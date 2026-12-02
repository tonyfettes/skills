# MoonBit Pattern Matching

Patterns work across `match`, `is` (`if` / `guard` / `while`), and
`try ... noraise`. This file covers core forms (`struct`, `enum`, `or`, `as`,
ranges, `const`), array/view patterns, string/`Bytes` patterns, bitstring
patterns, `Map` patterns, and `Json` patterns. For regex matching (`=~`), see
`strings-regex.md`; for `extenum` / `#non_exhaustive` exhaustiveness, see
`types.md`; for `catch` / `noraise`, see `errors.md`.

## Where patterns work (`match`, `is`, guards)

- **`match expr { pat if cond => body }`** returns a value. Partial matches are
  a compile **error** (`partial_match`, 0011).
- **`expr is Pat`** produces a `Bool` and introduces bindings into the right
  side of `&&`, the `if`/`while` true branch, and the code after
  `guard ... else`. Negation is `!(expr is Pat)` (no `is not`); bindings do not
  escape `||` or negation.

## Core patterns (`struct`, `enum`, `or`, `as`, ranges, `const`)

- **Struct / enum / tuple / newtype**: `{ x, y }`, `{ x, .. }` (ignore remaining
  fields), `Node(left~, x, right~)`, `Node(left~, ..)`, `(a, b)`, `Meters(v)`.
- **`or` patterns**: `pat1 | pat2`. Every alternative must bind the exact same
  variable names with matching types.
- **`as` bindings**: bind the matched value alongside a nested pattern
  (`[first, ..] as all`, `1..=9 as digit`).
- **Range patterns**: inclusive `a..=b`, half-open `a..<b`, and open-ended
  `_..<b` / `a..<_` (inclusive `a..=_` is error 3019 — use `a..<_`).
- **`const` patterns**: uppercase `const` identifiers match by value; lowercase
  identifiers always bind a new variable.

```mbt check
///|
const LIMIT : Int = 100

///|
priv struct Point {
  x : Int
  y : Int
}

///|
test "core patterns" {
  fn classify_point(p : Point) -> String {
    match p {
      { x: 0, y: 0 } => "origin"
      { x, y } if x == y => "diag"
      { x, .. } if x < 0 => "left"
      _ => "other"
    }
  }
  assert_eq(classify_point({ x: 0, y: 0 }), "origin")

  // open-ended ranges with `_` and `const` pattern
  fn bucket(n : Int) -> String {
    match n {
      _..<0 => "neg"
      0 => "zero"
      1..=LIMIT => "in-range"
      101..<_ => "over"
    }
  }
  assert_eq((bucket(-5), bucket(100), bucket(101)), ("neg", "in-range", "over"))

  // or-pattern binding the same variable + `as` binding
  let pair : (Int, Int) = (0, 7)
  let (x, whole) = match pair {
    ((0, x) | (x, 0)) as whole => (x, whole)
    _ => fail("expected axis point")
  }
  assert_eq((x, whole), (7, (0, 7)))

  // `while ... is`
  let it = [1, 2, 3].iter()
  let mut sum = 0
  while it.next() is Some(v) {
    sum += v
  }
  assert_eq(sum, 6)
}
```

## Array & view patterns

Works on `Array[T]`, `FixedArray[T]`, `ReadOnlyArray[T]`, and `ArrayView[T]`:

- Exact length: `[]`, `[single]`, `[a, b]`.
- Rest segment (`..` or `.. name`): matches zero or more elements at the start,
  middle, or end. At most one rest segment per array pattern. A bound rest
  always has type `ArrayView[T]` (zero-copy slice).

```mbt check
///|
test "array and view patterns" {
  let arr : Array[Int] = [10, 20, 25, 30]
  match arr {
    [] => fail("empty")
    [single] => fail("single: \{single}")
    [first, .. middle, last] => {
      let _ : ArrayView[Int] = middle
      assert_true(first is 10 && middle is [20, 25] && last is 30)
    }
  }

  let fixed : FixedArray[Int] = [1, 2, 3]
  guard fixed is [1, .. tail] else { fail("fixed") }
  let _ : ArrayView[Int] = tail
  assert_true(tail is [2, 3])
}
```

## String & `Bytes` patterns

Works directly on `String` / `StringView` and `Bytes` / `BytesView` (no `[:]`
conversion required):

- **`String` / `StringView`**: elements decode as Unicode scalar **`Char`**
  (surrogate pairs are handled transparently, unlike `s[i]` which returns
  `UInt16`); a bound rest `.. rest` has type `StringView`.
- **`Bytes` / `BytesView`**: elements are `Byte`; a bound rest `.. rest` has
  type `BytesView`.
- **Literal and `const` spread segments**: `[.. "prefix", .. body, .. "suffix"]`
  and `[.. b"GET ", .. path, .. b"\r\n"]` (including `const` `String` / `Bytes`)
  can appear alongside one variable `.. rest` segment.

```mbt check
///|
const SCHEME : String = "https://"

///|
const MAGIC : Bytes = b"PNG"

///|
test "string and bytes patterns" {
  // Unicode-safe Char matching and StringView slicing
  fn is_palindrome(s : StringView) -> Bool {
    for rest = s {
      match rest {
        [] | [_] => break true
        [a, .. mid, b] if a == b => continue mid
        _ => break false
      }
    }
  }
  assert_true(is_palindrome("abba"))
  assert_true(is_palindrome("😀a😀"))

  guard "😀abc" is [first, .. rest] else { fail("emoji") }
  let _ : Char = first
  let _ : StringView = rest
  assert_eq((first, rest), ('😀', "abc"))

  // prefix/suffix/const spread + Char range
  guard "https://example.com/ok" is [.. SCHEME, .. host, .. "/ok"] else {
    fail("url")
  }
  assert_eq(host, "example.com")
  guard "x9" is ['a'..='z' as letter, '0'..='9' as digit] else { fail("alnum") }
  assert_eq((letter, digit), ('x', '9'))

  // Bytes literal and const spread
  guard b"PNG\x00\x01" is [.. MAGIC, .. payload] else { fail("magic") }
  let _ : BytesView = payload
  assert_eq(payload, b"\x00\x01")
}
```

## Bitstring patterns (binary parsing)

Match packed bit fields directly out of `Bytes`, `BytesView`, `Array[Byte]`,
`FixedArray[Byte]`, `ReadOnlyArray[Byte]`, or `ArrayView[Byte]` using
`<sign><width><endian>(subpattern)`:

| Form | Widths | Endianness | Result type |
|---|---|---|---|
| `u1be` .. `u32be` | `1..=32` | big-endian (MSB-first) | `UInt` |
| `u33be` .. `u64be` | `33..=64` | big-endian (MSB-first) | `UInt64` |
| `i1be` .. `i32be` | `1..=32` | big-endian, two's complement (`i1be` → `0` or `-1`) | `Int` |
| `i33be` .. `i64be` | `33..=64` | big-endian, two's complement | `Int64` |
| `u<8n>le` / `i<8n>le` | `8, 16, 24, ..., 64` | little-endian (byte-aligned widths only) | same width rule |

Rules and gotchas:

- **Always specify `be` or `le` explicitly**: omitting endianness (`u4(x)`) or
  using unaligned little-endian widths (`u4le(x)`) is deprecated (warning 0027).
- **Exact length vs `..`**: without `..`, the pattern must consume the entire
  input exactly; a shorter buffer simply fails the match arm (no panic).
- **Byte alignment for bound `.. rest`**: an anonymous trailing `..` may follow
  any bit count (`[u3be(_), ..]`), but binding `.. rest` requires the preceding
  bits to be byte-aligned (error 4177 otherwise). `rest` has type `BytesView` on
  `Bytes`/`BytesView`, or `ArrayView[Byte]` on byte arrays.
- **Composable**: mix `.. b"HDR"`, literal/range sub-patterns (`u4be(0b1111)`,
  `u8be(1..=10 as n)`), and middle rest segments (`[u8be(h), .. mid, u8be(t)]`).

```mbt check
///|
test "bitstring patterns" {
  let packet : Bytes = b"\xD2\x10\x34\x12"
  match packet {
    // 1 + 3 + 4 + 8 + 16 = 32 bits — consumes all 4 bytes exactly
    [u1be(flag), u3be(kind), u4be(version), u8be(len), u16le(port)] => {
      assert_eq(flag, 1U)
      assert_eq(kind, 0b101U)
      assert_eq(version, 0b0010U)
      assert_eq(len, 16U)
      assert_eq(port, 0x1234U)
    }
    _ => fail("bad header")
  }

  // literal validation + bytes spread + byte-aligned rest (`BytesView`)
  guard b"HDR\xF1\xAA" is [.. b"HDR", u4be(0b1111), u4be(tag), .. rest] else {
    fail("bad prefix")
  }
  let _ : BytesView = rest
  assert_eq((tag, rest), (1U, b"\xAA"))

  // signed two's complement + 64-bit width + range sub-pattern
  guard b"\x80\x05" is [i1be(sign), u7be(0), u8be(1..=10 as n)] else {
    fail("signed")
  }
  assert_eq((sign, n), (-1, 5U))

  // short buffer simply does not match (no panic)
  assert_false(b"\x01" is [u16be(_)])
}
```

## Map patterns

Works on `Map[K, V]` with **literal keys** (`String`, `Int`, `Char`, `Bool`,
etc. — `const` identifiers are not allowed as map-pattern keys):

- **Always open — always write trailing `..`**: map patterns never reject
  unmentioned keys; omitting `..` triggers warning 0041 (`missing_rest_mark`)
  and still matches maps with extra entries. To enforce an exact key set, check
  `map.length() == N` in a guard.
- **Optional keys `"k"? : pat`**: looks up `"k"` as `V?` (`Some(v)` if present,
  `None` if absent). Write `"missing"? : None` to assert absence, or
  `"opt"? : val` to bind `val : V?`.
- **Match any map**: `{ .. }` (avoid bare `{}`, warning 0082).

```mbt check
///|
test "map patterns" {
  let m : Map[String, Int] = { "a": 1, "b": 2 }
  guard m is { "a": a, "b"? : Some(b), "c"? : None, "missing"? : opt, .. } else {
    fail("map")
  }
  let _ : Int? = opt
  assert_eq((a, b, opt), (1, 2, None))

  // non-String literal keys
  let by_id : Map[Int, String] = { 1: "one", 2: "two" }
  guard by_id is { 1: label, .. } else { fail("int key") }
  assert_eq(label, "one")
}
```

## JSON patterns

Prefer pattern matching over the deprecated `Json::as_*` / `Json::item` /
`Json::value` methods. The prelude `Json` enum is:

```mbt nocheck
pub enum Json {
  Null
  True
  False
  Number(Double, repr~ : String?)
  String(String)
  Array(Array[Json])
  Object(Map[String, Json])
}
```

Because JSON literals are overloaded in pattern position, you can match objects
(`{ "k": pat, .. }`), arrays (`[p1, p2, .. rest]`), strings (`"ok"`), numbers
(`42`, `-5`, `9.5`), and booleans (`true`, `false`) directly alongside `Json`
constructors (`String(s)`, `Number(n, ..)`, `Array(arr)`, `Object(map)`, `Null`,
`True`, `False`). Optional keys (`"k"? : opt` binding `Json?`) work just like
in `Map` patterns.

**Three silent traps to avoid:**

1. **Match JSON null with `Null`, NEVER lowercase `null`.** In expressions
   `null` is the prelude `let null : Json`, but in a pattern lowercase `null`
   is a **variable binding** that matches *any* JSON value!
2. **Write `Number(n, ..)`, not `Number(n)`.** `Number` has a labelled
   `repr~ : String?` field; omitting `..` warns `missing_pattern_arguments`
   (0021). Use `Number(n, repr=Some(raw))` when you need the original source
   spelling from `@json.parse(..., preserve_number_repr=true)`.
3. **JSON object patterns are always open (like `Map`).** Always include `..`
   (omitting it warns 0041 and still matches objects with extra keys). Check
   `Object(m) if m.length() == N` when exact keys are required.

```mbt check
///|
test "json patterns" {
  let payload : Json = {
    "type": "user",
    "id": 42,
    "active": true,
    "note": null,
    "tags": ["admin", "dev"],
    "meta": { "score": 9.5 },
  }

  guard payload is {
    "type": "user",
    "id": Number(id, ..),
    "active": true,
    "note": Null,                                // `Null`, NOT lowercase `null`
    "tags": [String(first_tag), .. rest_tags],   // no `Array(...)` wrapper needed
    "meta": { "score": 9.5, .. },
    "nickname"? : nick,
    ..
  } else {
    fail("unexpected payload")
  }
  let _ : Double = id
  let _ : ArrayView[Json] = rest_tags
  let _ : Json? = nick
  assert_eq((id, first_tag, nick), (42.0, "admin", None))

  // matching original number text when parsed with `preserve_number_repr=true`
  let parsed = @json.parse("{\"n\": 1e2}", preserve_number_repr=true)
  guard parsed is { "n": Number(v, repr=Some(raw)), .. } else { fail("repr") }
  assert_eq((v, raw), (100.0, "1e2"))
}
```
