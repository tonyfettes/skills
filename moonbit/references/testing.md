# MoonBit Testing Guide

Correctness testing: snapshot tests with the `inspect` family, black-box
defaults, docstring tests, full-output snapshots (`@test.Test::snapshot`), error
handling in tests, and the code-coverage workflow. Related files: `moon test`
command flags are in `toolchain.md`; performance measurement (`@bench.T`,
profiling) is in `optimization.md`.

## Snapshot tests with the `inspect` family

Snapshot tests are preferred — write the assertion, then run `moon test --update`
(or `-u`) to populate/refresh `content=` and `__snapshot__/` files, and review
the diff before committing.

| Helper | Use when |
|---|---|
| `inspect(value, content=...)` | Value implements `Show` (primitives, `String`, or manual `impl Show`) |
| `debug_inspect(value, content=...)` | Data types deriving `Debug` (default for your own structs/enums and containers: `Option`, `Result`, `Array`, tuples, `Map`) |
| `json_inspect(value, content=...)` | Complex nested structures (`ToJson` gives readable diffs; prelude function) |
| `@test.Test::snapshot(filename=...)` | Full multi-line or pipeline output saved to `__snapshot__/<filename>` |

- **Inspect whole values**: prefer snapshotting the entire return value when compact (derive `Debug` and/or `ToJson`, or implement `Show`, accordingly).
- **Black-box by default**: call public APIs qualified with `@pkg.fn` (warning `test_unqualified_package`, 0025). Reserve `*_wbtest.mbt` for private invariants.
- **Grouping**: combine related checks in one `test "..." { ... }` block for speed and clarity.
- **Panics**: name tests with prefix `test "panic ..." { ... }` and wrap any non-`Unit` return value with `ignore(...)`.
- **Comparing two computed values**: use `@debug.assert_eq`; reserve `inspect`/`debug_inspect` `content=` for literal snapshots.

## Skipping a test: `#skip`

`#skip` (or `#skip("reason")`) on a `test` block skips it at run time. The
block is **still type-checked**, so it can't rot silently — prefer this over
commenting a test out:

```mbt check
///|
#skip("blocked by external service")
test "not run, but still type-checked" {
  fail("never executes")
}
```

Skipped tests simply don't appear in the pass/fail totals.

## Docstring tests

Public APIs are encouraged to have docstring tests:

````mbt check
///|
/// Sum the elements of an `Array`.
///
/// # Example
/// ```mbt check
/// test {
///   inspect(@stats.sum_array([1, 2, 3, 4, 5, 6]), content="21")
/// }
/// ```
pub fn sum_array(xs : Array[Int]) -> Int {
  xs.fold(init=0, (a, b) => a + b)
}
````

MoonBit code in docstrings is type-checked and tested automatically (via `moon test --update`). In docstrings, `mbt check` blocks should only contain `test` or `async test`.

**Doc tests are always blackbox.** They compile as black-box tests of the
package, so attach docstring examples to public APIs and qualify calls with the
package alias (`@stats.` above). Test private items in `*_wbtest.mbt`.

## `.mbt.md` literate files

`*.mbt.md` files are black-box test files inside a package, and also work as
**standalone single-file projects**:

```bash
moon check README.mbt.md    # standalone: no moon.mod/moon.pkg needed
moon test  README.mbt.md
```

(Inside a project, keep using package-level `moon check` / `moon test`.)

The code-fence language id controls handling — there are four:

| Fence id | Semantics |
|---|---|
| `mbt` | compiled, but creates no test entry |
| `mbt check` | document-test code; put `test { .. }` / `async test` inside for assertions |
| `mbt nocheck` | displayed MoonBit, not compiled or tested |
| `moonbit` | ordinary display block, not compiled or tested |

Gotchas:

- All `mbt check` blocks in one file share a scope — a `fn` in one block is
  visible to a `test` in a later block.
- Plain `mbt` blocks were **not actually type-checked** by this toolchain
  version despite the documented semantics (a type error inside passed
  `moon check`/`moon test` silently). Put anything you want verified in
  `mbt check`.

Standalone files can declare YAML front matter for imports and target:

```markdown
---
moonbit:
  import:
    - moonbitlang/core/ref              # string form
    - path: moonbitlang/core/ref        # map form with explicit alias
      alias: ref
  backend:
    js                                  # target backend for this file
---
```

Use `moonbit.import` to name importable packages explicitly (third-party entries
take the form `username/module@version/package`). Prefer explicit `import` over
bare `moonbit.deps` (which triggers legacy whole-module import warnings).

## Full-output snapshots with `@test.Test::snapshot`

To capture the **entire output** of a process (codegen, formatter, renderer,
parser pretty-printer), use `@test.Test`:

```mbt nocheck
test "record anything" (t : @test.Test) {
  t.write("Hello, world!")
  t.writeln(" And hello, MoonBit!")
  t.snapshot(filename="record_anything.txt")
}
```

Import `moonbitlang/core/test` (`for "test"`) to avoid `core_package_not_imported`
(0071). `moon test --update` writes and refreshes `__snapshot__/<filename>` in
the package; subsequent runs diff actual output against the committed file.

### Constraints

- **`t.snapshot` raises** — put it at the **end** of the test block. Anything after it is unreachable.
- One snapshot per filename per test block. Use distinct filenames if you want to record multiple artifacts in one test.
- Snapshots are checked into version control alongside the test.

## Property tests with `@quickcheck`

Import it for the test targets that use it:

```
import {
  "moonbitlang/core/quickcheck",
} for "test"
```

(`for "wbtest"` for white-box tests.) `@quickcheck.check(prop, count=...)`
generates inputs, and on failure shrinks the input and reports
`QuickCheck falsified after N test(s)` with the shrunk `counterexample:`.
The input type needs `Arbitrary + Shrink + Debug`; tuples of such types work.
Other options: `seed?`, `max_size?`, `max_shrinks?`, `filter?`, `observe?`
(with `classify` / `label` / `collect`). `@quickcheck.report(...)` returns the
result as a value instead of raising, so it can be snapshotted — the way to
test a generator or shrinker.

### Custom generators: wrap in a test-local newtype

`#derive(@quickcheck.Arbitrary, @quickcheck.Shrink)` works, but must sit on the
type definition — deriving on a production type makes its package depend on
`quickcheck` outside tests, and gives you the default distribution. For
domain types (ASTs, anything with invariants), wrap them in a test-local
newtype and implement both traits there:

```mbt nocheck
///|
#derive(Debug)
priv struct Small(Tree)

///|
impl @quickcheck.Arbitrary for Small with fn arbitrary(size, state) {
  // `state : @quickcheck.RandomState`; draw with `state.next_uint()`.
  Small(gen_tree(if size < 4 { size } else { 4 }, state))
}

///|
impl @quickcheck.Shrink for Small with fn shrink(self) {
  shrink_tree(self.0).map(t => Small(t)).iter()
}
```

Lambda parameters cannot be patterns, so unwrap with `let` on the first line:
`(pair : (Small, Small)) => { let (Small(a), Small(b)) = pair; ... }`.

Always provide a `fn shrink(self)` body on `@quickcheck.Shrink` so failures
shrink to a minimal counterexample (an empty `impl` skips shrinking and reports
raw random inputs).

### Shrinking recursive types

The **derived** `Shrink` only shrinks one field **in place** (same
constructor, smaller field). It never replaces a node by one of its
sub-terms, so a tree's depth never decreases and a deep random
counterexample stays deep. For recursive types, hand-write a shrinker that
offers both:

```mbt nocheck
///|
fn shrink_tree(tree : Tree) -> Array[Tree] {
  match tree {
    Leaf(n) => if n > 0 { [Leaf(0)] } else { [] }
    Node(l, r) => {
      let smaller = [l, r] // replace the node by a sub-tree
      for s in shrink_tree(l) {
        smaller.push(Node(s, r)) // or shrink one child in place
      }
      for s in shrink_tree(r) {
        smaller.push(Node(l, s))
      }
      smaller
    }
  }
}
```

Keep the in-place candidates even though they look redundant: a failure that
depends on context (e.g. a variable and the binder above it) is lost if
shrinking can only jump to sub-terms. When the input is a pair built to be
related (e.g. a term and a transformed copy), shrink both sides **in
lockstep** so the relation survives.

### Check the property can fail

Random inputs rarely hit the interesting near-misses (two terms that differ
only in one detail). After writing a property, plant a bug in the code under
test and confirm some property fails; if none does, add a generator that
produces near-misses on purpose. Restore the code afterwards.

## Error handling in tests

- **Expected success**: call the raising function directly — if it unexpectedly raises, the test fails with the actual error.
- **Expected failure**: use `@test.expect_error(() => f())` (async: `@test.expect_error_async`) from `moonbitlang/core/test` — it fails the test if `f` does not raise and returns the concrete error `E` for direct assertions (`assert_true(@test.expect_error(() => f()) is EmptyTitle)` or `debug_inspect(..., content=...)`). Use `@test.assert_raise` / `@test.assert_raise_async` when only asserting that a call raises.

Handle unexpected errors in tests by propagating or calling `fail(...)` (which
reports a structured test failure rather than crashing the test runner):

1. **Re-raise / let it propagate.** A `test` block can raise, so catch only the
   variant you actually handle and re-raise the rest (`e => raise e`). If an
   over-broad error type forces spurious `catch` arms, narrow the error type to
   its domain.
2. **`fail("...")`** when stopping a test with a message (e.g. a pattern guard
   did not match).

```mbt nocheck
// Narrow the error type when possible, or re-raise unexpected variants:
let r = atlas.reserve(w, h) catch {
  AtlasFull => { full = true; break }
  e => raise e
}
```

## Code coverage

Full coverage workflow: instrument tests, generate reports in multiple formats,
upload to CI services. Coverage is **branch-based** — each coverage point is the
start of a branch, counted per execution.

For quick gap-hunting during development, `moon coverage analyze` (below) is
usually all you need; the manual `moon test --enable-coverage` + `moon coverage
report` pipeline is for CI and report files.

### Quick analysis (one command)

`moon coverage analyze` runs tests with instrumentation AND reports in one step.
Flags after `--` go to the report tool:

```sh
moon coverage analyze -- -f summary                     # per-file covered/total
moon coverage analyze -- -f caret -F path/to/file.mbt   # caret marks under uncovered lines
moon coverage analyze -p mymod/mypkg -- -f summary      # limit to one package
```

Workflow: run it, then add black-box tests through the **public API** to drive
uncovered branches.

### Manual pipeline (test, then report)

```sh
moon test --enable-coverage      # recompiles with instrumentation if needed
moon coverage report -f summary  # consume the collected data
```

`moon test --enable-coverage` drops `moonbit_coverage_*.txt` files under the
build directory (e.g. `_build/wasm/debug/test/`); `moon coverage report`
picks them up from there.

#### Report formats (`-f`)

| Format | Output | Use when |
|---|---|---|
| `summary` | stdout, `file: covered/total` per file | quick per-file % check |
| `caret` | stdout, carets under uncovered code | pinpointing exact uncovered branches |
| `bisect` (default) | `bisect.coverage` file | OCaml Bisect tooling |
| `coveralls` | `coveralls.json` | Coveralls / CodeCov upload (line-based JSON) |
| `cobertura` | Cobertura XML | Jenkins/GitLab-style CI dashboards |
| `html` | `_coverage/` directory | human browsing |

Other useful report flags (see `moon coverage report --help` for all):
`-o <file>` output path, `-p <pkg>` / `-F <file>` limit scope,
`--ignore-missing-files`, `--absolute-file-paths`.

#### HTML report

`moon coverage report -f html` writes `_coverage/`; open `index.html` for the
file list with percentages. In per-file pages, each coverage point is a
highlighted character: green = covered, red = not covered; yellow lines are
partially covered. Unhighlighted lines are not branch starts — they share the
coverage of the closest covered line above.

### CI integration (Coveralls / CodeCov)

`--send-to coveralls|codecov` uploads directly. GitHub Actions example:

```sh
moon test --enable-coverage
moon coverage report \
    -f coveralls \
    -o codecov_report.json \
    --service-name github \
    --service-job-id "$GITHUB_RUN_NUMBER" \
    --service-pull-request "${{ github.event.number }}" \
    --send-to coveralls
# env: COVERALLS_REPO_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

Related flags: `--coveralls-token`, `--service-number`,
`--coveralls-parallel` (parallel builds), `--coveralls-include-git-info`.

### Cleaning up

```sh
moon coverage clean   # remove coverage artifacts (stale data skews reports)
```

Run it when switching branches or after large refactors, so old
`moonbit_coverage_*` files don't pollute the next report.

### Skipping coverage

- Attribute `#coverage.skip` on a function excludes all its coverage points.
- Deprecated functions are automatically excluded — no need to chase 100% on
  code kept only for compatibility.
