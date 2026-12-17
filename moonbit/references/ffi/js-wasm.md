# MoonBit JS / Wasm / Wasm-GC FFI Reference

FFI for `js`, `wasm` (linear memory), and `wasm-gc` (`extern "js"`, `#module`,
host imports, `extern "wasm"`, `#external` types, closures, and exports). For
native C FFI, see `c.md`.

## Which backend FFI

| Target | Mechanism | Notes |
|---|---|---|
| `js` | `extern "js"` inline lambda, or `= "Module" "name"` import, or `#module` | Full JS interop; closures work natively |
| `wasm` | `= "module" "name"` host import, or `extern "wasm"` inline | Linear memory; refcounted; only numeric/ref types cross the boundary |
| `wasm-gc` | Same as `wasm` | Host GC reused; `String` can be a JS string via JS String Builtins |

Gate backend-specific files in `moon.pkg` so other targets still build, and
build/test with an explicit target (`moon build --target js`, `moon test --target wasm-gc`):

```
options(
  targets: {
    "ffi_js.mbt": ["js"],
    "ffi_wasm.mbt": ["wasm", "wasm-gc"],
  },
)
```

## JS backend

### Inline JS (`extern "js"`)

The body is a JS lambda after `=`, written with `#|` multiline strings. Parameter
count must match the MoonBit signature. Use `-> Unit` when the JS side returns nothing.

```mbt check
///|
extern "js" fn js_cos(d : Double) -> Double =
  #|(d) => Math.cos(d)

///|
extern "js" fn object_set(obj : JsObject, key : String, value : String) -> Unit =
  #|(obj, key, value) => { obj[key] = value }
```

Multi-statement bodies work — the lambda is pasted into the output verbatim:

```mbt check
///|
extern "js" fn try_parse(s : String) -> JsObject =
  #|(s) => {
  #|  try { return JSON.parse(s) } catch (e) { return null }
  #|}
```

Global-path import form: `fn name(..) = "Module" "func"` (no `extern` keyword,
no body) binds to `Module.func` in the JS global scope, e.g.
`fn cos(d : Double) -> Double = "Math" "cos"`.

### `#module` — import from a JS module

`#module("specifier")` generates a real module dependency: `import { name } from
"specifier"` in `esm` format, `const { name } = require("specifier")` in `cjs`.
The string after `=` is the imported binding name.

```mbt check
///|
#module("node:fs")
extern "js" fn read_file_sync(path : String, encoding : String) -> String = "readFileSync"
```

## Wasm / Wasm-GC backends

### Host imports

`fn name(..) = "module" "name"` declares a Wasm import. The host supplies it in
the import object at instantiation time (`{ math: { cos: Math.cos } }`):

```mbt check
///|
fn host_cos(d : Double) -> Double = "math" "cos"
```

### Inline Wasm (`extern "wasm"`)

The body is an anonymous Wasm `(func ...)` in text format (omit any function
name):

```mbt check
///|
extern "wasm" fn wasm_identity(d : Double) -> Double =
  #|(func (param f64) (result f64) (local.get 0))
```

### Host runtime requirements

- `main` is exported as `_start`; `init` compiles to the Wasm `start` function.
- `println` and stdlib I/O require the host to provide `spectest.print_char`
  (one UTF-16 code unit per call); for portable modules, return values to the
  host or declare explicit host imports instead.
- Closures passed to the host require `moonbit:ffi`/`make_closure` (see Callbacks).

## Foreign types

Annotating `type T` with `#external` on its own line directly above declares an
opaque host value — `externref` on wasm/wasm-gc, `any` on js (and `void*` on C)
with no GC/refcount tracking:

```mbt check
///|
#external
type JsObject

///|
extern "js" fn object_new() -> JsObject =
  #|() => ({})
```

## Type ABI mapping

Only the types below have a stable ABI. Anything else (structs, enums with
payload, `Option`, etc.) has an unstable representation — never pass them
across FFI; convert at the boundary.

| MoonBit type | js | wasm | wasm-gc |
|---|---|---|---|
| `Bool` | `boolean` | `i32` | `i32` |
| `Int` / `UInt` | `number` | `i32` | `i32` |
| `Int64` / `UInt64` | unstable | `i64` | `i64` |
| `Float` | `number` | `f32` | `f32` |
| `Double` | `number` | `f64` | `f64` |
| constant `enum` | `number` | `i32` | `i32` |
| `#external` on `type T` | `any` | `externref` | `externref` |
| `FuncRef[T]` | `Function` | `funcref` | `funcref` |
| `String` | `string` | unstable | `externref` iff JS String Builtin on |
| `Bytes` / `FixedArray[Byte]` | `Uint8Array` | unstable | unstable |
| `FixedArray[T]` | `T[]` | unstable | unstable |
| `Array[T]` | use `FixedArray[T]` | unstable | unstable |

On js, strings and `FixedArray`s cross the boundary directly — bind
string-taking JS APIs with MoonBit `String` freely. On wasm/wasm-gc, keep strings as host values
behind `#external` types with host accessor imports, or enable
`use-js-builtin-string` (wasm-gc + JS host only), or use linear memory (wasm).

## Callbacks

`FuncRef[T]` holds a **closed** function (captures nothing) — a plain JS
`Function` / Wasm `funcref`. Ordinary function values may capture state.

**js**: closures pass directly — nothing special needed.

```mbt check
///|
extern "js" fn set_timeout(f : () -> Unit, ms : Int) -> Unit =
  #|(f, ms) => setTimeout(f, ms)
```

**wasm / wasm-gc**: a closure parameter compiles to an import of
`moonbit:ffi` / `make_closure`. The host must do the partial application:

```mbt check
///|
fn host_on_event(f : (Int) -> Unit) -> Unit = "env" "on_event"
```

```javascript
const imports = {
  "moonbit:ffi": {
    make_closure: (funcref, closure) => funcref.bind(null, closure),
  },
  env: { on_event: (f) => { /* f is a callable host function */ } },
};
```

## Constant enums for host constants

Constant enums (no payloads) compile to a plain integer on every backend. Set
values with `= <int>`; an unspecified value is previous + 1 (first defaults to
0). Ideal for binding host flag/constant sets:

```mbt check
///|
pub enum SdlFlags {
  Timer = 0x1
  Audio = 0x10
  Video = 0x20
  Joystick // = 0x21
}
```

Passing `Video` to an extern emits the literal `32` — no wrapper object.

## Exporting to the host

Declare `pkgtype(kind: "foreign_library")` in `moon.pkg` and annotate exported
public, non-generic, non-method functions with `#export_name("...")` (full
rules and per-backend `options(link: { "js"|"wasm"|"wasm-gc": ... })` keys live
in `project-config.md`). When using `link` `"exports"` lists for per-backend
differences, `"name:alias"` renames an export; output is a standalone `.js`
file (`js`) or `.wasm` module (`wasm`/`wasm-gc`).

## Lifetime

- **js / wasm-gc**: host GC is reused — no manual reference counting.
- **wasm** (linear): reference counted like the C backend (`$moonbit.incref` /
  `$moonbit.decref`, plus `#borrow` / `#owned`; see `c-ownership.md`).

## Additional notes

- **Monomorphic externs only**: write one extern per concrete type (polymorphic externs are unsupported).
- **Dead-code elimination**: externs and `pub` functions unreachable from exports (or `main`) are dropped — export every host entry point.
- **Closed `FuncRef[T]`**: passing a capturing lambda where `FuncRef` is expected fails with error E4151; use a plain function type to allow captures.
