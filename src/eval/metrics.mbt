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
/// refusal_correct AND no out-of-scope AND F1 >= 0.5 AND precision >= 0.5
/// AND keyword coverage >= 0.5. The precision floor blocks the "cite every
/// Top-K chunk" strategy when K=3 (1 expected + 2 spurious gives P=1/3, F1=0.5).
pub fn strict_pass(
  refusal_correct : Bool,
  out_of_scope_citations : Int,
  citation_f1 : Double,
  citation_precision : Double,
  keyword_coverage : Double,
) -> Bool {
  refusal_correct &&
  out_of_scope_citations == 0 &&
  citation_f1 >= 0.5 &&
  citation_precision >= 0.5 &&
  keyword_coverage >= 0.5
}

///|
/// Locked refusal scoring rule: P=R=F1=1.0 only for a well-formed, final refusal
/// with no raw citations on an expected-refusal item. Format failures never earn
/// refusal credit.
pub fn locked_refusal_scores(
  format_ok : Bool,
  final_refused : Bool,
  raw_citation_count : Int,
  expect_answerable : Bool,
) -> (Double, Double, Double) {
  if format_ok && final_refused && raw_citation_count == 0 && !expect_answerable {
    (1.0, 1.0, 1.0)
  } else {
    (0.0, 0.0, 0.0)
  }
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
test "strict pass requires all predicates including precision floor" {
  assert_true(strict_pass(true, 0, 0.5, 0.5, 0.5))
  assert_eq(strict_pass(false, 0, 1.0, 1.0, 1.0), false)
  assert_eq(strict_pass(true, 1, 1.0, 1.0, 1.0), false)
  assert_eq(strict_pass(true, 0, 0.49, 1.0, 1.0), false)
  assert_eq(strict_pass(true, 0, 1.0, 0.49, 1.0), false)
  assert_eq(strict_pass(true, 0, 1.0, 1.0, 0.49), false)
  // "cite every Top-K chunk" with K=3: P=1/3, R=1, F1=0.5 must not pass.
  assert_eq(strict_pass(true, 0, 0.5, 0.3333333333, 1.0), false)
}

///|
test "locked refusal scoring rejects format failures" {
  assert_eq(locked_refusal_scores(true, true, 0, false), (1.0, 1.0, 1.0))
  assert_eq(locked_refusal_scores(false, true, 0, false), (0.0, 0.0, 0.0))
  assert_eq(locked_refusal_scores(true, true, 1, false), (0.0, 0.0, 0.0))
  assert_eq(locked_refusal_scores(true, true, 0, true), (0.0, 0.0, 0.0))
}
