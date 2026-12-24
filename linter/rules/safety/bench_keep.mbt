///|
priv struct KeepFinder {
  bench_var : String
  mut found : Bool
}

///|
impl @syntax.IterVisitor for KeepFinder with fn visit_Expr_DotApply(
  visitor,
  self~ : @syntax.Expr,
  method_name~ : @syntax.Label,
  args~ : @list.List[@syntax.Argument],
  return_self~ : Bool,
  loc~ : @basic.Location,
) -> Unit {
  if method_name.name == "keep" &&
    self is Ident(id={ name: Ident(name~), .. }, ..) &&
    name == visitor.bench_var {
    visitor.found = true
    return
  }
  @syntax.IterVisitor::visit_Expr_DotApply(
    @syntax.IterVisitor::base(visitor),
    self~,
    method_name~,
    args~,
    return_self~,
    loc~,
  )
}

///|
fn expr_calls_keep(bench_var : String, expr : @syntax.Expr) -> Bool {
  let finder : KeepFinder = { bench_var, found: false, }
  @syntax.IterVisitor::visit_Expr(finder, expr)
  finder.found
}

///|
priv struct BenchVisitor {
  ctx : @core.Context
}

///|
impl @syntax.IterVisitor for BenchVisitor with fn visit_Expr_DotApply(
  visitor,
  self~ : @syntax.Expr,
  method_name~ : @syntax.Label,
  args~ : @list.List[@syntax.Argument],
  return_self~ : Bool,
  loc~ : @basic.Location,
) -> Unit {
  if method_name.name == "bench" &&
    self is Ident(id={ name: Ident(name=b_name), .. }, ..) {
    for arg in args {
      if arg.value is Function(func~, ..) && !expr_calls_keep(b_name, func.body) {
        visitor.ctx.report(
          loc~,
          message="Benchmark closure does not call `\{b_name}.keep(...)`; the optimizer may drop pure work.",
        )
      }
    }
  }
  @syntax.IterVisitor::visit_Expr_DotApply(
    @syntax.IterVisitor::base(visitor),
    self~,
    method_name~,
    args~,
    return_self~,
    loc~,
  )
}

///|
let bench_missing_keep : @core.Rule = @core.Rule(
  id="bench-missing-keep",
  pack=PackName,
  summary="@bench.T::bench closure does not call b.keep(...)",
  check=ctx => {
    let visitor : BenchVisitor = { ctx, }
    for item in ctx.impls() {
      @syntax.IterVisitor::visit_Impl(visitor, item)
    }
  },
)
