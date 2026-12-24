///|
priv struct ToBytesVisitor {
  ctx : @core.Context
  to_bytes_vars : Set[String]
}

///|
fn is_to_bytes_call(expr : @syntax.Expr) -> Bool {
  match expr {
    DotApply(method_name={ name: "to_bytes", .. }, args=Empty, ..) => true
    Apply(
      func=Method(
        type_name={ name: Ident(name="String" | "StringView"), .. },
        method_name={ name: "to_bytes", .. },
        ..
      ),
      ..
    ) => true
    _ => false
  }
}

///|
fn ToBytesVisitor::is_tainted(
  self : ToBytesVisitor,
  expr : @syntax.Expr,
) -> Bool {
  if is_to_bytes_call(expr) {
    return true
  }
  if expr is Ident(id={ name: Ident(name~), .. }, ..) {
    return self.to_bytes_vars.contains(name)
  }
  false
}

///|
impl @syntax.IterVisitor for ToBytesVisitor with fn visit_Impl_TopFuncDef(
  self,
  fun_decl~ : @syntax.FunDecl,
  decl_body~ : @syntax.DeclBody,
  where_clause~ : @syntax.WhereClause?,
  loc~ : @basic.Location,
) -> Unit {
  let saved = self.to_bytes_vars.to_array()
  self.to_bytes_vars.clear()
  @syntax.IterVisitor::visit_Impl_TopFuncDef(
    @syntax.IterVisitor::base(self),
    fun_decl~,
    decl_body~,
    where_clause~,
    loc~,
  )
  self.to_bytes_vars.clear()
  for name in saved {
    self.to_bytes_vars.insert(name)
  }
}

///|
impl @syntax.IterVisitor for ToBytesVisitor with fn visit_Expr_Let(
  self,
  pattern~ : @syntax.Pattern,
  expr~ : @syntax.Expr,
  body~ : @syntax.Expr,
  loc~ : @basic.Location,
) -> Unit {
  @syntax.IterVisitor::visit_Expr(self, expr)
  let tracked : String? = if pattern is Var({ name, .. }) &&
    self.is_tainted(expr) {
    self.to_bytes_vars.insert(name)
    Some(name)
  } else {
    None
  }
  @syntax.IterVisitor::visit_Pattern(self, pattern)
  @syntax.IterVisitor::visit_Expr(self, body)
  if tracked is Some(name) {
    self.to_bytes_vars.remove(name)
  }
  ignore(loc)
}

///|
impl @syntax.IterVisitor for ToBytesVisitor with fn visit_Expr_Apply(
  self,
  func~ : @syntax.Expr,
  args~ : @list.List[@syntax.Argument],
  loc~ : @basic.Location,
) -> Unit {
  let msg = "`String::to_bytes()` emits UTF-16LE, not UTF-8; use `@utf8.encode(s)` instead."
  match func {
    Ident(
      id={
        name: Dot(pkg="utf8", id="decode" | "decode_lossy" | "decode_view"),
        ..
      },
      ..
    ) =>
      if args is More(first, ..) && self.is_tainted(first.value) {
        self.ctx.report(loc~, message=msg)
      }
    Ident(
      id={
        name: Dot(pkg="fs", id="write_binary")
        | Dot(pkg="http", id="post_binary" | "put_binary"),
        ..
      },
      ..
    ) =>
      if args is More(_, tail=More(second, ..)) && self.is_tainted(second.value) {
        self.ctx.report(loc~, message=msg)
      }
    _ => ()
  }
  @syntax.IterVisitor::visit_Expr_Apply(
    @syntax.IterVisitor::base(self),
    func~,
    args~,
    loc~,
  )
}

///|
impl @syntax.IterVisitor for ToBytesVisitor with fn visit_Expr_DotApply(
  visitor,
  self~ : @syntax.Expr,
  method_name~ : @syntax.Label,
  args~ : @list.List[@syntax.Argument],
  return_self~ : Bool,
  loc~ : @basic.Location,
) -> Unit {
  if method_name.name == "write_bytesview" &&
    args is More(first, ..) &&
    visitor.is_tainted(first.value) {
    visitor.ctx.report(
      loc~,
      message="`String::to_bytes()` emits UTF-16LE, not UTF-8; use `@utf8.encode(s)` instead.",
    )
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
let string_to_bytes_utf8 : @core.Rule = @core.Rule(
  id="string-to-bytes-utf8",
  pack=PackName,
  summary="String::to_bytes() emits UTF-16LE, not UTF-8; use @utf8.encode(s)",
  check=ctx => {
    let visitor : ToBytesVisitor = { ctx, to_bytes_vars: Set([]), }
    for item in ctx.impls() {
      @syntax.IterVisitor::visit_Impl(visitor, item)
    }
  },
)
