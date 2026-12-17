# MoonBit Strings & Regex

`String`/`StringView` (immutable UTF-16, indexing/slicing safety, `trim`/`to_owned()`,
UTF-8 truncation, length-major ordering), interpolation (`\{...}`, `<+`
streaming), multi-line strings, and regex (`re"..."`/`reb"..."`, `=~`,
`lexmatch`, `lexscan`).

## String (immutable UTF-16)

Native-runtime/FFI invariant: `String` allocations include a trailing UTF-16
zero code unit that is not counted by `length()`. C `const char *` APIs should
receive `Bytes`, not `String`; encode with `moonbitlang/core/encoding/utf8`
(`@utf8.encode` — never `String::to_bytes()`, which emits UTF-16LE),
and the resulting `Bytes` already has its own trailing zero byte sentinel.

`s[i]` returns a **code unit (`UInt16`)** — NOT a `Char`. Use `s.get_char(i)` for `Char?`.
`String[i]` aborts out of range and can land inside a surrogate pair, so do not
default to `[]` indexing for user text:

- **ASCII-only processing**: validate/canonicalize as ASCII first, then convert to `Bytes` and work on the bytes.
- **Unicode-safe prefix/suffix handling**: pattern-match with `if s is [.."pre", ..rest]` or `if s is [..rest, .."suf"]`.
- **Unicode-safe iteration**: `for c in s` iterates `Char` by `Char`.

### Slicing, clamping, and `StringView` (`trim` / `to_owned()`)

`String::trim`, `trim_start`, `trim_end`, and bracket slicing `s[a:b]` return a
**`StringView`** (borrowed slice — no allocation), not an owned `String`.

- **Bracket slicing `s[a:b]` clamps and never aborts**: a bound splitting a
  surrogate pair moves inward (silently dropping that character — use
  `split_at(i)` for a lossless partition). See `collections.md` ("Slicing modes")
  for `exact_view` / `get_view` / `unsafe_view`.
- **Safe truncation**: `text[:max].to_owned()` never splits a surrogate pair. To
  bound by an external **UTF-8 byte** limit, clamp UTF-16 units to a third of it
  (each UTF-16 code unit encodes to at most 3 UTF-8 bytes):
  ```mbt nocheck
  let title = title.trim()[:1024 / 3].to_owned()   // ≤ 1024 UTF-8 bytes
  ```
- **Predicates & literals**: `has_prefix`, `has_suffix`, `contains`, `length()`;
  string literals infer as `StringView`, so `assert_eq(captured.trim(), "ok")`
  needs no conversion. Materialize an owned `String` with `.to_owned()` only
  when ownership is required.

```mbt check
///|
test "string indexing and utf8 encode/decode" {
  let s = "hello world"
  let b0 : UInt16 = s[0]
  guard b0 is ('\n' | 'h' | 'b' | 'a'..='z') && s is [.. "hello", .. rest] else {
    fail("unexpected string content")
  }
  guard rest is " world" else { fail("unexpected suffix: \{rest}") }

  let b1 : Char? = s.get_char(0)
  assert_true(b1 is Some('a'..='z'))

  // Compare code-unit indexing against char literals, or use get_char() for Char variables
  let eq_char : Char = '='
  assert_true(s[0] == 'h' && s.get_char(0) != Some(eq_char))

  let bytes = @utf8.encode("中文")
  assert_true(bytes is [0xe4, 0xb8, 0xad, 0xe6, 0x96, 0x87])
  let s2 : String = @utf8.decode(bytes)
  assert_true(s2 is "中文")
  for c in "中文" {
    let _ : Char = c                        // unicode-safe iteration
    println("char: \{c}")
  }
}
```

### Ordering is by LENGTH first, not dictionary order

`String::compare` (and therefore `<`, `sort()`, and ordered containers
`@sorted_map.SortedMap` / `@sorted_set.SortedSet` — whereas `Map`/`Set` preserve
insertion order) compares **length before content**. `"b" < "aa"` is `true`.
Sorting produces length-major groups, alphabetical only within one length:

```mbt check
///|
test "string ordering is length-major" {
  assert_true("b" < "aa") // NOT dictionary order
  assert_eq("abc".compare("abd"), -1) // same length → content decides
  let words = ["b", "aa", "a", "zz", "cccc"]
  words.sort()
  assert_eq(words, ["a", "b", "aa", "zz", "cccc"])
}
```

`StringView` compares the same way. This is a silent-wrong-result trap, not a
compile error: nothing rejects `names.sort()` when what you needed was
dictionary order, and a test that pins a "sorted" expectation will look wrong
when it is the expectation that assumed lexicographic order.

When you need dictionary order, sort with an explicit comparator over the
characters. When you only need determinism (canonical output, stable snapshot),
the built-in order is fine — say so in a comment so the next reader does not
"fix" it. When the test only means "these are the elements", assert membership
and length instead of sorting at all.

### String interpolation and `StringBuilder`

`\{expr}` for interpolation; custom types must implement `Show`. `StringBuilder()`
takes an optional `size_hint~` counting UTF-16 code units:

```mbt check
///|
test "string interpolation" {
  let name : String = "Moon"
  let config = { "cache": 123 }
  let version = 1.0
  println("Hello \{name} v\{version}")

  // Quoted map keys are allowed inside interpolation expressions.
  println("'cache' section: \{config["cache"]}")
}
```

Expressions inside `\{}` must be single-line expressions. Nested
interpolations and string literals are supported, but line breaks inside `\{}`
are not.

### `<+` streaming string interpolation

Stream an interpolated string (or multi-line `$|` template string) directly into
a `Logger`/`StringBuilder`-style writer with `<+`:

```mbt check
///|
test "streaming interpolation with <+" {
  let x = 42
  let sb = StringBuilder()
  sb <+ "hello \{x}"
  inspect(sb, content="hello 42")

  let opt : StringBuilder? = Some(sb)
  if opt is Some(w) {
    w <+ "!"
  }
  inspect(sb, content="hello 42!")
}
```

For `writer <+ "hello \{x}"`, MoonBit expands the literal segments to
`writer.write_string("hello ")` and each interpolated expression to
`writer.write_string_interpolation(x)`. Because MoonBit allows local methods on
foreign types, a package can adapt a custom writer type (e.g. an HTML or JSON
builder) by defining `write_string` and `write_string_interpolation`.

For an optional writer, unwrap it first (`if writer is Some(w) { w <+ "..." }`)
and stream string or `$|` template literals directly with `<+`.

### Multi-line strings

```mbt check
///|
test "multi-line string literals" {
  let a : String =
    #|Hello "world"
    #|World
    #|
  let b : String =
    $|Line 1 ""
    $|Line 2 \{1+2}
    $|
  // `#|` — no escape. `$|` — only escape `\{..}`.
  assert_eq(a, "Hello \"world\"\nWorld\n")
  assert_eq(b, "Line 1 \"\"\nLine 2 3\n")
}
```


## Regex: `re"..."` literals and `=~` matching

`re"..."` is a compile-time-checked regex literal of type `Regex`. It is an
ordinary expression: bind it, pass it, use it as a default argument, define it
as a `const`. Combine with `+` (sequence) and `|` (alternation). Backslashes
are literal single backslashes: write `re"/\*"`.

`input =~ regex` searches a `StringView` and returns `Bool`. The right-hand
side must be a regex **constant** expression (literal, named `const`, or
`+`/`|` combination of those — no runtime values). Binders work like `is`:
usable after `&&`, in the `if` true-branch, and after `guard ... else`.

```mbt check
///|
const IDENT_START : Regex = re"[A-Za-z_]"

///|
const IDENT : Regex = IDENT_START + re"[A-Za-z0-9_]*"

///|
test "regex literals and =~" {
  // first-class Regex value: execute() returns the first match
  let r : Regex = re"(?<id>[0-9]+)"
  guard r.execute("abc42def") is Some(m) else { fail("no match") }
  assert_true(m.named_group("id") is Some("42"))

  // =~ searches a StringView, returns Bool; anchors constrain position
  assert_true("zabc!" =~ re"abc")        // search-based: matches anywhere
  assert_true(!("zabc!" =~ re"^abc"))

  // binders: `as` for the match, before~/after~ for the surroundings
  if " let_name = 42 " =~ (IDENT as ident, before=head, after=tail) {
    assert_true(ident is "let_name")
    assert_true(head is " ")
    assert_true(tail is " = 42 ")
  } else {
    fail("expected identifier")
  }
  if "abc" =~ (re"b", before~, after~) { // shorthand binds `before`/`after`
    assert_true(before is "a" && after is "c")
  }

  // a single-char regex binds a Char, not a StringView
  if ("abc" : StringView) =~ (re"." as ch, after=rest) {
    assert_eq(ch, 'a')
    assert_true(rest is "bc")
  }

  // POSIX character classes
  assert_true("a1" =~ re"[[:alpha:]][[:digit:]]")
  assert_true("HELLO" =~ re"(?i:hello)") // scoped case-insensitive
}

///|
fn classify(line : StringView) -> String {
  guard line =~ (re"^[[:space:]]*#", after=rest) else { return "code" }
  "comment:\{rest}"
}

///|
test "=~ in guard" {
  inspect(classify("  # hi"), content="comment: hi")
  inspect(classify("f()"), content="code")
}
```

Semantics and gotchas:

- **First-match semantics**: both `Regex::execute` and `=~` return the first
  match from the search position.
- **Character classes use POSIX syntax inside brackets**: `[[:digit:]]`,
  `[[:space:]]`, `[[:word:]]`, `[[:alpha:]]`, `[[:xdigit:]]`; negate as
  `[^[:digit:]]`.
- `^`/`$` are non-multiline (whole-input) anchors. `.` matches any char
  including newline. `\b`/`\B` word boundaries work in both `Regex` values and
  `=~`.
- Named groups `(?<id>...)` are engine metadata for `Regex::execute` /
  `MatchResult::named_group`; introduce MoonBit binders with `as` in `=~` /
  `lexmatch` / `lexscan` (`as` is disallowed under alternation or quantifiers).
- Match a literal `{` with `[{]`, Unicode escapes with `\uXXXX` / `\u{...}`, and
  a literal dash inside char classes with `\-`. No lookahead, lookbehind, or
  backreferences.
- Quantifiers: `*` `+` `?` `{n}` `{n,}` `{n,m}` plus non-greedy `?` variants;
  groups `(...)`, `(?:...)`; alternation `|`.

### `lexmatch`, `lexscan`, and `BytesRegex` (`reb"..."`)

For multi-branch regex dispatch or cursor-based lexing, use the compiled
statement/expression forms — zero `MatchResult` allocation:

- **`lexmatch input [with longest] { ... }`**: matches a `StringView` (with
  `re"..."`) or `BytesView` (with `reb"..."`) against ordered regex arms. Add
  `with longest` for longest-match (lexer) tie-breaking.
- **`lexscan target { ... }`**: advances a cursor in place across arms. Built-in
  cursors (all in prelude, from `moonbitlang/core/lexbuf`): `StringScanner(s)`,
  `BytesScanner(b)`, `Lexbuf`, `AsyncLexbuf`, `BytesLexbuf`, `AsyncBytesLexbuf`,
  or any type implementing `Scannable` / `BytesScannable`.
- **`BytesRegex` (`reb"..."`)**: byte-level compiled regex for ASCII/binary
  protocols without UTF-16 decoding.

```mbt check
///|
test "lexmatch, lexscan, and BytesRegex" {
  // Multi-branch matching with capture + trailing slice
  let kv : (StringView, StringView)? = lexmatch ("key=42" : StringView) {
    (re"^" + (re"[[:alpha:]]+" as k) + re"=", after=v) => Some((k, v))
    _ => None
  }
  assert_eq(kv, Some(("key", "42")))

  // Cursor-based scanning with prelude StringScanner
  let scanner = StringScanner("ab12")
  let tokens : Array[String] = []
  for ;; {
    lexscan scanner {
      re"^$" => break
      re"^[[:alpha:]]+" as w => tokens.push("word:\{w}")
      re"^[[:digit:]]+" as n => tokens.push("num:\{n}")
      _ => fail("unexpected token")
    }
  }
  assert_eq(tokens, ["word:ab", "num:12"])

  // Byte-level regex (`reb"..."`) over BytesView / BytesScanner
  let bs = BytesScanner(b"OK 200")
  let status = lexscan bs {
    reb"^OK " + (reb"[0-9]+" as code) => code
    _ => fail("bad status")
  }
  assert_eq(status, b"200")
}
```
