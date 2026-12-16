# MoonBit Proof-Carrying Code (`moon prove` / `.mbtp`)

Guide for writing, extending, and debugging verified MoonBit code backed by
Why3 (`moon prove`): abstraction functions (`model`), representation invariants,
named pre/post predicates, loop invariants and `proof_yield`, local
`proof_assert` steps, recursive data structures, and shrinking trusted bridges.
For basic loop `where { proof_invariant, proof_reasoning }` syntax, see also
`control-flow.md`.

## Goal

Write proof-carrying code, not proof-shaped comments:

- Runtime code in `.mbt` remains executable and readable.
- The abstract proof model is explicit.
- Contracts refer to named predicates/functions with consistent roles.
- Local `proof_assert` steps explain why the implementation satisfies the model.

## Package layout: `.mbtp` vs `.mbt`

Split verified packages into two layers by default:

- **`.mbtp`** (proof-side math — logic definitions, predicates, lemmas):
  - semantic abstraction functions (`model(x)`)
  - representation invariants (`tree_inv(x)`, `sparse_array_inv(x)`)
  - named contract predicates (`insert_pre(...)`, `insert_post(...)`)
  - reusable lemmas
  - avoid runtime implementation details in `.mbtp`
- **`.mbt`** (executable code):
  - runtime implementation
  - `where { proof_require: ..., proof_ensure: ... }` contracts over the named predicates
  - loop `where { proof_invariant: ..., proof_yield: ... }` clauses
  - local `proof_assert` steps after construction, array writes, branching, and loops

## Naming conventions

- Use `model(...)` as the default name for the main semantic abstraction:
  `model(set) : Fset[Int]`, `model(map) : Fmap[Int, Int]`, `model(tree) : Seq[Int]`.
- Use a specialized name only when it is materially clearer for an auxiliary view:
  `elements(node)` (subtree element set), `domain(bitmap)` (occupied index set),
  `height(tree)`, `rank(...)`.
- Default predicate names: `*_inv`, `*_pre`, `*_post`.

## Recommended workflow

1. Choose the simplest abstract model matching observable behavior (membership →
   finite set; key-value → finite map; tree/trie → `model(node)` /
   `elements(node)`; packed layout → separate domain/layout facts from semantics).
2. Define the smallest useful representation invariant (`*_inv`).
3. State contracts with named `*_pre` / `*_post` predicates.
4. Implement the runtime code.
5. Add loop invariants (`proof_invariant`, and `proof_yield` when the yielded
   value matters) for every proof-relevant loop as soon as its shape stabilizes.
6. Add local `proof_assert` steps where the solver needs help.
7. Introduce helper lemmas only after seeing actual failing verification conditions (VCs).
8. Shrink trusted bridges (`proof_axiomatized: true`) from constructors outward.

Do not start by writing a large pile of speculative lemmas.

## Abstract models and invariants

Keep `*_inv` focused on shape, bounds, layout, and well-formedness — put
semantic equalities in postconditions or lemmas rather than stuffing update
theorems into `*_inv`.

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
      avl(l) &&
      avl(r) &&
      all_lt(model(l), x) &&
      all_gt(x, model(r)) &&
      h == 1 + max2(height(l), height(r))
  }
}
```

Prefer named postconditions so contracts stay short and give the solver a
reusable target:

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

1. **Extensional equality for sets/maps** — often the cleanest way to close
   refinement proofs:

```mbt nocheck
predicate fmap_eq_hyp(m1 : Fmap[Int, Int], m2 : Fmap[Int, Int]) {
  (∀ k : Int, m1.mem(k) == m2.mem(k)) &&
  (∀ k : Int, m1.mem(k) → m1.find(k) == m2.find(k))
}

lemma fmap_eq_intro(m1 : Fmap[Int, Int], m2 : Fmap[Int, Int]) where {
  proof_require: fmap_eq_hyp(m1, m2),
  proof_ensure: m1.eq(m2),
} {
}
```

2. **Small transport lemmas for updates** — prefer several focused lemmas
   (add/remove `mem` at self and other keys; add/remove `find` at self and other
   keys; cardinality after adding/removing an absent/present element) over one
   monolithic theorem.

## Guiding the solver: `proof_assert`, loop invariants, and `proof_yield`

Use `proof_assert` in `.mbt` after record construction, array writes, case
splits, or loops that establish a stronger relation — prefer this over adding a
trusted wrapper function.

Attach loop invariants early to any loop that contributes to a postcondition
(index bounds, accumulator-to-model relation, prefix/suffix copy facts,
preservation of unchanged fields). Add `proof_yield` when the proof needs a fact
about the value produced by the whole loop expression:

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

For staged array updates (copy prefix → write new element → copy suffix), use
staged invariants matching each phase (`*_prefix_ok`, `*_middle_ok`,
`*_data_ok`), then connect the concrete update predicate to the semantic
`*_post` via a lemma rather than jumping straight from low-level mutation to the
final semantic theorem.

## Methods and recursive structures

- **Verify the natural API surface**: if the public API is method-oriented,
  attach contracts directly to `Type::method`:
  ```mbt nocheck
  pub fn HashSet::contains(self : HashSet, key : Int) -> Bool where {
    proof_require: set_inv(self),
    proof_ensure: result => result == model(self).mem(key),
  } {
    ...
  }
  ```
- **Recursive data structures**: define a semantic view (`model(node)` or
  `elements(node)`), define a shape invariant (`node_ok(node, level)`), recurse
  structurally, and declare `proof_decrease`:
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
  If the solver resists tail-recursive loops in contracted functions, try
  structurally recursive code first.

## Shared shim packages and lowering quirks

Keep reusable proof theories (finite-set/finite-map wrappers, bitmap
domain/rank/count helpers) in small shim packages rather than repeating raw
`#proof_import` in every client. Keep shared shims minimal — large shared lemma
sets can perturb unrelated proofs; keep single-package lemmas local.

Account for frontend lowering quirks in the shim package rather than duplicating
workarounds across clients: methods may work in contracts while static
constructors do not, so a free wrapper like `fmap_mk(...)` may be needed even if
`Fmap::mk(...)` parses.

## Trusted bridges (`proof_axiomatized: true`)

Treat trust as temporary. If a narrow bridge is temporarily unavoidable, keep
its preconditions concrete, target one named predicate, and keep the math in
`.mbtp`:

```mbt nocheck
fn singleton_bridge(res : SparseArray, idx : Int, value : Int) -> Unit where {
  proof_axiomatized: true,
  proof_require: valid_idx(idx),
  proof_require: res.data.length() == 1,
  proof_require: res.data[0] == value,
  proof_ensure: singleton_ok(res, idx, value),
} {
  ()
}
```

Remove trusted bridges in order: (1) constructors → (2) observers → (3) update
functions → (4) primitive machine-word bridges.

## Verification commands and debugging failures

Run after every proof edit (and re-run dependent packages after editing shared
proof shims):

```sh
moon check <pkg>
moon prove <pkg>   # --why3-config <PATH> overrides the generated Why3 config
moon test <pkg>    # whenever runtime code changed
```

When a proof fails, inspect `_build/verif/<pkg>/<pkg>.proof.json` first and
classify the cause before editing:

| Cause | Fix |
|---|---|
| Missing arithmetic / index fact | Add a local `proof_assert` |
| Missing semantic bridge | Add a focused helper lemma or intermediate predicate |
| Bad quantifier instantiation / solver perturbation | Trim or move a lemma out of a shared shim |
| Frontend / lowering limitation | Isolate in a tiny probe package (`moon check` fail vs `moon prove` crash vs VC timeout) and simplify the proof surface |

## Anti-patterns and handoff checklist

Avoid: repeating raw `#proof_import` across clients; large inline contract
formulas instead of named predicates; changing abstraction design and solver
guidance in one step; adding lemmas before reading the proof report; keeping
semantic theorems only in trusted `.mbt` functions; introducing generic
abstractions before a monomorphic slice proves cleanly.

Before handoff, confirm:
- Semantic `model(...)` (or justified auxiliary view) and `*_inv` exist.
- Contracts use named `*_pre` / `*_post` predicates; set/map models handle extensional equality explicitly.
- Proof logic lives in `.mbtp`; runtime `.mbt` has local `proof_assert` and loop `proof_invariant` (plus `proof_yield` where needed).
- Trusted surface (`proof_axiomatized`) is explicit and minimal.
- `moon check`, `moon prove`, and `moon test` (if runtime code changed) all ran cleanly.
