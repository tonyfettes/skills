---
name: moonbit
description: Authoritative MoonBit reference — syntax (newtype/struct/trait/type/enum), project layout (moon.mod/moon.pkg/moon.work), tooling (moon check/test/fmt/info/ide/run/build), C FFI (`extern "c"`, moonbit.h, ownership, ASan), .mbtx scripting. Load BEFORE writing or proposing ANY MoonBit code (even a 2-line snippet in a design discussion), running any `moon` command, reading .mbt/.mbti/.mbtx files, or discussing MoonBit syntax/APIs. Triggers - .mbt/.mbtx/.mbti files, moon.mod/moon.mod.json/moon.pkg/moon.pkg.json/moon.work in cwd, @pkg references, `extern "c"`, any `moon ...` command, any MoonBit keyword or syntax in conversation. Do not guess MoonBit syntax from training — consult this skill's references.
---

# MoonBit

Authoritative guide for writing, refactoring, testing, and binding MoonBit projects.

## Toolchain version baseline

Baseline: **moonc v1.0.0-rc1 / moon 0.1.20261126** (2026-11), with
`moonbitlang/core/async` (and legacy `moonbitlang/async` 0.22.x). Checked code blocks in `references/` compile on it.
Highest-impact changes vs training-era MoonBit (≈ v0.10.4):

- `moon.mod.json` / `moon.pkg.json` are rejected (`moon fmt` migrates); `pkgtype(kind: "executable")` replaces `"is-main"`; `preferred_target = "..."` is top-level in `moon.mod`.
- Derive via `#derive(...)` above the type; derives and `pub impl` are **not** implicitly attached as dot-methods (no `pub extend` needed — use operators or `Trait::m(x)`); `trait` methods and `impl ... with fn` carry `fn` (`moon fmt` inserts it).
- `.mbtx` inline `import { ... }` must live in a leading `---- ... ----` frontmatter block (error 3001 outside frontmatter).
- `try?` is removed, state loops use `for` (not `loop`), partial matches are errors, `moon fmt` rewrites `Int`/`UInt` to `Int32`/`UInt32` (same type; snippets may say `Int`).
- Builtin types have no `.to_json()` dot method (`Json(x)` or `@json.to_json(x)`).
- Bare `moon check/test/build` defaults to `wasm` (was `wasm-gc`).
- Async IO ships in core as `moonbitlang/core/async` (binary-first `BinaryReader`/`BinaryWriter` + `.text` UTF-8 views, `file.at(offset)`, declarative `@process.run`/`Cmd`); cancellation is not catchable (`references/async.md`).

**Assume v1.0.0-rc1** — do not preemptively run `moon version`. Deviate only when compiler diagnostics or existing code contradict this skill: run `moon version --all`, check <https://www.moonbitlang.com/updates/> and `${MOON_HOME}/lib/core/CHANGELOG.md`, follow the installed toolchain, and report the discrepancy to the user.

## Route to references by task

Load the matching reference **before** writing code:

### Language & stdlib

| Task | Read |
|---|---|
| Core syntax (record update, `const`, `Option`/`guard!` idioms, primitives/`BigInt`, `letrec`, label/optional params, `SourceLoc`) | `references/language.md` |
| Types (`struct`/`enum`/`extenum`/tuple-struct newtypes, custom constructors `T::T`), visibility, modeling absence | `references/types.md` |
| Pattern matching (`match`/`is`, array/view, string/`Bytes`, bitstring, `Map`, `Json`, `or`/`as`/ranges) | `references/pattern-matching.md` |
| Strings, `StringView` (`trim`, `.to_owned()`), UTF-16/UTF-8 safety, slicing/truncation, length-major ordering, interpolation (`<+`/`<?`), regex (`re"..."`, `=~`) | `references/strings-regex.md` |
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
| `moon` commands (`check`/`build`/`test`/`fmt`/`info`/`run`), build artifacts, `README.mbt.md`, spec-driven `declare`, standalone `.mbtx` scripts | `references/toolchain.md` |
| `moon.mod`, `moon.pkg`, `moon.work` workspaces, imports, `using` re-exports, `internal/` & type ownership, conditional compilation, `link`, warnings, `dev_build` | `references/project-config.md` |
| Semantic navigation (`moon ide outline`/`peek-def`/`find-references`/`rename`/`hover`/`doc`/`workspace-symbols`/`analyze`) | `references/moon-ide.md` |
| Testing (`inspect`/`debug_inspect`/`json_inspect`, black-box defaults, doc tests, `@test.Test::snapshot`, `@quickcheck` property tests, code coverage) | `references/testing.md` |
| Refactoring, API shrinkage, package splits, readability rules, published API shims (`#alias`, `#as_free_fn`, `#deprecated`, `#label_migration`, `#visibility`, `#alert`/`#internal`) | `references/refactoring.md` |
| Publishing to mooncakes.io (`.moonignore`, semver/MVS, `moon publish`/`deprecate`/`install`/`upgrade`) | `references/publishing.md` |

### Async, performance & FFI

| Task | Read |
|---|---|
| Async IO (`moonbitlang/core/async`: `with_task_group`, cancellation / `nocancel`, `@io` `BinaryReader`/`TextReader`, `@fs` `file.at`, `@process.run`/`Cmd`, `@http`/`@websocket`/`@tty`, backpressure, legacy `moonbitlang/async` migration) | `references/async.md` |
| Data layout with `#valtype` (unboxing, flat arrays, value enums, cross-package visibility) | `references/valtype.md` |
| Hot-path optimization (native refcount traffic, enum `Eq`, cross-package inlining, reading generated C/asm, `moon tool demangle`, `@bench.T`, `--profile`, `V128` SIMD) | `references/optimization.md` |
| C FFI (`extern "c"`, stubs, `#borrow`/`#owned`, callbacks, C sources, ASan, disabling mimalloc) | `references/ffi/c.md` (+ `c-*.md`) |
| JS / Wasm / Wasm-GC FFI (`extern "js"`, `#module`, host imports/exports, `moonbit:ffi`) | `references/ffi/js-wasm.md` |
| Wasm Component Model (WIT, `wit-bindgen moonbit`, `wasm-tools`, `wasmtime`) | `references/ffi/wasm-component.md` |

## API Lookup Rule

Do **not** answer MoonBit library API questions from memory, training data, or snippets in this skill. Do **not** use `context7` (MoonBit is not indexed there).

1. Resolve `MOON_HOME`: `printf '%s\n' "${MOON_HOME:-$HOME/.moon}"`
2. For `moonbitlang/core/*`, read `${MOON_HOME}/lib/core/<package>/pkg.generated.mbti` (or `pkg.mbti`), plus README/source/tests when behavior or edge cases matter.
3. For registry packages (including `moonbitlang/async`), check the pinned version in `moon.mod`, then fetch plain, greppable source:
   ```sh
   moon fetch <owner>/<package>@<version>   # → .repos/<owner>/<package>/<version>/ (add --no-update offline; gitignore .repos/)
   ```
   Read `pkg.generated.mbti` first, then README/source/tests. Fallback on older toolchains: `${MOON_HOME}/registry/cache/<owner>/<package>/<version>.zip`. Use `moon ide doc` / `moon ide peek-def` for semantic lookup.
4. Treat `.mbti` files as the public contract; quote signatures only after reading local files.

## Guardrails & Silent Traps

### Design and safety guardrails

- **Fix every warning — never silence one.** Apply every deprecation replacement immediately; never use `_`-prefixes, `#warnings("-...")`, or `--warn-list -x` to hide warnings. Sweep tests with `moon test` as well as `moon check` (`--deny-warn` in CI).
- **Never introduce `abort`, bare `guard`, or `guard!` without explicit user approval.** All three panic rather than raise (bypassing `catch`). Default to `guard ... else { ... }` with an early return, typed error, or fallback. In tests: **re-raise > `fail(...)` > never `abort`**.
- **Model absence and failure in the type — never sentinels (`""`, `-1`, empty array).** Return `T?` or raise a typed `suberror` (one variant per cause, display text in `impl Show`, not a string-bag `E(String)`), even when neighboring code uses sentinels. Flatten with `unwrap_or("")` only at the final display/serialization boundary (`references/types.md`, `references/errors.md`).
- **Use `raise` + `suberror`, not `Result[T, E]` returns or catch-to-rewrap.** Declare `-> T raise E`, propagate with plain calls, and keep `Result` local (`references/errors.md`).
- **API shape: prefer labelled/optional parameters and structured returns.** Use labelled (`arg~ : T`) or optional (`arg? : T`) arguments over positional parameter lists (reserve positional for `self` or a single obvious primary input — `references/language.md`). Return a named `struct` or `enum`, not a tuple — tuples hurt readability and are only acceptable for well-known pairs like coordinates `(x, y)` (`references/types.md`).
- **Almost never `pub extend` derived trait methods.** Operators (`==`, `<`), `debug_inspect`, `json_inspect`, `Repr(x)`, `Json(x)`, `\{x}`, and `Trait::method(x)` all work directly through the trait without `pub extend`. Add `pub extend T with Trait::{m}` only when a dot-method is deliberately part of the API or a `#deprecated` migration shim (`references/derive.md`).
- **Default to the smallest public surface.** Keep `fn` private; keep exported `struct`/`enum` abstract (no `pub`) unless callers need field reads or matching; use `priv` for internal-only types; reserve `pub(all)` for deliberate external construction; avoid public `mut` fields; never define public concrete types in `internal/*` and re-export via `pub using` (`references/types.md`, `references/project-config.md`).
- **Search `core` first; avoid `moonbitlang/x` when `core`/`async` covers it.** CLI parsing → stdlib `@argparse` (never hand-roll an argv loop — `references/cli.md`); String↔Bytes → `core/encoding/utf8`; URI percent-encoding → `core/encoding/percent`; IO (fs, net, sys) → `moonbitlang/core/async` / `@env`, not `moonbitlang/x/*`. Exception: `moonbitlang/x/path` is preferred for pure path manipulation.
- **Idiomatic Option, collections, and tests:**
  - Use `unwrap_or` / `if x is Some(v)` / `guard x is Some(v) else`, not `match` on `Option`; forward optional params via `arg?` without branching on `Some`/`None`.
  - Materialize views (`StringView`/`ArrayView`/`MutArrayView`/`BytesView`) with `.to_owned()`, never `.to_string()`.
  - Empty collections: `Map([])` / `Set([])`, not `{}` (warning 0082).
  - Derive `Debug` (not `Show`) for diagnostics; snapshot containers/structs with `debug_inspect`, `Show` types with `inspect`, computed comparisons with `@debug.assert_eq`, and full outputs with `@test.Test::snapshot` (import `moonbitlang/core/test`).
  - Black-box tests and doc tests qualify the package's own API (`@pkg.f`, warning 0025), and every named `moonbitlang/core/*` package needs an explicit `moon.pkg` import (0071).
- **No fail-closed target stubs; never claim speedups without measuring.** Leave backends without a real implementation off `supported_targets` (`references/project-config.md`), and benchmark/profile before asserting performance conclusions (`references/optimization.md`).
- **Static tables & readability:** Write literal `let`/`const` tables (or checked-in generators under `tools/`), never populate them in `init`. Apply the readability rules in `references/refactoring.md` across touched files.

**Renamed stdlib spellings** (old forms are deprecated or removed):

| Write | Not |
|---|---|
| `Ref(x)`, `Map([], capacity=...)`, `Set([])`, `Buffer()`, `Queue()`, `Deque([], capacity=...)`, `Iter(f)`, `Server(...)` | `X::new(...)` / `@pkg.new()` |
| `b"..."` for `Bytes` literals; `write_bytesview` on `Buffer` | plain string literal; `write_bytes` |
| `to_owned()` on `*View`; `s[a:b]` / `clamped_view` / `exact_view` / `get_view` / `unsafe_view` | `to_string` / `to_array` / `to_bytes`; `view(start_offset=)` |
| `trim()`, `has_prefix`/`has_suffix`, `length()`, `!expr` | `trim_space`, `starts_with`/`ends_with`, `size()`, `not(expr)` |
| `@string.parse_int` / `parse_uint` / `parse_int64` / `parse_double` | `@strconv.*` |
| `unwrap_or` / `unwrap_or_else` (`if a is Some(_) { a } else { b }` for Option→Option) | `Option::or` / `or_else` |
| `reinterpret_as_int` / `reinterpret_as_uint` / `reinterpret_as_int64` | sign-changing `to_*` |
| `@int.MAX_VALUE` / `MIN_VALUE` | `max_value` / `min_value` |

### Silent traps (compile cleanly, fail at runtime)

- **`String::compare` is length-major, NOT dictionary order** — `"b" < "aa"` is `true` and `["b", "aa", "a"].sort()` gives `["a", "b", "aa"]` (`references/strings-regex.md`).
- **UTF-16 `String` vs UTF-8 `Bytes` + runtime NUL** — `String[i]` returns `UInt16` and may abort; `String::to_bytes()` emits UTF-16LE (breaks UTF-8 / C `strlen`). Always use `@utf8.encode(s)` at UTF-8 / C `const char *` boundaries. Native `String` and `Bytes` already carry a trailing NUL sentinel excluded from `length()` (`references/strings-regex.md`, `references/ffi/c.md`).
- **Bracket slicing `s[a:b]` clamps silently** — never aborts, moves split surrogate pairs inward (silently dropping a char); use `exact_view` for strict bounds or `split_at` for lossless splits (`references/strings-regex.md`, `references/collections.md`).
- **Async cancellation kills unprotected async cleanup** — `defer`/`errdefer` run on cancellation while `catch` does not (so `error if @async.is_being_cancelled()` is dead code); async calls inside cleanup cancel immediately unless protected via `@async.protect_from_cancel` or marked `nocancel` (`references/async.md`).
- **Mixed-target workspaces & `#cfg`** — bare `moon check/test/build` defaults to `wasm` (pass `--target js|native`); never run `moon info --target X` on a multi-target package (overwrites `pkg.generated.mbti` with one target's surface); `--target all` checks backends, not other OSes' `#cfg` branches (`references/project-config.md`).
- **C `bool` ABI mismatch** — MoonBit `Bool` is `int32_t` (4 bytes), C99 `_Bool` is 1 byte; always interpose a C stub (`references/ffi/c.md`).
- **`FixedArray::make(n, v)` aliases one object** — use `FixedArray::makei` for reference elements (`references/collections.md`).

## Workflow & Project Layout

```
my_module
├── moon.mod                  # Module metadata (`preferred_target`, `source`, deps)
├── moon.pkg                  # Package metadata (each dir is a package; `pkgtype(kind: "executable")` for bins)
├── README.mbt.md             # Black-box tested docs (` ```mbt check ` blocks); symlink README.md -> README.mbt.md
├── cmd/main/{main.mbt,moon.pkg}
├── liba/{moon.pkg,...}       # Referenced as `@username/my_module/liba`
├── pkg.generated.mbti        # Compiler-generated public API summary (commit; NEVER edit by hand)
├── foo.mbt                   # Cohesive source files (top-level blocks separated by `///|`)
├── foo_test.mbt              # Black-box tests (default)
└── foo_wbtest.mbt            # White-box tests (only when private invariants need testing)
```

- **Module** = `moon.mod` (dependency boundary; multi-module repos add `moon.work`); **Package** = `moon.pkg` (compilation unit; imports name module + package path, never file names). `.mbt` filenames are purely organizational — split into small cohesive files and freely move `///|` blocks within a package.

### Standard execution loop

1. **Locate & discover**: find `moon.mod`/`moon.pkg`; explore existing APIs with `moon ide doc` / `outline` / `peek-def` / `find-references` before writing code (`references/moon-ide.md`). Use `moon ide rename` for semantic renames.
2. **Design minimal API**: start private/opaque; name members without repeating the package name (`@terminal.open`, not `@terminal.terminal_open`).
3. **Edit & validate tightly**: `moon check` (add `--warn-list +unnecessary_annotation` when polishing) → targeted `moon test [path] -f 'glob'` (`-u` for snapshots). For bug fixes and refactors, confirm `pkg.generated.mbti` stays unchanged.
4. **Finalize before handoff**: always run `moon fmt` and `moon info` (default target for multi-target packages), review `pkg.generated.mbti` for unjustified public items or mutable fields, and report changed files, validation commands, and remaining risks.
