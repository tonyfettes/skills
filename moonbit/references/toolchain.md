# MoonBit Toolchain Reference

`moon` commands, build artifacts, spec-driven development, and standalone
`.mbtx` scripts. (See `moon-ide.md` for `moon ide` and `project-config.md` for
manifest configuration.)

## Essential commands

- `moon new my_project` — create new project
- `moon run cmd/main` — run main package (`--target`, `--wasm-policy <PATH>`, `--profile`)
- `moon run - < hello.mbt` — run code from stdin (or heredoc); `moon run -e 'fn main { ... }'` runs an inline `.mbtx` snippet
- `moon run --target wasm <pkg>` — run a local package as linear-memory Wasm; `moonx user/module/pkg@1.2.3 [args]` runs a registry executable or `.mbtx` script without installing it
- `moon build` — build project (`--target`, `--diagnostic-limit <N>`)
- `moon check` — fast type check without building (`--target`, `--diagnostic-limit <N>`, `--fmt` to check formatting too, `--json` for one JSON result, `--output-json` for streaming JSON). Refreshes `pkg.generated.mbti` for checked local packages whose preferred backend is checked (`--no-mbti` or `--patch-file` skips this).
- `moon check --warn-list +unnecessary_annotation` — enable warning 73 for redundant annotations and over-qualified constructors
- `moon check --target all` — type check all backends
- `moon info` — regenerate `pkg.generated.mbti` from each package's canonical backend; `--target <backend>` inspects and diffs that backend's interface without modifying `pkg.generated.mbti`.
- `moon fix [PATH]...` — apply compiler-proposed fixes across source files and legacy `moon.pkg` fields (`--diff` previews the first round; pending-deprecation warning 99 is enabled by default).
- `moon explain` — built-in documentation for diagnostics and attributes:
  - `moon explain --diagnostic [ID|NAME]` — list all diagnostics or explain one (e.g. `31` / `unused_optional_argument`)
  - `moon explain --attribute [NAME]` — list all attributes or explain one (e.g. `cfg`, `export_name`, `warnings`, `doc`)
- `moon fmt` — format code (`moon fmt --check` for CI); normalizes `moon.mod`/`moon.pkg`
- `moon clean` — wipe `_build/`; add `--dep-cache`, `--build-cache`, or `--registry-cache` to clear global caches
- `moon check -w` / `moon build -w` — watch mode
- `moon doc --serve` — serve HTML docs locally (`-p <port>`, default 3000)
- `moon shell-completion --shell zsh` — print completion script (`bash`/`zsh`/`fish`/`elvish`/`powershell`)
- `moon -C <dir> <subcommand>` — run in a specific directory

### Build artifacts (where output lands)

Moon writes build artifacts under `_build/` at the module root:

```
_build/<target>/<mode>/build/<pkg-path>/<pkg>.<ext>
```

- `<target>`: `native`, `wasm-gc`, `js`, … — `<mode>`: `debug` (default) or `release` (`--release`)
- Native executables emit inspectable C (`_build/native/release/build/main/main.c`) alongside the binary (`main.exe`); see `valtype.md` and `optimization.md`.
- `_build/<target>/<mode>/build/.../*.core` is MoonBit IR; `.mi` is the compiled interface.

### Test commands

- `moon test` — run all tests (`--target`, `--wasm-policy <PATH>`, `--profile` to profile native test executables, `--include-skipped` to run `#skip` tests). Test executables run **in parallel by default** (`-j N` caps it, `--no-parallelize` serializes; per-package `max_concurrent_tests` in `moon.pkg`), so isolate ports/temp files across tests.
- `moon test --outline` — list tests that would run (with `index=`) and exit
- `moon test --update` (or `-u`) — update snapshots (`-l 4` caps update passes, default 256)
- `moon test -v` — verbose output with test names
- `moon test [dirname|filename|script.mbtx]` — test a directory, file, or standalone script
- `moon test [dirname|filename] --filter 'glob'` (shortcut `-f 'glob'`) — filter by test name
- `moon test path/to/file_test.mbt -i 2` — run the 3rd test (`-i 0-2` range; `--doc-index` for doc tests)
- `moon test --build-only` — compile tests without running them
- Doc tests and `README.mbt.md` (`mbt check` blocks) run as part of plain `moon test` (see `testing.md`).
- `moon testcli <check|test|update|docs>` — run Markdown `mooncram` CLI tests against executables.
- `moon bench` — run `bench` blocks (`-p <pkg> -f <file> -i <index>`, `--build-only`, `--no-parallelize`; see `optimization.md`).
- `moon coverage analyze` — run instrumented tests and report coverage (`-- -f summary`, `-- -f caret -F path/to/file.mbt`; see `testing.md`).

## Spec-driven development

Write a `spec.mbt` file (name is conventional, not mandatory) with stub code marked as declarations:

```mbt check
///|
declare pub type Yaml

///|
declare pub fn Yaml::to_string(y : Yaml) -> String raise

///|
declare pub impl Eq for Yaml

///|
declare pub fn parse_yaml(s : String) -> Yaml raise
```

- Add `spec_easy_test.mbt`, `spec_difficult_test.mbt`, etc. — everything type-checks.
- The AI or implementer can fill in `declare` functions in different files thanks to MoonBit's package organization.
- `moon test` to verify.
- `declare` is supported for functions, methods, and types.
- `pub type Yaml` line is an intentionally opaque placeholder — the implementer chooses representation.
- Spec files can also contain normal code, not just declarations.

`declare` is the keyword form. Some templates use the `#declaration_only` attribute placed before a normal `pub fn ... { ... }` (with body `{ ... }`) — the two are equivalent surface forms of the same feature. Pick `declare` for new code unless you're following an existing project's `#declaration_only` convention.

## `.mbtx` standalone scripts

Single-file MoonBit scripts run without `moon.mod`/`moon.pkg`. Put inline
`import { ... }` inside a leading `---- ... ----` frontmatter block (error 3001
outside frontmatter):

```moonbit
----
import {
  "package/name",
  "package/name/subpackage",
}
----

///|
fn main {
  ...
}
```

MoonBit 1.0 infers `async` and `raise` effects on `fn main` from its body (import
`"moonbitlang/core/async"` only if calling `@async.*` directly).

Import-block resolution rules:

- Entries may pin a version inline (`"moonbitlang/x@0.4.38/stack"`) and alias
  with a trailing `@name` (`"moonbitlang/x@0.4.38/stack" @xstack`).
- Versionless entries resolve from the local registry index (run `moon update`
  if resolution fails).
- Paths are `username/module[/package]` — each nested module uses its own module
  path (e.g. `"moonbitlang/moon_config"`).
- For `.mbt.md` single-file YAML front matter (`moonbit.import`), see `testing.md`.

Run scripts with the native target when they use native-only APIs or C FFI:

```sh
moon run --target native script.mbtx -- arg1 arg2
```

Arguments after `--` are passed to the script. `moon check`, `moon test`,
`moon fmt`, and `moon ide` all accept a `.mbtx` path; `moonx script.mbtx args`
runs it as linear-memory Wasm.

Experimental Wasm permission policies (`moonx --experimental-policy <policy.json>`,
or `--wasm-policy <PATH>` on `moon run` / `moon test`): supply a deny-by-default
JSON policy file to grant only required host capabilities (`env`, `fs`,
`network`, `process`). For process automation, prefer narrow `process.allow`
entries with exact `program` and `args_prefix`; note that the policy authorizes
launching the child process but does not sandbox the child itself.

```json
{
  "env": { "from_host": ["PATH", "HOME", "MOON_HOME"] },
  "process": {
    "allow": [
      {
        "program": "moon",
        "args_prefix": ["check", "--target", "all", "--output-json"]
      }
    ]
  }
}
```

```sh
moonx --experimental-policy policy.json script.mbtx [args...]
```
