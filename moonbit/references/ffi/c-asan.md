# AddressSanitizer (ASan) Validation for MoonBit C Bindings

Run native tests under AddressSanitizer to catch memory bugs in C stub code
(use-after-free, double-free, buffer overflows, leaks).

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

1. **`MOONBIT_ALLOCATOR=system`** disables bundled mimalloc so ASan tracks
   every allocation (see `c.md`).
2. **`MOON_CC` + `MOON_AR`** inject `-g -fsanitize=address -fno-omit-frame-pointer`
   into every compile and link invocation without modifying any `moon.pkg`.
   - Set `MOON_CC` to a single executable path (wrap flags in `/tmp/cc-asan`).
   - Always pass `MOON_AR` alongside a custom `MOON_CC` (`moon` otherwise looks
     for `ar` next to `MOON_CC`; `MOON_AR` is ignored unless `MOON_CC` is set).
   - Existing `cc-flags` / `stub-cc-flags` / `cc-link-flags` are preserved;
     only a hardcoded `"cc"` in `moon.pkg` bypasses `MOON_CC`.
3. **`ASAN_OPTIONS` / `LSAN_OPTIONS`**: `fast_unwind_on_malloc=0` improves
   stack traces; pass `LSAN_OPTIONS="suppressions=$PWD/.lsan-suppressions"` if
   using a suppression file.

## Platform Setup

- **macOS (Homebrew LLVM — ASan + LSan)**: `brew install llvm`, then set
  `ASAN_CC="$(brew --prefix llvm)/bin/clang"` and `MOON_AR=/usr/bin/ar`
  (Homebrew LLVM ships `llvm-ar`, not `ar`).
- **macOS (Apple Clang fallback — ASan only)**: keep `ASAN_CC=clang` and set
  `ASAN_OPTIONS="detect_leaks=0:fast_unwind_on_malloc=0"`.
- **Linux**: system `gcc` or `clang` supports ASan + LSan out of the box
  (minimal containers may need `libasan`).
- **Windows (MSVC)**: `cl.exe` never links mimalloc; temporarily add
  `/Z7 /fsanitize=address` to `cc-flags` and `stub-cc-flags` in
  `options(link: { "native": { ... } })`, run with `--target-dir _build-asan`,
  and revert `moon.pkg` afterwards.

## Leak Suppressions

macOS system libraries (`libobjc`, `libdispatch`, `dyld`) have known false
positives. Place `.lsan-suppressions` at the project root and pass its path via
`LSAN_OPTIONS`:

```plaintext
leak:_libSystem_initializer
leak:_objc_init
leak:libdispatch
```

Restrict suppressions to system/third-party libraries; fix leaks in your own
C stubs.

## Interpreting MoonBit-Specific ASan Reports

- **`heap-use-after-free`**: C object accessed after its finalizer ran or
  `moonbit_decref` was called too early; check `#borrow` vs `#owned` lifetimes.
- **`double-free`**: `moonbit_decref` called on an already-released object or
  `free()` called on a GC-owned external object container.
- **`heap-buffer-overflow`**: wrong byte-vs-element count passed to
  `moonbit_make_bytes` / `moonbit_make_int32_array`.
- **`detected memory leaks`**: C allocation missing a finalizer via
  `moonbit_make_external_object`, or missing `moonbit_decref` on `#owned`.
