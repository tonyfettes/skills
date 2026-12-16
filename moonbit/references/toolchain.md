# MoonBit Toolchain Reference

Covers `moon` commands, the dev/test/commit workflow, spec-driven development,
and standalone `.mbtx` scripts.

For IDE navigation (`moon ide` subcommands), see `moon-ide.md`.
Module/package/workspace configuration (`moon.mod`, `moon.pkg`, `moon.work`,
imports, conditional compilation, link config, warnings, pre-build) is in
`project-config.md`.

## Essential commands

- `moon new my_project` — create new project
- `moon run cmd/main` — run main package
- `moon run - < hello.mbt` — run code from stdin (quick experiments); also works with heredoc:
  ```bash
  moon run - <<'EOF'
  fn main {
    println("Hello, MoonBit!")
  }
  EOF
  ```
- `moon run -e "code snippet"` — run `.mbtx` source from a command line argument:
  ```bash
  moon run -e 'fn main { println("Hello, MoonBit!") }'
  ```
- `moon run --target wasm <pkg>` — run a local package as linear-memory Wasm; `moonx user/module/pkg@1.2.3 [args]` runs a registry executable or a `.mbtx` script without installing it
- `moon build` — build project (`--target` and `--diagnostic-limit <N>` supported)
- `moon check` — type check without building. Use REGULARLY — it is fast. (`--target` and `--diagnostic-limit <N>` supported.) A successful check also refreshes each local package's `pkg.generated.mbti` (only when its content changed; `--no-mbti` skips this), so expect `.mbti` diffs after plain `moon check`
- `moon check --warn-list +unnecessary_annotation` — enable warning 73 for redundant annotations and over-qualified constructors
- `moon check --target all` — type check for all backends
- `moon info` — type check AND regenerate `pkg.generated.mbti` files; review `.mbti` diffs as the public-API signal.
- `moon explain` — show built-in documentation for compiler diagnostics and attributes:
  - `moon explain --diagnostic` lists warning mnemonics and IDs
  - `moon explain --diagnostic 31` / `moon explain --diagnostic unused_optional_argument` explains a specific warning
  - `moon explain --attribute` lists supported attributes (`#deprecated`, `#alias`, `#export_name`, `#non_exhaustive`, `#cfg`, `#coverage.skip`, `#warnings`, etc.)
  - `moon explain --attribute export_name` explains a specific attribute and its supported forms
- Dependency & registry commands (`moon add`, `remove`, `update`, `fetch`, `search`, `view`, `tree`) — see `project-config.md` and `publishing.md`.
- `moon fmt` — format code (`moon fmt --check` for CI); also normalizes `moon.mod`/`moon.pkg` and migrates legacy JSON manifests.
- `moon check -w` / `moon build -w` — watch mode: re-run on file changes
- `moon doc --serve` — build and serve HTML docs locally (`-p <port>`, default 3000)
- `moon shell-completion --shell zsh` — print completion script (bash/zsh/fish/elvish/powershell)
- `moon -C <dir> <subcommand>` — run in a specific directory

`moon check --output-json` can be piped through `jq` or into
`moon run --target native -e` for richer diagnostics processing. Use `-e` for
inline snippets.

### Build artifacts (where output lands)

Moon writes build artifacts under `_build/` at the module root:

```
_build/<target>/<mode>/build/<pkg-path>/<pkg>.<ext>
```

- `<target>`: `native`, `wasm-gc`, `js`, … — `<mode>`: `debug` (default) or `release` (`--release`)
- Native executables emit inspectable C (`_build/native/release/build/main/main.c`) alongside the binary (`main.exe`); see `valtype.md` and `optimization.md` for reading generated C and `.core` IR.
- `_build/<target>/<mode>/build/.../*.core` is the MoonBit IR; `.mi` is the compiled interface. `moon clean` wipes `_build/`.

### Pre-commit checklist

Always run BEFORE committing:
1. `moon fmt` — format (user expects formatted code in every commit)
2. `moon info` — regenerates `.mbti` files (user expects up-to-date `.mbti` in every commit)

Then `git status` — include any files they produce in the commit.

### Test commands

- `moon test` — run all tests (`--target` supported). Test executables run **in parallel by default** (`-j N` caps it, `--no-parallelize` serializes; per-package `max_concurrent_tests` in `moon.pkg`), so isolate ports/temp files across tests.
- `moon test --outline` — list the tests that would run (with `index=`) and exit
- `moon test --update` (or `-u`) — update snapshots
- `moon test -v` — verbose output with test names
- `moon test [dirname|filename|script.mbtx]` — test specific directory, file, or standalone script
- `moon test [dirname|filename] --filter 'glob'` — run tests matching filter
  ```
  moon test float/float_test.mbt --filter "Float::*"
  moon test float -f "Float::*"          # shortcut
  ```
- `moon test path/to/file_test.mbt -i 2` — run only the 3rd test of one file (`-i 0-2` for a range; `--doc-index` for doc tests)
- `moon test --build-only` — compile tests without running them
- `moon test -l 4` — cap snapshot-update passes for `-u` (default 256); lower it when a non-converging `inspect` keeps rewriting itself
- Doc tests run as part of plain `moon test`; no extra flag
- `moon bench` — run `bench` blocks; select with `-p <pkg> -f <file> -i <index>`, plus `--build-only` and `--no-parallelize`. See `optimization.md` ("Benchmarking with `@bench.T`").
- `moon coverage analyze` — run instrumented tests and report coverage (`-- -f summary`, `-- -f caret -F path/to/file.mbt`). Full workflow, report formats, `#coverage.skip`, and CI upload: `testing.md` ("Code coverage").

Testing methodology (snapshot tests, black-box defaults, docstring tests, `.mbt.md` literate files, `@test.Test::snapshot`, error handling) is in `testing.md`. Benchmarks and profiling: `optimization.md`.

## `README.mbt.md`

Put `README.mbt.md` in the package directory and symlink `README.md -> README.mbt.md`. Use `mbt check` for compiled/tested examples and `mbt nocheck` for display-only snippets — see `testing.md` ("`.mbt.md` literate files") for fence semantics and YAML front matter.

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

MoonBit `.mbtx` is a single-file script format that runs without a surrounding
`moon.mod` or `moon.pkg`. Dependencies are declared inline in
the script and resolved by the toolchain. Use it when replacing shell/Python
automation with MoonBit scripts or when working with existing `.mbtx` files.

**API Lookup Rule applies.** Verify library signatures against current `.mbti`
files before writing or updating `.mbtx` scripts (see `SKILL.md`).

### Shape of a script

Scripts use normal MoonBit top-level blocks with inline `import { ... }` inside
a leading `---- ... ----` frontmatter block (error 3001 outside frontmatter):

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

MoonBit 1.0 infers `async` and `raise` effects on `fn main` from its body (still
import `"moonbitlang/core/async"` when calling async APIs; `async fn main` also
remains valid).

Import-block resolution rules (moon 0.1.20260716+):

- Entries may pin a version inline: `"moonbitlang/x@0.4.38/stack"`; alias with
  a trailing `@name`: `"moonbitlang/x@0.4.38/stack" @xstack`.
- Versionless entries must be resolvable from the local registry index (run
  `moon update` if resolution fails).
- The path is `username/module[/package]` — each nested module is imported by
  its own module path (e.g. `"moonbitlang/moon_config"`).
- For `.mbt.md` single-file YAML front matter (`moonbit.import`), see `testing.md`.

Run scripts with the native target when they use packages backed by native
runtime or C FFI:

```sh
moon run --target native script.mbtx -- arg1 arg2
```

Arguments after `--` are passed to the script. `moon check`, `moon test`,
`moon fmt`, and `moon ide` all accept a `.mbtx` path; `moonx script.mbtx args`
runs it as linear-memory Wasm.

Experimental Wasm permission policies (`moonx --experimental-policy <policy.json>`):
supply a deny-by-default JSON policy file to grant only required host
capabilities (`env`, `fs`, `network`, `process`). For process automation, prefer
narrow `process.allow` entries with exact `program` and `args_prefix` over
unrestricted spawn; note that the policy authorizes launching the child process
but does not sandbox the child itself.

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

(Inline `// policy:` YAML comment headers have also been used experimentally —
check `moonx --help` for the current CLI flags.)

### Common script-specific checks

- Confirm import syntax from current `.mbtx` examples or parser behavior before
  editing many scripts.
- Confirm target support. Native, JS, and platform-specific packages differ.
- Confirm resource cleanup idioms (`defer`, `close()`) from README/tests/source.
- Confirm whether a helper creates missing files/directories, follows symlinks,
  inherits environment, or buffers output from the current interface and tests.
- Confirm regex syntax and JSON conversion behavior from current core package
  docs before writing parsing code.

## More

- `project-config.md` — `moon.mod` / `moon.pkg` / `moon.work`, imports & aliases, `using` re-exports, conditional compilation, link config, warning control, pre-build commands
- `moon-ide.md` — `moon ide` subcommand deep reference (`peek-def`, `workspace-symbols`, `find-references`, `hover`, `rename`, `analyze`, `doc` query syntax)
- `testing.md` — testing methodology and coverage workflow (`--enable-coverage`, report formats, CI upload)
- `publishing.md` — publishing to mooncakes.io and advanced dependency tooling
- `ffi/wasm-component.md` — Wasm Component Model (WIT, wit-bindgen, wasm-tools, wasmtime)
