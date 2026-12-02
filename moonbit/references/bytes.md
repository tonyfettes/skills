# MoonBit Bytes & Binary Data

`Bytes` (immutable), `b"..."` literals, choosing a byte container
(`Buffer()`, `MutArrayView[Byte]`), and `BytesView`. `ArrayView`/`MutArrayView`
mechanics are in `collections.md`; byte and bitstring patterns are in
`pattern-matching.md`; wire-format FFI buffers are in `ffi/c.md` /
`ffi/js-wasm.md`.

## Bytes (immutable)

Native-runtime/FFI invariant: `Bytes` allocations include a trailing zero byte
sentinel that is not counted by `length()` and is not part of pattern matching
or iteration. This makes a UTF-8 `Bytes` value usable as a C `const char *`
without manually appending `\0`; interior zero bytes still terminate C string
APIs, so pass length-aware buffers for binary data. See `ffi/c.md` before
editing C FFI bindings or stubs.

```mbt check
///|
test "bytes literals and indexing" {
  let b0 : Bytes = b"abcd"
  let b1 : Bytes = b"abcd"                  // always use the b" prefix
  let b2 : Bytes = [0xff, 0x00, 0x01]       // array literal overloading
  guard b0 is [b'a', ..] && b0[1] is b'b' else {
    fail("unexpected bytes content")
  }
}
```

### Choosing a byte container

| Type | Ownership / mutability | Resizable | Typical use |
|---|---|---|---|
| `Bytes` | owned, immutable | no | final payloads, API boundaries |
| `BytesView` | borrowed, immutable | no | slicing/parsing without copying |
| `Array[Byte]` | owned, mutable | yes | general mutable byte storage |
| `FixedArray[Byte]` | owned, mutable | no | fixed-size working buffers |
| `ArrayView[Byte]` / `MutArrayView[Byte]` | borrowed view | no | passing / mutating slices in place |
| `@buffer.Buffer` | owned, mutable builder | yes | incremental construction, then `contents()` |

`MutArrayView[Byte]` comes from `data.mut_view(...)` and writes through to the
underlying array; `Buffer()` (the prelude constructor) accumulates writes and yields `Bytes`. `Buffer()` alone needs no
import; a `moonbitlang/core/buffer` import that only the prelude name uses
warns `unused_package` (0029) — import it only to write `@buffer.Buffer`. Text
goes in with an explicit encoding (`write_string_utf8`, `write_char_utf8`,
`write_string_utf16le`): `Buffer` has no `write_string` / `write_char` or `Logger` impl — use
`StringBuilder` for `Logger` APIs:

```mbt check
///|
test "mutable byte storage" {
  let data : Array[Byte] = [b'a', b'b', b'c', b'd']
  let mv : MutArrayView[Byte] = data.mut_view(start=1, end=3)
  mv[0] = b'X'                          // writes through to `data`
  assert_true(data[1] is b'X')

  let buf = Buffer()
  buf.write_byte(b'h')
  buf.write_bytesview(b"i!")
  let out : Bytes = buf.contents()
  assert_true(out is b"hi!")
}
```


## Bitstring patterns (binary parsing)

Packed bit-field extraction (`u<W>be` / `i<W>be` for widths 1..64, byte-aligned
`u<8n>le` / `i<8n>le`, and `.. b"..."` / `.. rest` slicing) works directly on
`Bytes`, `BytesView`, and byte arrays — see `pattern-matching.md` ("Bitstring
patterns").
