///|
pub const MAX_FORMAT_FAILURE_RATE : Double = 0.05

///|
pub struct RedlineStatus {
  out_of_scope_citations : Int
  format_failure_rate : Double
  replay_misses : Int
  provider_errors : Int
  cassette_errors : Int
  manifest_drift : Bool
}

///|
/// Redlines apply to the full verified pipeline. Baseline B1 reports its raw
/// out-of-scope counts separately and is not used to certify the main gate.
pub fn redlines_pass(status : RedlineStatus) -> Bool {
  status.out_of_scope_citations == 0 &&
  status.format_failure_rate <= MAX_FORMAT_FAILURE_RATE &&
  status.replay_misses == 0 &&
  status.provider_errors == 0 &&
  status.cassette_errors == 0 &&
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
/// Quality gates (main full pipeline): strict pass rate and answerable (A+B)
/// keyword coverage must clear explicit floors, so a pipeline that cites the
/// right chunks but answers wrong (or refuses everything) cannot pass the gate.
pub const MIN_STRICT_PASS_RATE : Double = 0.8

///|
pub const MIN_ANSWERABLE_KEYWORD_COVERAGE : Double = 0.5

///|
pub fn quality_gates_pass(metrics : GroupMetrics) -> Bool {
  metrics.strict_pass_rate >= MIN_STRICT_PASS_RATE &&
  metrics.keyword_coverage_answerable_mean >= MIN_ANSWERABLE_KEYWORD_COVERAGE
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
    provider_errors: 0,
    cassette_errors: 0,
    manifest_drift: false,
  }
  assert_true(redlines_pass(ok))
  let bad = RedlineStatus::{
    out_of_scope_citations: 0,
    format_failure_rate: 0.0501,
    replay_misses: 0,
    provider_errors: 0,
    cassette_errors: 0,
    manifest_drift: false,
  }
  assert_eq(redlines_pass(bad), false)
  let provider_bad = RedlineStatus::{
    out_of_scope_citations: 0,
    format_failure_rate: 0.0,
    replay_misses: 0,
    provider_errors: 1,
    cassette_errors: 0,
    manifest_drift: false,
  }
  assert_eq(redlines_pass(provider_bad), false)
  let cassette_bad = RedlineStatus::{
    out_of_scope_citations: 0,
    format_failure_rate: 0.0,
    replay_misses: 0,
    provider_errors: 0,
    cassette_errors: 1,
    manifest_drift: false,
  }
  assert_eq(redlines_pass(cassette_bad), false)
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

///|
fn metrics_with_quality(strict_pass_rate : Double, kw_ab : Double) -> GroupMetrics {
  GroupMetrics::{
    total: 10,
    strict_pass_count: 0,
    strict_pass_rate,
    citation_scored_items: 10,
    precision_mean: 0.0,
    recall_mean: 0.0,
    f1_mean: 0.0,
    evidence_verified_total: 0,
    raw_citations_total: 0,
    evidence_verifiable_rate: None,
    true_refusal_count: 0,
    true_refusal_total: 0,
    true_refusal_rate: 0.0,
    false_refusal_count: 0,
    false_refusal_total: 0,
    false_refusal_rate: 0.0,
    keyword_coverage_mean: 0.0,
    keyword_coverage_answerable_mean: kw_ab,
    format_failure_count: 0,
    format_failure_rate: 0.0,
    out_of_scope_total: 0,
    replay_miss_count: 0,
    provider_error_count: 0,
    cassette_error_count: 0,
    input_tokens_total: None,
    output_tokens_total: None,
    tokens_historical: false,
    latency_p50_ms: 0,
    latency_p95_ms: 0,
  }
}

///|
test "quality gates require both strict pass rate and answerable keyword coverage" {
  assert_true(quality_gates_pass(metrics_with_quality(0.8, 0.5)))
  assert_eq(quality_gates_pass(metrics_with_quality(0.799, 0.5)), false)
  assert_eq(quality_gates_pass(metrics_with_quality(0.8, 0.499)), false)
}
