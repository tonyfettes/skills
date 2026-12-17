---
name: moonbit
description: Authoritative MoonBit reference — syntax (newtype/struct/trait/type/enum), project layout (moon.mod/moon.pkg/moon.work), tooling (moon check/test/fmt/info/ide/run/build/fix/prove), C FFI (`extern "c"`, moonbit.h, ownership, ASan), .mbtx scripting. Load BEFORE writing or proposing ANY MoonBit code (even a 2-line snippet in a design discussion), running any `moon` command, reading .mbt/.mbti/.mbtx files, or discussing MoonBit syntax/APIs. Triggers - .mbt/.mbtx/.mbti/.mbtp files, moon.mod/moon.mod.json/moon.pkg/moon.pkg.json/moon.work in cwd, @pkg references, `extern "c"`, any `moon ...` command, any MoonBit keyword or syntax in conversation. Consult this skill's references for authoritative syntax and APIs.
---

# MoonBit

Authoritative guide for writing, refactoring, testing, verifying, and binding MoonBit projects.

## Toolchain version baseline

Baseline: **moonc v1.0.0-rc2 / moon 0.1.20261207** (2026-12), with
`moonbitlang/core/async`. Checked code blocks in `references/` compile on it.
Key v1.0 conventions:

- Manifests use DSL syntax (`moon.mod` / `moon.pkg`; `moon fmt` migrates legacy JSON); executables declare `pkgtype(kind: "executable")`; `preferred_target = "..."` is top-level in `moon.mod`.
- Derive via single-line `#derive(...)` above the type; traits and derives dispatch via operators, `Trait::m(x)`, `Repr(x)`, `Json(x)` / `@json.to_json(x)`, and `*_inspect` without implicit dot-methods (reserve `pub extend` for deliberate dot-method APIs or `#deprecated` shims — `references/derive.md`); `trait` methods and `impl ... with fn` carry `fn`.
- `.mbtx` inline `import { ... }` lives in a leading `---- ... ----` frontmatter block (error 3001 outside frontmatter); `fn main` infers `async` and `raise` effects from its body.
- Errors propagate directly with `raise`/`catch` (capture as `Option`/`Result` via `try ... catch ... [noraise]`), state loops use `for`, partial matches are errors, and `moon fmt` rewrites `Int`/`UInt` to `Int32`/`UInt32` (same type; snippets may say `Int`).
- Bare `moon check/test/build` defaults to `wasm` (pass `--target js|native` when needed).
- Async IO ships in core as `moonbitlang/core/async` (binary-first `BinaryReader`/`BinaryWriter` + `.text` UTF-8 views, `file.at(offset)`, declarative `@process.run`/`Cmd` — `references/async.md`).

**Assume v1.0.0-rc2.** Run `moon version --all` only when compiler diagnostics or existing code contradict this skill; then check <https://www.moonbitlang.com/updates/> and `${MOON_HOME}/lib/core/CHANGELOG.md`, follow the installed toolchain, and report the discrepancy to the user.

## Route to references by task

Load the matching reference **before** writing code:

### Language & stdlib

| Task | Read |
|---|---|
| Core syntax (record update, `const`, `Option`/`guard ... else`, primitives/`BigInt`, shifts, `@env.rand`, `letrec`, label/optional params, `SourceLoc`) | `references/language.md` |
| Types (`struct`/`enum`/`extenum`/tuple-struct newtypes, `T::T` constructors, `priv` fields, `mut` enum fields, `#non_exhaustive`, visibility, modeling absence) | `references/types.md` |
| Pattern matching (`match`/`is`, array/view, string/`Bytes`, bitstring, `Map`, `Json`, `or`/`as`/ranges) | `references/pattern-matching.md` |
| Strings, `StringView` (`trim`, `.to_owned()`), UTF-16/UTF-8 safety, truncation, length-major ordering, interpolation (`<+`), regex (`re"..."`/`reb"..."`, `=~`, `lexmatch`, `lexscan`) | `references/strings-regex.md` |
| Arrays (`FixedArray`/`ReadOnlyArray`), comprehensions, `Bytes`/`Buffer()`, `Map`/`SortedMap`/`SortedSet`, views (`ArrayView`/`MutArrayView`/`BytesView`), spread `..x`, `Iter` | `references/collections.md` |
| Checked errors (`suberror`, `raise`/`catch`/`noraise`, `raise?`, `E::_` narrowing, variant `Show` text) | `references/errors.md` |
| Control flow (`for` range/state loops, `while`/`nobreak`, labelled loops/blocks, pipes, `defer`/`errdefer`) | `references/control-flow.md` |
| Methods, traits, `&Trait` objects, default methods (`= _`), `#must_implement_one`, visibility, dot-resolution, local methods, operators, indexing `#alias` | `references/traits-methods.md` |
| Configuring `#derive(...)` (JSON enum styles, rename rules, manual `ToJson`/`FromJson`, `extend`) | `references/derive.md` |
| CLI, env & paths (`@argparse` `Command`/`parse_outcome`, `@env` `args`/`rand`/`exit`, `@path.Path`) | `references/cli.md` |

### Tooling, project & refactoring

| Task | Read |
|---|---|
| `moon` commands (`check`/`build`/`test`/`fmt`/`info`/`fix`/`explain`/`run`/`testcli`/`moonx`), build artifacts, spec-driven `declare`, standalone `.mbtx` scripts & policies | `references/toolchain.md` |
| `moon.mod`, `moon.pkg`, `moon.work` workspaces, package management (`add`/`search`/`view`/`tree`/`fetch`), `using`, `internal/`, `virtual`, `#cfg`, `#export_name`/`link`, `#warnings`, `dev_build`, `--moonbit-unstable-prebuild` | `references/project-config.md` |
| Semantic navigation (`moon ide outline`/`peek-def`/`find-references`/`rename`/`hover`/`doc`/`workspace-symbols`/`analyze`) | `references/moon-ide.md` |
| Testing (`inspect`/`debug_inspect`/`json_inspect`, `assert_eq`, black-box defaults, `#skip`, doc tests, `README.mbt.md`/`.mbt.md`, `@test.Test::snapshot`, `@quickcheck`, `moon testcli`, coverage) | `references/testing.md` |
| Proof-carrying code (`proof_enabled`, `.mbtp`, `model`/`*_inv`, `proof_require`/`proof_ensure`/`proof_invariant`/`proof_yield`/`proof_assert`, `#proof_*`, `moon prove`) | `references/proof.md` |
| Refactoring, package splits, published API shims (`#alias`, `#as_free_fn`, `#deprecated`, `#doc(hidden)`, `#label_migration`, `#visibility`, `#alert`/`#internal`) | `references/refactoring.md` |
| Publishing to mooncakes.io (`.moonignore`, `moon publish`/`deprecate`/`install`/`upgrade`) | `references/publishing.md` |

### Async, performance & FFI

| Task | Read |
|---|---|
| Async IO (`moonbitlang/core/async`: `with_task_group`, cancellation/`nocancel`, `@io` `BinaryReader`/`TextReader`, `@fs` `file.at`, `@process.run`/`Cmd`, `@http`/`@websocket`/`@tty`, backpressure) | `references/async.md` |
| Migrating legacy `moonbitlang/async` (0.22.x) projects to `moonbitlang/core/async` | `references/async-legacy.md` |
| Data layout with `#valtype` (unboxing, flat arrays, value enums, cross-package visibility) | `references/valtype.md` |
| Hot-path optimization (native ARC, `#unsafe_cycle_free`, enum `Eq`, `#inline`/`#locals`, reading generated C/asm, `moon tool demangle`, `@bench.T`, `--profile`, `core/simd` `V128`) | `references/optimization.md` |
| C FFI (`extern "c"`, stubs, `#borrow`/`#owned`, callbacks, C sources, ASan, disabling mimalloc) | `references/ffi/c.md` (+ `c-*.md`) |
| JS / Wasm / Wasm-GC FFI (`extern "js"`, `#module`, host imports/exports, `moonbit:ffi`) | `references/ffi/js-wasm.md` |
| Wasm Component Model (WIT, `wit-bindgen moonbit`, `wasm-tools`, `wasmtime`) | `references/ffi/wasm-component.md` |

## API Lookup Rule

Verify all MoonBit library APIs from local `.mbti`/source files rather than memory, snippets, or `context7` (MoonBit is not indexed there):

1. Resolve `MOON_HOME`: `printf '%s\n' "${MOON_HOME:-$HOME/.moon}"`
2. For `moonbitlang/core/*`, read `${MOON_HOME}/lib/core/<package>/pkg.generated.mbti` (or `pkg.mbti`), plus README/source/tests when behavior or edge cases matter.
3. For registry packages, check the pinned version in `moon.mod`, then fetch plain, greppable source:
   ```sh
   moon fetch <owner>/<package>@<version>   # → .repos/<owner>/<package>/<version>/ (add --no-update offline; gitignore .repos/)
   ```
   Read `pkg.generated.mbti` first, then README/source/tests. Fallback on older toolchains: `${MOON_HOME}/registry/cache/<owner>/<package>/<version>.zip`. Use `moon ide doc` / `moon ide peek-def` for semantic lookup.
4. Treat `.mbti` files as the public contract; quote signatures only after reading local files.

## Guardrails & Silent Traps

### Design and safety guardrails

- **Fix every warning at its source.** Apply deprecation replacements immediately and keep `moon check` and `moon test` warning-free (`--deny-warn` in CI) rather than suppressing warnings.
- **Handle failure explicitly with `guard ... else`, early return, or typed `raise`.** Reserve panicking forms (`abort`, bare `guard`, `guard!`) strictly for cases the user explicitly approves. In tests, prefer re-raising errors, then `fail(...)`.
- **Model absence and failure in the type.** Return `T?` for absence and raise a typed `suberror` (one variant per cause, display text in `impl Show`; declare `-> T raise E`, propagate directly, and keep `Result[T, E]` local), even when neighboring code uses sentinels. Flatten with `unwrap_or("")` only at the final display/serialization boundary (`references/types.md`, `references/errors.md`).
- **Prefer labelled/optional parameters and named return types.** Use labelled (`arg~ : T`) or optional (`arg? : T`) parameters beyond `self` or a single primary input (`references/language.md`), and return a named `struct` or `enum` (reserving tuples for obvious pairs like coordinates `(x, y)` — `references/types.md`).
- **Keep the public surface minimal.** Default `fn` to private, exported `struct`/`enum` to abstract (adding `pub` only for external reads/matching and `pub(all)` for external construction), and internal-only types to `priv`; encapsulate mutable state behind private `mut` fields and methods; define public concrete types in public packages rather than re-exporting from `internal/*` (`references/types.md`, `references/project-config.md`).
- **Use `core` stdlib first.** Prelude: `eprintln`, `stdin`/`stdout`/`stderr`, `assert_eq`, `Buffer()`, `StringBuilder()`, `Ref(x)`, `Array(capacity=...)`, `Map([])`, `Set([])`, `Json(x)`, `Regex`/`BytesRegex`, `StringScanner`/`Lexbuf`. Core packages: `@argparse`, `@env` (including `@env.rand`), `@path`, `core/encoding/{utf8,base64,hex,percent,utf16,ascii}`, `core/compress/{flate,gzip,zlib}`, `core/archive/zip`, `core/diff`, `core/sorted_map`/`sorted_set`, `@queue.Queue([])`, `@deque.Deque([])`, and `moonbitlang/core/async` for IO.
- **Idiomatic Option, collections, and tests:**
  - Handle `Option` with `unwrap_or` / `unwrap_or_else` for plain fallbacks, `if x is Some(v) { ... } else { ... }` when transforming with a fallback, or `guard x is Some(v) else` for early exit; forward optional parameters directly with `arg?`.
  - Derive `Debug` for diagnostics and implement `Show` for user-facing display; snapshot structs/containers with `debug_inspect`, `Show` values with `inspect`, computed comparisons with prelude `assert_eq`, and full outputs with `@test.Test::snapshot`.
  - In black-box and doc tests, qualify package APIs (`@pkg.f`, warning 0025), and explicitly import every named non-prelude `moonbitlang/core/*` package in `moon.pkg` (warning 0071).
- **Omit unimplemented backends from `supported_targets`, and measure before claiming speedups.** List only backends with real implementations (`references/project-config.md`), and benchmark/profile before asserting performance conclusions (`references/optimization.md`).
- **Declare static tables as literal `let`/`const` values** (or checked-in generators under `tools/`) rather than populating them in `init`.

### Silent traps (compile cleanly, fail at runtime)

- **`String::compare` is length-major, NOT dictionary order** — `"b" < "aa"` is `true` and `["b", "aa", "a"].sort()` gives `["a", "b", "aa"]` (also affects `SortedMap`/`SortedSet`; `Map`/`Set` preserve insertion order — `references/strings-regex.md`).
- **UTF-16 `String` vs UTF-8 `Bytes` + runtime NUL** — `String[i]` returns `UInt16` and may abort; `String::to_bytes()` emits UTF-16LE (breaks UTF-8 / C `strlen`). Always use `@utf8.encode(s)` at UTF-8 / C `const char *` boundaries. Native `String` and `Bytes` carry a trailing NUL sentinel excluded from `length()` (`references/strings-regex.md`, `references/ffi/c.md`).
- **Bracket slicing `s[a:b]` clamps silently** — never aborts, moves split surrogate pairs inward (silently dropping a char); use `exact_view` for strict bounds or `split_at` for lossless splits (`references/strings-regex.md`, `references/collections.md`).
- **Async cancellation skips `catch` and cancels unprotected async cleanup** — `defer`/`errdefer` run on cancellation while `catch` does not; wrap must-complete async cleanup in `@async.protect_from_cancel` or mark it `nocancel` (`references/async.md`).
- **`#cfg(not(platform="windows"))` matches non-native targets too** — `platform="..."` implies `target="native"`, so write `all(target="native", not(platform="windows"))` for native Unix; `--target all` checks backends on the current OS, not other OSes' `#cfg` branches (`references/project-config.md`).
- **C `bool` ABI mismatch** — MoonBit `Bool` is `int32_t` (4 bytes), C99 `_Bool` is 1 byte; always interpose a C stub (`references/ffi/c.md`).
- **`FixedArray::make(n, v)` aliases one object** — use `FixedArray::makei` for reference elements (`references/collections.md`).

## Workflow & Project Layout

```
my_module
├── moon.mod                  # Module metadata (deps, source, preferred_target)
├── moon.pkg                  # Package metadata (one package per directory)
├── README.mbt.md             # Black-box tested docs (` ```mbt check ` blocks); symlink README.md -> README.mbt.md
├── cmd/main/{main.mbt,moon.pkg}
├── liba/{moon.pkg,...}       # Referenced as `@username/my_module/liba`
├── pkg.generated.mbti        # Compiler-generated public API summary (commit; regenerate via `moon info`)
├── foo.mbt                   # Cohesive source files (top-level blocks separated by `///|`)
├── foo_test.mbt              # Black-box tests (default for library packages)
└── foo_wbtest.mbt            # White-box tests (only when private invariants need testing)
```

- **Module** = `moon.mod` (dependency boundary; multi-module repos add `moon.work`); **Package** = `moon.pkg` (compilation unit; imports name module + package path). `.mbt` filenames are purely organizational — split into small cohesive files and freely move `///|` blocks within a package.

### Standard execution loop

1. **Locate & discover**: find `moon.mod`/`moon.pkg`; explore existing APIs with `moon ide doc` / `outline` / `peek-def` / `find-references` before writing code (`references/moon-ide.md`). Use `moon ide rename` for semantic renames.
2. **Design minimal API**: start private/opaque; name members concisely for qualified calls (e.g. `@terminal.open`).
3. **Edit & validate tightly**: `moon check` (add `--warn-list +unnecessary_annotation` when polishing) → targeted `moon test [path] -f 'glob'` (`-u` for snapshots). For bug fixes and refactors, confirm `pkg.generated.mbti` stays unchanged.
4. **Finalize before handoff**: run `moon fmt` and `moon info`, review `pkg.generated.mbti` for unjustified public items or mutable fields, and report changed files, validation commands, and remaining risks.
