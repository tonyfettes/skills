# MoonBit Collections, Bytes & Views

The Array family (`Array`/`FixedArray`/`ReadOnlyArray` + `ArrayView`/`MutArrayView`),
`Bytes` & `Buffer()`, `Map`, `SortedMap`/`SortedSet`, spread `..x`, list
comprehensions, slicing modes, and `Iter[T]`/`Iter2` iterators.

## Array (resizable), FixedArray, ReadOnlyArray, ArrayView

```mbt check
///|
test "array literals" {
  let a0 : Array[Int] = [1, 2, 3]           // resizable; preallocate with Array(capacity=n)
  let a1 : FixedArray[Int] = [1, 2, 3]      // fixed size
  let a2 : ReadOnlyArray[Int] = [1, 2, 3]
  let a3 : ArrayView[Int] = [1, 2, 3]
}
```

### Capacity, element layout, and clearing

- For a table with a known length, use `FixedArray::makei(n, i => ...)` or fill
  a `FixedArray` by index. Use `Array(capacity=estimate)` for growing results.
- For a reusable scratch buffer with a proven upper bound, use a `FixedArray`
  plus a logical length; clear unused slots if elements hold references.
- **`Array::clear()` / `Deque::clear()` retain references**: shrinking or
  clearing an `Array` or `@deque.Deque` does not zero vacated slots, so removed
  elements stay alive until overwritten, the buffer is replaced, or you call
  `release_unused(placeholder~)` / `shrink_to_fit()`.
- Switching containers alone can still box tuples or records; see `valtype.md`
  for flat element layout on native.

### `FixedArray::make` shares ONE initial value

`FixedArray::make(n, v)` puts the *same* `v` in every cell. For a reference
type (nested arrays, structs) every cell aliases one object — use
`FixedArray::makei` to create one per index:

```mbt check
///|
test "FixedArray::makei allocates distinct elements" {
  let ok = FixedArray::makei(2, _i => FixedArray::make(2, 0))
  ok[0][0] = 1
  inspect(ok[1][0], content="0")        // makei creates one object per index
}
```

### Spread `..x` in literals

Array, `String`, and `Bytes` literals can splice in any sequence that has an
`iter()` method yielding the right element type (arrays, views, strings,
`@list.List`, your own types):

```mbt check
///|
test "spread in literals" {
  let a1 : Array[Int] = [1, 2, 3]
  let a2 : FixedArray[Int] = [4, 5]
  let a : Array[Int] = [..a1, ..a2, 6]
  debug_inspect(a, content="[1, 2, 3, 4, 5, 6]")
  let hello : String = "Hello"
  let s : String = [..hello, ' ', .."World"[:], '!']
  inspect(s, content="Hello World!")
  let b : Bytes = [..b"hi", ..b"hi"[0:1], 10]
  debug_inspect(b, content="<Bytes: [0x68, 0x69, 0x68, 0x0a]>")
}
```

This is the construction-side counterpart of the `..` rest pattern.

### List comprehensions (`[for x in xs => expr]`)

Array comprehensions work over any iterable (`Array`, `FixedArray`, `ArrayView`,
ranges, `Map`, custom `iter()`), support error-raising bodies, and overload to
both `Array[T]` and `ReadOnlyArray[T]` (ideal for dense top-level lookup tables):

```mbt check
///|
let squares : ReadOnlyArray[Int] = [for i in 0..<5 => i * i]

///|
test "comprehensions" {
  let fixed : FixedArray[Int] = [1, 2, 3]
  let doubled = [for x in fixed => x * 2]
  assert_eq(doubled, [2, 4, 6])
  assert_eq(squares[4], 16)
  let checked = [
    for x in [1, 2] => if x < 0 { fail("neg") } else { x * 10 }
  ]
  assert_eq(checked, [10, 20])
}
```

## Bytes & `Buffer()`

`Bytes` is immutable and carries a trailing NUL sentinel on native (excluded
from `length()`, pattern matching, and iteration; see `strings-regex.md` and
`ffi/c.md`). Choose byte containers by ownership and mutability:

| Type | Ownership / mutability | Resizable | Typical use |
|---|---|---|---|
| `Bytes` | owned, immutable | no | final payloads, API boundaries |
| `BytesView` | borrowed, immutable | no | slicing/parsing without copying |
| `Array[Byte]` | owned, mutable | yes | general mutable byte storage |
| `FixedArray[Byte]` | owned, mutable | no | fixed-size working buffers |
| `ArrayView[Byte]` / `MutArrayView[Byte]` | borrowed view | no | passing / mutating slices in place |
| `Buffer` (`Buffer()`) | owned, mutable builder | yes | incremental construction, then `contents()` |

`Buffer()` is in the prelude (importing `moonbitlang/core/buffer` without naming
`@buffer.Buffer` warns `unused_package` 0029). Encode text into `Buffer` with an
explicit encoding (`write_string_utf8`, `write_char_utf8`,
`write_string_utf16le`); use `StringBuilder()` when you need a `Logger`:

```mbt check
///|
test "bytes literals and Buffer" {
  let b0 : Bytes = b"abcd"
  let b1 : Bytes = [0xff, 0x00, 0x01]
  guard b0 is [b'a', ..] && b0[1] is b'b' else { fail("bytes") }
  ignore(b1)

  let buf = Buffer()
  buf.write_byte(b'h')
  buf.write_bytesview(b"i!")
  assert_true(buf.contents() is b"hi!")
}
```

## Map, Set, Queue, Deque, and Sorted containers

- **Prelude**: `Map([], capacity=...)` (insertion-order hash map), `Set([])`
  (insertion-order hash set), `Array(capacity=...)`, `Buffer()`, `Ref(x)`.
- **Explicit imports**: `@queue.Queue([], capacity=...)` (`moonbitlang/core/queue`),
  `@deque.Deque([], capacity=...)` (`moonbitlang/core/deque`),
  `@sorted_map.SortedMap([])` (`moonbitlang/core/sorted_map`),
  `@sorted_set.SortedSet([])` (`moonbitlang/core/sorted_set`).
- **Ordered navigation**: `SortedMap` and `SortedSet` order keys by `Compare`
  (remember `String::compare` is length-major!) and provide `first`, `last`,
  `pop_first`, `pop_last`, `first_ge`, `first_gt`, `last_le`, `last_lt`,
  `range_bounds` (with `@cmp.Bound`), and `rev_iter`.

### Map (mutable, insertion-order preserving)

```mbt check
///|
test "map literals and common operations" {
  let map : Map[String, Int] = { "a": 1, "b": 2, "c": 3 }
  let empty : Map[String, Int] = Map([])                // avoids ambiguous_braces (0082)
  let sized : Map[String, Int] = Map([], capacity=64)
  let from_pairs : Map[String, Int] = Map::from_array([("x", 1), ("y", 2)])

  map["new-key"] = 3
  map["a"] = 10

  guard map is { "new-key": 3, "missing"? : None, .. } else {
    fail("unexpected map")
  }
  let value : Int = map["a"]                 // panics if missing

  for k, v in map {
    println("\{k}: \{v}")                    // insertion order preserved
  }

  map.remove("b")
  guard map is { "a": 10, "c": 3, "new-key": 3, .. } && map.length() == 3 else {
    fail("unexpected map after removal")
  }
}
```


## View types

Zero-copy, non-owning slices — no allocation. All four built-in view types are
in the prelude:

| View | Mutability | Created from |
|---|---|---|
| `StringView` | read-only | `String`, `StringView` via `s[a:b]` |
| `BytesView` | read-only | `Bytes`, `BytesView` via `b[a:b]` |
| `ArrayView[T]` | read-only | `Array`, `FixedArray`, `ReadOnlyArray`, `UninitializedArray`, `ArrayView`, `MutArrayView` via `a[a:b]` |
| `MutArrayView[T]` | read-write | `Array`, `FixedArray`, `MutArrayView` via `.mut_view(start?, end?)` |

Functions taking `StringView`/`BytesView`/`ArrayView[T]` also accept
`String`/`Bytes`/`Array[T]` (and `MutArrayView[T]` implicitly converts to
`ArrayView[T]`); converting back to an owned container requires `.to_owned()`.

### Slicing modes

Built-in sequences and views provide four slicing levels:

- **`x[start:end]` / `clamped_view(start?, end?)`**: clamps out-of-range bounds
  to `[0, length()]`, turns inverted ranges into an empty view, and never
  aborts (on `String`/`StringView`, split surrogate pairs snap inward — see
  `strings-regex.md`). `Iter` also supports `it[start:end]` (`Iter::clamped_view`).
- **`exact_view(start?, end?)`**: strict bounds — aborts if invalid.
- **`get_view(start?, end?)`**: checked bounds — returns `None` if invalid.
- **`unsafe_view(start~, end~)`** (and **`unsafe_mut_view(start~, end~)`**):
  skips bounds checks; caller must guarantee `0 <= start <= end <= length()`
  (and valid UTF-16 char boundaries on strings).

### Mutable slices (`MutArrayView[T]`)

`MutArrayView[T]` writes through to the backing `Array` or `FixedArray` in
place (`mv[i] = x`, overlap-safe `blit_from_array`, and in-place `sort` /
`sort_by` / `sort_by_key` / `stable_sort` / `stable_sort_by`):

- **Strict bounds**: `mut_view(start?, end?)` aborts on invalid bounds (unlike
  clamping `[:]`).
- **Slicing downgrades to read-only**: `mv[a:b]` (`clamped_view`),
  `mv.exact_view(...)`, and `mv.unsafe_view(...)` return **`ArrayView[T]`**,
  not `MutArrayView[T]`. Call `mv.mut_view(start?, end?)` again for a mutable
  sub-slice.
- **Finish structural mutations before taking a view (or `.to_owned()` first)**:
  resizing an `Array` (`push`/`pop`/`clear`/`truncate`) does not update existing
  `ArrayView` or `MutArrayView` bounds/buffers — once the array grows into a new
  buffer, writes through `MutArrayView` no longer reach the array, and reads may
  see stale/removed elements (or `undefined` on JS past current length).

### Other core view entry points

- `Deque::as_views() -> (ArrayView[A], ArrayView[A])` — exposes a ring buffer
  as two contiguous slices without copying (`moonbitlang/core/deque`).
- `Buffer::view() -> ArrayView[Byte]` — read-only view of written bytes.
- `String::code_units()` / `StringView::code_units() -> ArrayView[UInt16]`.
- `Map::get_from_string(StringView)` / `Map::get_from_bytes(BytesView)` —
  zero-copy key lookup without `.to_owned()`.

```mbt check
///|
test "views, MutArrayView, and slicing modes" {
  let nums = [5, 3, 1, 4, 2]
  // Bracket slicing clamps; exact_view/get_view/unsafe_view control checking
  assert_eq(nums[3:10].to_owned(), [4, 2])
  assert_eq(nums.get_view(start=3, end=10), None)
  assert_eq(nums.exact_view(start=1, end=4).to_owned(), [3, 1, 4])
  assert_eq(nums.unsafe_view(start=1, end=3).to_owned(), [3, 1])

  // MutArrayView writes through and sorts in place
  let mid : MutArrayView[Int] = nums.mut_view(start=1, end=4)
  mid.sort()
  assert_eq(nums, [5, 1, 3, 4, 2])

  // Sub-slicing: mut_view stays mutable; [:] downgrades to read-only ArrayView
  let sub : MutArrayView[Int] = mid.mut_view(start=1, end=3)
  sub[0] = 30
  let ro : ArrayView[Int] = mid[:]
  assert_eq(ro.to_owned(), [1, 30, 4])

  // Overlap-safe blit into a MutArrayView
  let buf = [0, 1, 2, 3, 4]
  buf.mut_view(start=2).blit_from_array(buf[:3])
  assert_eq(buf, [0, 1, 0, 1, 2])

  // Other core view entry points
  let bb = Buffer()
  bb.write_bytesview(b"hi")
  assert_eq(bb.view().length(), 2)
  assert_eq("ab".code_units().length(), 2)
  let m : Map[String, Int] = { "foo": 42 }
  assert_eq(m.get_from_string("  foo  ".trim()), Some(42))
}
```

Views are also produced by rest patterns (`[first, .. rest]`). Materialize any
view (including `MutArrayView`) back to an owned container with `.to_owned()`.


## Iterators: `Iter[T]` and `Iter2[A, B]`

`Iter[T]` is the built-in external iterator: `next()` returns `Some(value)`
and advances, `None` when done. Combinators that build a new `Iter` (`filter`,
`map`, `concat`, `take`, ...) are **lazy** — nothing runs and no intermediate
collection is allocated until a consumer (`each`, `fold`, `collect`, `count`)
pulls. Prefer passing an `Iter` between functions over passing the container.

`for x in e` desugars to `e.iter()`; `for k, v in e` desugars to
`e.iter2() : Iter2[A, B]`. Give a custom type an `iter()` (and/or `iter2()`)
method and it works with `for .. in` directly:

```mbt check
///|
priv struct Sensor {
  samples : Bytes
}

///|
fn Sensor::iter(self : Sensor) -> Iter[Byte] {
  let mut i = 0
  Iter(() => if i < self.samples.length() {
    let b = self.samples[i]
    i += 1
    Some(b)
  } else {
    None
  })
}

///|
test "iter protocol" {
  // lazy combinators: no intermediate arrays until collect()
  let out = [1, 2, 3, 4, 5]
    .iter()
    .filter(x => (x & 1) == 0)
    .map(x => x * 10)
    .collect()
  debug_inspect(out, content="[20, 40]")

  // custom type: an `iter()` method enables `for .. in`
  let s = Sensor::{ samples: b"ab" }
  let mut sum = 0
  for b in s {
    sum += b.to_int()
  }
  inspect(sum, content="195")

  // iter2(): two-binder iteration (Map yields key/value; Array yields index/elem)
  let m : Iter2[String, Int] = { "a": 1, "b": 2 }.iter2()
  let mut acc = 0
  for _, v in m {
    acc += v
  }
  inspect(acc, content="3")

  // single-pass: next() advances shared state; request a fresh iter() to traverse again
  let it = [10, 20, 30].iter()
  debug_inspect(it.next(), content="Some(10)")
  debug_inspect(it.collect(), content="[20, 30]")
  debug_inspect(it.next(), content="None")
}
```

