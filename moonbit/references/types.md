# MoonBit User-Defined Types & Visibility

Defining types (struct / enum / `extenum` / newtype / type alias / `derive`),
custom constructors, access control, and modeling absence. Split out of
`language.md` — pattern matching is in `pattern-matching.md`, traits and
methods are in `traits-methods.md`, evolving a published API (`#alias`,
`#deprecated`, `#visibility`, ...) in `refactoring.md` ("Evolving public APIs").

## Access control

Fine-grained visibility modifiers.

```mbt nocheck
///|
/// `fn` defaults to private — only visible in current package
fn internal_helper() -> Unit { ... }

///|
pub fn get_value() -> Int { ... }

///|
/// Struct (default) — type visible outside package as abstract, implementation hidden
struct DataStructure { }

///|
/// `priv struct` — fully hidden: name unreferenceable outside the package
priv struct Secret { }

///|
/// `pub struct` — readable and pattern-matchable outside package, NOT constructible outside
pub struct Config { }

///|
/// `pub(all)` — full access: read, pattern match, AND construct outside
pub(all) struct Config2 { }
```

Traits have four visibility levels (`priv` / abstract / `pub` / `pub(open)`) and
separate impl visibility — see `traits-methods.md`.

### `priv` fields in `pub struct`

Fields of a public struct can be individually marked `priv` — completely hidden from other packages (not readable, not matchable). A `pub struct` with any private field also loses outside construction; export a factory function instead:

```mbt nocheck
// pkg base:
pub struct Session {
  id : Int                                    // readable outside
  priv secret : String                        // invisible outside
}
pub fn Session::open(id : Int) -> Session { { id, secret: "internal" } }

// pkg consumer:
// let s = @base.Session::open(2)
// s.id                                       // readable outside; `secret` is hidden
```

**Public cannot depend on `priv`** — `pub struct X(Inner)` (or `pub fn` signatures) referencing a `priv Inner` fails with `[4046] A public definition cannot depend on private type`. Default `struct` (no modifier) is already abstract to outside packages, so it works as the inner of a `pub` newtype. Only reach for `priv` when you want the type name itself completely unnameable from other packages — and in that case, drop `pub` on the wrapper too and export it via a custom constructor `pub fn X::X(...)` or factory functions (the type becomes opaque in the `.mbti`).

### Visibility design heuristics

Use this decision order when choosing visibility:

1. If the item is purely implementation detail, keep it private.
   Use `priv` for helper types whose names should not appear in public
   signatures or `.mbti`.
2. If outside code only needs to hold/pass the value and call methods, prefer
   opaque `struct` / `enum` without `pub`.
3. If outside code needs to inspect fields or pattern-match variants, use
   `pub struct` / public enum deliberately.
4. If outside code must also construct the value directly, consider `pub(all)`,
   but treat that as a stronger API promise.

Review `.mbti` after `moon info` with this lens:

- Could this public item be private?
- Could this readable type be opaque instead?
- Is a public mutable field really necessary?
- Is this item public only because tests currently touch it?

---


## User-defined types

### struct

```mbt check
///|
priv struct Point {
  x : Int
  mut y : Int                                // `mut` allows field mutation
}

///|
/// `Type::` can be omitted when the type is already known in context
let p : Point = Point::{ x: 10, y: 20 }

///|
test "mut field" {
  let q : Point = { x: 1, y: 2 }
  q.y = 3                                    // only `mut` fields can be assigned
  assert_eq(q.y, 3)
}

///|
/// pub(all) — readable AND constructible outside the package
pub(all) struct Config {
  host : String
  port : Int
}
```

### Prefer named return types

Return a named `struct` (or `enum` when outcomes are mutually exclusive) so call
sites stay self-documenting without relying on field order. Reserve tuple
returns strictly for universally understood pairs such as coordinates `(x, y)`
or `(row, col)`.

### Custom struct constructors: `fn Type::Type(...)`

A method named after its own struct becomes a constructor — `TypeName(args)` then builds the value directly (no `Type::{ ... }` literal needed at call sites). Constructors are ordinary functions: labelled/optional params, `raise`, and `async` all work:

```mbt check
///|
priv struct IntBox {
  value : Int
}

///|
fn IntBox::IntBox(value : Int) -> IntBox {
  { value, }
}

///|
priv struct Sized {
  x : Int
  y : Int
}

///|
fn Sized::Sized(x~ : Int, y~ : Int = x) -> Sized {   // labelled + defaulted, default sees earlier params
  { x, y }
}

///|
priv suberror NegativeInput

///|
priv struct Positive {
  value : Int
}

///|
fn Positive::Positive(x : Int) -> Positive raise NegativeInput {
  guard x >= 0 else { raise NegativeInput }
  { value: x }
}

///|
test "struct constructors" {
  assert_eq(IntBox(10).value, 10)
  assert_eq(Sized(x=1).y, 1)
  let p = Positive(10) catch {
    NegativeInput => fail("unexpected")
  }
  assert_eq(p.value, 10)
}
```

Struct constructors are call-only (pattern match via record syntax). `async fn Type::Type(...)` declares an async constructor. Prefer `fn Type::Type(...)` for new type constructors (`Ref(x)`, `Map(...)`, `Buffer()` follow this pattern).

### enum

```mbt check
///|
enum Tree[T] {
  Leaf(T)                                           // no trailing comma
  Node(left~ : Tree[T], T, right~ : Tree[T])        // variants can use labels
}

///|
pub enum MyResult[T, E] {
  MyOk(T)                                           // semicolon optional when newline follows
  MyErr(E)                                          // variants must start Uppercase
}

///|
pub fn Tree::sum(tree : Tree[Int]) -> Int {
  match tree {
    Leaf(x) => x                                    // no `Tree::` needed when type known
    Node(left~, x, right~) => left.sum() + x + right.sum()
  }
}
```

### Enum constructors with `mut` fields

Only **labelled** constructor fields can be `mut`. Bind the matched constructor with an as-pattern, then assign through it — this mutates in place (key for imperative structures like linked lists / BSTs with parent pointers):

```mbt check
///|
priv enum Chain {
  End
  Link(mut value~ : Int, mut next~ : Chain)
}

///|
test "mutable constructor fields" {
  let c = Link(value=1, next=End)
  match c {
    Link(_) as node => node.value = 5       // in-place mutation via as-binding
    End => fail("impossible")
  }
  assert_true(c is Link(value=5, ..))
}
```

### Extensible enums: `extenum`

`extenum` declares an *open* enum — more constructors can be added later with `extenum Type += { ... }`, even from other packages. Use for shared event/message/extension-point types. Regular `enum` stays closed.

```mbt nocheck
// pkg base:
pub extenum LogEvent[T]                       // declaration: no constructors here
pub(all) extenum LogEvent[T] += {             // constructors go in `+=` blocks
  Info(T)
  Warning(T)
}

// pkg plugin (imports base):
pub(all) extenum @base.LogEvent[T] += {       // append from another package
  Debug(T)
}

// pkg app (imports base + plugin) — one type, constructors from both:
pub fn describe(event : @base.LogEvent[String]) -> String {
  match event {
    @base.Info(m) => "info: \{m}"
    @base.Warning(m) => "warning: \{m}"
    @plugin.Debug(m) => "debug: \{m}"
    _ => "unknown"                            // wildcard is MANDATORY — the enum is open
  }
}
```

- Constructors are qualified by the package that **defines the constructor** (`@plugin.Debug`), not the type's package; unqualified names work for current-package constructors when the expected type is known.
- Fully explicit form: `@base.LogEvent::@plugin.Debug(msg)` (type package + constructor package).
- A `match` without a wildcard arm is a partial-match error — new constructors can always appear elsewhere.
- Visibility sits on each `+=` block: `pub` constructors are matchable outside
  but not constructible (4036); `pub(all)` allows outside construction.
  Declare constructors exclusively in `+=` blocks separate from the type
  declaration.

### `#non_exhaustive` enums

`#non_exhaustive` on a public enum reserves the right to add constructors. In
**other** packages, a `match` must end with a `TypeName::..` arm even when
every current constructor is listed (otherwise `partial_match`, an error); a
`_` arm after all known constructors warns `unused_pattern` and suggests
`TypeName::..`. Using `T::..` on an ordinary enum warns (0093).

```mbt nocheck
// pkg base:
#non_exhaustive
pub(all) enum Mode {
  Fast
  Slow
}

// pkg app:
match mode {
  Fast => "fast"
  Slow => "slow"
  @base.Mode::.. => "newer mode"              // required outside `base`
}
```

### No local types

A `struct`/`enum` declared inside a function body is a parse error, even though older docs present it as a
feature. Define types at toplevel.

### Newtype / tuple-struct

Prefer a tuple struct for a newtype that wraps a single existing type (over a single-variant enum or single-field named struct, unless an API or matching shape requires otherwise). Access positional fields via `.0`, `.1`, etc. Single-field tuple structs wrapping a closure are directly callable (`h("hello")`):

```mbt check
///|
priv struct Meters(Int)

///|
let distance : Meters = Meters(100)

///|
let raw : Int = distance.0                 // .0 for first positional field

///|
/// Newtype wrapping a closure — directly callable
pub struct Handler((String) -> Unit)
// let h : Handler = Handler(s => println(s))
// h("hello")                                // calls the closure directly
```

### Type alias

```mbt nocheck
pub type UserId = Int                       // Int is aliased to UserId (symlink-like)
```

### Derivable traits

Attach derives via `#derive(...)` directly above the declaration. Default to
`#derive(Debug, Eq)` for data types, add `ToJson` when testing with
`json_inspect()`, and write a manual `impl Show` for user-facing display
formats. See `derive.md` for the full derivable-trait table, JSON options, and
trait dispatch rules.

```mbt check
///|
#derive(Debug, Eq, ToJson)
priv struct Coordinate {
  x : Int
  y : Int
}

///|
#derive(Debug, Eq, Compare)
priv enum Status {
  Active
  Inactive
}
```

---


## Modeling absence with `Option`

Represent a value that may be missing as `T?` so the type system distinguishes
absence (`None`) from a valid empty value (`Some("")`). Litmus test: **whenever
downstream code checks `== ""` / `.is_empty()` / `== -1` to decide "present or
not", model the value as `T?`** (or raise a typed `suberror`).

The example uses `moonbitlang/core/async/process` (see `references/async.md`).

```mbt nocheck
// Absence is in the type; errors propagate, and callers decide what None means.
async fn git_output(dir : String, args : Array[String]) -> String? {
  let result = @process.run("git", args, cwd=dir, stdout=Collect)
  guard result.exit_code == 0 else { return None }
  Some(result.stdout_text().trim().to_owned())
}
```

Apply `T?` consistently across boundaries:

- **Return values**: return `T?` for lookups or computations that can come up
  empty; raise a typed `suberror` when failure carries diagnostic information
  (see `references/errors.md`).
- **Struct fields**: type optional or initially unset fields as `T?` (`String?`,
  `Int?`, `Array[T]?`).
- **Parameters**: declare optional arguments as `arg? : T` (bound as `T?` inside
  and forwarded with `arg?`).
- **Decoding JSON/protocol input**: raise a decode error for a missing required
  field; keep missing optional fields as `None` (`T?`).
- **Flattening defaults**: apply `unwrap_or(...)` only at the final display or
  serialization boundary where the default genuinely renders as empty.
- **Error paths**: handle or propagate errors explicitly rather than collapsing
  them into placeholder values (see `references/errors.md`).

Legitimate empty/null cases outside this rule: `""` as a genuine domain value
(an empty document, an empty executable suffix), boundary validation rejecting
empty input (`guard name.trim() != "" else { raise ... }`), and raw `#external`
C pointers exposing `is_null()` directly (see `ffi/c.md`).

---


## Pattern matching

Pattern matching (`match`, `is`, struct/enum/`or`/`as`/ranges, array/view,
string/`Bytes`, bitstring, `Map`, and `Json` patterns) lives in
`pattern-matching.md`. (See the `extenum` and `#non_exhaustive` sections above
for open-enum exhaustiveness rules.)
