///|
fn is_c_extern(decl_body : @syntax.DeclBody) -> Bool {
  match decl_body {
    DeclStubs(Embedded(language=Some("c" | "C"), ..)) => true
    DeclStubs(Import(language=Some("c" | "C"), ..)) => true
    _ => false
  }
}

///|
fn is_bool_type(ty : @syntax.Type) -> Bool {
  ty is Name(constr_id={ id: Ident(name="Bool"), .. }, tys=Empty, ..)
}

///|
fn param_type(p : @syntax.Parameter) -> @syntax.Type? {
  match p {
    DiscardPositional(ty~, ..)
    | Positional(ty~, ..)
    | Labelled(ty~, ..)
    | Optional(ty~, ..)
    | QuestionOptional(ty~, ..) => ty
  }
}

///|
let ffi_c_option_return : @core.Rule = @core.Rule(
  id="ffi-c-option-return",
  pack=PackName,
  summary="extern \"c\" returning T? is ABI-broken (C NULL does not map to Option)",
  check=ctx => {
    for item in ctx.impls() {
      if item is TopFuncDef(fun_decl~, decl_body~, ..) &&
        is_c_extern(decl_body) &&
        fun_decl.return_type is Some(Option(..)) {
        ctx.report(
          loc=fun_decl.loc,
          message="`extern \"c\"` returning `T?` is ABI-broken (C NULL does not map to Option); use a `#borrow` `Ref[T]` output parameter + status code.",
        )
      }
    }
  },
)

///|
let ffi_c_public_extern : @core.Rule = @core.Rule(
  id="ffi-c-public-extern",
  pack=PackName,
  summary="Raw extern \"c\" declaration should stay private behind a safe wrapper",
  check=ctx => {
    for item in ctx.impls() {
      if item is TopFuncDef(fun_decl~, decl_body~, ..) &&
        is_c_extern(decl_body) &&
        fun_decl.vis is Pub(..) {
        ctx.report(
          loc=fun_decl.loc,
          message="Keep raw `extern \"c\"` declarations private and expose a safe MoonBit wrapper instead.",
        )
      }
    }
  },
)

///|
let ffi_c_bool_abi : @core.Rule = @core.Rule(
  id="ffi-c-bool-abi",
  pack=PackName,
  summary="extern \"c\" uses Bool (int32_t vs C99 1-byte _Bool); verify C stub conversion",
  check=ctx => {
    for item in ctx.impls() {
      if item is TopFuncDef(fun_decl~, decl_body~, ..) && is_c_extern(decl_body) {
        let mut has_bool = false
        if fun_decl.return_type is Some(ret) && is_bool_type(ret) {
          has_bool = true
        }
        if fun_decl.decl_params is Some(params) {
          for p in params {
            if param_type(p) is Some(ty) && is_bool_type(ty) {
              has_bool = true
            }
          }
        }
        if has_bool {
          ctx.report(
            loc=fun_decl.loc,
            message="MoonBit `Bool` is `int32_t` (4 bytes) while C99 `_Bool` is 1 byte; ensure a C stub widens/converts bool (suppress with `// lint-allow(ffi-c-bool-abi)` if stubbed).",
          )
        }
      }
    }
  },
)
