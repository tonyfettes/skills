# MoonBit Proof-Carrying Code (`moon prove` / `.mbtp`)

Why3-backed formal verification in MoonBit: package setup (`proof_enabled`),
`.mbtp` vs `.mbt` layering, `model` / `*_inv` / `*_pre` / `*_post` conventions,
`proof_require` / `proof_ensure` / `proof_invariant` / `proof_yield` /
`proof_decrease` / `proof_assert`, `#proof_*` attributes, trusted bridges, and
debugging `moon prove`.

## Package setup & layout

Enable verification in `moon.pkg` — `moon prove` skips packages without it:

```
proof_enabled = true
```

Split verified packages into two layers:

- **`.mbtp`** (proof-side logic — no runtime details):
  - semantic abstraction `model(x)` (use specialized names like `elements(node)`,
    `domain(bitmap)`, `height(tree)`, or `rank(...)` only for auxiliary views)
  - minimal representation invariant `*_inv` (shape, bounds, layout,
    well-formedness — put semantic equalities in postconditions or lemmas)
  - named contract predicates (`*_pre`, `*_post`) and reusable `lemma`s
- **`.mbt`** (executable code):
  - runtime implementation with `where { proof_require: ..., proof_ensure: ... }`
  - loop `where { proof_invariant: ..., proof_yield: ... }` clauses
  - local `proof_assert` steps after construction, array writes, case splits,
    and loops

**Workflow order**: pick the simplest abstract model (`Fset`, `Fmap`, `Seq`) →
define the smallest `*_inv` → write named `*_pre`/`*_post` contracts →
implement runtime code with loop invariants early → add local `proof_assert`
where the solver stalls → introduce helper lemmas only after inspecting actual
failing VCs → shrink `proof_axiomatized: true` bridges from constructors outward.

## Abstract models, invariants, and contracts

```mbt nocheck
// .mbtp
fn model(t : Tree) -> Fset[Int] {
  match t {
    Empty => @fset.fset_empty()
    Node(l, x, r, _) => model(l).union(model(r)).add(x)
  }
}

predicate avl(t : Tree) {
  match t {
    Empty => true
    Node(l, x, r, h) =>
      avl(l) && avl(r) &&
      all_lt(model(l), x) && all_gt(x, model(r)) &&
      h == 1 + max2(height(l), height(r))
  }
}
```

Use named postconditions so contracts stay short and give the solver a reusable
target, and guide the solver with local `proof_assert` in `.mbt`:

```mbt nocheck
// .mbtp
predicate singleton_post(res : SparseArray, idx : Int, value : Int) {
  sparse_ok(res) &&
  model(res).eq(@fmap.fmap_empty().add(idx, value))
}

// .mbt
pub fn singleton(idx : Int, value : Int) -> SparseArray where {
  proof_require: valid_idx(idx),
  proof_ensure: result => singleton_post(result, idx, value),
} {
  let data = FixedArray::make(1, value)
  proof_assert data.length() == 1
  proof_assert data[0] == value
  let result = { bitmap, data }
  proof_assert sparse_ok(result)
  proof_assert singleton_post(result, idx, value)
  result
}
```

### Recurring `.mbtp` lemma patterns

1. **Extensional equality for sets/maps** — cleanest way to close refinement proofs:

```mbt nocheck
predicate fmap_eq_hyp(m1 : Fmap[Int, Int], m2 : Fmap[Int, Int]) {
  (∀ k : Int, m1.mem(k) == m2.mem(k)) &&
  (∀ k : Int, m1.mem(k) → m1.find(k) == m2.find(k))
}

lemma fmap_eq_intro(m1 : Fmap[Int, Int], m2 : Fmap[Int, Int]) where {
  proof_require: fmap_eq_hyp(m1, m2),
  proof_ensure: m1.eq(m2),
} {}
```

2. **Small transport lemmas** — prefer focused lemmas (add/remove `mem`/`find`
   at self vs other keys; cardinality changes) over one monolithic theorem.

## Loop invariants, `proof_yield`, methods, and recursion

Attach `proof_invariant` early to proof-relevant loops (bounds, accumulator vs
model, copy prefixes/suffixes), and add `proof_yield` when the proof needs a
fact about the loop's yielded value:

```mbt nocheck
for i = 0, acc = 0; i < xs.length(); {
  continue i + 1, acc + xs[i]
} nobreak {
  acc
} where {
  proof_invariant: 0 <= i,
  proof_invariant: i <= xs.length(),
  proof_invariant: acc == prefix_sum(xs, i),
  proof_yield: res => res == prefix_sum(xs, xs.length()),
}
```

For staged array updates (copy prefix → write element → copy suffix), prove
staged concrete predicates (`*_prefix_ok`, `*_middle_ok`, `*_data_ok`), then
bridge the final concrete predicate to semantic `*_post` via a lemma.

- **Methods**: attach contracts directly to `pub fn Type::method(...) where { ... }`.
- **Recursive structures**: recurse structurally and declare `proof_decrease`:
  ```mbt nocheck
  fn contains_at(node : Node, key : Int, level : Int) -> Bool where {
    proof_decrease: node,
    proof_require: node_ok(node, level),
    proof_ensure: result => result == model(node).mem(key),
  } {
    match node {
      Flat(k) => key == k
      Branch(children) => ...
    }
  }
  ```
  If the solver resists tail-recursive loops in contracted functions, prefer
  structural recursion.

## Proof attributes & shared shim packages

- `#proof_pure` on a side-effect-free, non-recursive `.mbt` function/method
  exposes it to both runtime code and proof logic.
- `#proof_external("set.Fset", "fset")` maps an abstract MoonBit type to a Why3
  type (trusted boundary; no runtime/FFI representation).
- `#proof_import("set.Fset")` maps a `.mbtp` declaration to a Why3 symbol
  (`fn proof_set_mem(x : Int32, s : ProofSet[Int32]) -> Bool = "mem"`).

Centralize `#proof_external` / `#proof_import` theories and lowering workarounds
(e.g. a free wrapper `fmap_mk(...)` if static constructors do not lower in
contracts) in small shared shim packages rather than repeating them in clients.
Keep shared shims minimal — large shared lemma sets can perturb unrelated proofs.

## Trusted bridges (`proof_axiomatized: true`)

Treat trust as temporary: keep preconditions concrete, target one named
predicate, and keep the mathematical statement in `.mbtp`:

```mbt nocheck
fn singleton_bridge(res : SparseArray, idx : Int, value : Int) -> Unit where {
  proof_axiomatized: true,
  proof_require: valid_idx(idx),
  proof_require: res.data.length() == 1,
  proof_require: res.data[0] == value,
  proof_ensure: singleton_ok(res, idx, value),
} { () }
```

Remove trusted bridges in order: constructors → observers → update functions →
primitive machine-word bridges.

## Verification commands and debugging failures

Run after every proof edit (and re-run dependent packages after editing shims):

```sh
moon check <pkg>
moon prove <pkg>   # --why3-config <PATH> overrides the generated Why3 config
moon test <pkg>    # whenever runtime code changed
```

Inspect `_build/verif/<module>/<pkg-path>/<pkg>.proof.json` first and classify
the failure before editing:

| Cause | Fix |
|---|---|
| Missing arithmetic / index fact | Add a local `proof_assert` |
| Missing semantic bridge | Add a focused helper lemma or intermediate predicate |
| Quantifier instantiation / solver perturbation | Trim or move a lemma out of a shared shim |
| Frontend / lowering limitation | Isolate in a tiny probe package (`moon check` fail vs `moon prove` crash vs VC timeout) and simplify the proof surface |

Change abstraction design and solver guidance in separate steps, and prove a
monomorphic slice before generalizing.
