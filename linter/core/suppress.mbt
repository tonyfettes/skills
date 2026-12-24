///|
fn parse_allow_directive(line : StringView, prefix : String) -> Array[String]? {
  let trimmed = line.trim()
  guard trimmed.find(prefix) is Some(idx) else { return None }
  let after = trimmed[idx + prefix.length():]
  guard after.find(")") is Some(end_idx) else { return None }
  let inside = after[:end_idx]
  let rules : Array[String] = []
  for part in inside.split(",") {
    let name = part.trim().to_owned()
    if !name.is_empty() {
      rules.push(name)
    }
  }
  Some(rules)
}

///|
/// Parse inline suppression comments from a source string into a 1-based
/// line-number map.
///
/// Supported directives:
/// - `// lint-allow(rule-id, pack/rule-id)` — suppresses on the same line
/// - `// lint-allow-next-line(rule-id)` — suppresses on the following line
/// - `*` matches every rule on the targeted line
fn collect_suppressions(source : String) -> Map[Int32, Set[String]] {
  let map : Map[Int32, Set[String]] = Map([])
  fn add_rules(target_line : Int32, rules : Array[String]) {
    let set = if map.get(target_line) is Some(existing) {
      existing
    } else {
      let fresh : Set[String] = Set([])
      map[target_line] = fresh
      fresh
    }
    for r in rules {
      set.insert(r)
    }
  }
  let mut line_no : Int32 = 1
  for raw_line in source.split("\n") {
    if parse_allow_directive(raw_line, "// lint-allow(") is Some(rules) {
      add_rules(line_no, rules)
    }
    if parse_allow_directive(raw_line, "// lint-allow-next-line(")
      is Some(rules) {
      add_rules(line_no + 1, rules)
    }
    line_no += 1
  }
  map
}

///|
fn is_line_suppressed(
  suppressions : Map[Int32, Set[String]],
  line~ : Int32,
  id~ : String,
  qualified_id~ : String,
) -> Bool {
  guard suppressions.get(line) is Some(set) else { return false }
  set.contains("*") || set.contains(id) || set.contains(qualified_id)
}
