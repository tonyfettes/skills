///|
let registered_packs : ReadOnlyArray[(String, ReadOnlyArray[@core.Rule])] = [
  ("safety", @safety.rules),
]

///|
fn resolve_rules(
  pack_names : Array[String],
) -> Result[Array[@core.Rule], String] {
  if pack_names.is_empty() {
    let all : Array[@core.Rule] = []
    for pair in registered_packs {
      for rule in pair.1 {
        all.push(rule)
      }
    }
    return Ok(all)
  }
  let by_name : Map[String, ReadOnlyArray[@core.Rule]] = Map([])
  for pair in registered_packs {
    by_name[pair.0] = pair.1
  }
  let selected : Array[@core.Rule] = []
  let seen : Set[String] = Set([])
  for name in pack_names {
    guard by_name.get(name) is Some(pack_rules) else {
      let available = [ for p in registered_packs => p.0 ].join(", ")
      return Err("unknown rule pack '\{name}' (available: \{available})")
    }
    if !seen.contains(name) {
      seen.insert(name)
      for rule in pack_rules {
        selected.push(rule)
      }
    }
  }
  Ok(selected)
}

///|
fn is_excluded_dir(path : String, extra_excludes : Set[String]) -> Bool {
  let base = @path.Path(path).basename()
  if base == "." || base == ".." || base == "" {
    return false
  }
  base.has_prefix(".") ||
  base == "_build" ||
  base == "node_modules" ||
  base == "target" ||
  extra_excludes.contains(base.to_owned())
}

///|
async fn collect_mbt_files(
  target : String,
  extra_excludes : Set[String],
  out : Array[String],
) -> Unit {
  match @fs.kind(target) {
    Regular => if target.has_suffix(".mbt") { out.push(target) }
    Directory =>
      @fs.walk(
        target,
        async fn(dir, entries) {
          for name in entries {
            if name.has_suffix(".mbt") && !extra_excludes.contains(name) {
              let full = @path.Path(dir).join(@path.Path(name)).to_string()
              if @fs.kind(full) is Regular {
                out.push(full)
              }
            }
          }
        },
        exclude=p => is_excluded_dir(p, extra_excludes),
      )
    _ => ()
  }
}

///|
async fn main {
  let cmd = @argparse.Command(
    "moonbit-skills-linter",
    about="Composable MoonBit AST linter built on moonbitlang/parser",
    flags=[
      @argparse.FlagArg(
        "list-rules",
        long="list-rules",
        about="List available rules and exit",
      ),
      @argparse.FlagArg(
        "json",
        long="json",
        about="Emit findings as JSON Lines",
      ),
    ],
    options=[
      @argparse.OptionArg(
        "pack",
        long="pack",
        about="Rule pack to enable (repeatable; defaults to all packs)",
        action=Append,
      ),
      @argparse.OptionArg(
        "disable",
        long="disable",
        about="Disable a rule by ID or <pack>/<id> (repeatable)",
        action=Append,
      ),
      @argparse.OptionArg(
        "exclude",
        long="exclude",
        about="Exclude directory or file name during traversal (repeatable)",
        action=Append,
      ),
    ],
    positionals=[
      @argparse.PositionArg(
        "paths",
        about="MoonBit files or directories to scan (default: .)",
        num_args=@argparse.ValueRange(lower=0),
      ),
    ],
  )
  let matches = cmd.parse() catch {
    e => {
      println("\{e}")
      @env.exit(2)
    }
  }
  let pack_names = matches.values.get("pack").unwrap_or([])
  let rules = match resolve_rules(pack_names) {
    Ok(rs) => rs
    Err(msg) => {
      println("error: \{msg}")
      @env.exit(2)
    }
  }
  if matches.flags.get("list-rules").unwrap_or(false) {
    for rule in rules {
      println("\{rule.qualified_id()}\t\{rule.summary}")
    }
    return
  }
  let json_mode = matches.flags.get("json").unwrap_or(false)
  let disabled : Set[String] = Set([])
  if matches.values.get("disable") is Some(vals) {
    for v in vals {
      disabled.insert(v)
    }
  }
  let extra_excludes : Set[String] = Set([])
  if matches.values.get("exclude") is Some(vals) {
    for v in vals {
      extra_excludes.insert(v)
    }
  }
  let targets = if matches.values.get("paths") is Some(vals) && !vals.is_empty() {
    vals
  } else {
    ["."]
  }
  let files : Array[String] = []
  for target in targets {
    collect_mbt_files(target, extra_excludes, files)
  }
  files.sort()
  let mut total_findings : Int32 = 0
  let mut parse_errors : Int32 = 0
  for file in files {
    let source = @fs.read_text(file)
    let result = @core.lint_source(file~, source~, rules~, disabled~)
    for report in result.parse_reports {
      parse_errors += 1
      if !json_mode {
        println("parse warning: \{report}")
      }
    }
    for f in result.findings {
      total_findings += 1
      if json_mode {
        println(@json.to_json(f).stringify())
      } else {
        println(
          "\{f.file}:\{f.line}:\{f.col}: [\{f.pack}/\{f.rule}] \{f.message}",
        )
      }
    }
  }
  if !json_mode {
    if total_findings == 0 && parse_errors == 0 {
      println("ok: scanned \{files.length()} file(s), 0 findings")
    } else if total_findings > 0 {
      println(
        "found \{total_findings} issue(s) across \{files.length()} file(s)",
      )
    }
  }
  if total_findings > 0 {
    @env.exit(1)
  }
}
