///|
priv struct SnapshotVisitor {
  ctx : @core.Context
}

///|
fn has_filename_arg(args : @list.List[@syntax.Argument]) -> Bool {
  for arg in args {
    match arg.kind {
      Labelled({ name: "filename", .. })
      | LabelledPun({ name: "filename", .. }) => return true
      _ => ()
    }
  }
  false
}

///|
fn is_snapshot_call(expr : @syntax.Expr) -> Bool {
  match expr {
    DotApply(method_name={ name: "snapshot", .. }, args~, ..) =>
      has_filename_arg(args)
    _ => false
  }
}

///|
impl @syntax.IterVisitor for SnapshotVisitor with fn visit_Expr_Sequence(
  self,
  exprs~ : @list.List[@syntax.Expr],
  last_expr~ : @syntax.Expr,
  loc~ : @basic.Location,
) -> Unit {
  for expr in exprs {
    if is_snapshot_call(expr) {
      self.ctx.report(
        loc=expr.loc(),
        message="`@test.Test::snapshot` raises; statements after it in the same block are unreachable.",
      )
    }
  }
  @syntax.IterVisitor::visit_Expr_Sequence(
    @syntax.IterVisitor::base(self),
    exprs~,
    last_expr~,
    loc~,
  )
}

///|
let test_snapshot_not_last : @core.Rule = @core.Rule(
  id="test-snapshot-not-last",
  pack=PackName,
  summary="Statements after t.snapshot(filename=...) are unreachable",
  check=ctx => {
    let visitor : SnapshotVisitor = { ctx, }
    for item in ctx.impls() {
      @syntax.IterVisitor::visit_Impl(visitor, item)
    }
  },
)
