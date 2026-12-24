///|
priv struct LegacyOsErrorVisitor {
  ctx : @core.Context
}

///|
impl @syntax.IterVisitor for LegacyOsErrorVisitor with fn visit_Pattern_Constr(
  self,
  constr~ : @syntax.Constructor,
  args~ : @list.List[@syntax.ConstrPatArg]?,
  is_open~ : Bool,
  loc~ : @basic.Location,
) -> Unit {
  if constr.name.name == "OSError" && constr.extra_info is Package("os_error") {
    self.ctx.report(
      loc~,
      message="`@os_error.OSError` is the legacy `moonbitlang/async` type and silently misses `core/async` `@os_error.OsError`.",
    )
  }
  @syntax.IterVisitor::visit_Pattern_Constr(
    @syntax.IterVisitor::base(self),
    constr~,
    args~,
    is_open~,
    loc~,
  )
}

///|
impl @syntax.IterVisitor for LegacyOsErrorVisitor with fn visit_Expr_Constr(
  self,
  constr~ : @syntax.Constructor,
  loc~ : @basic.Location,
) -> Unit {
  if constr.name.name == "OSError" && constr.extra_info is Package("os_error") {
    self.ctx.report(
      loc~,
      message="`@os_error.OSError` is the legacy `moonbitlang/async` type; migrate to `@os_error.OsError`.",
    )
  }
  @syntax.IterVisitor::visit_Expr_Constr(
    @syntax.IterVisitor::base(self),
    constr~,
    loc~,
  )
}

///|
let async_legacy_os_error : @core.Rule = @core.Rule(
  id="async-legacy-os-error",
  pack=PackName,
  summary="@os_error.OSError is legacy moonbitlang/async and silently misses core OsError",
  check=ctx => {
    let visitor : LegacyOsErrorVisitor = { ctx, }
    for item in ctx.impls() {
      @syntax.IterVisitor::visit_Impl(visitor, item)
    }
  },
)
