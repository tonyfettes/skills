///|
priv struct FixedArrayMakeVisitor {
  ctx : @core.Context
}

///|
fn is_mutable_container_ctor(name : String) -> Bool {
  match name {
    "Map" | "Set" | "Ref" | "Buffer" | "StringBuilder" | "Queue" | "Deque" =>
      true
    _ => false
  }
}

///|
fn is_mutable_container_method(ty : String, meth : String) -> Bool {
  let is_container = match ty {
    "FixedArray"
    | "Array"
    | "Map"
    | "Set"
    | "Ref"
    | "Buffer"
    | "StringBuilder"
    | "Queue"
    | "Deque" => true
    _ => false
  }
  let is_ctor_meth = match meth {
    "make" | "makei" | "new" | "from_array" | "from_iter" => true
    _ => false
  }
  is_container && is_ctor_meth
}

///|
fn is_shared_ref_init_expr(expr : @syntax.Expr) -> Bool {
  match expr {
    Array(..) | ArraySpread(..) | Map(..) | Record(..) => true
    Apply(func~, ..) =>
      match func {
        Constr(constr={ name: { name, .. }, extra_info: NoExtraInfo, .. }, ..) =>
          is_mutable_container_ctor(name)
        Method(
          type_name={ name: Ident(name=ty), .. },
          method_name={ name: meth, .. },
          ..
        ) => is_mutable_container_method(ty, meth)
        Ident(id={ name: Dot(pkg~, id="new"), .. }, ..) =>
          match pkg {
            "buffer" | "deque" | "queue" | "hashmap" | "hashset" => true
            _ => false
          }
        _ => false
      }
    _ => false
  }
}

///|
impl @syntax.IterVisitor for FixedArrayMakeVisitor with fn visit_Expr_Apply(
  self,
  func~ : @syntax.Expr,
  args~ : @list.List[@syntax.Argument],
  loc~ : @basic.Location,
) -> Unit {
  if func
    is Method(
      type_name={ name: Ident(name="FixedArray"), .. },
      method_name={ name: "make", .. },
      ..
    ) &&
    args is More(_, tail=More(second, tail=Empty)) &&
    is_shared_ref_init_expr(second.value) {
    self.ctx.report(
      loc~,
      message="`FixedArray::make(n, value)` aliases one object in every slot; use `FixedArray::makei(n, _i => ...)`.",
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
let fixedarray_make_shared_ref : @core.Rule = @core.Rule(
  id="fixedarray-make-shared-ref",
  pack=PackName,
  summary="FixedArray::make(n, value) aliases one mutable/reference object across all slots",
  check=ctx => {
    let visitor : FixedArrayMakeVisitor = { ctx, }
    for item in ctx.impls() {
      @syntax.IterVisitor::visit_Impl(visitor, item)
    }
  },
)
