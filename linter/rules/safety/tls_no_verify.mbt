///|
priv struct TlsVisitor {
  ctx : @core.Context
}

///|
fn is_no_verification_expr(expr : @syntax.Expr) -> Bool {
  match expr {
    Constr(
      constr={
        name: { name: "NoVerification", .. },
        extra_info: NoExtraInfo
        | Package("tls"),
        ..
      },
      ..
    ) => true
    Constr(
      constr={
        name: { name: "NoVerification", .. },
        extra_info: TypeName(
          { name: Dot(pkg="tls", id="Trust") | Ident(name="Trust"), .. },
        ),
        ..
      },
      ..
    ) => true
    _ => false
  }
}

///|
impl @syntax.IterVisitor for TlsVisitor with fn visit_Expr_Apply(
  self,
  func~ : @syntax.Expr,
  args~ : @list.List[@syntax.Argument],
  loc~ : @basic.Location,
) -> Unit {
  if func
    is Method(
      type_name={ name: Dot(pkg="tls", id="Tls"), .. },
      method_name={ name: "client", .. },
      ..
    ) {
    for arg in args {
      if arg.kind is Labelled({ name: "trust", .. }) &&
        is_no_verification_expr(arg.value) {
        self.ctx.report(
          loc~,
          message="Disabling TLS certificate verification (`trust=NoVerification`) exposes connections to MITM attacks.",
        )
      }
    }
  }
  @syntax.IterVisitor::visit_Expr_Apply(
    @syntax.IterVisitor::base(self),
    func~,
    args~,
    loc~,
  )
}

///|
let tls_no_verification : @core.Rule = @core.Rule(
  id="tls-no-verification",
  pack=PackName,
  summary="TLS certificate verification disabled via trust=NoVerification",
  check=ctx => {
    let visitor : TlsVisitor = { ctx, }
    for item in ctx.impls() {
      @syntax.IterVisitor::visit_Impl(visitor, item)
    }
  },
)
