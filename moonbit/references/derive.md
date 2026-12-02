# `#derive(...)` Reference

Configuring auto-derived traits. For the bare list of derivable traits, see `types.md`. This file covers the configuration arguments — especially for `FromJson` / `ToJson`, where the defaults often aren't what you want.

## Quick rules

- Write derives as an attribute line directly above the declaration (after any `///|` / doc comment): `#derive(Debug, Eq)` then `pub struct T { ... }`.
- A trait `T` can be derived only if every field used in the type already implements `T`.
- Always derive `Debug` and `Eq` on data types; add `ToJson` if you `json_inspect` them in tests. Reserve `Show` for genuine display formats via a manual `impl Show for T with fn output(...)`.
- For `FromJson` / `ToJson` arguments more advanced than `style`, `rename_fields`, and per-field `rename`, **manually implement the trait** — not the old `repr` / `case_repr` / `default` / `rename_all` arguments.
- Do **not** add `pub extend` for derived trait methods in almost all cases — see below.

## Derives do NOT need `pub extend`

Derived impls (and `pub impl`) are **not** implicitly attached to the type as
dot-methods on `moonc v1.0.0-rc1` (the old implicit-promotion warning `0079` is
gone; calling an unextended method with dot syntax is simply E4015).

In the vast majority of cases, **write only `#derive(...)` with no `pub extend`
lines**:

```mbt check
///|
#derive(Debug, Eq, ToJson)
pub(all) enum Level {
  Low
  High
}

///|
test "derived traits work without pub extend" {
  assert_true(Level::Low != Level::High)
  debug_inspect(Level::Low, content="Low")
  json_inspect(Level::High, content="High")
  let _ : Json = @json.to_json(Level::Low)
}
```

- Operators (`==`, `!=`, `<`, ...), `debug_inspect`, `json_inspect`, `Repr(x)`,
  `Json(x)` / `@json.to_json(x)`, `@json.from_json`, `Default::default()`, and
  `Trait::method(x)` all dispatch through the trait and need **no** `pub extend`.
- Only write `pub extend T with Trait::{m}` in rare cases where a dot-method
  (`x.m()`) is deliberately part of your public API, or `#deprecated pub extend`
  when keeping a compatibility shim for existing downstream callers (see
  `refactoring.md`).
- Note: naming `@debug.Debug` in an `extend` line requires importing
  `moonbitlang/core/debug`; `#derive(Debug)` alone does not.

## Derivable traits

| Trait | Enables |
|---|---|
| `Debug` | `debug_inspect()`, `\{Repr(value)}` interpolation — the derivable default for data types |
| `Show` | `to_string()`, string interpolation `\{value}` — manual `impl` for display formats; derive `Debug` for debugging instead |
| `Eq` | `==`, `!=` |
| `Compare` | `<`, `>`, `<=`, `>=` (orders enums by definition order) |
| `Default` | `Default::default()` (`T::default()` needs `pub extend T with Default::{default}`) |
| `Hash` | `Map` / `HashSet` keys |
| `Arbitrary` | property testing (`@quickcheck`); write as `#derive(@quickcheck.Arbitrary)` |
| `Shrink` | counterexample shrinking (`#derive(@quickcheck.Shrink)`) — in-place field shrinking only, see `testing.md` "Property tests" |
| `ToJson` | `json_inspect`, `Json(x)` / `@json.to_json(x)` (`x.to_json()` needs an `extend` line; builtins such as `String`/`Array` have no `.to_json()` method any more — error 4015) |
| `FromJson` | `@json.from_json` — the package must import `moonbitlang/core/json` even for the derive alone (else `core_package_not_imported`, 0071) |

### `Default` requirements

- **Struct**: every field's type must derive `Default`.
- **Enum**: exactly one constant (no-payload) variant — ambiguous if multiple, undefined if none.

```mbt nocheck
#derive(Default, Eq, Debug)
enum DeriveDefaultEnum {
  Case1(Int)
  Case2(label~ : String)
  Case3                              // chosen as default
}
```

## `FromJson` / `ToJson`

### Enum encoding styles

Omitting `style` defaults to `style="flat"`. Specify `style="flat"` or `style="legacy"` explicitly when pinning a wire format. Considering:

```mbt nocheck
enum E {
  One
  Uniform(Int)
  Axes(x~ : Int, y~ : Int)
}
```

| Variant | `style="legacy"` | `style="flat"` (default) |
|---|---|---|
| `E::One` | `{"$tag": "One"}` | `"One"` |
| `E::Uniform(2)` | `{"$tag": "Uniform", "0": 2}` | `["Uniform", 2]` |
| `E::Axes(x=-1, y=1)` | `{"$tag": "Axes", "x": -1, "y": 1}` | `["Axes", {"x": -1, "y": 1}]` |

Pick `flat` (the default) for compact output; pick `legacy` when consumers expect tagged objects.

### `Option[T]` direct-field rule

Inside a struct field, `Option[T]` is encoded as `T | undefined` only when it's a **direct** struct field. In nested positions (tuples, nested options, collections), it falls back to `[T] | null`.

```mbt nocheck
#derive(ToJson)
struct A {
  x : Int?         // direct field      → Some(1) ⇒ 1, None ⇒ omitted
  y : Int??        // nested            → Some(None) ⇒ null, Some(Some(1)) ⇒ [1]
  z : (Int?, Int??)// nested            → uses [T] | null encoding
}
```

This is why `Some(None)` and `None` would otherwise be indistinguishable for `Option[Option[T]]`.

### Container arguments

```mbt nocheck
#derive(ToJson(rename_fields="PascalCase"))
struct S { my_long_name : Int }
// → { "MyLongName": 0 }
```

- **`rename_fields = "..."`** — applies to struct fields and enum case payloads. Available formats: `lowercase`, `UPPERCASE`, `camelCase`, `PascalCase`, `snake_case`, `SCREAMING_SNAKE_CASE`, `kebab-case`, `SCREAMING-KEBAB-CASE`. Assumes input fields are `snake_case`.
- **`rename_cases = "..."`** (enum only) — same formats; assumes input variants are `PascalCase`.
- **`fields(x(...), y(...))`** (struct only) — per-field overrides.
- **`cases(A(...), B(...))`** (enum only) — per-case overrides.

### Per-field / per-case arguments

- **`rename = "..."`** — overrides container-wide `rename_fields` / `rename_cases`. Cannot rename positional fields.
- Combine with `fields(...)` to scope: `#derive(ToJson(fields(x(rename="renamedX"))))`.

```mbt nocheck
#derive(
  FromJson(fields(x(rename="renamedX"))),
  ToJson(fields(x(rename="renamedX"))),
)
struct JsonTest3 {
  x : Int
  y : Int
}
// → { "renamedX": 123, "y": 456 }
```

## When to skip `derive` and implement manually

- You need custom keys, conditional fields, computed fields, or version migration.
- You need a layout that's neither `legacy` nor `flat` (e.g. internally-tagged objects).
- You need what the old `repr` / `case_repr` / `default` / `rename_all` arguments did.

`impl ToJson for MyType with fn to_json(self) { ... }` and `impl FromJson for MyType with fn from_json(json) { ... }` are usually clearer than fighting the derive macro.
