# MoonBit Project Configuration

Module/package/workspace configuration: `moon.mod`, `moon.pkg`, `moon.work`,
dependencies, imports & aliases, `using` re-exports, conditional compilation,
link configuration, warning control, and pre-build commands.

Day-to-day `moon` commands and the dev/test workflow are in `toolchain.md`.

## Package management

```sh
moon add moonbitlang/x[@0.4.6]       # add latest or pinned version
moon remove moonbitlang/x            # remove dependency
moon update                          # refresh registry index
moon search <keyword> [--json]       # search registry modules/packages
moon view user/module[@version]      # metadata (--versions lists releases & deprecations)
moon view <username>                 # user's published modules
moon tree [--package] [--json]       # inspect resolved dependency graph
moon fetch <owner>/<mod>[@<ver>]     # download source to .repos/ without adding to moon.mod
```

## `moon.mod` (module metadata)

```
name = "username/hello"
version = "0.1.0"
readme = "README.mbt.md"
repository = ""
license = "Apache-2.0"
keywords = []
description = "..."
preferred_target = "native"   # optional: default backend when none is specified
source = "src"                # optional: default is "."
private = true                # optional: requests restricted visibility on `moon publish`

import {
  "moonbitlang/x@0.4.6",
}
```

Manage `import` with `moon add` / `moon remove` (and `moon fmt` to normalize
manifests). Set `preferred_target = "native"` for FFI/native modules so
`moon build`/`test`/`run` default to native.

## `moon.work` (workspace manifest)

A `moon.work` file at the repository root manages **multiple modules** in one
repo (each member keeps its own `moon.mod`). Local path dependencies are **not**
accepted in `moon.mod` `import` — use `moon.work` for local multi-module graphs:

```
members = [
  "./mod_a",
  "./mod_b",
]
```

Manage it with `moon work`:

- `moon work init mod_a mod_b` — create `moon.work`
- `moon work use mod_c` — add a member
- `moon work sync` — align cross-member versions in member `moon.mod` files

Rules and caveats:

- Run workspace-wide commands at the root (`moon check --target all`, `moon test`, `moon info`, `moon clean`), and single-module commands inside the member (`moon -C mod_a publish`).
- A `moon.work` colocated in the same directory as a `moon.mod` takes precedence over that `moon.mod` and warns unless `"."` is listed in `members`.
- Override workspace discovery with `MOON_WORK=off` or `MOON_WORK=<path>`.
- **Mixed-target workspaces**: pass `--target js|native` explicitly for target-specific checks/tests. `moon info` always writes `pkg.generated.mbti` from each package's canonical backend (`moon info --target <backend>` only diffs without overwriting `.mbti`). `moon check --target all` covers backends on the current OS, not other OSes' `#cfg` branches.

## `moon.pkg` (package configuration)

Modern (preferred):
```
import {
  "username/hello/liba",
  "moonbitlang/x/encoding" @libb,
}
import {
  "username/hello/test_helpers",
} for "test"
import {
  "username/hello/internal_test_helpers",
} for "wbtest"
pkgtype(kind: "executable")
```

`pkgtype(kind: ...)` sets the package kind: `"library"` (default),
`"executable"` (has `fn main`), or `"foreign_library"` (force-linked for
foreign consumers). Keep executables as entry points only: importing an
executable package from another package warns now and is slated to become an
error — move reusable code into a library package.

Use `supported_targets = "<target-set>"` at top level when the whole package
only supports selected backends: `"native"` (single), `"+js+wasm-gc"` (explicit
set), `"+all-js"` (all except js). `moon.mod` accepts the same field; the
effective set is the module∩package intersection.

List a backend in `supported_targets` only when the package has a real
implementation there — leave unsupported backends off `supported_targets`
rather than adding fail-closed stub files that return `None`/failure. Replacing
an FFI call with a portable implementation is a real implementation and is fine.

```
supported_targets = "native"
pkgtype(kind: "executable")
```

Command behavior: `moon check/build/test/bench` keep only packages supporting
the selected target; `moon info` skips unsupported packages with a warning; if
a *required dependency* doesn't support the target, the command fails with a
dependency-path error. Omitting the field means all backends. For
backend-specific **main** packages, `supported_targets` must accompany
file-level `targets` — see the pitfall in "Conditional compilation".

Other top-level declarations:

- `formatter(ignore: [ "generated.mbt" ])` — files `moon fmt` skips (pre-build outputs are skipped automatically)
- `max_concurrent_tests = 2` — cap parallel test executables in this package
- `regex_backend = "table"` — `auto` / `block` / `table` / `runtime`
- `proof_enabled = true` — include this package in `moon prove` (`proof.md`)
- `virtual(...)` — see "Virtual packages" below

Settings without a direct form stay in `options(...)` (object keys inside
`{ }` must be quoted strings — unquoted keys are a parse error): `targets`,
`link`, `"native-stub"`, `overrides`, `"bin-name"`, `"bin-target"`,
`experimental: true` (mark this package experimental), and
`"allow-experimental-packages": ["moonbitlang/core/simd"]` (or `true` to
acknowledge importing experimental packages without manifest warnings).

Packages are per directory. Directories without a `moon.pkg` are not recognized as packages.

### Virtual packages

A virtual package is an interface (declared in a `pkg.mbti` file) whose
implementation downstream users can swap — e.g. replacing
`moonbitlang/core/abort` behavior:

```
// interface package (pkg.mbti declares the API):
virtual(has_default: true)   // true = ships a fallback impl
// implementing package:
virtual(implement: "moonbitlang/core/abort")
// consumer (executable) package:
options(overrides: [ "moonbitlang/dummy_abort/abort_show_msg" ])
```

A package declares `virtual(...)` at most once — `has_default` and
`implement` cannot be combined. Consumers without an override get the default
implementation when `has_default` is `true`.

## Package importing & aliases

- Import format: `"module_name/package_path"`
- Usage in code: `@alias.function()` to call imported functions
- **Default alias**: last part of path (e.g. `liba` for `username/hello/liba`)
- **Custom alias**: `import { "moonbitlang/x/encoding" @enc }` → `@enc.encode()` (unnecessary when last path segment is identical to alias)
- In `_test.mbt` / `_wbtest.mbt` files, the package being tested is auto-imported

Example:
```mbt nocheck
// After importing "username/hello/liba" in moon.pkg:
fn main {
  println(@liba.hello())
}
```

## `using` re-exports

`using` brings symbols from another package into the current one without the `@pkg.` prefix. With `pub using`, those symbols are also re-exported as part of the current package's public API:

```mbt nocheck
// In pkg_b
pub using @pkg_a { incr, type Counter, trait Tickable }
```

Now downstream callers can write `@pkg_b.incr(...)` and it resolves to `@pkg_a.incr(...)`. This is the cleanest way to:

- **Split a package gradually** — re-export from the new package, migrate callers one at a time, then move the actual definitions later (see `refactoring.md`).
- **Provide a curated facade** — collect symbols from several public packages into one public-facing one.

Without `pub`, `using` brings names into local scope without re-exporting.
`import { ... }` in `moon.pkg` adds a package dependency, while `using` in
`.mbt` re-exports or aliases symbols from an already-imported package.

### `internal/` packages

A package at `<a>/<b>/<c>/internal/<x>` is only importable from `<a>/<b>/<c>` and its descendants. Use this for implementation support that should not leak into your public API: scanners, parsers for sub-syntax, escaping/encoding helpers, validation helpers, low-level algorithms, private helper result types.

### Type ownership: `pub using` is for facade ergonomics, not type ownership

A package should own the public concrete types whose constructors, fields, pattern matching, and methods users are expected to use. If users think of a type as `@foo.X`, define `X` in package `foo` — or in a **non-internal public package** that `foo` re-exports. Public type ownership matters more than implementation locality.

Re-exporting a type from a non-internal public package works: MoonBit implicitly loads the owning package for method lookup, so users can name a value `@foo.X` and still call methods owned by `@bar.X`.

**Define public concrete types in the facade or a non-internal public package.**
External callers do not get implicit method-owner loading for `internal/*`
packages, so `x.method()` can fail when a public concrete type lives in
`internal/*` and is re-exported via `pub using`.

- Good: `pub using @parser { parse }`, `pub using @dom { type Node, to_markdown }` where `@parser` / `@dom` are public packages that own those APIs.
- Acceptable: `pub using @impl { decode_entities }` — a **value** from an internal package, if its signature exposes no internal types and it is intentionally public API.

When translating internal helper results into public types, enforcing public defaults, or hiding internal types, write an explicit wrapper in the public package. Keep `internal/*` types internal or limited to simple helper results.

## Standard library (`moonbitlang/core`)

`moonbitlang/core` needs no `moon.mod` dependency. Prelude items (`assert_eq`,
`assert_not_eq`, `inspect`, `debug_inspect`, `json_inspect`, `println`,
`eprintln`, `stdin`, `stdout`, `stderr`, `Buffer`, `StringBuilder`, `Array`,
`Map`, `Set`, `Ref`, `Json`, `Repr`, `Lazy`, `Regex`, `BytesRegex`, `Lexbuf`,
`StringScanner`, `BytesScanner`) need no `moon.pkg` import (importing their
home package without referencing `@pkg` warns `unused_package`, 0029).
Non-prelude core packages (`@utf8`, `@json`, `@argparse`, `@env`, `@path`,
`@test`, `@bench`, `@queue`, `@deque`, `@sorted_map`, `@simd`, etc.) require
explicit `moon.pkg` imports (warning 0071). Deriving `FromJson` or `Debug`
alone needs no `moon.pkg` import.

## Conditional compilation

### File-level `targets` (in `moon.pkg`)

Gate individual `.mbt` files to backends/modes. `targets` goes inside
`options(...)`:

```
options(
  targets: {
    "wasm_only.mbt": [ "wasm" ],
    "js_only.mbt": [ "js" ],
    "debug_only.mbt": [ "debug" ],
    "wasm_or_js.mbt": [ "wasm", "js" ],
    "not_js.mbt": [ "not", "js" ],
    "complex.mbt": [ "or", [ "and", "wasm", "release" ], [ "and", "js", "debug" ] ],
  },
)
```

Available conditions:
- **Backends**: `"wasm"`, `"wasm-gc"`, `"js"`, `"native"`
- **Build modes**: `"debug"`, `"release"`
- **Logical operators**: `"and"`, `"or"`, `"not"`

**Backend-specific main packages need BOTH mechanisms.** File-level `targets`
controls which backends a *file* compiles on; package-level `supported_targets`
(see the `moon.pkg` section) controls which backends the *package* exists on.
A wasm-only executable with only `targets: { "main.mbt": ["wasm"] }` fails
`moon check --target native` with E4067 "Missing main function in the main
package" — main.mbt is skipped but the package is still an executable. Add
`supported_targets = "wasm"` so root-level checks skip the whole package
(explicitly checking that package path with `--target native` then errors with
"does not support target backend", which is the expected semantics).

### Declaration and import `#cfg(...)`

Gate individual declarations with `#cfg(...)` on its own line directly above
the item. Supported predicates: `true`, `false`, `target="wasm"|"wasm-gc"|"js"|"native"`,
`platform="windows"|"macos"|"linux"`, and combinators `not(...)`, `all(...)`, `any(...)`:

```mbt nocheck
#cfg(platform="windows")
fn host_kind() -> String { "native-windows" }

#cfg(all(target="native", not(platform="windows")))
fn host_kind() -> String { "native-unix" }

#cfg(not(target="native"))
fn host_kind() -> String { "non-native" }
```

**Silent trap:** `platform="..."` implies `target="native"` (so
`platform="windows"` equals `all(target="native", platform="windows")`).
Under negation, `not(platform="windows")` matches **every non-native target
too** — write `all(target="native", not(platform="windows"))` for native
non-Windows.

In `moon.pkg`, prefix an `import` block with `#cfg(...)` (`target` predicates
only, not `platform`) to avoid `unused_package` warnings on other targets:

```
#cfg(any(target="native", target="wasm"))
import {
  "moonbitlang/core/async/fs",
}
```

### Single-module fullstack layout

One module can host `frontend/` (`supported_targets = "js"`), `backend/`
(`supported_targets = "native"`), and `shared/` (target-agnostic) packages —
per-package `supported_targets` lets each command build only the packages that
match its `--target`, while `shared/` compiles everywhere. Verify the whole
matrix with `moon check --deny-warn --target all` and `moon test --target all`.

## Link configuration & exports

### Exporting functions (`#export_name` + `foreign_library`)

Prefer `#export_name("...")` on functions in a `pkgtype(kind: "foreign_library")`
package over backend-specific `exports` lists in `options(link: ...)`:

```
// moon.pkg
pkgtype(kind: "foreign_library")
```

```mbt nocheck
///|
#export_name("add")
pub fn add_one(value : Int32) -> Int32 {
  value + 1
}
```

Rules (run `moon explain --attribute export_name` for details):

- The exported function must be `pub`, non-generic, have no optional arguments,
  not be a method, and have a body.
- Export names must be unique within the package (native requires valid C
  identifiers; Wasm accepts UTF-8 names).
- Exports are scoped to the artifact-producing package; wrap dependency
  functions there if you need to re-export them.
- Native `foreign_library` produces a static archive (`.a` / `.lib`), not a
  shared library, and the host must call `moonbit_init()` first.

### Backend link options

Place backend-specific linker settings in `options(link: { ... })` with quoted
backend and option keys (use `"exports"` here only when export sets/names must
differ by backend or source cannot be annotated):

```
options(
  link: {
    "native": {
      "cc-flags": "-I/path/to/include",
      "cc-link-flags": "-L/path/to/lib -lmylib",
    },
  },
)
```

Full per-backend key set (`//` comments are annotations only). To force-link
a non-executable package, use `pkgtype(kind: "foreign_library")`.

```
options(
  link: {
    "wasm": {
      "exports": ["hello", "foo:bar"],
      "heap-start-address": 1024,
      "import-memory": {
        "module": "env",
        "name": "memory"
      },
      "memory-limits": {                 // linear memory min/max (pages)
        "min": 1,
        "max": 65536
      },
      "shared-memory": true,             // enable shared linear memory
      "export-memory-name": "memory"
    },
    "wasm-gc": {
      "exports": ["hello"],
      "use-js-builtin-string": true,
      "imported-string-constants": "_"
    },
    "js": {
      "exports": ["hello"],
      "format": "esm"                    // "esm", "cjs", or "iife"
    },
    "native": {
      "cc": "gcc",
      "cc-flags": "-O2 -DMOONBIT",
      "cc-link-flags": "-s",
      "stub-cc-flags": "-DMY_LIB_STATIC",
      "exports": ["hello"]
    }
  },
)
```

## Warning control

In `moon.mod` / `moon.pkg`, use the top-level `warnings` field, or scope to a
single top-level declaration with `#warnings("-unused_value")`:

```
warnings = "+unnecessary_annotation"  // enable warning 73
warnings = "+73"                      // equivalent
warnings = "-alert_unsafe"            // disable a specific alert category
```

Prefixes: `+` enable, `-` disable (prefer fixing warnings at their source and
using `--deny-warn` in CI to fail builds). For `#alert` / `#internal` /
`#visibility` alert categories (`alert_<category>`), see `refactoring.md`.

Common warning numbers (current defaults):
- `1` — unused function/value; `2` — unused variable
- `11` / `partial_match` — partial pattern matching (**error** by default)
- `12` — unreachable code
- `25` / `test_unqualified_package` — blackbox test uses an implicitly imported name; write `@pkg.name`
- `29` / `unused_package` — unused import (including unused explicit `moonbitlang/core/*` imports)
- `71` / `core_package_not_imported` — core package used without an explicit `import`
- `73` / `unnecessary_annotation` — redundant annotations and over-qualified constructors (off by default)
- `82` / `ambiguous_braces` — bare `{}` (empty map / block / struct / JSON); write `Map([])`, `{ () }`, `T::{}`, or `Json::empty_object()`
- `99` / `pending_deprecated` — upcoming deprecations (enabled by default in `moon fix`)
- `100` / `mixed_multiline_string`, `101` / `unsafe_operation` — opt-in checks (off by default)

Run `moon explain --diagnostic` for the full list.

## Pre-build commands (`rule` / `dev_build`)

Generate files before `moon check` / `moon build` / `moon test` — e.g. embed
external data as MoonBit code. In `moon.pkg` DSL:

```
rule(name: "embed", command: ":embed -i $input -o $output --name data --text")
dev_build(rule: "embed", input: "data.txt", output: "embedded.mbt")
```

- `rule(name:, command:)` declares a reusable command template; `$input` /
  `$output` are filled in by the `dev_build(rule:, input:, output:)` that uses
  it. Both may appear multiple times per file.
- `rule` can also live in `moon.mod` (module-level, visible to every package);
  lookup checks the package's own `moon.pkg` first, then `moon.mod`.
- Safety: pre-build does NOT run when the package is consumed as a dependency —
  commit the generated outputs so downstream builds work (they are skipped by
  `moon fmt` automatically).

Moon does not run `moonlex` / `moonyacc` on `.mbl` / `.mby` files
automatically: declare them as a `dev_build` input with an explicit generator rule (an undeclared `.mbl`/`.mby`
in a package is a migration error), and commit the generated `.mbt`. Set
`MOON_IGNORE_PREBUILD=1` to skip package-level `dev_build` commands.

Generated code example:

```mbt check
///|
let data : String =
  #|hello,
  #|world
  #|
```

## Module build scripts (`--moonbit-unstable-prebuild`, experimental)

Unlike package-level `rule` / `dev_build` (which generates `.mbt` files only in
local development), a **module-level build script** runs for every module in
the dependency graph — including third-party dependencies — to compute dynamic
native compiler/linker flags and transitive link arguments (macOS frameworks,
Linux `pkg-config`, Windows SDK `.lib`/`.res`, etc.).

Declare it in `moon.mod`:

```
options(
  "--moonbit-unstable-prebuild": "build.mbtx",
)
```

### Runtime, trigger rules, and security

- **Supported extensions**: `.mbtx` (preferred — no external runtime required;
  compiled to standalone Wasm under `<target_dir>/prebuild/<hash>/` and run by
  `moonrun`, keeping dependency source dirs read-only), `.py` (`python`/`python3`),
  and `.js`/`.cjs`/`.mjs` (`node`).
- **When it runs**: only on **native backends** (`native`, `llvm`) and **not**
  during `moon check` (`moon build` / `test` / `run` / `bench` run it). It
  re-runs on every native build (`rerun_if` is parsed but not yet acted on).
  `MOON_IGNORE_PREBUILD` applies only to package-level `dev_build`, not this script.
- **Working directory**: module root.
- **Security**: executes arbitrary code during builds, including from
  dependencies — only trust dependencies whose build scripts you audit.

### Inputs (environment variables)

Read build inputs from the `MOON_*` environment variables:

| Variable | Value |
|---|---|
| `MOON_MOD` | Path to the module's `moon.mod` (or `moon.mod.json`) |
| `MOON_BUILD_DIR` | Caller-owned writable directory under `_build/.../prebuild/<hash>/` — write generated artifacts here instead of mutating module sources |
| `MOON_HOST_OS` | Host OS (`"linux"`, `"macos"`, `"windows"`, …) |
| `MOON_HOST_ARCH` | Host arch (`"x86_64"`, `"aarch64"`, …) |
| `MOON_BACKEND` | Selected backend (`"native"`, `"llvm"`) |
| `MOON_PROFILE` | `"debug"` or `"release"` |
| `MOON_JOBS` | Parallel job count (`-j`) |

### Output protocol (`stdout` JSON)

Print one JSON object to `stdout` (send logs/subprocess output to `stderr`;
exit non-zero on failure):

```json
{
  "vars": {
    "MACOS_STUB_FLAGS": "-ObjC -fblocks",
    "LINUX_STUB_FLAGS": ""
  },
  "link_configs": [
    {
      "package": "owner/mod/subpkg",
      "link_flags": "-framework AppKit",
      "link_libs": ["SDL3"],
      "link_search_paths": ["/opt/local/lib"]
    }
  ]
}
```

- **`vars`** (`Map[String, String]`): referenced in **that module's own**
  `moon.pkg` files as `${build.NAME}` (`[a-zA-Z0-9_]+`). Substituted in
  `options(link: { "native": { ... } })` fields: `"cc"`, `"stub-cc"`,
  `"cc-flags"`, `"stub-cc-flags"`, and `"cc-link-flags"`.
  - **Always emit every referenced key** (use `""` on non-matching OSes):
    missing keys warn and expand to `""`, and if `vars` is completely empty
    (`{}`), substitution is skipped so literal `${build.NAME}` remains.
  - Flag strings are split with POSIX `shlex`: quote paths with spaces and
    normalize Windows `\` to `/` before quoting so backslashes are not treated
    as escapes.
- **`link_configs`** (array of `{ package, link_flags?, link_libs?, link_search_paths? }`):
  - `package` must belong to the **same module** (e.g. `"owner/mod"` for the
    root package or `"owner/mod/subpkg"`).
  - **Propagated transitively** to downstream native executables and tests in
    dependency order (whereas `moon.pkg` `"cc-link-flags"` applies only to the
    executable/test package itself).
  - `link_libs` lowers portably to `-l<name>` (GCC/Clang) or `<name>.lib`
    (MSVC); `link_search_paths` lowers to `-L<path>` or `/LIBPATH:<path>`;
    `link_flags` is `shlex`-split and passed verbatim.

### Idiomatic `.mbtx` build script

```moonbit
----
import {
  "moonbitlang/core/env",
  "moonbitlang/core/async/process",
}
----

///|
fn main {
  let (links, mac, linux) = match @env.get_env_var("MOON_HOST_OS") {
    Some("macos") => {
      let link : Json = {
        "package": "owner/my_binding",
        "link_flags": "-framework AppKit",
      }
      ([link], "-ObjC", "")
    }
    Some("linux") => {
      let res = @process.run(
        "pkg-config",
        ["--cflags", "gio-2.0"],
        stdout=Collect,
        accepted_exit_code=code => code == 0,
      )
      ([], "", res.stdout_text().trim().to_owned())
    }
    _ => ([], "", "")
  }
  let output : Json = {
    "vars": { "MACOS_STUB_FLAGS": mac, "LINUX_STUB_FLAGS": linux },
    "link_configs": links,
  }
  println(output.stringify())
}
```

And in `moon.pkg`:

```
options(
  "native-stub": ["stub_macos.c", "stub_linux.c"],
  link: {
    "native": {
      "stub-cc-flags": "${build.MACOS_STUB_FLAGS} ${build.LINUX_STUB_FLAGS}",
    },
  },
)
```
