# Including C Library Sources

How to include C library sources in MoonBit native builds.

## Constraint

The `moon` toolchain compiles `native-stub` files from the package directory
only — it does not recurse into subdirectories. All C source files must be in
the same directory as `moon.pkg`.

## Strategies

Choose the strategy that matches your library, listed by increasing complexity:

### Flat directory & header-only libraries

- **Flat directory**: copy `.c`/`.h` files directly into the package directory
  and list the `.c` files in `"native-stub"`.
- **Header-only (stb-style)**: copy the `.h` file into the package directory
  and define the implementation macro (e.g. `#define STB_IMAGE_IMPLEMENTATION`)
  inside a single `stub.c` listed in `"native-stub"`.

### System library linking

Include only headers in the stub and configure flags in `options(link: { "native": ... })`
(`project-config.md`). Remember that `"cc-link-flags"` in `moon.pkg` applies
only to executable/test packages (it does not propagate transitively from a
library dependency), and `-I`/`-L`/`-l` flags are GCC/Clang-only. For
cross-platform bindings (macOS frameworks, Linux `pkg-config`, Windows SDKs) or
transitive library link flags, use a module-level `--moonbit-unstable-prebuild`
`.mbtx` script with `vars` (`${build.*}`) and `link_configs` (`project-config.md`).

### Nested source tree (flattening)

Libraries with nested directories (e.g., `src/unix/async.c`, `lib/src/parser.c`)
must be **flattened** into the package directory. See below.

## Flattening Nested Source Trees

A flattening script (typically a shell or Python script) should handle three
concerns:

### 1. Filename mangling

Copy each source file into the package directory, encoding the original path
into a flat filename. A common convention is replacing `/` with `#`:

| Original path | Flattened filename |
|---|---|
| `lib/src/lib.c` | `tree-sitter#lib#src#lib.c` |
| `src/unix/async.c` | `uv#src#unix#async.c` |

The `#` has no special meaning to `moon` — it simply makes it easy to trace a
file back to its original location. Use a library-name prefix (e.g.,
`tree-sitter`, `uv`) to avoid collisions.

### 2. Include rewriting

After flattening, `#include "relative/path.h"` directives become invalid because
the directory structure is gone. The script should rewrite quoted includes to
reference the mangled filenames:

```c
// Before (original source)
#include "unix/internal.h"

// After (flattened)
#include "uv#src#unix#internal.h"
```

Only rewrite quoted includes (`#include "..."`), not system includes (`#include
<...>`). The script should also recursively copy and flatten any discovered
headers.

### 3. Platform-conditional guards

For cross-platform libraries, different source files are needed per OS. Wrap
platform-specific file contents in preprocessor guards so all variants can
coexist in a single `native-stub` list:

```c
// uv#src#win#async.c — Windows-only source
#if defined(_WIN32)
/* ... original source with rewritten includes ... */
#endif
```

`moon` compiles all `.c` files on every platform, but the guards ensure only
relevant code is included.

### Updating `moon.pkg`

When a library has many source files, the script should also update the
`native-stub` array in `moon.pkg` programmatically to stay in sync with the
files on disk.
