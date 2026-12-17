# `#valtype` — Unboxed Value Types

`#valtype` is a native-backend optimization attribute. Reach for it only when
profiling or layout analysis shows boxing/allocation is a cost — eliminating
per-value heap allocation in a hot path, or making a large `Array[T]` flat
instead of an array of pointers. It changes representation, not semantics.

All claims below were verified by reading generated C (build an executable or
whitebox test and inspect `_build/.../<pkg>.c`; see `optimization.md`). When in
doubt, re-verify the same way — the rules are strict and compiler diagnostics
are the ground truth.

## What it does

- On native, a `#valtype` struct or enum can be stored inline in a local,
  another struct, `Array[T]` or `FixedArray[T]`. The enclosing buffer still
  needs storage. Reference fields such as `String` and `Bytes` still point to
  their payloads and can incur reference counting.
- Verify layout and timing separately for each backend you ship.
- `#valtype` does **not** appear in `.mbti` — it is an internal representation
  detail, so adding/removing it never changes the public API.

## Flatten small records in arrays

When a builder pushes `(byte, next)` into `Array[(Byte, Int32)]`, inspect the
loop for a tuple allocation per push. Preallocating capacity or changing to
`FixedArray[(Byte, Int32)]` can leave that allocation intact. Try a named
value type while keeping the growing array if the final size is unknown.

```mbt check
///|
#valtype
priv struct Edge {
  byte : Byte
  next : Int32
}

///|
test "value elements in a growing array" {
  let edges : Array[Edge] = []
  edges.push({ byte: b'a', next: 1 })
  assert_eq(edges[0].byte, b'a')
  assert_eq(edges[0].next, 1)
}
```

Compare the same workload with only the element type changed. In generated
C, look for a buffer of structs (`T *`) where you previously saw an array of
pointers (`T **`), and check that the per-element allocation disappeared.

## Gotcha: `Byte`/small fields are NOT sub-word packed

Each field still occupies a full machine slot. `#valtype struct { r:Byte; g:Byte; b:Byte }`
compiles to a struct of **three `int32_t` = 12 bytes**, not 3. To get a compact
value, pack the fields yourself into one `UInt` (4 bytes) and decode in
accessors:

```moonbit
pub struct RGB(UInt)                            // 4 bytes, transparent scalar
pub fn RGB::from_rgb(r : Byte, g : Byte, b : Byte) -> RGB {
  RGB((r.to_uint() << 16) | (g.to_uint() << 8) | b.to_uint())
}
pub fn RGB::r(self : RGB) -> Byte { ((self.0 >> 16) & 0xFFU).to_byte() }
```

A **newtype over a scalar is itself a transparent scalar**: `struct RGB(UInt)`
compiles so that `RGB::from_rgb` literally returns `uint32_t` — there is no wrapper
struct. This is the key building block for the rules below.

## Field / payload rules (compile errors, error 4173)

| Declaration | Result |
|---|---|
| `#valtype` struct with any `mut` field | ❌ `Value type is not allowed for struct with mutable field` |
| a value type that contains itself (directly or via another value type) | ❌ `Value type is not allowed for recursive value type` |
| fields / payloads that are scalars, newtypes, plain (reference) structs/enums, or other `#valtype` types | ✅ |
| more than 6 fields | ✅ (no field-count cap) |

A value type is copied by value, so in-place mutation has no meaning; model
updates as functional `with_*` helpers that return a new value.

A `#valtype` enum stays fully **pattern-matchable** (`match c { None => … ; Rgb(rgb) => … }`)
and the payload binds the real type (e.g. a real `RGB`). Its layout is
`{ uint32_t tag; uint32_t size; union { … } payload; }` — note the extra `size`
word, so a small value enum is ~12 bytes, not "two words". You gain *no
allocation*, not minimal size (re-check the generated C if size matters).

A **plain (reference) struct may freely hold `#valtype` fields** — only value
*containers* are restricted. (E.g. a normal heap `CellStyle` can store inline
`#valtype StyleColor` fields with zero sub-object boxes.)

## The visibility interaction (the part that bites cross-package)

To use a type `T` as a `#valtype` struct field or enum payload **from another
package**, the compiler must see `T`'s representation — so `T` cannot be
abstract:

```
Value type is not allowed for using abstract type as field type
```

This collides with the usual "keep types opaque" guidance. For a newtype you
have a useful middle setting:

| Declaration | Cross-pkg `#valtype` payload? | External `.0` / destructure read | External raw construct `T(x)` |
|---|---|---|---|
| `struct RGB(UInt)` (abstract) | ❌ abstract-type error | ❌ | ❌ |
| `pub struct RGB(UInt)` | ✅ | ✅ (representation readable) | ❌ blocked (error 4036) |
| `pub(all) struct RGB(UInt)` | ✅ | ✅ | ✅ |

So **`pub` (not `pub(all)`) on a newtype** (`pub struct RGB(UInt)`) lets other
packages embed it in a `#valtype` enum (`#valtype enum StyleColor { None; Palette(Byte); Rgb(RGB) }`)
and read `.0` while keeping construction controlled via `RGB::from_rgb` (at the
cost of exposing the packed layout read-only).

## Verifying in generated C

Build a release executable or whitebox test (`optimization.md` → "Golden rule")
and verify:

- Transparent newtype: constructor returns the bare scalar (`uint32_t`).
- `#valtype` enum: inline `{ tag, size, union payload }` struct rather than a pointer.
- Flat arrays: `moonbit_make_scalar_valtype_array` (or `_raw`) for scalar
  fields, or `moonbit_make_ref_valtype_array` for inline records containing
  references.
- Unboxed field/payload: stored inline as `T` rather than a `T*` pointer.
