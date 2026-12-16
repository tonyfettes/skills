---
name: moonbit
description: Authoritative MoonBit reference — syntax (newtype/struct/trait/type/enum), project layout (moon.mod/moon.pkg/moon.work), tooling (moon check/test/fmt/info/ide/run/build), C FFI (`extern "c"`, moonbit.h, ownership, ASan), .mbtx scripting. Load BEFORE writing or proposing ANY MoonBit code (even a 2-line snippet in a design discussion), running any `moon` command, reading .mbt/.mbti/.mbtx files, or discussing MoonBit syntax/APIs. Triggers - .mbt/.mbtx/.mbti files, moon.mod/moon.mod.json/moon.pkg/moon.pkg.json/moon.work in cwd, @pkg references, `extern "c"`, any `moon ...` command, any MoonBit keyword or syntax in conversation. Consult this skill's references for authoritative syntax and APIs.
---

# MoonBit

Authoritative guide for writing, refactoring, testing, and binding MoonBit projects.

## Toolchain version baseline

Baseline: **moonc v1.0.0-rc1 / moon 0.1.20261126** (2026-11), with
`moonbitlang/core/async`. Checked code blocks in `references/` compile on it.
Highest-impact changes vs older MoonBit (≈ v0.10.4):

- Manifests use DSL syntax (`moon.mod` / `moon.pkg`; `moon fmt` migrates legacy JSON); executables declare `pkgtype(kind: "executable")`; `preferred_target = "..."` is top-level in `moon.mod`.
- Derive via `#derive(...)` above the type; traits and derives dispatch via operators, `Trait::m(x)`, `Repr(x)`, `Json(x)`, and `*_inspect` without implicit dot-methods (reserve `pub extend` for deliberate dot-method APIs or `#deprecated` shims — `references/derive.md`); `trait` methods and `impl ... with fn` carry `fn` (`moon fmt` inserts it).
- `.mbtx` inline `import { ... }` lives in a leading `---- ... ----` frontmatter block (error 3001 outside frontmatter).
- Errors propagate directly with `raise`/`catch` (`try?` is removed), state loops use `for`, partial matches are errors, and `moon fmt` rewrites `Int`/`UInt` to `Int32`/`UInt32` (same type; snippets may say `Int`).
- Convert values to JSON with `Json(x)` or `@json.to_json(x)` (builtin types have no `.to_json()` dot method).
- Bare `moon check/test/build` defaults to `wasm` (pass `--target js|native` when needed).
- Async IO ships in core as `moonbitlang/core/async` (binary-first `BinaryReader`/`BinaryWriter` + `.text` UTF-8 views, `file.at(offset)`, declarative `@process.run`/`Cmd` — `references/async.md`).

**Assume v1.0.0-rc1.** Run `moon version --all` only when compiler diagnostics or existing code contradict this skill; then check <https://www.moonbitlang.com/updates/> and `${MOON_HOME}/lib/core/CHANGELOG.md`, follow the installed toolchain, and report the discrepancy to the user.

## Route to references by task

Load the matching reference **before** writing code:

### Language & stdlib

| Task | Read |
|---|---|
| Core syntax (record update, `const`, `Option`/`guard ... else` idioms, primitives/`BigInt`, `letrec`, label/optional params, `SourceLoc`) | `references/language.md` |
| Types (`struct`/`enum`/`extenum`/tuple-struct newtypes, custom constructors `T::T`), visibility, modeling absence | `references/types.md` |
| Pattern matching (`match`/`is`, array/view, string/`Bytes`, bitstring, `Map`, `Json`, `or`/`as`/ranges) | `references/pattern-matching.md` |
| Strings, `StringView` (`trim`, `.to_owned()`), UTF-16/UTF-8 safety, slicing/truncation, length-major ordering, interpolation (`<+`), regex (`re"..."`, `=~`) | `references/strings-regex.md` |
| Arrays, `Map`, view types (`ArrayView`, `MutArrayView`, `BytesView`, `StringView`), spread `..x`, `Iter`/`iter()` protocol | `references/collections.md` |
| `Bytes`, byte containers (`Buffer()`, `MutArrayView[Byte]`), `BytesView` | `references/bytes.md` |
| Checked errors (`suberror`, `raise`/`catch`/`noraise`, `raise?`, variant `Show` text, expected-failure tests) | `references/errors.md` |
| Control flow (`for` range/state loops, `while`/`nobreak`, labelled loops/blocks, pipes, loop invariants, `defer`) | `references/control-flow.md` |
| Methods, traits, `&Trait` objects, trait/impl visibility, dot-resolution, package-private local methods, operator overloading, indexing `#alias` | `references/traits-methods.md` |
| Configuring `#derive(...)` (JSON enum styles, rename rules, `extend` lines) | `references/derive.md` |
| CLI programs (`@argparse` `Command`/`FlagArg`/`OptionArg`/`PositionArg`, `@env`) | `references/cli.md` |

### Tooling, project & refactoring

| Task | Read |
|---|---|
| `moon` commands (`check`/`build`/`test`/`fmt`/`info`/`run`/`explain`/`moonx`), build artifacts, `README.mbt.md`, spec-driven `declare`, standalone `.mbtx` scripts & policy | `references/toolchain.md` |
| `moon.mod`, `moon.pkg`, `moon.work` workspaces, imports, `using` re-exports, `internal/` & type ownership, conditional compilation, `#export_name` & `link`, warnings, `dev_build`, `--moonbit-unstable-prebuild` | `references/project-config.md` |
| Semantic navigation (`moon ide outline`/`peek-def`/`find-references`/`rename`/`hover`/`doc`/`workspace-symbols`/`analyze`) | `references/moon-ide.md` |
| Testing (`inspect`/`debug_inspect`/`json_inspect`, black-box defaults, doc tests, `@test.Test::snapshot`, `@quickcheck` property tests, code coverage) | `references/testing.md` |
| Proof-carrying code (`.mbtp`, `model`/`*_inv`, `proof_require`/`proof_ensure`/`proof_invariant`/`proof_yield`/`proof_assert`, `moon prove`) | `references/proof.md` |
| Refactoring, API shrinkage, package splits, readability rules, published API shims (`#alias`, `#as_free_fn`, `#deprecated`, `#label_migration`, `#visibility`, `#alert`/`#internal`) | `references/refactoring.md` |
| Publishing to mooncakes.io (`.moonignore`, semver/MVS, `moon publish`/`deprecate`/`install`/`upgrade`) | `references/publishing.md` |

### Async, performance & FFI

| Task | Read |
|---|---|
| Async IO (`moonbitlang/core/async`: `with_task_group`, cancellation / `nocancel`, `@io` `BinaryReader`/`TextReader`, `@fs` `file.at`, `@process.run`/`Cmd`, `@http`/`@websocket`/`@tty`, backpressure) | `references/async.md` |
| Migrating legacy `moonbitlang/async` (0.22.x) projects to `moonbitlang/core/async` | `references/async-legacy.md` |
| Data layout with `#valtype` (unboxing, flat arrays, value enums, cross-package visibility) | `references/valtype.md` |
| Hot-path optimization (native refcount traffic, enum `Eq`, cross-package inlining, reading generated C/asm, `moon tool demangle`, `@bench.T`, `--profile`, `V128` SIMD) | `references/optimization.md` |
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
- **Model absence and failure in the type.** Return `T?` for absence and raise a typed `suberror` (one variant per cause, display text in `impl Show`) for errors, even when neighboring code uses sentinels. Flatten with `unwrap_or("")` only at the final display/serialization boundary (`references/types.md`, `references/errors.md`).
- **Propagate errors with `raise` + `suberror`.** Declare `-> T raise E`, propagate directly across calls, and keep `Result[T, E]` local (`references/errors.md`).
- **Prefer labelled/optional parameters and named return types.** Use labelled (`arg~ : T`) or optional (`arg? : T`) parameters beyond `self` or a single primary input (`references/language.md`), and return a named `struct` or `enum` (reserving tuples for obvious pairs like coordinates `(x, y)` — `references/types.md`).
- **Keep the public surface minimal.** Default `fn` to private, exported `struct`/`enum` to abstract (adding `pub` only for external reads/matching and `pub(all)` for external construction), and internal-only types to `priv`; encapsulate mutable state behind private `mut` fields and methods; define public concrete types in public packages rather than re-exporting from `internal/*` (`references/types.md`, `references/project-config.md`).
- **Use `core` stdlib first.** CLI parsing → `@argparse` (`references/cli.md`); String↔Bytes → `core/encoding/utf8`; URI percent-encoding → `core/encoding/percent`; paths → `moonbitlang/core/path`; IO (fs, net, sys) → `moonbitlang/core/async` and `@env`.
- **Idiomatic Option, collections, and tests:**
  - Handle `Option` with `unwrap_or` / `unwrap_or_else` for plain fallbacks, `if x is Some(v) { ... } else { ... }` when transforming with a fallback (clearer than default-first `map_or`), or `guard x is Some(v) else` for early exit; forward optional parameters directly with `arg?`.
  - Derive `Debug` for diagnostics and implement `Show` for user-facing display; snapshot structs/containers with `debug_inspect`, `Show` values with `inspect`, computed comparisons with `@debug.assert_eq`, and full outputs with `@test.Test::snapshot` (import `moonbitlang/core/test`).
  - In black-box and doc tests, qualify package APIs (`@pkg.f`, warning 0025), and explicitly import every named `moonbitlang/core/*` package in `moon.pkg` (warning 0071).
- **Omit unimplemented backends from `supported_targets`, and measure before claiming speedups.** List only backends with real implementations (`references/project-config.md`), and benchmark/profile before asserting performance conclusions (`references/optimization.md`).
- **Declare static tables as literal `let`/`const` values** (or checked-in generators under `tools/`) rather than populating them in `init`. Apply the readability rules in `references/refactoring.md` across touched files.

**Current stdlib spellings:**

- **Constructors**: `Ref(x)`, `Map([], capacity=...)`, `Set([])`, `Buffer()`, `Queue()`, `Deque([], capacity=...)`, `Iter(f)`, `Server(...)` (type/factory constructors; empty map/set avoids `ambiguous_braces` 0082)
- **Bytes & buffers**: `b"..."` literals; `buf.write_bytesview(v)`
- **Views & slicing**: `.to_owned()` to materialize `*View`; `s[a:b]`, `clamped_view`, `exact_view`, `get_view`, `unsafe_view`
- **Strings & booleans**: `trim()`, `has_prefix`, `has_suffix`, `length()`, `!expr`
- **Numbers & parsing**: `@string.parse_int` / `parse_uint` / `parse_int64` / `parse_double`; `reinterpret_as_int` / `reinterpret_as_uint` / `reinterpret_as_int64`; `@int.MAX_VALUE` / `@int.MIN_VALUE`
- **Option fallback**: `unwrap_or` / `unwrap_or_else` (`if a is Some(_) { a } else { b }` for `Option -> Option`)

### Silent traps (compile cleanly, fail at runtime)

- **`String::compare` is length-major, NOT dictionary order** — `"b" < "aa"` is `true` and `["b", "aa", "a"].sort()` gives `["a", "b", "aa"]` (`references/strings-regex.md`).
- **UTF-16 `String` vs UTF-8 `Bytes` + runtime NUL** — `String[i]` returns `UInt16` and may abort; `String::to_bytes()` emits UTF-16LE (breaks UTF-8 / C `strlen`). Always use `@utf8.encode(s)` at UTF-8 / C `const char *` boundaries. Native `String` and `Bytes` carry a trailing NUL sentinel excluded from `length()` (`references/strings-regex.md`, `references/ffi/c.md`).
- **Bracket slicing `s[a:b]` clamps silently** — never aborts, moves split surrogate pairs inward (silently dropping a char); use `exact_view` for strict bounds or `split_at` for lossless splits (`references/strings-regex.md`, `references/collections.md`).
- **Async cancellation skips `catch` and cancels unprotected async cleanup** — `defer`/`errdefer` run on cancellation while `catch` does not; wrap must-complete async cleanup in `@async.protect_from_cancel` or mark it `nocancel` (`references/async.md`).
- **Multi-target packages & `#cfg`** — run bare `moon info` (default target, without `--target`) on multi-target packages so `pkg.generated.mbti` preserves the full surface; `--target all` checks backends, not other OSes' `#cfg` branches (`references/project-config.md`).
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
├── foo_test.mbt              # Black-box tests (default)
└── foo_wbtest.mbt            # White-box tests (only when private invariants need testing)
```

- **Module** = `moon.mod` (dependency boundary; multi-module repos add `moon.work`); **Package** = `moon.pkg` (compilation unit; imports name module + package path). `.mbt` filenames are purely organizational — split into small cohesive files and freely move `///|` blocks within a package.

### Standard execution loop

1. **Locate & discover**: find `moon.mod`/`moon.pkg`; explore existing APIs with `moon ide doc` / `outline` / `peek-def` / `find-references` before writing code (`references/moon-ide.md`). Use `moon ide rename` for semantic renames.
2. **Design minimal API**: start private/opaque; name members concisely for qualified calls (e.g. `@terminal.open`).
3. **Edit & validate tightly**: `moon check` (add `--warn-list +unnecessary_annotation` when polishing) → targeted `moon test [path] -f 'glob'` (`-u` for snapshots). For bug fixes and refactors, confirm `pkg.generated.mbti` stays unchanged.
4. **Finalize before handoff**: run `moon fmt` and `moon info`, review `pkg.generated.mbti` for unjustified public items or mutable fields, and report changed files, validation commands, and remaining risks.
