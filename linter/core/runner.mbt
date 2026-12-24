///|
/// Check whether a rule is disabled by either its short `id` or `<pack>/<id>`.
pub fn is_rule_disabled(disabled : Set[String], rule : Rule) -> Bool {
  disabled.contains(rule.id) || disabled.contains(rule.qualified_id())
}

///|
/// Parse `source` once and run all enabled `rules` against its AST.
/// Findings are returned in source order `(line, col, rule)`.
pub fn lint_source(
  file~ : String,
  source~ : String,
  rules~ : ArrayView[Rule],
  disabled~ : Set[String] = Set([]),
) -> LintResult {
  let (impls, parse_reports) = @parser.parse_string(source, name=file)
  let ctx : Context = {
    file,
    source,
    impls,
    suppressions: collect_suppressions(source),
    findings: [],
    active_id: "",
    active_pack: "",
    active_qualified_id: "",
  }
  for rule in rules {
    if is_rule_disabled(disabled, rule) {
      continue
    }
    ctx.active_id = rule.id
    ctx.active_pack = rule.pack
    ctx.active_qualified_id = rule.qualified_id()
    (rule.check)(ctx)
  }
  ctx.findings.sort_by((a, b) => {
    let by_line = a.line.compare(b.line)
    if by_line != 0 {
      return by_line
    }
    let by_col = a.col.compare(b.col)
    if by_col != 0 {
      return by_col
    }
    a.rule.compare(b.rule)
  })
  { findings: ctx.findings, parse_reports, }
}
