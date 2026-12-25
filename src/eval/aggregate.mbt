///|
pub struct ItemResult {
  group : String
  id : String
  category : String
  question : String
  expect_answerable : Bool
  replay_miss : Bool
  provider_error : Bool
  cassette_error : Bool
  replay_key : String
  format_ok : Bool
  model_refused : Bool
  final_refused : Bool
  refusal_reason : String
  refusal_correct : Bool
  out_of_scope_count : Int
  raw_citation_count : Int
  quote_verified_count : Int
  valid_ids : Array[String]
  expected_ids : Array[String]
  precision : Double
  recall : Double
  f1 : Double
  keyword_coverage : Double
  strict_pass : Bool
  answer : String
  input_tokens : Int?
  output_tokens : Int?
  historical : Bool
  latency_ms : Int
}

///|
pub struct GroupMetrics {
  total : Int
  strict_pass_count : Int
  strict_pass_rate : Double
  citation_scored_items : Int
  precision_mean : Double
  recall_mean : Double
  f1_mean : Double
  evidence_verified_total : Int
  raw_citations_total : Int
  evidence_verifiable_rate : Double?
  true_refusal_count : Int
  true_refusal_total : Int
  true_refusal_rate : Double
  false_refusal_count : Int
  false_refusal_total : Int
  false_refusal_rate : Double
  keyword_coverage_mean : Double
  keyword_coverage_answerable_mean : Double
  format_failure_count : Int
  format_failure_rate : Double
  out_of_scope_total : Int
  replay_miss_count : Int
  provider_error_count : Int
  cassette_error_count : Int
  input_tokens_total : Int?
  output_tokens_total : Int?
  tokens_historical : Bool
  latency_p50_ms : Int
  latency_p95_ms : Int
}

///|
pub struct GroupResult {
  group : String
  metrics : GroupMetrics
  items : Array[ItemResult]
}

///|
fn ascii_lower_string(s : String) -> String {
  let out = StringBuilder()
  for ch in s.to_array() {
    if ch >= 'A' && ch <= 'Z' {
      out.write_char(Int::unsafe_to_char(ch.to_int() + 32))
    } else {
      out.write_char(ch)
    }
  }
  out.to_string()
}

///|
/// Keyword matching normalization: quote normalization (NFC/whitespace/quotes)
/// plus ASCII case folding. Locale independent.
pub fn normalize_keyword_text(s : String) -> String {
  ascii_lower_string(@verify.normalize_quote(s))
}

///|
/// Keyword coverage = matched expected keywords / total expected keywords.
/// Empty keyword list is vacuously 1.0 (used by refusal categories).
pub fn keyword_coverage(answer : String, keywords : Array[String]) -> Double {
  if keywords.length() == 0 {
    return 1.0
  }
  let ans = normalize_keyword_text(answer)
  let mut hit = 0
  for kw in keywords {
    let k = normalize_keyword_text(kw)
    if !k.is_empty() && ans.contains(k) {
      hit += 1
    }
  }
  hit.to_double() / keywords.length().to_double()
}

///|
/// Build a scored ItemResult using the locked evaluation-spec formulas.
/// `valid_ids` means:
/// - full/B0/B2: citations passing existence + evidence gates (unique ids);
/// - B1: raw model citation ids treated as valid without verification.
pub fn score_item(
  group : String,
  item : QAItem,
  replay_miss : Bool,
  replay_key : String,
  format_ok : Bool,
  model_refused : Bool,
  final_refused : Bool,
  refusal_reason : String,
  out_of_scope_count : Int,
  raw_citation_count : Int,
  quote_verified_count : Int,
  valid_ids : Array[String],
  answer : String,
  input_tokens : Int?,
  output_tokens : Int?,
  historical : Bool,
  latency_ms : Int,
) -> ItemResult {
  let expected_ids = item.expect_citations
  let provider_error = refusal_reason.has_prefix("provider_error: ")
  let cassette_error = refusal_reason.has_prefix("cassette_error: ")
  let answer_valid = format_ok && !replay_miss
  let refusal_correct = answer_valid && (if item.expect_answerable {
    !final_refused
  } else {
    final_refused
  })
  let mut precision = 0.0
  let mut recall = 0.0
  let mut f1 = 0.0
  if final_refused {
    // Locked rule: 1.0 only for a well-formed correct refusal with zero
    // raw citations; format failures are never refusal credit.
    let (p, r, f) = locked_refusal_scores(
      answer_valid,
      final_refused,
      raw_citation_count,
      item.expect_answerable,
    )
    precision = p
    recall = r
    f1 = f
  } else {
    let expected_set : Map[String, Bool] = Map([])
    for e in expected_ids {
      expected_set[e] = true
    }
    let mut hit = 0
    for v in valid_ids {
      if expected_set.get(v) is Some(_) {
        hit += 1
      }
    }
    if valid_ids.length() > 0 {
      precision = hit.to_double() / valid_ids.length().to_double()
    }
    if expected_ids.length() > 0 {
      recall = hit.to_double() / expected_ids.length().to_double()
    }
    f1 = f1_from_pr(precision, recall)
  }
  let kcov = keyword_coverage(answer, item.keywords)
  // B1 is the raw unverified baseline: out-of-scope is reported separately and
  // does not additionally disqualify its raw strict-pass comparison.
  let out_for_pass = if group == "b1" {
    0
  } else {
    out_of_scope_count
  }
  let passed = !replay_miss &&
    strict_pass(refusal_correct, out_for_pass, f1, precision, kcov)
  ItemResult::{
    group,
    id: item.id,
    category: item.category,
    question: item.question,
    expect_answerable: item.expect_answerable,
    replay_miss,
    provider_error,
    cassette_error,
    replay_key,
    format_ok,
    model_refused,
    final_refused,
    refusal_reason,
    refusal_correct,
    out_of_scope_count,
    raw_citation_count,
    quote_verified_count,
    valid_ids,
    expected_ids,
    precision,
    recall,
    f1,
    keyword_coverage: kcov,
    strict_pass: passed,
    answer,
    input_tokens,
    output_tokens,
    historical,
    latency_ms,
  }
}

///|
fn nearest_rank(sorted : Array[Int], p : Int) -> Int {
  let n = sorted.length()
  if n == 0 {
    return 0
  }
  let rank = (n * p + 99) / 100
  let idx = if rank < 1 {
    0
  } else if rank > n {
    n - 1
  } else {
    rank - 1
  }
  sorted[idx]
}

///|
pub fn aggregate_items(items : Array[ItemResult]) -> GroupMetrics {
  let n = items.length()
  let mut strict_pass_count = 0
  let mut citation_scored_items = 0
  let mut sum_p = 0.0
  let mut sum_r = 0.0
  let mut sum_f1 = 0.0
  let mut sum_kw = 0.0
  let mut sum_kw_ab = 0.0
  let mut evidence_verified_total = 0
  let mut raw_citations_total = 0
  let mut true_refusal_count = 0
  let mut true_refusal_total = 0
  let mut false_refusal_count = 0
  let mut false_refusal_total = 0
  let mut format_failure_count = 0
  let mut out_of_scope_total = 0
  let mut replay_miss_count = 0
  let mut provider_error_count = 0
  let mut cassette_error_count = 0
  let mut in_total = 0
  let mut out_total = 0
  let mut have_in = false
  let mut have_out = false
  let mut all_historical = true
  let latency : Array[Int] = []
  for it in items {
    if it.strict_pass {
      strict_pass_count += 1
    }
    if it.expect_answerable {
      citation_scored_items += 1
      sum_p += it.precision
      sum_r += it.recall
      sum_f1 += it.f1
      sum_kw_ab += it.keyword_coverage
    }
    sum_kw += it.keyword_coverage
    evidence_verified_total += it.quote_verified_count
    raw_citations_total += it.raw_citation_count
    if it.category == "C" || it.category == "D" {
      true_refusal_total += 1
      if it.refusal_correct {
        true_refusal_count += 1
      }
    } else {
      false_refusal_total += 1
      if it.final_refused && it.format_ok && !it.replay_miss {
        false_refusal_count += 1
      }
    }
    if !it.format_ok && !it.replay_miss && !it.provider_error && !it.cassette_error {
      format_failure_count += 1
    }
    out_of_scope_total += it.out_of_scope_count
    if it.replay_miss {
      replay_miss_count += 1
    }
    if it.provider_error {
      provider_error_count += 1
    }
    if it.cassette_error {
      cassette_error_count += 1
    }
    match it.input_tokens {
      Some(v) => {
        in_total += v
        have_in = true
      }
      None => ()
    }
    match it.output_tokens {
      Some(v) => {
        out_total += v
        have_out = true
      }
      None => ()
    }
    if !it.historical {
      all_historical = false
    }
    latency.push(it.latency_ms)
  }
  let nf = if n == 0 { 1.0 } else { n.to_double() }
  let cf = if citation_scored_items == 0 {
    1.0
  } else {
    citation_scored_items.to_double()
  }
  let evidence_rate : Double? = if raw_citations_total == 0 {
    None
  } else {
    Some(evidence_verified_total.to_double() / raw_citations_total.to_double())
  }
  let true_rate = if true_refusal_total == 0 {
    0.0
  } else {
    true_refusal_count.to_double() / true_refusal_total.to_double()
  }
  let false_rate = if false_refusal_total == 0 {
    0.0
  } else {
    false_refusal_count.to_double() / false_refusal_total.to_double()
  }
  let sorted_lat = latency.copy()
  sorted_lat.sort()
  GroupMetrics::{
    total: n,
    strict_pass_count,
    strict_pass_rate: strict_pass_count.to_double() / nf,
    citation_scored_items,
    precision_mean: sum_p / cf,
    recall_mean: sum_r / cf,
    f1_mean: sum_f1 / cf,
    evidence_verified_total,
    raw_citations_total,
    evidence_verifiable_rate: evidence_rate,
    true_refusal_count,
    true_refusal_total,
    true_refusal_rate: true_rate,
    false_refusal_count,
    false_refusal_total,
    false_refusal_rate: false_rate,
    keyword_coverage_mean: sum_kw / nf,
    keyword_coverage_answerable_mean: sum_kw_ab / cf,
    format_failure_count,
    format_failure_rate: format_failure_count.to_double() / nf,
    out_of_scope_total,
    replay_miss_count,
    provider_error_count,
    cassette_error_count,
    input_tokens_total: if have_in { Some(in_total) } else { None },
    output_tokens_total: if have_out { Some(out_total) } else { None },
    tokens_historical: all_historical && n > 0,
    latency_p50_ms: nearest_rank(sorted_lat, 50),
    latency_p95_ms: nearest_rank(sorted_lat, 95),
  }
}

///|
test "keyword coverage normalizes case and quotes and empty list is 1" {
  let cov = keyword_coverage("发布窗口在 “周二” 10:00", ["周二", "10:00", "不存在"])
  assert_true(cov > 0.65 && cov < 0.67)
  assert_eq(keyword_coverage("", []), 1.0)
}

///|
test "score_item applies locked refusal F1 rule" {
  let item_refuse = QAItem::{
    id: "C-1",
    question: "q",
    expect_answerable: false,
    expect_citations: [],
    keywords: [],
    category: "C",
  }
  let clean = score_item("full", item_refuse, false, "k", true, true, true, "model_refused", 0, 0, 0, [], "", None, None, true, 1)
  assert_eq(clean.f1, 1.0)
  assert_true(clean.strict_pass)
  let noisy = score_item("full", item_refuse, false, "k", true, true, true, "model_refused", 0, 1, 0, [], "", None, None, true, 1)
  assert_eq(noisy.f1, 0.0)
  assert_eq(noisy.strict_pass, false)
  let item_ans = QAItem::{
    id: "A-1",
    question: "q",
    expect_answerable: true,
    expect_citations: ["a.md#0", "b.md#0"],
    keywords: ["周二"],
    category: "A",
  }
  let ans = score_item("full", item_ans, false, "k", true, false, false, "", 0, 1, 1, ["a.md#0"], "周二发布", Some(1), Some(2), true, 5)
  assert_eq(ans.precision, 1.0)
  assert_eq(ans.recall, 0.5)
  assert_true(ans.f1 > 0.66 && ans.f1 < 0.67)
  assert_true(ans.strict_pass)
}

///|
test "aggregate separates true and false refusal rates" {
  let item_ans = QAItem::{
    id: "A-1", question: "q", expect_answerable: true,
    expect_citations: ["a.md#0"], keywords: ["周二"], category: "A",
  }
  let item_c = QAItem::{
    id: "C-1", question: "q", expect_answerable: false,
    expect_citations: [], keywords: [], category: "C",
  }
  let a = score_item("full", item_ans, false, "k", true, false, false, "", 0, 1, 1, ["a.md#0"], "周二", Some(3), Some(4), true, 10)
  let c = score_item("full", item_c, false, "k", true, true, true, "model_refused", 0, 0, 0, [], "", None, None, true, 20)
  let m = aggregate_items([a, c])
  assert_eq(m.total, 2)
  assert_eq(m.true_refusal_rate, 1.0)
  assert_eq(m.false_refusal_rate, 0.0)
  assert_eq(m.evidence_verifiable_rate, Some(1.0))
  assert_eq(m.input_tokens_total, Some(3))
  assert_eq(m.tokens_historical, true)
}

///|
test "format failure never earns refusal credit or strict pass on C/D" {
  let item_c = QAItem::{
    id: "C-1", question: "q", expect_answerable: false,
    expect_citations: [], keywords: [], category: "C",
  }
  let bad = score_item("full", item_c, false, "k", false, false, true, "format_gate: bad", 0, 0, 0, [], "", None, None, true, 1)
  assert_eq(bad.refusal_correct, false)
  assert_eq(bad.f1, 0.0)
  assert_eq(bad.strict_pass, false)
}

///|
test "strict pass has precision floor to block cite-all strategy" {
  let item = QAItem::{
    id: "A-1", question: "q", expect_answerable: true,
    expect_citations: ["a.md#0"], keywords: ["周二"], category: "A",
  }
  // 1 expected + 2 spurious among valid citations gives P=1/3, R=1, F1=0.5.
  let r = score_item(
    "full", item, false, "k", true, false, false, "", 0, 3, 3,
    ["a.md#0", "b.md#0", "c.md#0"], "周二", Some(1), Some(1), true, 1,
  )
  assert_eq(r.f1, 0.5)
  assert_true(r.precision < 0.34)
  assert_eq(r.strict_pass, false)
}

///|
test "macro P/R/F1 excludes refusal items" {
  let ans = QAItem::{
    id: "A-1", question: "q", expect_answerable: true,
    expect_citations: ["a.md#0"], keywords: ["周二"], category: "A",
  }
  let c = QAItem::{
    id: "C-1", question: "q", expect_answerable: false,
    expect_citations: [], keywords: [], category: "C",
  }
  let pass = score_item("full", ans, false, "k", true, false, false, "", 0, 1, 1, ["a.md#0"], "周二", None, None, true, 1)
  let fail = score_item("full", ans, false, "k", true, false, false, "", 0, 1, 1, ["z.md#0"], "周二", None, None, true, 1)
  let refusal_item = score_item("full", c, false, "k", true, true, true, "model_refused", 0, 0, 0, [], "", None, None, true, 1)
  let m = aggregate_items([pass, fail, refusal_item])
  assert_eq(m.citation_scored_items, 2)
  assert_true(m.f1_mean > 0.49 && m.f1_mean < 0.51)
  assert_true(m.precision_mean > 0.49 && m.precision_mean < 0.51)
}

///|
test "refusal rate aggregates exclude format failures" {
  let item_c = QAItem::{
    id: "C-1", question: "q", expect_answerable: false,
    expect_citations: [], keywords: [], category: "C",
  }
  let item_a = QAItem::{
    id: "A-1", question: "q", expect_answerable: true,
    expect_citations: ["a.md#0"], keywords: ["k"], category: "A",
  }
  let bad_c = score_item("full", item_c, false, "k", false, false, true, "format_gate: bad", 0, 0, 0, [], "", None, None, true, 1)
  let mc = aggregate_items([bad_c])
  assert_eq(mc.true_refusal_total, 1)
  assert_eq(mc.true_refusal_count, 0)
  assert_eq(mc.true_refusal_rate, 0.0)
  let bad_a = score_item("full", item_a, false, "k", false, false, true, "format_gate: bad", 0, 0, 0, [], "", None, None, true, 1)
  let ma = aggregate_items([bad_a])
  assert_eq(ma.false_refusal_total, 1)
  assert_eq(ma.false_refusal_count, 0)
  assert_eq(ma.false_refusal_rate, 0.0)
  let refused_a = score_item("full", item_a, false, "k", true, true, true, "model_refused", 0, 0, 0, [], "", None, None, true, 1)
  let mr = aggregate_items([refused_a])
  assert_eq(mr.false_refusal_count, 1)
  assert_eq(mr.false_refusal_rate, 1.0)
}

///|
test "replay miss never counts as refusal credit strict pass or format failure" {
  let item_a = QAItem::{
    id: "A-1", question: "q", expect_answerable: true,
    expect_citations: ["a.md#0"], keywords: ["周二"], category: "A",
  }
  let item_c = QAItem::{
    id: "C-1", question: "q", expect_answerable: false,
    expect_citations: [], keywords: [], category: "C",
  }
  let miss_a = score_item("full", item_a, true, "k", false, false, true, "replay_miss", 0, 0, 0, [], "", None, None, true, 1)
  let miss_c = score_item("full", item_c, true, "k", false, false, true, "replay_miss", 0, 0, 0, [], "", None, None, true, 1)
  assert_eq(miss_a.strict_pass, false)
  assert_eq(miss_c.strict_pass, false)
  assert_eq(miss_c.refusal_correct, false)
  assert_eq(miss_c.f1, 0.0)
  let m = aggregate_items([miss_a, miss_c])
  assert_eq(m.replay_miss_count, 2)
  assert_eq(m.strict_pass_count, 0)
  assert_eq(m.true_refusal_count, 0)
  assert_eq(m.true_refusal_rate, 0.0)
  assert_eq(m.false_refusal_count, 0)
  assert_eq(m.false_refusal_rate, 0.0)
  assert_eq(m.format_failure_count, 0)
  assert_eq(m.format_failure_rate, 0.0)
}

///|
test "B1 raw baseline does not get extra strict-pass penalty for out-of-scope" {
  let item = QAItem::{
    id: "A-1", question: "q", expect_answerable: true,
    expect_citations: ["a.md#0"], keywords: ["周二"], category: "A",
  }
  let full = score_item("full", item, false, "k", true, false, false, "", 1, 2, 1, ["a.md#0"], "周二", None, None, true, 1)
  let b1 = score_item("b1", item, false, "k", true, false, false, "", 1, 2, 1, ["a.md#0"], "周二", None, None, true, 1)
  assert_eq(full.out_of_scope_count, 1)
  assert_eq(full.strict_pass, false)
  assert_eq(b1.out_of_scope_count, 1)
  assert_true(b1.strict_pass)
}

///|
test "answerable keyword coverage mean excludes refusal categories" {
  let item_a = QAItem::{
    id: "A-1", question: "q", expect_answerable: true,
    expect_citations: ["a.md#0"], keywords: ["周二", "10:00"], category: "A",
  }
  let item_c = QAItem::{
    id: "C-1", question: "q", expect_answerable: false,
    expect_citations: [], keywords: [], category: "C",
  }
  let a = score_item("full", item_a, false, "k", true, false, false, "", 0, 1, 1, ["a.md#0"], "周二发布", None, None, true, 1)
  let c = score_item("full", item_c, false, "k", true, true, true, "model_refused", 0, 0, 0, [], "", None, None, true, 1)
  let m = aggregate_items([a, c])
  assert_eq(m.keyword_coverage_mean, 0.75)
  assert_eq(m.keyword_coverage_answerable_mean, 0.5)
}
