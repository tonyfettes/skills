///|
const PackName : String = "safety"

///|
/// All rules in the `safety` rule pack.
pub let rules : ReadOnlyArray[@core.Rule] = [
  fixedarray_make_shared_ref, json_lowercase_null_pattern, string_to_bytes_utf8,
  async_catch_is_being_cancelled, async_legacy_os_error, async_spawn_orphan, tls_no_verification,
  bench_missing_keep, test_snapshot_not_last, ffi_c_option_return, ffi_c_public_extern,
  ffi_c_bool_abi,
]
