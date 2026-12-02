# MoonBit C FFI Reference

Step-by-step workflow for binding any C library to MoonBit using native FFI.

**Use this reference when**:
- Adding `extern "c" fn` declarations for a C library
- Writing C stub files (`moonbit.h`, `MOONBIT_FFI_EXPORT`)
- Configuring `moon.pkg` for native builds (`native-stub`, `link.native`)
- Choosing `#borrow` vs ownership transfer for FFI parameters
- Wrapping C handles with external objects and finalizers
- Implementing callback trampolines (closures or `FuncRef`)
- Converting strings between MoonBit (UTF-16) and C (UTF-8)
- Running AddressSanitizer to catch memory bugs

**Companion references:**
- `c-ownership.md` — detailed `#owned` / `#borrow` semantics, `moonbit_incref`/`decref` rules
- `c-callbacks.md` — callback trampolines (FuncRef, closures)
- `c-sources.md` — strategies for including C library sources
- `c-asan.md` — AddressSanitizer validation

## Type mapping

Map C types to MoonBit types before writing any declarations.

| C Type | MoonBit Type | Notes |
|---|---|---|
| `int`, `int32_t` | `Int` | 32-bit signed |
| `uint32_t` | `UInt` | 32-bit unsigned |
| `int64_t` | `Int64` | 64-bit signed |
| `uint64_t` | `UInt64` | 64-bit unsigned |
| `float` | `Float` | 32-bit float |
| `double` | `Double` | 64-bit float |
| `bool` | `Bool` | **ABI is** `int32_t`, **not C99** `_Bool` — see Bool pitfall below |
| `uint8_t`, `char` | `Byte` | Single byte |
| `void` | `Unit` | Return type only |
| `void *` (opaque, GC-managed) | `type Handle` (opaque) | External object with finalizer |
| `void *` (opaque, C-managed) | `#external pub type Handle` | No GC tracking; C manages lifetime |
| `const uint8_t *`, `uint8_t *` | `Bytes` or `FixedArray[Byte]` | Use `#borrow` if C doesn't store it |
| `const char *` (UTF-8 string) | `Bytes` | Null-terminated by runtime; pass directly to C |
| `struct *` (small, no cleanup) | `struct Foo(Bytes)` | Value-as-Bytes pattern |
| `struct *` (needs cleanup) | `type Foo` (opaque) | External object with finalizer |
| `int` (enum/flags) | `UInt`, `Int`, or constant `enum` | `enum Foo { A = 0; B = 1 }` maps to `int32_t` |
| callback function pointer | `FuncRef[...]` or closure | See `c-callbacks.md` |
| output `int *` | `Ref[Int]` | Borrow the Ref |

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

**Key fields** (all inside `options(...)`; verified on moon 0.1.20261016 —
`link(native(...))` does not parse):

| Field | Purpose |
|---|---|
| `"native-stub"` | C source files to compile. Must be in the same directory as `moon.pkg`. |
| `targets` | Gate `.mbt` files to backends: `"ffi.mbt": ["native"]` |
| `link: { "native": { "cc-flags": ... } }` | Compile flags (`-I`, `-D`). Only for system libraries. |
| `link: { "native": { "cc-link-flags": ... } }` | Linker flags (`-L`, `-l`). Only for system libraries. |
| `link: { "native": { "stub-cc-flags": ... } }` | Compile flags for stub files only |
| `link: { "native": { "exports": [...] } }` | Export MoonBit functions to C (reverse direction) |

> **Warning — `supported_targets`:** Avoid package-wide `supported_targets = "native"` unless the whole package is native-only. Use `targets` to gate individual files when only the FFI file is native-specific.

> **Warning — `cc` / `cc-flags` portability:** Setting `cc` disables TCC for debug builds. Setting `cc-flags` with `-I` / `-L` breaks Windows portability. Only set these for system libraries.

**Including library sources**: all files in `"native-stub"` must be in the same directory as `moon.pkg`. For inclusion strategies (flattening, header-only, system library linking), see `c-sources.md`.

### Phase 2: FFI layer

Write extern declarations and C stubs together. Keep externs private; expose safe wrappers in Phase 3. Both `extern "c"` and `extern "C"` are valid — pick one and be consistent.

#### Critical — `Bool` ABI mismatch with C `bool`

MoonBit `Bool` uses `int32_t` (4 bytes) in the C ABI, but C99 `bool` / `_Bool` is typically 1 byte. **You cannot directly bind a C function that returns or accepts `bool` using MoonBit `Bool`.** Write a C stub that converts:

```c
// WRONG: direct passthrough to C bool function
//   extern "c" fn is_ready() -> Bool = "IsReady"
//   ^^^ IsReady() returns bool (_Bool, 1 byte), MoonBit reads int32_t — ABI mismatch

// CORRECT: stub wrapper that casts bool → int
MOONBIT_FFI_EXPORT
int32_t moonbit_is_ready(void) {
  return (int)IsReady();  // bool → int widens to int32_t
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

**Rule**: never bind directly to a C symbol that uses `bool` in its signature. Always interpose a stub.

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

`#external` is an annotation (like `#borrow` and `#owned`) — it goes on its own line BEFORE the `type` declaration, not on the same line.

No C stub wrapper or `moonbit_make_external_object` needed — the extern calls the C function directly. Use this when the C API has explicit create/destroy and you want manual lifetime control, OR for **borrowed opaque pointers** (transfer="none"), like signal parameters or borrowed returns that you must not free.

#### Ownership annotations

| Annotation | When to use |
|---|---|
| `#borrow(param)` | C only reads during the call; does not store a reference |
| `#owned(param)` | Ownership transfers to C; C must `moonbit_decref` when done |

Rules:
- Annotate every non-primitive parameter as `#borrow` or `#owned` — an
  unannotated pointer-typed parameter is a compile error (`unannotated_ffi`,
  0055, error by default).
- Primitives (`Int`, `UInt`, `Bool`, `Double`, etc.) are passed by value — no annotation needed.
- If unsure whether C stores a reference, do NOT use `#borrow`.
- Use `Ref[T]` with `#borrow` for output parameters where C writes a value back.

See `c-ownership.md` for detailed semantics.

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

**Never** use `T?` (nullable) as the return type of an `extern "c" fn` that returns a GC-managed external object. MoonBit's C ABI doesn't correctly map C `NULL` → `None` for external objects — you'll always get `None` even when the C side returns a valid pointer.

Use the `Ref[T]` output parameter pattern instead:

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

For the full API, read `$MOON_HOME/lib/moonbit.h` (default `MOON_HOME` is `~/.moon`).

### Phase 3: MoonBit API

Build safe public wrappers over the raw externs.

**Type declarations:**

```mbt nocheck
///|
type Parser               // opaque, backed by external object (has finalizer)

///|
struct Settings(Bytes)    // value type, backed by GC-managed Bytes

///|
struct Node(Bytes)        // small value struct
```

**Safe constructors and methods:**

```mbt nocheck
///|
pub fn Parser::create() -> Parser {
  ts_parser_new()
}

///|
pub fn Parser::set_language(self : Parser, language : Language) -> Bool {
  ts_parser_set_language(self, language)
}
```

**Error mapping:**

```mbt nocheck
///|
pub fn result_from_status(status : Int) -> Unit raise {
  if status < 0 {
    raise MyLibError(status)
  }
}
```

For callback patterns (FuncRef, closures, trampolines), see `c-callbacks.md`.

### Phase 4: Testing

```bash
moon test --target native -v
```

Run with AddressSanitizer to catch memory bugs:

```bash
moon run --target native scripts/run-asan.mbtx -- \
  --repo-root <project-root> \
  --pkg moon.pkg \
  --pkg main/moon.pkg
```

The `run-asan.mbtx` script lives under the skill's `scripts/` directory. See `c-asan.md` for details.

## Decision table

| Situation | Pattern | Key action |
|---|---|---|
| C reads pointer only during call | `#borrow(param)` | No decref in C |
| C takes ownership of pointer | `#owned(param)` | C must `moonbit_decref` |
| C handle needs cleanup on GC | External object + finalizer | `moonbit_make_external_object` |
| C pointer, C manages lifetime | `#external` annotation on `type` | No GC tracking; call C destroy explicitly |
| Small C struct, no cleanup | Value-as-Bytes | `moonbit_make_bytes` + `struct Foo(Bytes)` |
| Borrowed opaque pointer (transfer="none") | `#external pub type Foo` | No finalizer, no RC overhead |
| C returns null on failure (external object) | `Ref[T]` output + error code | Avoid `T?` return — ABI broken |
| Callback with data parameter | FuncRef + Callback trick | See `c-callbacks.md` |
| Callback without data parameter | FuncRef only | See `c-callbacks.md` |
| C string (UTF-8) output | `Bytes` across FFI | `moonbit_make_bytes` + `memcpy` in C; `@utf8.decode_lossy` in MoonBit |
| C function uses `bool` in signature | Stub wrapper with `int` | Return `(int)c_func()` in C; accept `int`, cast `(bool)` when calling C |
| Output parameter (`int *result`) | `Ref[T]` with `#borrow` | C writes into Ref; MoonBit reads `.val` |

## Common pitfalls

1. **`#borrow` when C stores the pointer.** GC may collect the object while C holds a stale reference. Only borrow for call-scoped access.

2. **Forgetting `moonbit_decref` on `#owned` parameters.** Every `#owned` non-primitive parameter transfers ownership to C (leaving a pointer-typed parameter unannotated is compile error `unannotated_ffi`, 0055). Missing decrefs leak memory.

3. **Calling `free()` on external object containers.** The GC manages the container. Finalizers must only release the inner C resource.

4. **Using `moonbit_make_bytes` for structs with inner pointers.** Bytes have no finalizer, so inner heap allocations leak. Use external objects instead.

5. **Missing `moonbit_incref` before callback invocation.** When C calls back into MoonBit, the GC may run. Incref MoonBit-managed objects before the call; decref after.

6. **Forgetting `MOONBIT_FFI_EXPORT`.** Without it, the function is invisible to the MoonBit linker.

7. **Binding directly to C functions that use `bool`.** MoonBit `Bool` is `int32_t` (4 bytes), but C99 `bool` / `_Bool` is 1 byte. Directly binding `extern "c" fn foo() -> Bool = "c_foo"` where `c_foo` returns `bool` causes an ABI mismatch — MoonBit reads 4 bytes from the return register but only 1 byte was set, leaving garbage in the upper bytes. **Always write a C stub** that returns `int` (cast via `(int)`) for Bool return values, and accepts `int` for Bool parameters. This applies to both return types and parameters.

8. **`extern "c" fn ... -> T?` for external objects.** The Option encoding doesn't match the raw pointer return. `None` is always returned. Use `Ref[T]` output pattern + error code instead.

9. **Hand-rolling String↔Bytes/C-string conversion.** Do not write manual byte loops (`c.to_int() & 0xff`, custom `cstr` helpers) or C-side conversion helpers — always use `moonbitlang/core/encoding/utf8` for String↔Bytes at FFI boundaries.

10. **Stringly-typed wrapper APIs.** Safe wrappers should return domain types (enums/structs), not `String` or tuples. For raw `#external` C pointer types, expose `is_null()` on the pointer type itself rather than wrapping every return in `Option` (an intentional FFI exception to the general `Option`-for-absence rule in `types.md`; GC-managed external objects still return `T?` via the `Ref[T]` pattern above). Don't prefix or suffix extern binding names with `ffi_` / `_ffi` — name raw externs after the C symbol and keep them private.

11. **Reaching for runtime `dlopen`/`dlsym` to dodge link problems.** Loading symbols at runtime instead of `link.native` config is situational — legitimate for genuinely optional dependencies, wrong as a workaround for a toolchain limitation (e.g. tcc lacking `-framework` support in debug `moon test`). Before converting an existing link-config approach to `dlopen`, discuss with the user; prefer fixing or scoping the dev loop (e.g. release-mode tests) instead.

12. **Disabling the bundled mimalloc (Linux allocator conflicts).** The toolchain (moonc ≥ v0.10.5) links mimalloc into every native executable via `$MOON_HOME/lib/libmoonbitrun.o`, which can crash libraries a MoonBit executable dlopens (observed with CEF: SIGSEGV inside glibc `malloc_usable_size`). Select the system allocator per build with an environment variable:

    ```sh
    MOONBIT_ALLOCATOR=system moon build --target native   # or test/run; values: mimalloc | system
    ```

    moon then compiles the runtime with `-DMOONBIT_ALLOCATOR=MOONBIT_ALLOCATOR_SYSTEM` and stops linking `libmoonbitrun.o`; setting `MOON_CC` has the same effect. Set it in every build (CI too) and verify with `nm <exe> | grep -c mi_malloc` → 0. Do **not** replace `libmoonbitrun.o` with an empty object any more: on moon 0.1.20261016 the runtime calls `mi_malloc`/`mi_free` directly, so the link fails with undefined `_mi_malloc`/`_mi_free`. MSVC (`cl.exe`) and tcc builds never use mimalloc.

## See also

- `c-ownership.md` — ownership semantics, `#owned`/`#borrow` rules, `moonbit_incref`/`decref` operations
- `c-callbacks.md` — FuncRef, closures, trampolines
- `c-sources.md` — C library source inclusion strategies
- `c-asan.md` — AddressSanitizer validation workflow

JS / Wasm / Wasm-GC FFI (`extern "js"`, host imports, `#module`) is not covered here — see `js-wasm.md`.
