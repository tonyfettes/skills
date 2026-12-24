///|
priv struct CatchCancelVisitor {
  ctx : @core.Context
  mut catch_depth : Int32
}

///|
impl @syntax.IterVisitor for CatchCancelVisitor with fn visit_Expr_Try(
  self,
  body~ : @syntax.Expr,
  catch_~ : @list.List[@syntax.Case],
  try_else~ : @list.List[@syntax.Case]?,
  has_try~ : Bool,
  try_loc~ : @basic.Location,
  catch_loc~ : @basic.Location,
  else_loc~ : @basic.Location,
  loc~ : @basic.Location,
) -> Unit {
  @syntax.IterVisitor::visit_Expr(self, body)
  self.catch_depth += 1
  for c in catch_ {
    @syntax.IterVisitor::visit_Case(self, c)
  }
  self.catch_depth -= 1
  if try_else is Some(cases) {
    for c in cases {
      @syntax.IterVisitor::visit_Case(self, c)
    }
  }
  ignore((has_try, try_loc, catch_loc, else_loc, loc))
}

///|
impl @syntax.IterVisitor for CatchCancelVisitor with fn visit_Expr_Apply(
  self,
  func~ : @syntax.Expr,
  args~ : @list.List[@syntax.Argument],
  loc~ : @basic.Location,
) -> Unit {
  if self.catch_depth > 0 &&
    func
    is Ident(id={ name: Dot(pkg="async", id="is_being_cancelled"), .. }, ..) {
    self.ctx.report(
      loc~,
      message="In `moonbitlang/core/async`, cancellation never enters `catch`; remove legacy `@async.is_being_cancelled()` inside `catch`.",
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
let async_catch_is_being_cancelled : @core.Rule = @core.Rule(
  id="async-catch-is-being-cancelled",
  pack=PackName,
  summary="@async.is_being_cancelled() inside `catch` is dead legacy code in core/async",
  check=ctx => {
    let visitor : CatchCancelVisitor = { ctx, catch_depth: 0, }
    for item in ctx.impls() {
      @syntax.IterVisitor::visit_Impl(visitor, item)
    }
  },
)
