# Optimizing MoonBit hot paths (native backend)

Use `@bench.T`, the native profiler and generated code to distinguish allocation,
reference counting, indirect calls and algorithmic work. For array capacity and
scratch buffers see `collections.md`. For element layout see `valtype.md`.

A `mut` field prevents `#valtype`. For a small counter or cursor, try keeping the
changing scalar in a local and returning the updated value. A tuple returned
on every step can introduce a box of its own, so check the caller too.

## Golden rule: read the generated C, then the assembly

Verify what the compiler actually emits rather than guessing. Source-level
intuitions ("this is a branch", "this allocates", "this is branchless") are
frequently wrong after two lowering stages (moonc → C → clang/gcc). The
workflow:

1. Build a TU that contains the function. A library package only emits
   `.core` IR; readable C is generated when linking an executable or a
   **whitebox test** (white-box tests link the whole package in):
   ```sh
   moon test -p <pkg> --target native --release --build-only
   # → _build/native/release/test/<module>/<pkg>/<pkg>.whitebox_test.c
   ```
   A benchmark/main build emits C under
   `_build/native/release/build/<...>/<name>.c` — prefer this when you want
   the *same* inlining decisions the profiled binary used (whitebox and
   bench builds inline differently).
2. Find the function. Symbols are mangled
   `_M0MP<len><module><len><pkg><len><Type><len><method>`. Look for the
   definition with a body. It can be `static`, and generic functions can
   have several specializations. To go the other way —
   from a C symbol (in generated C, `nm`, or a profiler stack) back to the
   MoonBit name — use `moon tool demangle`:
   ```sh
   $ moon tool demangle _M0MP26tester4demo5Point4norm _M0FP26tester4demo8identityGiE
   @tester/demo.Point::norm
   @tester/demo.identity[Int]
   ```
   It also decodes trait-impl symbols (`_M0IP...` →
   `impl @.../builtin.Show for ... with to_string`). Feed it the symbol as it
   appears in the C source; strip the extra leading `_` that macOS `nm`
   prepends (`__M0...` → `_M0...`), otherwise the name passes through
   undemangled. Unrecognized input is echoed back unchanged.
3. Inspect the actual release executable with its original compiler and link
   flags. For example, set `exe` to the executable path and use the command
   for your platform.
   ```sh
   otool -tvV "$exe"  # macOS
   objdump -d "$exe"  # Linux
   ```
   If a helper has been inlined, inspect its caller. Follow the branches
   taken by the measured input. A slow path can allocate in the same function.

## Measure first; the bottleneck is usually not what you're staring at

Always back performance claims with a benchmark or profile run — propose the
measurement first, then conclude (in review comments and design discussions as
well as committed optimizations).

### Benchmarking with `@bench.T`

A test block whose argument is `@bench.T` (alias of `@bench.Bench`) is a benchmark: `moon bench` runs it and reports timing statistics; `moon test` skips it. The package must import `moonbitlang/core/bench`.

```mbt nocheck
fn fib(n : Int) -> Int {
  if n < 2 { return n }
  fib(n - 1) + fib(n - 2)
}

test (b : @bench.T) {
  b.bench(fn() { b.keep(fib(20)) })
}
```

Output:

```
time (mean ± σ)         range (min … max)
  21.67 µs ±   0.54 µs    21.28 µs …  23.14 µs  in 10 ×   4619 runs
```

`10 × 4619` — outer count × inner iteration count. The inner number is auto-tuned. Override the outer with `count`:

```mbt nocheck
test (b : @bench.T) {
  b.bench(fn() { b.keep(fib(20)) }, count=20)
}
```

**`b.keep(...)` is mandatory for pure functions** — without it, the optimizer
drops the call. `b.keep` is a method on `@bench.T`; there is no free-standing
`keep` function.

**Batch comparison** — multiple `b.bench` calls in one test block compare
implementations side-by-side:

```mbt nocheck
test (b : @bench.T) {
  b.bench(name="naive_fib", fn() { b.keep(fib(20)) })
  b.bench(name="fast_fib",  fn() { b.keep(fast_fib(20)) })
}
```

```
name      time (mean ± σ)         range (min … max)
naive_fib   21.01 µs ±   0.21 µs    20.76 µs …  21.32 µs  in 10 ×   4632 runs
fast_fib     0.02 µs ±   0.00 µs     0.02 µs …   0.02 µs  in 10 × 100000 runs
```

**Raw stats for further analysis** — `@bench.single_bench` returns a `Summary`
with min/max/mean/median/quartiles/stddev — JSON-serializable. Useful for
plotting or regression detection in CI.

```mbt nocheck
fn collect_bench() -> Unit {
  let mut saved = 0
  let summary : @bench.Summary = @bench.single_bench(name="fib", fn() {
    saved = fib(20)
  })
  println(saved)                                       // touch saved so it's not dropped
  println(@json.to_json(summary).stringify(escape_slash=true, indent=4))
}
```

Time units in the summary are microseconds. The `Summary` type's exact shape is not stability-guaranteed — treat it as observable JSON.

**Custom timing harnesses** — when `@bench.T` / `single_bench` cannot wrap the
code directly, for example an async benchmark that must avoid measuring event
loop startup, use the lower-level monotonic clock helpers from
`moonbitlang/core/bench` instead of adding a project-local timer stub:

```mbt nocheck
let start = @bench.monotonic_clock_start()
// run the operation being measured
let elapsed_us = @bench.monotonic_clock_end(start)
```

`monotonic_clock_end` returns elapsed microseconds as a `Double`.

### Profiling (native)

```sh
moon run ./bench/<name> --release --target native --profile
```

Read **"Top self time"** and especially **"Runtime leaf costs attributed to
MoonBit callers"** — the latter pins `moonbit_incref/decref_inlined` samples
onto the MoonBit function whose machine code contains them (incref/decref
inline into the caller, so a `callee <- moonbit_decref_inlined` line means
the cost lives in `callee`'s body, often from a *different* source function
that clang inlined into it).

Decode any raw mangled `_M0...` profile frame with `moon tool demangle` (see
step 2 of the "Golden rule" above).

### Before/after methodology

Build the baseline and candidate separately with the same flags and entry
point. Check outputs first, then alternate the binaries over several runs.
Include representative traffic and inputs that exercise the suspected slow
path. For a scanner, hold byte length fixed and compare many short spans with
one long run. Record how often the optimized path was taken.

For an allocation claim, define the measured interval. Separate initialization,
input conversion, output storage and scratch space. Count allocation requests
and requested bytes for both new inputs and warm cache hits. If instrumenting
native allocation, cover both inlined allocations in generated C and helpers
in the runtime. Time an uninstrumented build separately. Reusing memory may
remove every allocation while leaving most comparisons and data movement intact.

## Pitfall 1 — refcount traffic on the per-element hot path

ARC (incref/decref) was the single biggest cost in a terminal print path
(~21% of self time), an order above any arithmetic. Two recurring causes,
both fixable from source with no API change:

**(a) A heap value held live across a call between an indexed load and its
store.** Passing a call like `self.table.intern(x)` directly inside an indexed
assignment `self.cells[r][c] = make(..., self.table.intern(x), ...)` forces the
compiler to `incref` the row array (and conservatively the table) across
`intern`, then `decref` after — per element. Compute inputs into locals first so
the store has **no intervening call**:

```moonbit
let id = self.table.intern(x)
let v = make(..., id, ...)
self.cells[r][c] = v   // load → store, nothing between → no incref/decref
```
This removed all 6 per-cell refcount ops in one case (the row-array *and* the
table increfs both vanished once the liveness window closed).

**(b) Calling a method that only fast-returns for the common argument.**
`table.intern(None)` that immediately returns a sentinel still costs a call +
an incref/decref of the table receiver. Guard the common case out:
```moonbit
let id = if x is Some(_) { self.table.intern(x) } else { sentinel_id }
```

Always confirm in the C that the `moonbit_incref`/`moonbit_decref` lines are
gone for the common path.

## Pitfall 2 — comparisons in a classifier can hide a call

On a payload-free enum with `#derive(Eq)`, `!=` can leave a call to the
generic `Eq::not_equal` default implementation and `==` can leave a call
to the derived `Eq::equal` implementation.

If the intent is to check a variant, try **pattern matching** and inspect
the generated tag test.

- guard form: `guard x.kind() is SomeVariant else { return }`
- negation: `if !(x.kind() is SomeVariant) { ... }`
- when a following `match` already dispatches on the value, fold the comparison
  into the active arms:
  ```moonbit
  match a {
    Wide => if !(b is Wide) { ... }
    SpacerTail => if !(b is SpacerTail) { ... }
    _ => ()
  }
  ```

For integer classifiers, try `b is (0x41..=0x5A | 0x61..=0x7A)` or
`kind is (LETTER | MARK)` when these express the valid set clearly. Check
the endpoints and measure the real loop before claiming a speedup.

## Pitfall 3 — small accessors don't inline across packages

The native inliner is conservative across package boundaries. It **will**
inline a leaf that is a single expression (e.g. `has_grapheme = (self.0 >>
S) & M != 0` folds into a bit test at the call site), but **stops** when the
callee is multi-level or returns a constructed value:
- `self.flags().wide()` (two-level, builds an intermediate struct) → not
  inlined. Rewriting it to decode the field directly in one `match` removes
  the intermediate but a value-returning `match` (enum result) still may not
  inline — returning `Bool` from a single comparison inlines, returning an
  enum often does not.
- A builder like `with_bit(mask, value)` carrying a set/clear/noop branch is
  too big; a branchless single-expression setter (`self.0 | MASK`) folds in.
  When you only ever set or only ever clear on the hot path, add dedicated
  `set_x` / `clear_x` (each one expression) instead of the general `with_x`.

So: make hot leaves single, branchless expressions. Don't fight the inliner
on value-returning matches — instead avoid the call (see Pitfall 4).

### `#inline` / `#inline(never)` attributes

Before restructuring a callee, try the attribute:

```mbt nocheck
#inline           // hint: inline when possible
fn add_one(x : Int) -> Int { x + 1 }

#inline(never)    // hint: keep the call (cold paths, profiling anchors)
fn Grid::slow_path_rescan(self : Grid) -> Unit { ... }
```

Both are *hints* — they don't change source-level behavior, and the compiler
may still decide otherwise (which is why the source-shaping advice above
exists: a single-expression leaf gets inlined with or without the hint, and a
value-returning `match` may not even with it). `#inline(never)` is also useful
to keep a cold branch out of a hot function's body and to keep a symbol
visible in profiler stacks. Either way, verify the outcome in the generated C
(step 2 of the golden rule), not by assumption.

## Pitfall 4 — split functions re-derive and re-check what a sibling knows

When a per-element operation is spread across functions (e.g. `read old →
write → update flags`), each non-inlined function independently re-loads the
container, re-checks bounds, and recomputes values a sibling already had. In
one case the cell slot was bounds-checked and dereferenced **three times**
per element, and the flag-update re-read the word just written to recompute
bits that the writer already knew (`has_grapheme` always false on that path,
`has_styled = style_id != default`, `has_hyperlink = has_link`).

Fix by **fusing** the hot path into one private function that loads the
container once and threads the known values instead of re-reading. Keep the
original standalone functions for their other callers (don't change a `pub`
signature with many call sites; add a private fused variant). This removed a
full re-read + recompute per element (~7% end-to-end) on top of the
mechanical wins above.

## Pitfall 5 — a callback captures a mutable accumulator

In `let mut total = 0` followed by `scan(xs, x => { total += cost(x) })`,
check three costs independently. An outer `#inline` hint can still leave a
callback passed through several helpers.

| Question | Evidence in a native release build |
|---|---|
| Is the accumulator boxed? | Look for a `MutLocal` allocation at the caller and writes through that pointer. |
| Is a closure allocated? | Find the environment allocation and captured fields. Check whether construction is outside or inside the loop. |
| Is each invocation indirect? | Follow `->code(...)` in C to the call site in assembly, e.g. `blr` on ARM64 or `call *…` in x86-64 AT&T syntax. The C compiler may have resolved the target. |

For a directly invoked callback, try `#locals(f)` on the function accepting
`f`. Forwarding `f` to another helper can trigger error 4163 (parameter
escapes), even when both helpers have the annotation. Check the whole chain.

If the cost survives, let the loop return its count and optionally append
matches to a caller-supplied array. A trait bound lets the compiler specialize
each helper for the concrete type (see `traits-methods.md`). Compare both
modes with the original functions, since sharing code can change inlining.

```mbt check
///|
fn[T : Eq] scan_matches(
  xs : ArrayView[T],
  key : T,
  out : Array[Int32]?,
) -> Int32 {
  let mut count = 0
  for i, x in xs {
    if x == key {
      count += 1
      if out is Some(positions) {
        positions.push(i)
      }
    }
  }
  count
}

///|
test "count and emit agree" {
  let xs : ArrayView[Int32] = [7, 2, 7]
  let positions = []
  let count = scan_matches(xs, 7, None)
  assert_eq(count, 2)
  assert_eq(scan_matches(xs, 7, Some(positions)), count)
  assert_eq(positions, [0, 2])
}
```

## SIMD with `V128` (experimental)

`moonbitlang/core/v128` exposes the built-in 128-bit vector type `V128` with
~265 free functions mirroring the wasm SIMD128 opcode set 1:1: lane families
`i8x16` / `i16x8` / `i32x4` / `i64x2` / `f32x4` / `f64x2` with
`*_const` / `*_splat` / `*_extract_lane` / `*_replace_lane`, integer/float
arithmetic, compares, shifts, extends, and `v128_load*` ops over
`FixedArray[Byte] + offset`. Import `"moonbitlang/core/v128"` and call the free
functions directly — `@v128.i8x16_add(a, b)`, `@v128.i64x2_const(lo, hi)`.

Caveats:

- **Experimental**: every op is `#internal(experimental, "subject to breaking
  change without notice")` — expect alerts when calling it from application
  code, and expect the API to move.
- **Hidden from `.mbti`**: ops are `#doc(hidden)`, so `pkg.generated.mbti`
  shows only the `V128` trait impls. To see the current op list, read the
  source under `${MOON_HOME}/lib/core/v128/` (`simd_*.mbt`) — do not conclude
  "no API" from the interface file.
- Ops carry `#intrinsic("%v128...")` fast paths with portable MoonBit fallback
  bodies, so code compiles on all backends and is accelerated where the
  backend supports the intrinsic. Benchmark before/after as with any other
  hot-path change.

## What to leave to the compiler

- **Keep readable `if cond { x |= bit }`**: clang already lowers these to
  `csel`/`orr` at `-O2` (verified in arm64 asm), so branchless bit-twiddling
  only hurts readability.
- **Keep predictable guards around cold paths**: a bounds-check panic or guard
  around a rare full rescan is predicted not-taken and ≈free.
- **Keep safe bounds-checked indexing**: a repeated bounds check on the same
  index is one well-predicted compare; keep safe indexing over `unsafe` unless
  profiling proves otherwise.

## Checklist

- [ ] Profiled; identified the real hot function (and any `<- decref/incref`
      leaf cost attributed to it).
- [ ] Read the generated C for that function; refcount ops and polymorphic
      `Eq` calls accounted for.
- [ ] Checked whether hot variant tests lower to simple tag comparisons.
- [ ] No heap value held live across a call between an indexed load and store.
- [ ] Common-case fast paths guard out fast-returning calls.
- [ ] Hot cross-package leaves are single branchless expressions.
- [ ] Checked captured locals, closure construction and indirect calls separately.
- [ ] Repeated before/after timings and measured allocations separately where relevant.
- [ ] `moon fmt` + `moon info`; intended `.mbti` change only.
