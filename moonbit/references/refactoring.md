# Refactoring & API Evolution

Patterns for evolving MoonBit code without breaking callers: package splits,
migration shims for published APIs, coverage-driven gap filling, and
readability refactors. All assume you follow the `SKILL.md` standard execution
loop and use `moon ide rename` / `find-references` / `outline` for navigation
(see `moon-ide.md`).

## Splitting a package

Splitting `pkg_a` into `pkg_a` + `pkg_b` (extracting some symbols out):

1. **Create `pkg_b`** with its own `moon.pkg` and temporarily re-export the
   moved symbols with `pub using @pkg_a { ... }` (see `project-config.md`).
   Confirm `moon check` passes before migrating any caller.
2. **Migrate callers** with `moon ide find-references <symbol>` and replace `@pkg_a.incr` → `@pkg_b.incr`.
3. **Move the actual definitions** from `pkg_a` to `pkg_b` and drop the temporary `using`.
4. **Audit both `pkg.generated.mbti` files** — demote symbols that were only public for re-exporting or are no longer used externally.

## Evolving public APIs (migration shims)

Shims and attributes for changing a published API without breaking callers:
renaming (`#alias`), fn↔method moves (`#as_free_fn`), deprecation
(`#deprecated`), parameter changes (`#label_migration`), visibility tightening
(`#visibility`), and usage warnings (`#alert` / `#internal`). Needed whenever a package has
external consumers — during feature work and releases, not just refactors.

### Free function ↔ method: `#as_free_fn`

When you want to convert a free function `foo(x)` into a method `Bar::foo(self)`, place `#as_free_fn(foo, deprecated="Use Bar::foo")` on the new method. The compiler emits a deprecated free function `foo` that forwards to the method. Old callers keep working with a warning; you migrate them one at a time guided by the warnings.

```mbt nocheck
#as_free_fn(reader_next, deprecated="Use Reader::next instead")
fn Reader::next(self : Reader) -> Char? { ... }
// Old: reader_next(r)         — still compiles, emits deprecation warning
// New: r.next()
```

The reverse direction — exposing a method as a free function intentionally — uses the same attribute without `deprecated`:

```mbt nocheck
#as_free_fn(m)                            // public method exposed as `m()`
#as_free_fn(n, visibility="pub")          // also pick a visibility
fn List::f() -> Bool { true }
```

### Renaming an existing API: `#alias`

`#alias(old_name, deprecated)` adds an alternate (deprecated) name for an existing function. Use it when **renaming**, not when changing function-vs-method shape:

```mbt nocheck
#alias(compute_sum, deprecated="Use calculate_sum")
pub fn calculate_sum(a : Int, b : Int) -> Int { a + b }
```

Strip the alias once `find-references compute_sum` returns nothing.

### `#deprecated` for shape-preserving deprecation

If you don't need a forwarding shim — just want to discourage callers — `#deprecated("message")` annotates an existing item:

```mbt nocheck
#deprecated("Will be removed in 0.5; use BarV2")
pub fn old_api() -> Unit { ... }
```

Add `skip_current_package=true` when intra-package callers are intentional and don't need warnings.

### Evolving parameters: `#label_migration`

Changes a function's *parameter shape* without breaking callers — the shim
lives on the parameter, not on a duplicate function. Three forms (one
attribute per parameter; stack several on one function):

```mbt nocheck
#label_migration(x, fill=true, msg="x will become required")   // optional → required:
#label_migration(y, fill=false, msg="y will be removed")       //   warns on call sites that OMIT x
fn evolve(x~ : Int = 0, y~ : Int = 1) -> Int { ... }           // fill=false: warns on sites that PASS y

#label_migration(count, allow_positional=true)   // positional → labelled:
fn take(count~ : Int) -> Int { ... }             //   take(3) still compiles, warns to use count=3

#label_migration(size, alias=len, msg="len is renamed to size") // rename a label:
fn resize(size~ : Int) -> Int { ... }            //   resize(len=4) works; warns only if msg given
```

The warnings surface as `deprecated`-class warnings at the exact call sites that
will break, so `moon check` output is the migration worklist. Omitting `msg` on
the `alias` form makes the old label a silent, permanent alias — include `msg`
when you intend to remove it.

### Trait methods on the type (`extend`) and `#doc(hidden)`

Add `pub extend` only when deliberately exposing a dot-method API or keeping a
compatibility shim (`#doc(hidden)` keeps a public declaration callable without
showing it in generated docs):

```mbt nocheck
pub extend Reverse with Eq::{equal}          // deliberate dot-method API

#deprecated("Use `!=` instead", skip_current_package=true)
#doc(hidden)
pub extend Reverse with Eq::{not_equal}      // compatibility shim, hidden from docs
```

### Announcing visibility tightening: `#visibility`

When a `pub(all)` type is headed for `readonly` or `abstract`, warn users
*before* the break. Usages that the future visibility would invalidate get an
`alert_visibility` warning now:

```mbt nocheck
#visibility(change_to="readonly", "Point will be readonly in the future.")
pub(all) struct Point {
  x : Int
  y : Int
}
// Downstream: Point::{ x: 1, y: 2 }  → warns (construction breaks under readonly)
//             p.x                    → no warning (reads stay legal)
```

`change_to="readonly"` flags construction and field mutation;
`change_to="abstract"` additionally flags pattern matching and field access.
Pass the message as a positional string argument.

### Warning on use: `#alert` and `#internal`

Both attributes attach a warning (`Warning [0014]`, `alert_<category>`) to an
API — for `unsafe`, `experimental`, or project-specific categories — without
implying removal the way `#deprecated` does. They differ in **scope**:

- `#alert(category, "msg")` fires at **every** call site (same package, other
  packages in the same module, and downstream modules).
- `#internal(category, "msg")` fires only at call sites in **other modules**
  (same-module callers stay silent — used by `moonbitlang/core` for
  experimental stdlib APIs like `@simd`).

```mbt nocheck
#alert(experimental, "parser API may change in 0.x")
pub fn parse_v2(s : String) -> Ast { ... }
// any call site warns: Warning (alert_experimental): parser API may change in 0.x

#internal(experimental, "subject to breaking change without notice")
pub fn low_level_op() -> Unit { ... }
// external-module call sites warn: Warning (alert_experimental): ...
```

Control per category via the package `warnings` field (`alert_<category>`, or
`alert` for all categories; pair with `--deny-warn` in CI to fail builds).
Gotcha: `alert_unsafe` is **off by default** — an `#alert(unsafe, ...)` or
`#internal(unsafe, ...)` stays silent until consumers enable `+alert_unsafe`;
pick another category if you need the warning visible out of the box.

## Refactoring checks

- **Match paired values once** (`match (value, state) { (Some(v), None) => ... }`)
  instead of repeating independent checks on the same pair; keep direct branches
  when values have unrelated meanings.
- **Prefer constructors with labelled/optional arguments** (`T(bg~, label?)`)
  over building an object and mutating it with chained setters.
- **Watch `pkg.generated.mbti` diffs**: a growing `.mbti` during a refactor
  signals an accidental API widening; settle package boundaries first, then
  tighten files and drive uncovered branches via `moon coverage analyze`
  (`testing.md`).
