///|
priv struct JsonNullVisitor {
  ctx : @core.Context
  mut refutable_pat_depth : Int32
}

///|
impl @syntax.IterVisitor for JsonNullVisitor with fn visit_Expr_Is(
  self,
  expr~ : @syntax.Expr,
  pat~ : @syntax.Pattern,
  loc~ : @basic.Location,
) -> Unit {
  @syntax.IterVisitor::visit_Expr(self, expr)
  self.refutable_pat_depth += 1
  @syntax.IterVisitor::visit_Pattern(self, pat)
  self.refutable_pat_depth -= 1
  ignore(loc)
}

///|
impl @syntax.IterVisitor for JsonNullVisitor with fn visit_Case(
  self,
  case_ : @syntax.Case,
) -> Unit {
  self.refutable_pat_depth += 1
  @syntax.IterVisitor::visit_Pattern(self, case_.pattern)
  self.refutable_pat_depth -= 1
  if case_.guard_ is Some(g) {
    @syntax.IterVisitor::visit_Expr(self, g)
  }
  @syntax.IterVisitor::visit_Expr(self, case_.body)
}

///|
impl @syntax.IterVisitor for JsonNullVisitor with fn visit_Pattern_Var(
  self,
  binder : @syntax.Binder,
) -> Unit {
  if self.refutable_pat_depth > 0 && binder.name == "null" {
    self.ctx.report(
      loc=binder.loc,
      message="Lowercase `null` in a pattern is a variable binding that matches ANY value, not JSON null. Use `Null` instead.",
    )
  }
}

///|
let json_lowercase_null_pattern : @core.Rule = @core.Rule(
  id="json-lowercase-null-pattern",
  pack=PackName,
  summary="Lowercase `null` in a pattern is a variable binding, not Json::Null",
  check=ctx => {
    let visitor : JsonNullVisitor = { ctx, refutable_pat_depth: 0, }
    for item in ctx.impls() {
      @syntax.IterVisitor::visit_Impl(visitor, item)
    }
  },
)
