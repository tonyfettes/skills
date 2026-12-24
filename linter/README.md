# linter (`tonyfettes/moonbit-skills-linter`)

Composable MoonBit AST linter built on `moonbitlang/parser`.

## Package Layout

```text
linter/
├── moon.mod              # Module manifest
├── main.mbt              # CLI entry point (--pack, --disable, --exclude, --json, --list-rules)
├── core/                 # Reusable framework: Rule, Context, Finding, inline suppressions
└── rules/
    └── safety/           # MoonBit safety rule pack (one file per rule)
```

## Usage

```sh
# Run from linter/
moon run . -- <path> [...]
moon run . -- --list-rules
moon run . -- --pack safety --disable ffi-c-bool-abi <path>
moon run . -- --json <path>

# Run tests
moon test
```

Exit codes: `0` clean, `1` findings reported, `2` usage error.

## Inline Suppressions

Suppress individual findings per line and per rule (short `id`, qualified `<pack>/<id>`, or `*`):

```moonbit
// lint-allow-next-line(ffi-c-bool-abi)
extern "c" fn is_ready() -> Bool = "moonbit_is_ready"

let _ = @tls.Tls::client(stream, trust=NoVerification) // lint-allow(safety/tls-no-verification)
```

## Extending With New Rules or Packs

Construct `@core.Rule(id~, pack~, summary~, check~)` values as top-level `let` bindings in any package, expose them as a `ReadOnlyArray[@core.Rule]`, and pass any `ArrayView[@core.Rule]` to `@core.lint_source` (or add a new pack under `rules/<pack>/` and register it in `main.mbt`).
