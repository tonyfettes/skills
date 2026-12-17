# MoonBit Language Reference

Core syntax and idioms: record update, `const`, `Option`/`guard ... else`,
primitives/`BigInt`, integer arithmetic, reference semantics, `letrec`,
labelled/optional parameters, and `SourceLoc`.

## Must-know gotchas

### Record update: `{ ..base, field: value }`

To build a struct value from an existing one with a few fields changed, use the
functional-update spread with **two dots** (`..`):

```moonbit
struct Style { fg : Color; bg : Color; flags : UInt }

fn Style::with_fg(self : Style, fg : Color) -> Style { { ..self, fg } }
fn Style::with_flags(self : Style, flags : UInt) -> Style { { ..self, flags, } }
```

- The `..base` part copies every field of `base`; the listed fields override it.
- Field shorthand works (`{ ..self, fg }` when a local `fg` is in scope), and a
  trailing comma is allowed (`{ ..self, flags, }`).
- This is the idiom for "mutating" an immutable struct: each `with_*` returns a
  new value. On a `#valtype` struct the new value and any chain temporaries are
  stack copies, not allocations (see `valtype.md`).

### Module-level constants: `const PascalCase`

Use `const PascalCase` for module-level compile-time constants. `const` requires an **uppercase** identifier and an immutable primitive or `Regex` type (numbers, `Char`, `Bool`, `String`, `Regex`); a collection is error 4143 and stays a lowercase top-level `let`:

```mbt nocheck
const DefaultScope : String = "read"                     // ✓ correct
const PI : Double = 3.14159                              // ✓ also common: UPPER_SNAKE
let default_scopes : ReadOnlyArray[String] = ["read", "write"]  // ✓ collections use top-level `let`
```

### Shared constructor names need the type when nothing infers it

Two enums in one package may both have a `Failed` variant. Where the expected
type is known (a `return`, a match arm, a typed `let`) the bare constructor
resolves; in an untyped `let` it is error 4124 *ambiguous*, so qualify with
the type:

```mbt nocheck
let invalid = @protocol.SessionShareReply::Failed(message="...")
```

### Option idioms: `unwrap_or` / `if is Some` / `guard is Some else`

```mbt nocheck
let value = opt.unwrap_or(fallback)          // or unwrap_or_else / unwrap_or_default
let mapped = if opt is Some(v) { v.field } else { default }
```

Use `if x is Some(v) { ... } else { ... }` whenever transforming `Some(v)` with
a fallback — it keeps the happy path first and reads naturally. Use
`guard x is Some(v) else { ... }` for early exit, and reserve `match` for enums
with several meaningful arms.

### `guard ... else` vs panicking `guard` / `guard!`

Default to `guard cond else { ... }` / `guard x is Pattern else { ... }` with an
explicit failure path (early return, typed `raise`, or fallback value):

```mbt nocheck
guard queue.pop() is Some(job) else { return }
guard parsed is Some(v) else { fail("parse failed: \{input}") }  // in tests
```

Omitting `else` (or writing `guard!`) **panics** rather than raising — it
bypasses `catch` and the function's error type (bare `guard` also triggers
warning 0087 `guard_inexhaustive`). Reserve `guard!` strictly for genuine
invariants with explicit user confirmation (same policy as `abort`).

---


## Core facts

- **Expression-oriented**: `if`, `match`, and loops return values; the last expression is the return value.
- **Top-level blocks** separated by `///|`. For blank lines inside a `{...}` block, add a comment line after the blank (comment text optional).
- **Naming**: `lower_snake` for values/functions; `UpperCamel` for types/enums; enum variants start `UpperCamel`.
- **Packages**: configure imports in `moon.pkg` and call imported symbols via `@alias.fn`.
- **Placeholders**: `...` is a valid placeholder for incomplete implementations.
- **Global values**: immutable by default; generally require type annotations.
- **Ranges**: `a..<b` (exclusive) / `a..=b` (inclusive) iterate increasing; **decreasing** ranges are `a>..b` (excludes `a`) and `a>=..b` (includes `a`) — `for i in 3>..0` yields `2, 1, 0`; `for i in 3>=..0` yields `3, 2, 1, 0`.

## Primitives: Int, Char, Byte

MoonBit supports `Byte`, `Int16`, `Int` (`Int32`), `UInt16`, `UInt` (`UInt32`),
`Int64`, `UInt64`, `Float`, and `Double` (`moon fmt` canonicalizes `Int`/`UInt`
to `Int32`/`UInt32`; they are the same types). Number parsing lives in
`moonbitlang/core/string` (`@string.parse_int`, `parse_uint`, `parse_int64`,
`parse_double`); integer limits live in `@int.MAX_VALUE` / `@int.MIN_VALUE`.
Literals overload when the type is known:

```mbt check
///|
test "integer/char literal overloading via context" {
  let a0 = 1 // Int by default
  let (int, uint, uint16, int64, byte) : (Int, UInt, UInt16, Int64, Byte) = (
    1, 1, 1, 1, 1,
  )
  assert_eq(int, uint16.to_int())
  let a1 : Int = 'b'    // unicode value
  let a2 : Char = 'b'
}
```

### `Char` ASCII casing

For ASCII-only casing, use:

- `Char::to_ascii_lowercase`
- `Char::to_ascii_uppercase`

For full Unicode case conversion or locale-sensitive text transforms, confirm a
dedicated library with the user before introducing one.

### Numeric literal forms & BigInt

`0b`/`0o`/`0x` prefixes (case-insensitive), underscores **anywhere** in the
number, and suffixes `U` (`UInt`), `L` (`Int64`), `UL` (`UInt64`), `N`
(`BigInt`). `BigInt` is arbitrary-precision and accepts plain overloaded
literals when the type is known.

```mbt check
///|
test "numeric literal forms" {
  let bin = 0b110010                    // 50
  let oct = 0o377                       // 255
  let hex = 0xFF_FF
  let i64 : Int64 = 42L
  let u : UInt = 42U
  let u64 : UInt64 = 42UL
  let big : BigInt = 10000000000000000000000N
  let big2 : BigInt = 42
  inspect(big * big2, content="420000000000000000000000")
  ignore((bin, oct, hex, i64, u, u64))
}
```


### Integer arithmetic, shifts, and literal methods

- **32-bit `Int` wrapping & shifts**: `Int` arithmetic wraps modulo 2^32.
  Right shift (`>>`) is arithmetic on signed `Int`, and shift counts are masked
  to 5 bits (`1 << 32 == 1`). For a logical right shift on `Int`, reinterpret
  through unsigned: `((-8).reinterpret_as_uint() >> 1).reinterpret_as_int()`.
- **Remainder sign**: `%` preserves the sign of the left operand (`-1 % 256 == -1`).
- **Methods on integer literals**: parenthesize the literal so `.` invokes a
  method rather than starting a decimal literal: `(65).to_byte()`.
- **Randomness (`@random` vs `@env.rand`)**: `@random.Rand()` is a reproducible
  PRNG, not cryptographic OS entropy. For keys, IVs, salts, or tokens, use
  `@env.rand(n) -> Bytes?` from `moonbitlang/core/env` (OS CSPRNG on
  native/JS/Wasm; returns `None` on `wasm-gc` or failure).

```mbt check
///|
test "integer shifts, remainder, and literal method calls" {
  assert_eq(1 << 32, 1)
  assert_eq((-8) >> 1, -4)
  assert_eq(((-8).reinterpret_as_uint() >> 1).reinterpret_as_int(), 2147483644)
  assert_eq(-1 % 256, -1)
  assert_eq((65).to_byte(), b'A')
}
```

## Reference semantics

MoonBit is garbage-collected (no lifetime annotations or ownership system) and passes most types by reference semantically (the optimizer may copy immutables). Use `let mut x = ...` only to reassign a local binding; mutating struct fields or collection elements requires no `mut` on the binding or parameter (use `Ref(x)` for primitive mutability):

```mbt check
///|
priv struct Counter {
  mut value : Int
}

///|
fn increment(c : Counter) -> Unit {
  c.value += 1                                // modifies the original
}

///|
fn modify_array(arr : Array[Int]) -> Unit {
  arr[0] = 999                                // modifies original array (no `mut` param)
}

///|
test "reference semantics" {
  let counter : Ref[Int] = Ref(0)
  counter.val += 1
  assert_true(counter.val is 1)

  let arr : Array[Int] = [1, 2, 3]            // no `mut` keyword
  modify_array(arr)
  assert_true(arr[0] is 999)

  let mut x = 3                               // `mut` needed for reassignment of binding
  x += 2
  assert_true(x is 5)
}
```

---


## Local mutually recursive functions: `letrec`

Toplevel functions see each other freely, but a **local** `fn` can only refer to itself and to local functions defined *before* it. For local mutual recursion, use `letrec ... and ...`:

```mbt check
///|
test "letrec" {
  letrec even = x => x == 0 || odd(x - 1)
  and odd = x => x != 0 && even(x - 1)
  assert_true(even(10))
  assert_true(odd(7))
}
```

---


## Label and optional parameters

Use labelled (`arg~ : T`) and optional (`arg? : T`) parameters beyond `self` or
a single primary input so call sites stay self-documenting:

```mbt check
///|
fn g(
  positional : Int,
  required~ : Int,
  optional? : Int,                            // no default => Option
  optional_with_default~ : Int = 42,          // default => plain Int
) -> String {
  let _ : Int = positional
  let _ : Int = required
  let _ : Int? = optional
  let _ : Int = optional_with_default
  "\{positional},\{required},\{Repr(optional)},\{optional_with_default}"
}

///|
test {
  inspect(g(1, required=2), content="1,2,None,42")
  inspect(g(1, required=2, optional=3), content="1,2,Some(3),42")
  inspect(g(1, required=4, optional_with_default=100), content="1,4,None,100")
  // Forward an existing Option to an optional param with `label?=expr` (or `label?` when names match):
  let maybe : Int? = Some(7)
  let optional : Int? = None
  inspect(g(1, required=2, optional?=maybe), content="1,2,Some(7),42")
  inspect(g(1, required=2, optional?), content="1,2,None,42")
}
```

Use `arg~ : Type` for a required label, `arg~ : Type = default` for a defaulted
label (bound as plain `Type`), and `arg? : Type` for an optional parameter
without a default (bound as `Type?` inside the body — write the inner `Type`).
Prefer labelled optional parameters directly on the function signature over an
options-bag struct so call sites stay concise.

### Autofill arguments: `SourceLoc` / `ArgsLoc`

`#callsite(autofill(...))` makes the compiler fill listed labelled arguments at each call site when the caller omits them. Two supported types: `SourceLoc` (location of the whole call) and `ArgsLoc` (per-argument locations). This is how `assert_eq`/`inspect` report caller locations — the key tool for writing assertion/test helpers:

```mbt check
///|
#callsite(autofill(loc, args_loc))
fn where_am_i(msg : String, loc~ : SourceLoc, args_loc~ : ArgsLoc) -> String {
  "\{msg} at \{loc}; args at \{args_loc}"
}

///|
test "autofill" {
  let s = where_am_i("boom")                  // loc/args_loc filled automatically
  assert_true(s.contains(".mbt"))
}
```
