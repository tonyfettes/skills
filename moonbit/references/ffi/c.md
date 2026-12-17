# MoonBit C FFI Reference

Binding C libraries to MoonBit using native FFI (`extern "c"`, C stubs with
`moonbit.h`, `moon.pkg` native options, external objects, `#external`, strings,
and allocator configuration).

**Companion references:**
- `c-ownership.md` — `#owned` / `#borrow` semantics, `Ref[T]` outputs, `moonbit_incref`/`decref`
- `c-callbacks.md` — callback trampolines (`FuncRef`, closures)
- `c-sources.md` — C library source inclusion & nested-tree flattening
- `c-asan.md` — AddressSanitizer validation

## Type mapping

| C Type | MoonBit Type | Key action / notes |
|---|---|---|
| `int`, `int32_t` / `uint32_t` | `Int` / `UInt` | 32-bit signed / unsigned |
| `int64_t` / `uint64_t` | `Int64` / `UInt64` | 64-bit signed / unsigned |
| `float` / `double` | `Float` / `Double` | 32-bit / 64-bit float |
| `bool` | `Bool` | **ABI is `int32_t` (4 bytes), NOT C99 `_Bool` (1 byte)** — always interpose a C stub |
| `uint8_t`, `char` | `Byte` | Single byte |
| `void` | `Unit` | Return type only |
| `void *` (opaque, GC-managed) | `type Handle` (opaque) | `moonbit_make_external_object(finalizer, size)` |
| `void *` (opaque, C-managed) | `#external` on `pub type Handle` | No GC tracking; expose `is_null()` and call C destroy explicitly |
| `const uint8_t *`, `uint8_t *` | `Bytes` or `FixedArray[Byte]` | `#borrow` if C reads only during call; `#owned` if C retains |
| `const char *` (UTF-8 string) | `Bytes` | Runtime NUL-terminated; `@utf8.encode` / `@utf8.decode_lossy` |
| `struct *` (small, no cleanup) | `struct Foo(Bytes)` | Value-as-Bytes via `moonbit_make_bytes` |
| `struct *` (nullable return) | `Ref[Foo]` out-param + status | Avoid `T?` return on external objects (ABI broken) |
| `int` (enum/flags) | `UInt`, `Int`, or constant `enum` | Constant `enum` maps to `int32_t` |
| callback function pointer | `FuncRef[...]` or closure | See `c-callbacks.md` |
| output `int *` | `Ref[Int]` | `#borrow(out)`, C writes through pointer, MoonBit reads `.val` |

## Workflow

Follow these 4 phases in order.

### Phase 1: Project setup

Set up `moon.mod` and `moon.pkg` for native compilation.

**Module (`moon.mod`):** set `preferred_target = "native"` so that `moon build`/`test`/`run` default to native:

```
preferred_target = "native"
```

**Package (`moon.pkg`):**

```
options(
  "native-stub": ["stub.c"],
  targets: {
    "ffi.mbt": ["native"],
  },
  link: {
    "native": {
      "stub-cc-flags": "-DMY_LIB_STATIC",
    },
  },
)
```

**Key fields** (all inside `options(...)`; full backend keys in `project-config.md`):

| Field | Purpose |
|---|---|
| `"native-stub"` | C source files to compile (must live in the same directory as `moon.pkg`). |
| `targets` | Gate `.mbt` files to backends: `"ffi.mbt": ["native"]` |
| `link: { "native": { "cc-flags": ... } }` | Compile flags (`-I`, `-D`) for generated C (system libraries only) |
| `link: { "native": { "cc-link-flags": ... } }` | Linker flags (`-L`, `-l`) — **applies only to executable/test packages, not transitively from libraries** (use `--moonbit-unstable-prebuild` `link_configs` for library bindings; see `project-config.md`) |
| `link: { "native": { "stub-cc-flags": ... } }` | Compile flags for stub files only |

> **Target gating:** Set `supported_targets = "native"` on native-only binding packages so `moon check --target all` skips them cleanly. Use file-level `targets` alone only when other backends have real implementations.

> **Portability:** Setting `"cc"` disables TCC for debug builds; hardcoding `-I`/`-L` in `cc-flags` breaks Windows portability. Use `--moonbit-unstable-prebuild` (`project-config.md`) for cross-platform library discovery.

**Including library sources**: see `c-sources.md` for strategies (flat, header-only, flattening nested trees, system libraries).

### Phase 2: FFI layer

Write extern declarations and C stubs together. Keep externs private; expose safe wrappers in Phase 3. Both `extern "c"` and `extern "C"` are valid — pick one and be consistent.

#### Critical — `Bool` ABI mismatch with C `bool`

MoonBit `Bool` uses `int32_t` (4 bytes) in the C ABI, but C99 `bool` / `_Bool` is typically 1 byte. **You cannot directly bind a C function that returns or accepts `bool` using MoonBit `Bool`.** Write a C stub that converts:

```c
// Stub wrapper that widens C bool (1 byte) to int32_t (4 bytes)
MOONBIT_FFI_EXPORT
int32_t moonbit_is_ready(void) {
  return (int)IsReady();
}
```

```mbt nocheck
extern "c" fn is_ready() -> Bool = "moonbit_is_ready"
```

Same for parameters — accept `int` in the stub, cast to `bool` when calling C:

```c
MOONBIT_FFI_EXPORT
unsigned int moonbit_load_depth(int w, int h, int use_rb) {
  return rlLoadTextureDepth(w, h, (bool)use_rb);  // int → bool
}
```

#### External object pattern (C handle with cleanup, GC-managed)

```mbt nocheck
///|
type Parser  // opaque type backed by external object

///|
extern "c" fn ts_parser_new() -> Parser = "moonbit_ts_parser_new"

///|
#borrow(parser)
extern "c" fn ts_parser_language(parser : Parser) -> Language = "moonbit_ts_parser_language"
```

```c
// stub.c
#include "tree_sitter/api.h"
#include <moonbit.h>

typedef struct { TSParser *parser; } MoonBitTSParser;

static void moonbit_ts_parser_destroy(void *ptr) {
  ts_parser_delete(((MoonBitTSParser *)ptr)->parser);
  // Do NOT free ptr — GC manages the container
}

MOONBIT_FFI_EXPORT
MoonBitTSParser *moonbit_ts_parser_new(void) {
  MoonBitTSParser *p = (MoonBitTSParser *)moonbit_make_external_object(
    moonbit_ts_parser_destroy, sizeof(TSParser *)
  );
  p->parser = ts_parser_new();
  return p;
}
```

#### `#external` annotation (C pointer, C-managed lifetime)

When C fully manages the pointer's lifetime (no GC cleanup needed), annotate the type with `#external`. The pointer is passed as raw `void*` without reference counting:

```mbt nocheck
///|
#external
pub type RawPtr  // void*, not GC-tracked

///|
extern "c" fn raw_create() -> RawPtr = "lib_create"

///|
extern "c" fn raw_destroy(ptr : RawPtr) = "lib_destroy"
```

Place `#external` on its own line directly above the `type` declaration (just
like `#borrow` and `#owned`). No C stub wrapper or
`moonbit_make_external_object` is needed — the extern calls the C function
directly. Use this when the C API has explicit create/destroy functions for
manual lifetime control, or for **borrowed opaque pointers** (`transfer="none"`),
such as signal parameters or borrowed returns that you must not free.

#### Ownership annotations

Annotate every non-primitive FFI parameter with `#borrow(param)` (C reads only
during the call) or `#owned(param)` (C takes ownership and must call
`moonbit_decref`) — omitting the annotation is compile error 0055. See
`c-ownership.md` for full rules, `Ref[T]` outputs, and `incref`/`decref`.

#### String conversion across FFI

MoonBit `Bytes` is null-terminated by the runtime, so it can be passed directly to C functions expecting `const char *`. For the reverse (C string → MoonBit), use `moonbit_make_bytes` + `memcpy`:

```c
// C side: return a C string as MoonBit Bytes
MOONBIT_FFI_EXPORT
moonbit_bytes_t moonbit_get_name(void *handle) {
  const char *str = lib_get_name(handle);
  int32_t len = strlen(str);
  moonbit_bytes_t bytes = moonbit_make_bytes(len, 0);
  memcpy(bytes, str, len);
  return bytes;  // if str was malloc'd, free(str) before returning
}
```

```mbt nocheck
// MoonBit side: decode UTF-8 Bytes to String
// Requires import "moonbitlang/core/encoding/utf8" in moon.pkg
///|
pub fn get_name(handle : Handle) -> String {
  @utf8.decode_lossy(moonbit_get_name(handle))
}
```

#### Value-as-Bytes pattern (small struct, no cleanup)

```c
MOONBIT_FFI_EXPORT
void *moonbit_settings_new(void) {
  return moonbit_make_bytes(sizeof(settings_t), 0);
}
```

```mbt nocheck
///|
struct Settings(Bytes)  // backed by GC-managed Bytes, no finalizer
```

#### Nullable external object returns — use `Ref[T]` output pattern

Return nullable GC-managed external objects via a `#borrow` `Ref[T]` output
parameter + status code (MoonBit's C ABI does not map C `NULL` to `T?`, so an
extern returning `T?` yields `None`):

```c
// C side: writes into *out, returns error code
MOONBIT_FFI_EXPORT
int32_t moonbit_foo_new(MoonBitFoo **out, /* ... args ... */) {
  MoonBitFoo *f = /* construct or NULL */;
  if (!f) return -1;
  *out = f;
  return 0;
}
```

```mbt nocheck
///|
#borrow(out)
extern "c" fn moonbit_foo_new(out : Ref[Foo], /* args */) -> Int = "moonbit_foo_new"

///|
pub fn Foo::create(/* args */) -> Foo? {
  let out = Ref(moonbit_foo_placeholder()) // returns a valid-but-empty Foo
  let code = moonbit_foo_new(out, /* args */)
  if code == 0 { Some(out.val) } else { None }
}
```

You need a `moonbit_foo_placeholder()` that returns a valid-but-empty external object for `Ref` initialization.

#### `moonbit.h` core API

| API | Purpose |
|---|---|
| `moonbit_make_external_object(finalizer, size)` | GC-tracked object with cleanup finalizer |
| `moonbit_make_bytes(len, init)` | GC-managed byte array (MoonBit `Bytes`) |
| `moonbit_incref(ptr)` | Prevent GC collection of C-held object |
| `moonbit_decref(ptr)` | Release C's reference (pair with incref) |
| `Moonbit_array_length(arr)` | Length of GC-managed array or Bytes |
| `MOONBIT_FFI_EXPORT` | Required macro on all exported functions |

For the full API, read `$MOON_HOME/include/moonbit.h` (default `MOON_HOME` is `~/.moon`).

### Phase 3: MoonBit API

Build safe public wrappers over the raw externs (constructors, methods, and
error mapping from C status codes):

```mbt nocheck
///|
pub fn Parser::create() -> Parser {
  ts_parser_new()
}

///|
pub fn Parser::set_language(self : Parser, language : Language) -> Bool {
  ts_parser_set_language(self, language)
}

///|
pub fn result_from_status(status : Int) -> Unit raise {
  if status < 0 {
    raise MyLibError(status)
  }
}
```

For callback patterns (`FuncRef`, closures, trampolines), see `c-callbacks.md`.

### Phase 4: Testing

```bash
moon test --target native -v
```

Run AddressSanitizer (`MOONBIT_ALLOCATOR=system` + `MOON_CC` wrapper) to catch memory bugs — see `c-asan.md`.

## Additional C FFI guidelines

1. **Mark every exported C stub `MOONBIT_FFI_EXPORT`** and release only the inner C resource in finalizers (never `free()` the GC-owned external object container).
2. **Design typed wrapper APIs**: return domain structs/enums from public wrappers, and name private raw externs directly after the C symbol. For raw `#external` C pointer types, expose `is_null()` directly (an intentional FFI exception to the `Option`-for-absence rule in `types.md`; GC-managed external objects still return `T?` via the `Ref[T]` pattern above).
3. **Prefer `link.native` over runtime `dlopen`/`dlsym`**: reserve `dlopen`/`dlsym` for genuinely optional dependencies (discuss with the user before replacing `link.native` to work around a dev-loop/TCC issue; release-mode tests often suffice).
4. **Disabling bundled mimalloc (Linux allocator conflicts)**: native executables link mimalloc via `$MOON_HOME/lib/libmoonbitrun.o`, which can conflict with `dlopen`'d libraries (e.g. CEF). Select the system allocator per build:

   ```sh
   MOONBIT_ALLOCATOR=system moon build --target native   # or test/run; values: mimalloc | system
   ```

   This compiles the runtime with `-DMOONBIT_ALLOCATOR=MOONBIT_ALLOCATOR_SYSTEM` and omits `libmoonbitrun.o` (`MOON_CC` has the same effect; MSVC and TCC never use mimalloc). Set it in every build (including CI) and verify `nm <exe> | grep -c mi_malloc` is `0`.

For JS / Wasm / Wasm-GC FFI (`extern "js"`, host imports, `#module`), see `js-wasm.md`.
