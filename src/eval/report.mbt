///|
pub struct EvalReport {
  model : String
  b1_model : String
  top_k : Int
  replay_mode : String
  qa_count : Int
  manifest_chunking_version : String
  manifest_chunk_manifest_sha256 : String
  full : GroupResult
  b0 : GroupResult
  b1 : GroupResult
  b2 : GroupResult
  redlines : RedlineStatus
  gate_passed : Bool
  manifest_drift_detected : Bool
  b1_note : String
}

///|
fn jnum(d : Double) -> String {
  @json.Json::number(d).stringify()
}

///|
fn jopt_num(d : Double?) -> String {
  match d {
    Some(v) => jnum(v)
    None => "null"
  }
}

///|
fn jopt_int(d : Int?) -> String {
  match d {
    Some(v) => v.to_string()
    None => "null"
  }
}

///|
fn jbool(b : Bool) -> String {
  if b {
    "true"
  } else {
    "false"
  }
}

///|
fn jstr_array(arr : Array[String]) -> String {
  let sb = StringBuilder()
  sb.write_char('[')
  for i in 0..<arr.length() {
    if i > 0 {
      sb.write_string(",")
    }
    sb.write_string(@llm.json_escape(arr[i]))
  }
  sb.write_char(']')
  sb.to_string()
}

///|
fn metrics_to_json(m : GroupMetrics, indent : String) -> String {
  let inner = indent + "  "
  let sb = StringBuilder()
  sb.write_string("{\n")
  sb.write_string(inner)
  sb.write_string("\"total\": ")
  sb.write_string(m.total.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"citation_scored_items\": ")
  sb.write_string(m.citation_scored_items.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"strict_pass_count\": ")
  sb.write_string(m.strict_pass_count.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"strict_pass_rate\": ")
  sb.write_string(jnum(m.strict_pass_rate))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"precision_mean\": ")
  sb.write_string(jnum(m.precision_mean))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"recall_mean\": ")
  sb.write_string(jnum(m.recall_mean))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"f1_mean\": ")
  sb.write_string(jnum(m.f1_mean))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"evidence_verified_total\": ")
  sb.write_string(m.evidence_verified_total.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"raw_citations_total\": ")
  sb.write_string(m.raw_citations_total.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"evidence_verifiable_rate\": ")
  sb.write_string(jopt_num(m.evidence_verifiable_rate))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"true_refusal_count\": ")
  sb.write_string(m.true_refusal_count.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"true_refusal_total\": ")
  sb.write_string(m.true_refusal_total.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"true_refusal_rate\": ")
  sb.write_string(jnum(m.true_refusal_rate))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"false_refusal_count\": ")
  sb.write_string(m.false_refusal_count.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"false_refusal_total\": ")
  sb.write_string(m.false_refusal_total.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"false_refusal_rate\": ")
  sb.write_string(jnum(m.false_refusal_rate))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"keyword_coverage_mean\": ")
  sb.write_string(jnum(m.keyword_coverage_mean))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"keyword_coverage_answerable_mean\": ")
  sb.write_string(jnum(m.keyword_coverage_answerable_mean))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"format_failure_count\": ")
  sb.write_string(m.format_failure_count.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"format_failure_rate\": ")
  sb.write_string(jnum(m.format_failure_rate))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"out_of_scope_total\": ")
  sb.write_string(m.out_of_scope_total.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"replay_miss_count\": ")
  sb.write_string(m.replay_miss_count.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"provider_error_count\": ")
  sb.write_string(m.provider_error_count.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"cassette_error_count\": ")
  sb.write_string(m.cassette_error_count.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"input_tokens_total\": ")
  sb.write_string(jopt_int(m.input_tokens_total))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"output_tokens_total\": ")
  sb.write_string(jopt_int(m.output_tokens_total))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"tokens_historical\": ")
  sb.write_string(jbool(m.tokens_historical))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"latency_p50_ms\": ")
  sb.write_string(m.latency_p50_ms.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"latency_p95_ms\": ")
  sb.write_string(m.latency_p95_ms.to_string())
  sb.write_string("\n")
  sb.write_string(indent)
  sb.write_string("}")
  sb.to_string()
}

///|
fn item_to_json(it : ItemResult, indent : String) -> String {
  let inner = indent + "  "
  let sb = StringBuilder()
  sb.write_string("{\n")
  sb.write_string(inner)
  sb.write_string("\"id\": ")
  sb.write_string(@llm.json_escape(it.id))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"category\": ")
  sb.write_string(@llm.json_escape(it.category))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"expect_answerable\": ")
  sb.write_string(jbool(it.expect_answerable))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"replay_miss\": ")
  sb.write_string(jbool(it.replay_miss))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"provider_error\": ")
  sb.write_string(jbool(it.provider_error))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"cassette_error\": ")
  sb.write_string(jbool(it.cassette_error))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"replay_key\": ")
  sb.write_string(@llm.json_escape(it.replay_key))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"format_ok\": ")
  sb.write_string(jbool(it.format_ok))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"model_refused\": ")
  sb.write_string(jbool(it.model_refused))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"final_refused\": ")
  sb.write_string(jbool(it.final_refused))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"refusal_reason\": ")
  sb.write_string(@llm.json_escape(it.refusal_reason))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"refusal_correct\": ")
  sb.write_string(jbool(it.refusal_correct))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"out_of_scope_count\": ")
  sb.write_string(it.out_of_scope_count.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"raw_citation_count\": ")
  sb.write_string(it.raw_citation_count.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"quote_verified_count\": ")
  sb.write_string(it.quote_verified_count.to_string())
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"valid_ids\": ")
  sb.write_string(jstr_array(it.valid_ids))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"expected_ids\": ")
  sb.write_string(jstr_array(it.expected_ids))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"precision\": ")
  sb.write_string(jnum(it.precision))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"recall\": ")
  sb.write_string(jnum(it.recall))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"f1\": ")
  sb.write_string(jnum(it.f1))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"keyword_coverage\": ")
  sb.write_string(jnum(it.keyword_coverage))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"strict_pass\": ")
  sb.write_string(jbool(it.strict_pass))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"answer\": ")
  sb.write_string(@llm.json_escape(it.answer))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"input_tokens\": ")
  sb.write_string(jopt_int(it.input_tokens))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"output_tokens\": ")
  sb.write_string(jopt_int(it.output_tokens))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"historical\": ")
  sb.write_string(jbool(it.historical))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"latency_ms\": ")
  sb.write_string(it.latency_ms.to_string())
  sb.write_string("\n")
  sb.write_string(indent)
  sb.write_string("}")
  sb.to_string()
}

///|
fn items_to_json(items : Array[ItemResult], indent : String) -> String {
  let sb = StringBuilder()
  sb.write_string("[\n")
  let inner = indent + "  "
  for i in 0..<items.length() {
    sb.write_string(inner)
    sb.write_string(item_to_json(items[i], inner))
    if i + 1 < items.length() {
      sb.write_char(',')
    }
    sb.write_char('\n')
  }
  sb.write_string(indent)
  sb.write_string("]")
  sb.to_string()
}

///|
fn group_to_json(g : GroupResult, indent : String) -> String {
  let inner = indent + "  "
  let sb = StringBuilder()
  sb.write_string("{\n")
  sb.write_string(inner)
  sb.write_string("\"group\": ")
  sb.write_string(@llm.json_escape(g.group))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"metrics\": ")
  sb.write_string(metrics_to_json(g.metrics, inner))
  sb.write_string(",\n")
  sb.write_string(inner)
  sb.write_string("\"items\": ")
  sb.write_string(items_to_json(g.items, inner))
  sb.write_string("\n")
  sb.write_string(indent)
  sb.write_string("}")
  sb.to_string()
}

///|
/// Machine-readable report JSON. Same object feeds eval.md (single source of truth).
pub fn report_to_json(r : EvalReport) -> String {
  let sb = StringBuilder()
  sb.write_string("{\n")
  sb.write_string("  \"model\": ")
  sb.write_string(@llm.json_escape(r.model))
  sb.write_string(",\n")
  sb.write_string("  \"b1_model\": ")
  sb.write_string(@llm.json_escape(r.b1_model))
  sb.write_string(",\n")
  sb.write_string("  \"top_k\": ")
  sb.write_string(r.top_k.to_string())
  sb.write_string(",\n")
  sb.write_string("  \"replay_mode\": ")
  sb.write_string(@llm.json_escape(r.replay_mode))
  sb.write_string(",\n")
  sb.write_string("  \"qa_count\": ")
  sb.write_string(r.qa_count.to_string())
  sb.write_string(",\n")
  sb.write_string("  \"manifest_chunking_version\": ")
  sb.write_string(@llm.json_escape(r.manifest_chunking_version))
  sb.write_string(",\n")
  sb.write_string("  \"manifest_chunk_manifest_sha256\": ")
  sb.write_string(@llm.json_escape(r.manifest_chunk_manifest_sha256))
  sb.write_string(",\n")
  sb.write_string("  \"gate_passed\": ")
  sb.write_string(jbool(r.gate_passed))
  sb.write_string(",\n")
  sb.write_string("  \"manifest_drift_detected\": ")
  sb.write_string(jbool(r.manifest_drift_detected))
  sb.write_string(",\n")
  sb.write_string("  \"redlines\": {\n")
  sb.write_string("    \"out_of_scope_citations\": ")
  sb.write_string(r.redlines.out_of_scope_citations.to_string())
  sb.write_string(",\n")
  sb.write_string("    \"format_failure_rate\": ")
  sb.write_string(jnum(r.redlines.format_failure_rate))
  sb.write_string(",\n")
  sb.write_string("    \"replay_misses\": ")
  sb.write_string(r.redlines.replay_misses.to_string())
  sb.write_string(",\n")
  sb.write_string("    \"provider_errors\": ")
  sb.write_string(r.redlines.provider_errors.to_string())
  sb.write_string(",\n")
  sb.write_string("    \"cassette_errors\": ")
  sb.write_string(r.redlines.cassette_errors.to_string())
  sb.write_string(",\n")
  sb.write_string("    \"manifest_drift\": ")
  sb.write_string(jbool(r.redlines.manifest_drift))
  sb.write_string(",\n")
  sb.write_string("    \"max_format_failure_rate\": ")
  sb.write_string(jnum(MAX_FORMAT_FAILURE_RATE))
  sb.write_string("\n  },\n")
  sb.write_string("  \"quality_gates\": {\n")
  sb.write_string("    \"strict_pass_rate\": ")
  sb.write_string(jnum(r.full.metrics.strict_pass_rate))
  sb.write_string(",\n")
  sb.write_string("    \"min_strict_pass_rate\": ")
  sb.write_string(jnum(MIN_STRICT_PASS_RATE))
  sb.write_string(",\n")
  sb.write_string("    \"answerable_keyword_coverage_mean\": ")
  sb.write_string(jnum(r.full.metrics.keyword_coverage_answerable_mean))
  sb.write_string(",\n")
  sb.write_string("    \"min_answerable_keyword_coverage\": ")
  sb.write_string(jnum(MIN_ANSWERABLE_KEYWORD_COVERAGE))
  sb.write_string(",\n")
  sb.write_string("    \"passed\": ")
  sb.write_string(jbool(quality_gates_pass(r.full.metrics)))
  sb.write_string("\n  },\n")
  sb.write_string("  \"groups\": {\n")
  sb.write_string("    \"full\": ")
  sb.write_string(group_to_json(r.full, "    "))
  sb.write_string(",\n")
  sb.write_string("    \"b0\": ")
  sb.write_string(group_to_json(r.b0, "    "))
  sb.write_string(",\n")
  sb.write_string("    \"b1\": ")
  sb.write_string(group_to_json(r.b1, "    "))
  sb.write_string(",\n")
  sb.write_string("    \"b2\": ")
  sb.write_string(group_to_json(r.b2, "    "))
  sb.write_string("\n  },\n")
  sb.write_string("  \"notes\": {\n")
  sb.write_string("    \"b1\": ")
  sb.write_string(@llm.json_escape(r.b1_note))
  sb.write_string(",\n")
  sb.write_string("    \"tokens\": \"replay mode reports historical token usage recorded in cassettes\",\n")
  sb.write_string("    \"latency\": \"replay latency includes local retrieval and verification overhead\",\n")
  sb.write_string("    \"citation_macro\": \"P/R/F1 macro means are over answerable items (A+B) only; refusal items are not mixed in\",\n")
  sb.write_string("    \"refusal_rates\": \"true refusal (C+D) and false refusal (A+B) are reported separately\",\n")
  sb.write_string("    \"provider_errors\": \"replay_misses counts missing cassettes only; provider/HTTP errors and corrupt/mismatched cassette errors are counted separately\"\n")
  sb.write_string("  }\n")
  sb.write_string("}\n")
  sb.to_string()
}

///|
fn pow10(digits : Int) -> Int {
  let mut p = 1
  for _ in 0..<digits {
    p *= 10
  }
  p
}

///|
fn fmt_fixed(d : Double, digits : Int) -> String {
  let scale = pow10(digits)
  let neg = d < 0.0
  let v = if neg { -d } else { d }
  let scaled = (v * scale.to_double() + 0.5).to_int()
  let ip = scaled / scale
  let mut frac = scaled % scale
  let sb = StringBuilder()
  if neg && (ip != 0 || frac != 0) {
    sb.write_char('-')
  }
  sb.write_string(ip.to_string())
  if digits > 0 {
    sb.write_char('.')
    let mut div = scale / 10
    while div > 0 {
      let digit = frac / div
      sb.write_char(Int::unsafe_to_char(48 + digit))
      frac = frac % div
      div = div / 10
    }
  }
  sb.to_string()
}

///|
fn fmt_pct(d : Double) -> String {
  fmt_fixed(d * 100.0, 1) + "%"
}

///|
fn fmt_opt_pct(d : Double?) -> String {
  match d {
    Some(v) => fmt_pct(v)
    None => "n/a（无引用）"
  }
}

///|
fn fmt_tokens(m : GroupMetrics) -> String {
  match (m.input_tokens_total, m.output_tokens_total) {
    (None, None) => "n/a"
    (a, b) => {
      let ins = jopt_int(a)
      let outs = jopt_int(b)
      let suffix = if m.tokens_historical { " (historical)" } else { "" }
      ins + "/" + outs + suffix
    }
  }
}

///|
fn group_row(g : GroupResult) -> String {
  let m = g.metrics
  "| " +
  g.group +
  " | " +
  m.strict_pass_count.to_string() +
  "/" +
  m.total.to_string() +
  " (" +
  fmt_pct(m.strict_pass_rate) +
  ") | " +
  fmt_fixed(m.precision_mean, 3) +
  " | " +
  fmt_fixed(m.recall_mean, 3) +
  " | " +
  fmt_fixed(m.f1_mean, 3) +
  " | " +
  fmt_opt_pct(m.evidence_verifiable_rate) +
  " | " +
  fmt_pct(m.true_refusal_rate) +
  " (" +
  m.true_refusal_count.to_string() +
  "/" +
  m.true_refusal_total.to_string() +
  ") | " +
  fmt_pct(m.false_refusal_rate) +
  " (" +
  m.false_refusal_count.to_string() +
  "/" +
  m.false_refusal_total.to_string() +
  ") | " +
  fmt_pct(m.keyword_coverage_mean) +
  " | " +
  fmt_pct(m.keyword_coverage_answerable_mean) +
  " | " +
  fmt_pct(m.format_failure_rate) +
  " | " +
  m.out_of_scope_total.to_string() +
  " | " +
  m.replay_miss_count.to_string() +
  " | " +
  m.provider_error_count.to_string() +
  " | " +
  m.cassette_error_count.to_string() +
  " | " +
  m.latency_p50_ms.to_string() +
  " | " +
  m.latency_p95_ms.to_string() +
  " | " +
  fmt_tokens(m) +
  " |"
}

///|
pub fn report_to_markdown(r : EvalReport) -> String {
  let sb = StringBuilder()
  sb.write_string("# kb-qa evaluation report\n\n")
  sb.write_string("- model: `")
  sb.write_string(r.model)
  sb.write_string("`\n")
  sb.write_string("- B1 raw model: `")
  sb.write_string(r.b1_model)
  sb.write_string("`\n")
  sb.write_string("- replay mode: `")
  sb.write_string(r.replay_mode)
  sb.write_string("`")
  let mode_note = if r.replay_mode == "strict" || r.replay_mode == "replay-record" {
    " (offline cassettes; no network or API key for strict replay)"
  } else if r.replay_mode == "record" {
    " (fill-missing record mode; existing cassettes reused, missing keys requested from live)"
  } else if r.replay_mode == "live" {
    " (live network calls; not reproducible offline)"
  } else {
    ""
  }
  sb.write_string(mode_note)
  sb.write_string("\n")
  sb.write_string("- top_k: ")
  sb.write_string(r.top_k.to_string())
  sb.write_string("\n")
  sb.write_string("- QA items: ")
  sb.write_string(r.qa_count.to_string())
  sb.write_string("\n")
  sb.write_string("- manifest chunking_version: `")
  sb.write_string(r.manifest_chunking_version)
  sb.write_string("`\n")
  sb.write_string("- manifest chunk_manifest_sha256: `")
  sb.write_string(r.manifest_chunk_manifest_sha256)
  sb.write_string("`\n")
  sb.write_string("- gate_passed: **")
  sb.write_string(jbool(r.gate_passed))
  sb.write_string("**\n\n")
  sb.write_string("## Redline gates\n\n")
  sb.write_string("| gate | observed | threshold | pass |\n|---|---|---|---|\n")
  sb.write_string(
    "| out-of-scope citations (full) | " +
    r.redlines.out_of_scope_citations.to_string() +
    " | == 0 | " +
    jbool(r.redlines.out_of_scope_citations == 0) +
    " |\n",
  )
  sb.write_string(
    "| format failure rate (full) | " +
    fmt_pct(r.redlines.format_failure_rate) +
    " | <= " +
    fmt_pct(MAX_FORMAT_FAILURE_RATE) +
    " | " +
    jbool(r.redlines.format_failure_rate <= MAX_FORMAT_FAILURE_RATE) +
    " |\n",
  )
  sb.write_string(
    "| replay misses (all groups) | " +
    r.redlines.replay_misses.to_string() +
    " | == 0 | " +
    jbool(r.redlines.replay_misses == 0) +
    " |\n",
  )
  sb.write_string(
    "| provider errors (all groups) | " +
    r.redlines.provider_errors.to_string() +
    " | == 0 | " +
    jbool(r.redlines.provider_errors == 0) +
    " |\n",
  )
  sb.write_string(
    "| cassette errors (all groups) | " +
    r.redlines.cassette_errors.to_string() +
    " | == 0 | " +
    jbool(r.redlines.cassette_errors == 0) +
    " |\n",
  )
  sb.write_string(
    "| manifest drift | " +
    (if r.redlines.manifest_drift { "detected" } else { "none" }) +
    " | none | " +
    jbool(!r.redlines.manifest_drift) +
    " |\n\n",
  )
  sb.write_string("## Quality gates (full pipeline)\n\n")
  sb.write_string("| gate | observed | threshold | pass |\n|---|---|---|---|\n")
  sb.write_string(
    "| strict pass rate (full) | " +
    fmt_pct(r.full.metrics.strict_pass_rate) +
    " | >= " +
    fmt_pct(MIN_STRICT_PASS_RATE) +
    " | " +
    jbool(r.full.metrics.strict_pass_rate >= MIN_STRICT_PASS_RATE) +
    " |\n",
  )
  sb.write_string(
    "| answerable keyword coverage (A+B, full) | " +
    fmt_pct(r.full.metrics.keyword_coverage_answerable_mean) +
    " | >= " +
    fmt_pct(MIN_ANSWERABLE_KEYWORD_COVERAGE) +
    " | " +
    jbool(r.full.metrics.keyword_coverage_answerable_mean >= MIN_ANSWERABLE_KEYWORD_COVERAGE) +
    " |\n\n",
  )
  sb.write_string("## Quality metrics and ablations\n\n")
  sb.write_string(
    "| group | strict pass | P (macro) | R (macro) | F1 (macro) | evidence verifiable | true refusal (C+D) | false refusal (A+B) | keyword coverage (all) | keyword coverage (A+B) | format fail | out-of-scope | replay miss | provider err | cassette err | p50 ms | p95 ms | tokens in/out |\n",
  )
  sb.write_string(
    "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n",
  )
  sb.write_string(group_row(r.full) + "\n")
  sb.write_string(group_row(r.b0) + "\n")
  sb.write_string(group_row(r.b1) + "\n")
  sb.write_string(group_row(r.b2) + "\n")
  sb.write_string("\n")
  sb.write_string("Notes:\n\n")
  sb.write_string("- " + r.b1_note + ".\n")
  sb.write_string("- true refusal rate (C+D) and false refusal rate (A+B) are reported separately, never merged.\n")
  sb.write_string("- P/R/F1 macro means are computed over answerable items (A+B) only; refusal items are not mixed in.\n")
  sb.write_string("- Replay token counts are historical values recorded in cassettes; latency includes local retrieval and verification overhead.\n")
  sb.write_string("- Evidence verifiable rate denominator is zero -> n/a (no citations), never faked as 1.0.\n")
  sb.write_string("- keyword coverage (all) includes refusal categories whose empty keywords are vacuously 1.0; the quality gate uses answerable-only (A+B) keyword coverage.\n")
  sb.write_string("- Replay misses (missing cassettes), provider errors (live/record HTTP/API failures), and cassette errors (corrupt or key-mismatched local cassette files) are reported separately; none is counted as correct refusal, strict pass, format failure, or false refusal.\n")
  sb.write_string("- B2 treats whole documents as retrieval/prompt units (doc-level citation ids), so chunk-level expected ids do not match.\n")
  sb.to_string()
}

///|
test "fixed formatting helper" {
  assert_eq(fmt_fixed(0.667, 3), "0.667")
  assert_eq(fmt_fixed(1.0, 1), "1.0")
  assert_eq(fmt_pct(0.05), "5.0%")
  assert_eq(fmt_opt_pct(None), "n/a（无引用）")
}

///|
test "report json and markdown share the same report" {
  let empty_items : Array[ItemResult] = []
  let m = aggregate_items(empty_items)
  let g = GroupResult::{ group: "full", metrics: m, items: empty_items }
  let status = RedlineStatus::{
    out_of_scope_citations: 0,
    format_failure_rate: 0.0,
    replay_misses: 0,
    provider_errors: 0,
    cassette_errors: 0,
    manifest_drift: false,
  }
  let r = EvalReport::{
    model: "m",
    b1_model: "m-raw",
    top_k: 4,
    replay_mode: "strict",
    qa_count: 0,
    manifest_chunking_version: "v1",
    manifest_chunk_manifest_sha256: "abc",
    full: g,
    b0: g,
    b1: g,
    b2: g,
    redlines: status,
    gate_passed: true,
    manifest_drift_detected: false,
    b1_note: "note",
  }
  let json = report_to_json(r)
  let md = report_to_markdown(r)
  assert_true(json.contains("\"gate_passed\": true"))
  assert_true(json.contains("\"groups\""))
  assert_true(md.contains("## Redline gates"))
  assert_true(md.contains("| full |"))
}

///|
test "report exposes answerable keyword mean and quality gates" {
  let item_ans = QAItem::{
    id: "A-1", question: "q", expect_answerable: true,
    expect_citations: ["a.md#0"], keywords: ["周二", "10:00"], category: "A",
  }
  let a = score_item("full", item_ans, false, "k", true, false, false, "", 0, 1, 1, ["a.md#0"], "发布", None, None, true, 1)
  let m = aggregate_items([a])
  let g = GroupResult::{ group: "full", metrics: m, items: [a] }
  let status = RedlineStatus::{
    out_of_scope_citations: 0,
    format_failure_rate: 0.0,
    replay_misses: 0,
    provider_errors: 0,
    cassette_errors: 0,
    manifest_drift: false,
  }
  let r = EvalReport::{
    model: "m",
    b1_model: "m-raw",
    top_k: 4,
    replay_mode: "strict",
    qa_count: 1,
    manifest_chunking_version: "v3",
    manifest_chunk_manifest_sha256: "abc",
    full: g,
    b0: g,
    b1: g,
    b2: g,
    redlines: status,
    gate_passed: false,
    manifest_drift_detected: false,
    b1_note: "note",
  }
  let json = report_to_json(r)
  assert_true(json.contains("\"keyword_coverage_answerable_mean\": 0"))
  assert_true(json.contains("\"quality_gates\""))
  assert_true(json.contains("\"passed\": false"))
  let md = report_to_markdown(r)
  assert_true(md.contains("## Quality gates"))
  assert_true(md.contains("keyword coverage (A+B)"))
}
