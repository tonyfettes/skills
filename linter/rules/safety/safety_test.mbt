///|
fn safety_rule_ids(source : String) -> Array[String] {
  let res = @core.lint_source(file="test.mbt", source~, rules=@safety.rules)
  guard res.parse_reports.is_empty() else { return ["PARSE_ERROR"] }
  res.findings.map(f => f.rule)
}

///|
test "fixedarray-make-shared-ref" {
  let bad =
    #|fn f() -> Unit {
    #|  let _ = FixedArray::make(4, [1, 2])
    #|  let _ = FixedArray::make(4, FixedArray::make(4, 0))
    #|  let _ = FixedArray::make(4, Map([]))
    #|  let _ = FixedArray::make(4, { "a": 1 })
    #|  let _ = FixedArray::make(4, { x: 1 })
    #|}
  let good =
    #|fn g() -> Unit {
    #|  let _ = FixedArray::make(4, 0)
    #|  let _ = FixedArray::make(4, "")
    #|  let _ = FixedArray::makei(4, _i => Map([]))
    #|}
  debug_inspect(
    safety_rule_ids(bad),
    content=(
      #|[
      #|  "fixedarray-make-shared-ref",
      #|  "fixedarray-make-shared-ref",
      #|  "fixedarray-make-shared-ref",
      #|  "fixedarray-make-shared-ref",
      #|  "fixedarray-make-shared-ref",
      #|]
    ),
  )
  debug_inspect(safety_rule_ids(good), content="[]")
}

///|
test "json-lowercase-null-pattern" {
  let bad =
    #|fn f(j : Json) -> Bool {
    #|  if j is null { return true }
    #|  if j is { "a": 1, "note": null, .. } { return true }
    #|  match j {
    #|    { "x": [null, ..], .. } => true
    #|    null => true
    #|    _ => false
    #|  }
    #|}
  let good =
    #|fn g(j : Json) -> Bool {
    #|  let null = 1
    #|  ignore(null)
    #|  if j is { "note": Null, .. } { return true }
    #|  match j {
    #|    Null => true
    #|    _ => false
    #|  }
    #|}
  debug_inspect(
    safety_rule_ids(bad),
    content=(
      #|[
      #|  "json-lowercase-null-pattern",
      #|  "json-lowercase-null-pattern",
      #|  "json-lowercase-null-pattern",
      #|  "json-lowercase-null-pattern",
      #|]
    ),
  )
  debug_inspect(safety_rule_ids(good), content="[]")
}

///|
test "ffi-c rules and inline suppressions" {
  let src =
    #|pub extern "c" fn bad_pub(x : Int) -> Int = "c_bad_pub"
    #|extern "c" fn bad_opt() -> Handle? = "c_bad_opt"
    #|extern "c" fn bad_bool(flag : Bool) -> Bool = "c_bad_bool"
    #|// lint-allow-next-line(ffi-c-bool-abi)
    #|extern "c" fn stubbed_bool(flag : Bool) -> Int = "moonbit_stub_bool"
    #|extern "c" fn ok_c(x : Int) -> Int = "c_ok"
  debug_inspect(
    safety_rule_ids(src),
    content=(
      #|["ffi-c-public-extern", "ffi-c-option-return", "ffi-c-bool-abi"]
    ),
  )
}

///|
test "async, tls, bench, snapshot, and to_bytes rules" {
  let src =
    #|async fn f(s : String, stream : Int) -> Unit {
    #|  let raw = s.to_bytes()
    #|  ignore(@utf8.decode(raw))
    #|  let _ = g() catch {
    #|    @os_error.OSError(_) => 0
    #|    A => 1
    #|    B => 2
    #|    e => {
    #|      if @async.is_being_cancelled() { raise e }
    #|      3
    #|    }
    #|  }
    #|  let _ = @process.spawn_orphan("sleep", ["1"])
    #|  let _ = @tls.Tls::client(stream, trust=NoVerification)
    #|}
    #|test "bench" (b : @bench.T) {
    #|  b.bench(fn() { ignore(1 + 2) })
    #|  b.bench(fn() { b.keep(1 + 2) })
    #|}
    #|test "snap" (t : @test.Test) {
    #|  t.write("a")
    #|  t.snapshot(filename="a.txt")
    #|  t.write("unreachable")
    #|}
  debug_inspect(
    safety_rule_ids(src),
    content=(
      #|[
      #|  "string-to-bytes-utf8",
      #|  "async-legacy-os-error",
      #|  "async-catch-is-being-cancelled",
      #|  "async-spawn-orphan",
      #|  "tls-no-verification",
      #|  "bench-missing-keep",
      #|  "test-snapshot-not-last",
      #|]
    ),
  )
}
