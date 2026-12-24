///|
priv struct SpawnOrphanVisitor {
  ctx : @core.Context
}

///|
impl @syntax.IterVisitor for SpawnOrphanVisitor with fn visit_Expr_Apply(
  self,
  func~ : @syntax.Expr,
  args~ : @list.List[@syntax.Argument],
  loc~ : @basic.Location,
) -> Unit {
  if func is Ident(id={ name: Dot(pkg="process", id="spawn_orphan"), .. }, ..) {
    self.ctx.report(
      loc~,
      message="`@process.spawn_orphan` detaches from TaskGroup cancellation; prefer `@process.run` or `@process.spawn`.",
    )
  }
  @syntax.IterVisitor::visit_Expr_Apply(
    @syntax.IterVisitor::base(self),
    func~,
    args~,
    loc~,
  )
}

///|
let async_spawn_orphan : @core.Rule = @core.Rule(
  id="async-spawn-orphan",
  pack=PackName,
  summary="@process.spawn_orphan detaches child from TaskGroup cancellation",
  check=ctx => {
    let visitor : SpawnOrphanVisitor = { ctx, }
    for item in ctx.impls() {
      @syntax.IterVisitor::visit_Impl(visitor, item)
    }
  },
)
