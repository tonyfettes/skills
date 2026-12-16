# MoonBit Error Handling (Checked Errors)

Declaring and raising `suberror`s, `raise`/`catch`/`noraise`, error polymorphism (`raise?`), the `Error` bound on generics, and `try` block inference. Split out of `language.md`.

## Error handling (checked errors)

MoonBit uses checked errors tracked in function signatures (`raise` or `raise SomeError`); all errors are subtypes of `Error` and custom errors use `suberror`. Calls inside a raising function propagate errors directly without a `try` keyword:
- Plain call inside a `raise` function — propagates automatically.
- `expr catch { ... }` or `try { } catch { } [noraise { }]` — handle explicitly.
- `try! expr` — abort if it raises.

To capture a raising call as a value (`try?` is removed), write `try Some(f()) catch { _ => None }` when the error value is unneeded, `try Ok(f()) catch { e => Err(e) }` to keep it, or `try ... catch ... noraise { ... }` to branch on both outcomes. Handle or propagate errors explicitly — when "no value" is a legitimate outcome, return `T?` (see "Modeling absence" in `references/types.md`).

```mbt check
///|
priv struct Position(Int, Int)

///|
priv suberror ParseError {
  InvalidChar(pos~ : Position, Char)
  InvalidEof(pos~ : Position)
  InvalidNumber(pos~ : Position, String)
  InvalidIdentEscape(pos~ : Position)
}

///|
fn parse_int(s : String, position~ : Position) -> Int raise ParseError {
  if s is "" {
    raise ParseError::InvalidEof(pos=position)
  }
  ...
}

///|
/// Unqualified `raise` — erases specific error type to `Error`
fn div(x : Int, y : Int) -> Int raise {
  if y is 0 { fail("Division by zero") }
  x / y
}

///|
test "inspect raise function" {
  let err = @test.expect_error(() => parse_int("", position=Position(0, 0)))
  assert_true(err is InvalidEof(pos=Position(0, 0)))
  @test.assert_raise(() => div(1, 0))
}

///|
/// Errors propagate automatically — no `try` needed
fn use_parse(position~ : Position) -> Int raise ParseError {
  let x = parse_int("123", position~)
  x * 2
}

///|
/// try-catch with specific patterns
fn handle_parse(s : String, position~ : Position) -> Int {
  try parse_int(s, position~) catch {
    ParseError::InvalidEof(pos=_) => {
      println("Parse failed: InvalidEof")
      -1
    }
    _ => 2
  }
}

///|
test "convert to a value" {
  // replaces the removed `try?`; keep `Result` as local data — a function
  // returning `Result[T, SomeError]` warns `result_error_return` (0078):
  // declare `-> T raise E` instead
  let r : Result[Int, ParseError] = try parse_int("", position=Position(0, 0)) catch {
    err => Err(err)
  } noraise {
    v => Ok(v)                                // noraise block runs on success
  }
  assert_true(r is Err(InvalidEof(_)))
}
```

A test that expects a *specific* failure uses `@test.expect_error` (from `moonbitlang/core/test`; async: `@test.expect_error_async`) to obtain the concrete error `E` and assert the variant directly (see `testing.md`):

```mbt nocheck
assert_true(
  @test.expect_error(() => Snapshot(title="  ", html="<html/>", json="{}"))
  is EmptyTitle,
)
```

All `async` functions can raise errors without explicitly stating `raise`.

**Returning a function from a raising function**: parenthesize the returned
function type before `raise` — `-> ((A) -> B) raise E`, not `-> (A) -> B raise E`
(the unparenthesized form attaches `raise E` to the returned function type
rather than the outer function).

### Variant suberrors carry their display text in `Show`

Give package-owned `suberror` types one variant per distinct failure cause
(`EmptyTitle`, `Oversized`, `CacheRootMismatch`, `IndexFailed(String)`) and put
user-facing text in a single `impl Show`; callers and tests match the variant
directly and render `"\{error}"` (internal invariants do not need their own
variant).

```mbt nocheck
///|
pub(all) suberror ShareError {
  EmptyTitle
  Oversized
}

///|
pub impl Show for ShareError with fn output(self, logger) {
  logger.write_string(
    match self {
      EmptyTitle => "The conversation title must not be empty."
      Oversized => "This export exceeds the 20 MiB share limit."
    },
  )
}
```

`"\{error}"`, `inspect(error)`, and `Show::to_string(error)` dispatch directly
through `Show` (and derived traits dispatch directly through their traits — see
`derive.md`).

Binding several variants in a `catch` gives an `Error`, and interpolation
still reaches the suberror's `Show`:

```mbt nocheck
} catch {
  (@shares.EmptyTitle | @shares.Oversized) as refusal =>
    Failed(message="\{refusal}")
}
```

### Error polymorphism: `raise?` and `noraise`

A higher-order function whose own raising depends on its callback's raising must use `raise?`. The compiler resolves `raise?` to `raise` or `noraise` at each call site based on the callback type:

```mbt nocheck
fn[T] map(arr : Array[T], f : (T) -> T raise?) -> Array[T] raise? {
  let res = []
  for x in arr { res.push(f(x)) }
  res
}

fn pure(arr : Array[Int]) -> Array[Int] noraise {
  map(arr, x => x + 1)              // f is noraise → map call site is noraise
}

fn fallible(arr : Array[Int]) -> Array[Int] raise {
  map(arr, x => if x < 0 { fail("neg") } else { x })   // f raises → map call site raises
}
```

Without `raise?`, `map` would unconditionally appear to raise, polluting all callers. Use `raise?` whenever a function's raising is purely "as-raising-as my callback".

`noraise` makes the no-raise contract explicit on a signature. You'll see it most often on `async` functions (which otherwise raise implicitly):

```mbt nocheck
async fn tick() -> Unit noraise { @async.sleep(10) }   // sleep is itself noraise
```

### `Error` bound on generics

To write a function generic in the *concrete* error type (not just `Error`), bind a type parameter with `: Error`:

```mbt nocheck
fn[T, E : Error] unwrap_or_error(r : Result[T, E]) -> T raise E {
  match r {
    Ok(x)  => x
    Err(e) => raise e
  }
}
```

This preserves the specific error type at call sites — better than the catch-all `raise` (which is `raise Error`) when callers want to handle one variant.

### `try` block error inference

Inside a `try` block, multiple raise types collapse to `Error`. The handler must use `_` to catch all variants and re-raise unhandled ones:

```mbt nocheck
try {
  f1()                                // raise E1
  f2()                                // raise E2
} catch {
  E1(_) => ...
  E2    => ...
  e     => raise e                    // re-raise anything else
}
```

`E::_` matches **any** constructor of suberror `E` (verified on moonc 0.10.16), so an
`Error` can be narrowed by type without listing variants; `E::_ as err` binds
`err : E`, keeping `E`'s own impls (`Repr(err)` needs `E : Debug`):

```mbt nocheck
f() catch {
  ParseError::_ as err => report(err)  // err : ParseError
  IoError::_ => retry()
  e => raise e
}
```

### Parse-or-mismatch: pattern arms in `noraise`

When a raising call and a pattern miss on its result lead to the same outcome,
put the pattern arms in `noraise` and the raise in `catch`; the pair reads as
one decision and needs no placeholder value (`Json::null()`, `Option`) to
carry "it did not parse" across to a later `match`:

```mbt nocheck
let invalid = "The share server did not return a valid share link."
try body.json() catch {
  _ => Failed(message=invalid)
} noraise {
  { "url": String(url), .. } => Shared(url~)
  _ => Failed(message=invalid)
}
```

## Let errors propagate directly

Let raising calls propagate their original error straight through:

```mbt nocheck
let toolchain = @moonbit.resolve_toolchain()
```

When callers only render the error's `Show` text (a log line, a JSON-RPC
`message`), propagating the original error keeps messages clean instead of
stacking redundant prefixes. Wrap into a new variant only when a caller
specifically matches on that variant, and remove the variant again if nothing
matches it.
