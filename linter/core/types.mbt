///|
/// A single composable lint rule: metadata plus its check function.
pub struct Rule {
  id : String
  pack : String
  summary : String
  priv check : (Context) -> Unit
}

///|
pub fn Rule::Rule(
  id~ : String,
  pack~ : String,
  summary~ : String,
  check~ : (Context) -> Unit,
) -> Rule {
  { id, pack, summary, check, }
}

///|
/// Full qualified identifier (`<pack>/<id>`).
pub fn Rule::qualified_id(self : Rule) -> String {
  "\{self.pack}/\{self.id}"
}

///|
/// A single diagnostic reported by a lint rule.
#derive(Debug, Eq, ToJson)
pub struct Finding {
  rule : String
  pack : String
  file : String
  line : Int32
  col : Int32
  message : String
}

///|
/// Output of linting a single MoonBit source string.
pub struct LintResult {
  findings : Array[Finding]
  parse_reports : Array[@basic.Report]
}

///|
/// Shared per-file context passed to every rule during a scan.
/// Encapsulates parsed AST, inline suppressions, and finding collection.
struct Context {
  file : String
  source : String
  impls : @list.List[@syntax.Impl]
  suppressions : Map[Int32, Set[String]]
  findings : Array[Finding]
  mut active_id : String
  mut active_pack : String
  mut active_qualified_id : String
}

///|
pub fn Context::file(self : Context) -> String {
  self.file
}

///|
pub fn Context::source(self : Context) -> String {
  self.source
}

///|
pub fn Context::impls(self : Context) -> @list.List[@syntax.Impl] {
  self.impls
}

///|
/// Record a finding for the currently executing rule unless suppressed inline.
pub fn Context::report(
  self : Context,
  loc~ : @basic.Location,
  message~ : String,
) -> Unit {
  let line = loc.start.lnum
  if is_line_suppressed(
      self.suppressions,
      line~,
      id=self.active_id,
      qualified_id=self.active_qualified_id,
    ) {
    return
  }
  self.findings.push({
    rule: self.active_id,
    pack: self.active_pack,
    file: self.file,
    line,
    col: loc.start.column(),
    message,
  })
}
