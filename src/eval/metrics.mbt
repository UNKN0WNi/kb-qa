///|
pub const MAX_FORMAT_FAILURE_RATE : Double = 0.05

///|
pub struct RedlineStatus {
  out_of_scope_citations : Int
  format_failure_rate : Double
  replay_misses : Int
  manifest_drift : Bool
}

///|
/// Redlines apply to the full verified pipeline. Baseline B1 reports its raw
/// out-of-scope counts separately and is not used to certify the main gate.
pub fn redlines_pass(status : RedlineStatus) -> Bool {
  status.out_of_scope_citations == 0 &&
  status.format_failure_rate <= MAX_FORMAT_FAILURE_RATE &&
  status.replay_misses == 0 &&
  !status.manifest_drift
}

///|
/// Headline single-item pass predicate:
/// refusal_correct AND no out-of-scope AND F1 >= 0.5 AND keyword coverage >= 0.5.
pub fn strict_pass(
  refusal_correct : Bool,
  out_of_scope_citations : Int,
  citation_f1 : Double,
  keyword_coverage : Double,
) -> Bool {
  refusal_correct &&
  out_of_scope_citations == 0 &&
  citation_f1 >= 0.5 &&
  keyword_coverage >= 0.5
}

///|
pub fn f1_from_pr(precision : Double, recall : Double) -> Double {
  if precision + recall <= 0.0 {
    0.0
  } else {
    2.0 * precision * recall / (precision + recall)
  }
}

///|
pub fn module_summary() -> String {
  "eval: 4 redlines, P/R/F1, separate refusal rates, strict pass, B0/B1/B2 ablations"
}

///|
test "format failure redline uses inclusive 5 percent boundary" {
  let ok = RedlineStatus::{
    out_of_scope_citations: 0,
    format_failure_rate: 0.05,
    replay_misses: 0,
    manifest_drift: false,
  }
  assert_true(redlines_pass(ok))
  let bad = RedlineStatus::{
    out_of_scope_citations: 0,
    format_failure_rate: 0.0501,
    replay_misses: 0,
    manifest_drift: false,
  }
  assert_eq(redlines_pass(bad), false)
}

///|
test "strict pass requires all four predicates" {
  assert_true(strict_pass(true, 0, 0.5, 0.5))
  assert_eq(strict_pass(false, 0, 1.0, 1.0), false)
  assert_eq(strict_pass(true, 1, 1.0, 1.0), false)
  assert_eq(strict_pass(true, 0, 0.49, 1.0), false)
  assert_eq(strict_pass(true, 0, 1.0, 0.49), false)
}
