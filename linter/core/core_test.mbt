///|
test "inline same-line, next-line, qualified, wildcard, and cli disable" {
  let src =
    #|fn reported() -> Unit { () }
    #|fn allowed_same() -> Unit { () } // lint-allow(dummy-rule)
    #|// lint-allow-next-line(demo/dummy-rule)
    #|fn allowed_next() -> Unit { () }
    #|fn allowed_star() -> Unit { () } // lint-allow(*)
  let dummy = @core.Rule(
    id="dummy-rule",
    pack="demo",
    summary="Flag every top-level fn",
    check=ctx => {
      for item in ctx.impls() {
        if item is TopFuncDef(fun_decl~, ..) {
          ctx.report(loc=fun_decl.loc, message="found fn \{fun_decl.name.name}")
        }
      }
    },
  )
  let rules = [dummy]
  let res = @core.lint_source(file="a.mbt", source=src, rules~)
  debug_inspect(res.parse_reports.length(), content="0")
  debug_inspect(
    res.findings.map(f => "\{f.line}:\{f.rule}:\{f.message}"),
    content=(
      #|["1:dummy-rule:found fn reported"]
    ),
  )

  let disabled = Set(["demo/dummy-rule"])
  let res2 = @core.lint_source(file="a.mbt", source=src, rules~, disabled~)
  debug_inspect(res2.findings.length(), content="0")
}
