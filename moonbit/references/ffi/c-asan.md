# AddressSanitizer (ASan) Validation for MoonBit C Bindings

Reference for detecting memory bugs in C stub code using AddressSanitizer.

## Why ASan Matters

C bindings introduce manual memory management invisible to MoonBit's GC. These
bugs silently corrupt memory or leak resources. ASan catches them at runtime:

| Bug Class | Typical Cause in Bindings |
|---|---|
| Use-after-free | Accessing a C object after its finalizer ran |
| Double-free | Calling `moonbit_decref` on an already-released object |
| Memory leaks | Missing finalizer via `moonbit_make_external_object` |
| Buffer overflow | Wrong size passed to `moonbit_make_bytes` |
| Use-after-return | Returning a pointer to a local C variable |

## Quick Start (Linux / macOS)

No `moon.pkg` edits are needed. Create a small temporary compiler wrapper so
MoonBit compiles and links the runtime, generated C, and every package's
`native-stub` with ASan in one pass:

```sh
cat > /tmp/cc-asan <<'EOF'
#!/usr/bin/env bash
for arg in "$@"; do
  case "$arg" in
    -dumpmachine|--version|-v) exec "${ASAN_CC:-cc}" "$@" ;;
  esac
done
exec "${ASAN_CC:-cc}" -g -fsanitize=address -fno-omit-frame-pointer "$@"
EOF
chmod +x /tmp/cc-asan
```

Run tests against a dedicated `--target-dir` (keeps `_build/` clean):

```sh
MOONBIT_ALLOCATOR=system \
MOON_CC=/tmp/cc-asan \
MOON_AR="$(which ar)" \
ASAN_OPTIONS="detect_leaks=1:fast_unwind_on_malloc=0" \
  moon test --target native --target-dir _build-asan
```

### How It Works

1. **`MOONBIT_ALLOCATOR=system`** compiles the native runtime against libc
   `malloc` and omits the bundled mimalloc (`libmoonbitrun.o`), which would
   otherwise intercept allocations and hide them from ASan (`MOON_CC` has the
   same effect; see `c.md`).
2. **`MOON_CC` + `MOON_AR`** inject `-g -fsanitize=address -fno-omit-frame-pointer`
   into every compile and link invocation without modifying any `moon.pkg`.
   - `MOON_CC` must point to a single executable path (not `"cc -fsanitize=address"`).
   - `MOON_AR` is required alongside a custom `MOON_CC`, because `moon`
     otherwise looks for `ar` in the same directory as `MOON_CC` (`MOON_AR` is
     ignored unless `MOON_CC` is set).
   - Existing `cc-flags` / `stub-cc-flags` / `cc-link-flags` in `moon.pkg` are
     preserved automatically; only a hardcoded `"cc"` in `moon.pkg` would bypass
     `MOON_CC`.
3. **`ASAN_OPTIONS` / `LSAN_OPTIONS`**:
   - `fast_unwind_on_malloc=0` produces more accurate stack traces.
   - Pass `LSAN_OPTIONS="suppressions=$PWD/.lsan-suppressions"` if you have a
     suppression file (see below).

## Platform Setup

### macOS

- **Homebrew LLVM** (preferred — supports both ASan and LSan): install with
  `brew install llvm`, then set `ASAN_CC="$(brew --prefix llvm)/bin/clang"` and
  `MOON_AR=/usr/bin/ar` (Homebrew LLVM ships `llvm-ar`, not `ar`).
- **Apple Clang (Xcode 15+)** (fallback — ASan only, no LSan): keep default
  `ASAN_CC=clang` and set `ASAN_OPTIONS="detect_leaks=0:fast_unwind_on_malloc=0"`.

### Linux

System `gcc` or `clang` supports both ASan and LSan out of the box. On minimal
container images, install `libasan` (e.g., `apt-get install libasan6` or the
matching distro package).

### Windows (MSVC)

`moon` never links mimalloc into MSVC builds (for non-MSVC toolchains, set
`$env:MOONBIT_ALLOCATOR = "system"`). To instrument with MSVC `cl.exe`,
temporarily add `/Z7 /fsanitize=address` to `cc-flags` and `stub-cc-flags` in
`options(link: { "native": { ... } })` for packages with `native-stub` and test
entry packages, run `moon test --target native --target-dir _build-asan`, and
revert `moon.pkg` afterwards.

## Leak Suppressions

macOS system libraries (`libobjc`, `libdispatch`, `dyld`) have known leaks that
trigger false positives. Place `.lsan-suppressions` at the project root:

```plaintext
leak:_libSystem_initializer
leak:_objc_init
leak:libdispatch
```

Each `leak:<pattern>` is matched against stack traces; if any frame matches, the
leak is suppressed. Pass it via `LSAN_OPTIONS="suppressions=$PWD/.lsan-suppressions"`.

Restrict `.lsan-suppressions` to system/third-party libraries you do not
control; fix leaks reported in your own C stub functions.

## Interpreting Results

### heap-use-after-free

Object was freed but still accessed. Check finalizer order and that
`moonbit_decref` is not called too early. Verify raw C pointers do not outlive
the MoonBit wrapper.

### double-free

Same pointer freed twice. Ensure each C resource has exactly one owner. Check
that `moonbit_decref` is not called on already-released objects.

### heap-buffer-overflow

Writing past allocated buffer. Check `moonbit_make_bytes` and
`moonbit_make_int32_array` size calculations, especially byte-count vs
element-count conversions.

### detected memory leaks

C allocations not freed. Verify every C allocation is wrapped with
`moonbit_make_external_object` so a finalizer is registered for cleanup.

### Fix Workflow

1. Read the ASan stack trace to find the first frame in your C stub code.
2. Identify which external object or buffer is involved.
3. Trace its lifetime: creation, `incref`/`decref` calls, finalizer registration.
4. Fix the root cause and re-run under ASan to confirm.
