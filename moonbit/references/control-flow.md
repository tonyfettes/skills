# MoonBit Control Flow

Pipes (`|>` / `<|`), range and functional state `for` loops, loop `where`
invariants, `while`/`nobreak`, labelled loops/blocks, and `defer`/`errdefer`.

## Pipe operator `|>`

`x |> f` is `f(x)`; `x |> f(y)` inserts `x` as the **first** argument — `f(x, y)`.
Useful for left-to-right data pipelines across free functions and `Type::method`
references:

```mbt check
///|
fn add(a : Int, b : Int) -> Int {
  a + b
}

///|
test "pipe" {
  let r = [3, 1, 2]
    |> Array::map(x => x * 10)
    |> Array::fold(init=0, add)
  inspect(r, content="60")
}
```

The reverse pipe `f <| x` is `f(x)` (right-associative). It reads well for
DSL-ish trailing arguments — e.g. `h1 <| [ ... ]` in rabbita views, and similar
patterns in `moonbitlang/core/async` code. To pipe into a non-first argument,
use a braced arrow lambda `x |> y => { f(a, y) }` (or parenthesize the whole
lambda); the braced body may call async functions.

### Functional `for` loop

```mbt check
///|
pub fn binary_search(arr : ArrayView[Int], value : Int) -> Result[Int, Int] {
  let len = arr.length()
  // for: initial state; [predicate]; [post-update] {
  //   body — `continue` updates state
  // } nobreak { exit block }
  for i = 0, j = len; i < j; {
    let h = i + (j - i) / 2
    if arr[h] < value {
      continue h + 1, j
    } else {
      continue i, h
    }
  } nobreak {
    if i < len && arr[i] == value { Ok(i) } else { Err(i) }
  } where {
    proof_invariant: 0 <= i && i <= j && j <= len,
    proof_invariant: i == 0 || arr[i - 1] < value,
    proof_invariant: j == len || arr[j] >= value,
    proof_reasoning: (
      #|For a sorted array, boundary invariants are witnesses:
      #|  arr[i-1] < value implies all arr[0..i) < value (by sortedness)
      #|  arr[j] >= value implies all arr[j..len) >= value
      #|Termination: j - i decreases each iteration.
      #|Correctness at exit: arr[0..i) < value and arr[i..len) >= value.
    ),
  }
}

///|
test "iteration" {
  let arr : Array[Int] = [1, 3, 5, 7, 9]
  debug_inspect(binary_search(arr, 5), content="Ok(2)")
  for i, v in arr {
    println("\{i}: \{v}")                    // i = index, v = value
  }
  let mut total = 0
  for (_name, count) in [("a", 1), ("b", 2)] { // irrefutable patterns destructure
    total += count
  }
  assert_eq(total, 3)
}
```

**Prefer functional `for`** over imperative. For trivial loops, use `for x in collection` — no reasoning needed.
`for .. in` binders (and comprehensions) accept irrefutable patterns — tuples,
records — so destructure in the header instead of the first body line.

#### Loop invariants (`where` clause)

Attach checkable `proof_invariant` / `proof_yield` / `proof_reasoning` clauses
to functional `for` loops via `where { ... }` (as in `binary_search` above). For
full Why3-backed proof-carrying code (`.mbtp` models/predicates/lemmas,
`proof_require`/`proof_ensure`/`proof_decrease`/`proof_assert`, `proof_enabled`,
and `moon prove`), see `proof.md`.

### State loops with functional `for`

Write state loops as a functional `for` with one binder per state value, `match`
inside the body, `continue` with the new state, and an explicit `break value`
for the result:

```mbt check
///|
/// Pattern-match on a @list.List
fn sum_list(list : @list.List[Int]) -> Int {
  for rest = list, acc = 0 {
    match rest {
      Empty => break acc
      More(x, tail~) => continue tail, x + acc
    }
  }
}

///|
/// Two-pointer search
fn find_pair(arr : Array[Int], target : Int) -> (Int, Int)? {
  for i = 0, j = arr.length() - 1 {
    if i >= j {
      break None
    }
    let sum = arr[i] + arr[j]
    if sum == target {
      break Some((i, j))
    } else if sum < target {
      continue i + 1, j
    } else {
      continue i, j - 1
    }
  }
}
```

Write infinite loops as `for ;; { ... }`.

### `while` returns a value

```mbt check
///|
test "while with break value" {
  let array = [1, 2, 3, 4, 5]
  let mut i = 0
  let target = 3
  let found : Int? = while i < array.length() {
    if array[i] == target {
      break Some(i)                          // exit with a value
    }
    i = i + 1
  } nobreak {
    None                                     // value when loop completes normally
  }
  assert_eq(found, Some(2))
}
```

The no-break block on `while` / functional `for` is spelled `nobreak { ... }`.

### Labelled loops

Write the trailing `~` on both the label declaration (`label~:`) and every jump
targeting it (`break label~`, `continue label~`) so it binds as a label rather
than a break value:

```mbt check
///|
test "labelled break" {
  let mut seen = 0
  outer~: for ;; {
    for x in [1, 2, 3] {
      seen = x
      if x == 2 {
        break outer~
      }
    }
  }
  assert_eq(seen, 2)
}
```

### Labelled blocks

A plain `{ ... }` block can carry a label too: `label~: { ... }` is an
expression, and `break label~ value` exits the block immediately with `value`
as its result (`break label~` with no value exits with `Unit`). The block's
last expression is the normal result; every `break label~` and the final
expression must agree on type. This is early-exit-with-value without a helper
function — like Rust's label-break-value or Zig's labelled blocks:

```mbt check
///|
fn absolute(n : Int) -> Int {
  result~: {
    if n < 0 {
      break result~ -n // early exit: -n becomes the block's value
    }
    n // normal exit: last expression
  }
}

///|
test "labelled block" {
  assert_eq(absolute(-5), 5)
  // the break may cross intervening loops:
  let found : Int? = search~: {
    for i in 0..<10 {
      for j in 0..<10 {
        if i * j == 12 {
          break search~ Some(i * 10 + j)
        }
      }
    }
    None
  }
  assert_eq(found, Some(26))
}
```

Rules:
- Exit labelled blocks with `break label~ [value]` (`continue label~` targets
  loop labels only).
- Remove unused block labels (warning `unused_block_label`, 0037).
- Keep the trailing `~` on both declarations and `break` statements.

## `defer` — scope-exit cleanup

Use `defer expr` / `defer { ... }` for scope-exit cleanup — it runs on normal
exit and when an error propagates. Multiple defers run in FILO order:

```mbt nocheck
fn with_raw_mode(term : Terminal) -> Unit raise {
  term.enter_raw_mode()
  defer term.leave_raw_mode()      // runs even if body raises
  defer { log.write_string("bye") } // block form; runs before the line above
  run_body(term)
}
```

Prefer `defer` over duplicating cleanup in both the success path and a `catch`
branch. `defer` / `errdefer` bodies may raise and may call async functions:
a cleanup error replaces the pending
error, and the remaining cleanups still run. `errdefer` runs only when the
scope exits by an error.

In `moonbitlang/core/async` (and `moonbitlang/async`), `defer` does run on cancellation; cancellation-safe
async cleanup (`@async.protect_from_cancel` and its refinements,
`TaskGroup::add_defer`) is covered in `async.md`.
