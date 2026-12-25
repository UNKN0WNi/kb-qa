///|
#derive(Debug, Eq)
pub enum GateKind {
  FormatGate
  ExistenceGate
  EvidenceGate
  SupportGate
}

///|
pub struct Citation {
  id : String
  quote : String
}

///|
pub struct ModelOutput {
  refuse : Bool
  answer : String
  citations : Array[Citation]
}

///|
/// Evaluation and runtime differ only on out-of-scope degradation:
/// - strict eval: out-of-scope is a redline and never hidden by degradation;
/// - `kb ask` runtime UX: degrade an out-of-scope answer into a refusal with notice.
pub struct VerificationPolicy {
  degrade_out_of_scope : Bool
  format_failure_is_refusal : Bool
  minimum_valid_citations : Int
}

///|
pub fn strict_eval_policy() -> VerificationPolicy {
  VerificationPolicy::{
    degrade_out_of_scope: false,
    format_failure_is_refusal: true,
    minimum_valid_citations: 1,
  }
}

///|
pub fn runtime_ask_policy() -> VerificationPolicy {
  VerificationPolicy::{
    degrade_out_of_scope: true,
    format_failure_is_refusal: true,
    minimum_valid_citations: 1,
  }
}

///|
/// Gate 4: after invalid quotes are discarded, zero valid citations forces refusal.
pub fn passes_support_gate(valid_citation_count : Int) -> Bool {
  valid_citation_count >= 1
}

///|
pub fn module_summary() -> String {
  "verify: 4 gates (format/existence/evidence/support); eval redline != runtime degrade"
}

///|
test "eval policy never hides out-of-scope citations" {
  assert_eq(strict_eval_policy().degrade_out_of_scope, false)
  assert_true(runtime_ask_policy().degrade_out_of_scope)
  assert_eq(passes_support_gate(0), false)
  assert_true(passes_support_gate(1))
  assert_eq(strict_eval_policy().format_failure_is_refusal, true)
  assert_eq(strict_eval_policy().minimum_valid_citations, 1)
  let gates = [FormatGate, ExistenceGate, EvidenceGate, SupportGate]
  assert_eq(gates.length(), 4)
  let output = ModelOutput::{
    refuse: false,
    answer: "周二或周四发布",
    citations: [Citation::{ id: "docs/deploy.md#0", quote: "周二、周四" }],
  }
  assert_eq(output.citations.length(), 1)
  assert_eq(output.citations[0].id, "docs/deploy.md#0")
  assert_true(output.citations[0].quote.length() > 0)
  assert_true(output.answer.length() > 0)
  assert_eq(output.refuse, false)
}
///|
/// Retrieval context visible to the model: logical id -> chunk original text.
pub(all) struct RetrievalContext {
  id : String
  content : String
}

///|
pub enum ParseResult {
  Parsed(ModelOutput)
  FormatError(String)
}

///|
fn json_object_exact_keys(j : Json, expected : Array[String]) -> Map[String, Json]? {
  match j {
    Object(m) => {
      if m.length() != expected.length() {
        return None
      }
      for k in expected {
        if m.get(k) is None {
          return None
        }
      }
      Some(m)
    }
    _ => None
  }
}

///|
/// Gate 1 strict parser: no code fences, no surrounding prose, no unknown keys,
/// duplicated keys rejected, refuse=true with citations is a format error.
pub fn parse_model_output(raw : String) -> ParseResult {
  let trimmed = raw.trim()
  if trimmed.is_empty() {
    return FormatError("empty output")
  }
  let parsed = @json.parse(trimmed, reject_duplicate_keys=true) catch {
    _ => return FormatError("output is not a single strict JSON object")
  }
  let obj = match json_object_exact_keys(parsed, ["refuse", "answer", "citations"]) {
    Some(m) => m
    None => return FormatError("top-level must have exactly refuse, answer, citations")
  }
  let refuse = match obj.get("refuse") {
    Some(True) => true
    Some(False) => false
    _ => return FormatError("refuse must be a boolean")
  }
  let answer = match obj.get("answer") {
    Some(String(s)) => s
    _ => return FormatError("answer must be a string")
  }
  let arr = match obj.get("citations") {
    Some(Array(a)) => a
    _ => return FormatError("citations must be an array")
  }
  let citations : Array[Citation] = []
  for item in arr {
    let m = match json_object_exact_keys(item, ["id", "quote"]) {
      Some(m) => m
      None => return FormatError("each citation must have exactly id and quote")
    }
    let id = match m.get("id") {
      Some(String(s)) => s
      _ => return FormatError("citation.id must be a string")
    }
    let quote = match m.get("quote") {
      Some(String(s)) => s
      _ => return FormatError("citation.quote must be a string")
    }
    citations.push(Citation::{ id, quote })
  }
  if refuse && citations.length() > 0 {
    return FormatError("refuse=true requires citations=[]")
  }
  Parsed(ModelOutput::{ refuse, answer, citations })
}

///|
fn is_combining_mark(ch : Char) -> Bool {
  ch >= '\u{0300}' && ch <= '\u{036F}'
}

///|
fn compose_pair(base : Char, mark : Char) -> Char? {
  match (base, mark) {
    ('a', '\u{0301}') => Some('á')
    ('e', '\u{0301}') => Some('é')
    ('i', '\u{0301}') => Some('í')
    ('o', '\u{0301}') => Some('ó')
    ('u', '\u{0301}') => Some('ú')
    ('y', '\u{0301}') => Some('ý')
    ('c', '\u{0301}') => Some('ć')
    ('n', '\u{0301}') => Some('ń')
    ('s', '\u{0301}') => Some('ś')
    ('z', '\u{0301}') => Some('ź')
    ('l', '\u{0301}') => Some('ĺ')
    ('r', '\u{0301}') => Some('ŕ')
    ('A', '\u{0301}') => Some('Á')
    ('E', '\u{0301}') => Some('É')
    ('I', '\u{0301}') => Some('Í')
    ('O', '\u{0301}') => Some('Ó')
    ('U', '\u{0301}') => Some('Ú')
    ('Y', '\u{0301}') => Some('Ý')
    ('C', '\u{0301}') => Some('Ć')
    ('N', '\u{0301}') => Some('Ń')
    ('S', '\u{0301}') => Some('Ś')
    ('Z', '\u{0301}') => Some('Ź')
    ('a', '\u{0300}') => Some('à')
    ('e', '\u{0300}') => Some('è')
    ('i', '\u{0300}') => Some('ì')
    ('o', '\u{0300}') => Some('ò')
    ('u', '\u{0300}') => Some('ù')
    ('A', '\u{0300}') => Some('À')
    ('E', '\u{0300}') => Some('È')
    ('I', '\u{0300}') => Some('Ì')
    ('O', '\u{0300}') => Some('Ò')
    ('U', '\u{0300}') => Some('Ù')
    ('a', '\u{0302}') => Some('â')
    ('e', '\u{0302}') => Some('ê')
    ('i', '\u{0302}') => Some('î')
    ('o', '\u{0302}') => Some('ô')
    ('u', '\u{0302}') => Some('û')
    ('A', '\u{0302}') => Some('Â')
    ('E', '\u{0302}') => Some('Ê')
    ('I', '\u{0302}') => Some('Î')
    ('O', '\u{0302}') => Some('Ô')
    ('U', '\u{0302}') => Some('Û')
    ('a', '\u{0303}') => Some('ã')
    ('n', '\u{0303}') => Some('ñ')
    ('o', '\u{0303}') => Some('õ')
    ('A', '\u{0303}') => Some('Ã')
    ('N', '\u{0303}') => Some('Ñ')
    ('O', '\u{0303}') => Some('Õ')
    ('a', '\u{0308}') => Some('ä')
    ('e', '\u{0308}') => Some('ë')
    ('i', '\u{0308}') => Some('ï')
    ('o', '\u{0308}') => Some('ö')
    ('u', '\u{0308}') => Some('ü')
    ('y', '\u{0308}') => Some('ÿ')
    ('A', '\u{0308}') => Some('Ä')
    ('E', '\u{0308}') => Some('Ë')
    ('I', '\u{0308}') => Some('Ï')
    ('O', '\u{0308}') => Some('Ö')
    ('U', '\u{0308}') => Some('Ü')
    ('Y', '\u{0308}') => Some('Ÿ')
    ('a', '\u{030A}') => Some('å')
    ('A', '\u{030A}') => Some('Å')
    ('c', '\u{0327}') => Some('ç')
    ('C', '\u{0327}') => Some('Ç')
    ('c', '\u{030C}') => Some('č')
    ('s', '\u{030C}') => Some('š')
    ('z', '\u{030C}') => Some('ž')
    ('r', '\u{030C}') => Some('ř')
    ('e', '\u{030C}') => Some('ě')
    ('n', '\u{030C}') => Some('ň')
    ('d', '\u{030C}') => Some('ď')
    ('t', '\u{030C}') => Some('ť')
    ('l', '\u{030C}') => Some('ľ')
    ('C', '\u{030C}') => Some('Č')
    ('S', '\u{030C}') => Some('Š')
    ('Z', '\u{030C}') => Some('Ž')
    ('R', '\u{030C}') => Some('Ř')
    ('E', '\u{030C}') => Some('Ě')
    ('N', '\u{030C}') => Some('Ň')
    ('a', '\u{0304}') => Some('ā')
    ('e', '\u{0304}') => Some('ē')
    ('i', '\u{0304}') => Some('ī')
    ('o', '\u{0304}') => Some('ō')
    ('u', '\u{0304}') => Some('ū')
    ('a', '\u{0306}') => Some('ă')
    ('g', '\u{0306}') => Some('ğ')
    ('e', '\u{0306}') => Some('ĕ')
    ('a', '\u{0328}') => Some('ą')
    ('e', '\u{0328}') => Some('ę')
    ('i', '\u{0328}') => Some('į')
    ('u', '\u{0328}') => Some('ų')
    ('z', '\u{0307}') => Some('ż')
    ('c', '\u{0307}') => Some('ċ')
    ('e', '\u{0307}') => Some('ė')
    ('g', '\u{0307}') => Some('ġ')
    ('I', '\u{0307}') => Some('İ')
    _ => None
  }
}

///|
/// Canonical composition for combining marks used by Latin text (plus passthrough
/// for already-composed text). Independent of platform locale APIs.
fn nfc_compose(s : String) -> String {
  let chars = s.to_array()
  let out : Array[Char] = []
  let mut i = 0
  while i < chars.length() {
    let ch = chars[i]
    if i + 1 < chars.length() && is_combining_mark(chars[i + 1]) {
      match compose_pair(ch, chars[i + 1]) {
        Some(composed) => {
          out.push(composed)
          i += 2
          continue
        }
        None => ()
      }
    }
    out.push(ch)
    i += 1
  }
  String::from_array(out)
}

///|
fn map_quote_char(ch : Char) -> Char {
  if ch == '“' ||
    ch == '”' ||
    ch == '„' ||
    ch == '‟' ||
    ch == '«' ||
    ch == '»' ||
    ch == '‹' ||
    ch == '›' ||
    ch == '＂' ||
    ch == '〝' ||
    ch == '〞' {
    '"'
  } else if ch == '‘' ||
    ch == '’' ||
    ch == '‚' ||
    ch == '‛' ||
    ch == '＇' {
    '\''
  } else {
    ch
  }
}

///|
fn is_quote_ws(ch : Char) -> Bool {
  ch == ' ' ||
  ch == '\t' ||
  ch == '\n' ||
  ch == '\r' ||
  ch == '\u{000B}' ||
  ch == '\u{000C}' ||
  ch == '\u{00A0}' ||
  ch == '\u{3000}'
}

///|
/// Quote normalization (locale independent):
/// 1. canonical composition (NFC for common Latin marks);
/// 2. newlines unified to '\n';
/// 3. quote-like characters unified;
/// 4. whitespace runs collapsed to a single ASCII space;
/// 5. leading/trailing whitespace removed.
pub fn normalize_quote(s : String) -> String {
  let chars = s.to_array()
  let nl = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    let ch = chars[i]
    if ch == '\r' {
      if i + 1 < chars.length() && chars[i + 1] == '\n' {
        i += 1
      }
      nl.write_char('\n')
    } else {
      nl.write_char(ch)
    }
    i += 1
  }
  let composed = nfc_compose(nl.to_string())
  let sb = StringBuilder()
  let mut pending_space = false
  let mut wrote = false
  for ch in composed.to_array() {
    let mapped = map_quote_char(ch)
    if is_quote_ws(mapped) {
      if wrote {
        pending_space = true
      }
    } else {
      if pending_space {
        sb.write_char(' ')
        pending_space = false
      }
      sb.write_char(mapped)
      wrote = true
    }
  }
  sb.to_string()
}

///|
/// Minimum evidence length (Unicode code points after normalization). Prevents
/// single-character quotes such as "的" from passing the evidence gate.
pub const MIN_QUOTE_CODEPOINTS : Int = 8

///|
/// Gate 3 evidence check: normalized quote must be at least
/// `MIN_QUOTE_CODEPOINTS` code points and a substring of the normalized chunk.
pub fn quote_matches(content : String, quote : String) -> Bool {
  let q = normalize_quote(quote)
  if q.is_empty() || q.to_array().length() < MIN_QUOTE_CODEPOINTS {
    return false
  }
  let c = normalize_quote(content)
  c.contains(q)
}

///|
pub struct CitationCheck {
  id : String
  quote : String
  in_scope : Bool
  quote_verified : Bool
  valid : Bool
}

///|
pub struct CitationAudit {
  checks : Array[CitationCheck]
  raw_count : Int
  out_of_scope_count : Int
  quote_verified_count : Int
  valid_ids : Array[String]
}

///|
/// Runs gates 2 (existence) and 3 (evidence) over raw citations.
pub fn audit_citations(
  citations : Array[Citation],
  candidates : Array[RetrievalContext],
) -> CitationAudit {
  let content_by_id : Map[String, String] = Map([])
  for c in candidates {
    content_by_id[c.id] = c.content
  }
  let checks : Array[CitationCheck] = []
  let valid_ids : Array[String] = []
  let mut out_of_scope_count = 0
  let mut quote_verified_count = 0
  for cit in citations {
    match content_by_id.get(cit.id) {
      Some(content) => {
        let verified = quote_matches(content, cit.quote)
        let valid = verified
        if verified {
          quote_verified_count += 1
        }
        if valid && !valid_ids.contains(cit.id) {
          valid_ids.push(cit.id)
        }
        checks.push(CitationCheck::{
          id: cit.id,
          quote: cit.quote,
          in_scope: true,
          quote_verified: verified,
          valid,
        })
      }
      None => {
        out_of_scope_count += 1
        checks.push(CitationCheck::{
          id: cit.id,
          quote: cit.quote,
          in_scope: false,
          quote_verified: false,
          valid: false,
        })
      }
    }
  }
  CitationAudit::{
    checks,
    raw_count: citations.length(),
    out_of_scope_count,
    quote_verified_count,
    valid_ids,
  }
}

///|
pub struct VerificationResult {
  format_ok : Bool
  format_error : String
  model_refused : Bool
  final_refused : Bool
  refusal_reason : String
  answer : String
  raw_citation_count : Int
  out_of_scope_count : Int
  quote_verified_count : Int
  valid_citation_ids : Array[String]
  checks : Array[CitationCheck]
  degraded_out_of_scope : Bool
  support_failed : Bool
}

///|
fn empty_verification(
  format_ok : Bool,
  format_error : String,
  force_refusal : Bool,
) -> VerificationResult {
  let final_refused = if format_ok { false } else { force_refusal }
  let reason = if format_ok {
    ""
  } else if final_refused {
    "format_gate: " + format_error
  } else {
    "format_error: " + format_error
  }
  VerificationResult::{
    format_ok,
    format_error,
    model_refused: false,
    final_refused,
    refusal_reason: reason,
    answer: "",
    raw_citation_count: 0,
    out_of_scope_count: 0,
    quote_verified_count: 0,
    valid_citation_ids: [],
    checks: [],
    degraded_out_of_scope: false,
    support_failed: false,
  }
}

///|
/// Four gates: format -> existence -> evidence -> support, with policy deciding
/// whether out-of-scope cites degrade at runtime (strict eval never degrades).
pub fn verify_model_output(
  raw : String,
  candidates : Array[RetrievalContext],
  policy : VerificationPolicy,
) -> VerificationResult {
  let output = match parse_model_output(raw) {
    Parsed(o) => o
    FormatError(msg) =>
      return empty_verification(false, msg, policy.format_failure_is_refusal)
  }
  let audit = audit_citations(output.citations, candidates)
  let mut final_refused = false
  let mut reason = ""
  let mut degraded = false
  let mut support_failed = false
  if output.refuse {
    final_refused = true
    reason = "model_refused"
  } else if policy.degrade_out_of_scope && audit.out_of_scope_count > 0 {
    final_refused = true
    degraded = true
    reason = "degraded_out_of_scope"
  } else if audit.valid_ids.length() < policy.minimum_valid_citations {
    final_refused = true
    support_failed = true
    reason = "support_gate"
  }
  VerificationResult::{
    format_ok: true,
    format_error: "",
    model_refused: output.refuse,
    final_refused,
    refusal_reason: reason,
    answer: output.answer,
    raw_citation_count: audit.raw_count,
    out_of_scope_count: audit.out_of_scope_count,
    quote_verified_count: audit.quote_verified_count,
    valid_citation_ids: audit.valid_ids,
    checks: audit.checks,
    degraded_out_of_scope: degraded,
    support_failed,
  }
}

///|
test "quote normalization handles whitespace, quotes, and nfc" {
  assert_eq(normalize_quote("  周一\r\n\t发布  “窗口” "), "周一 发布 \"窗口\"")
  assert_eq(normalize_quote("cafe\u{0301}"), "café")
  assert_eq(normalize_quote("‘单引号’"), "'单引号'")
}

///|
test "quote evidence requires non-empty normalized substring" {
  let content = "常规版本只允许在每周二、周四的 10:00–11:30 发布。"
  assert_true(quote_matches(content, "每周二、周四的 10:00–11:30"))
  assert_true(quote_matches(content, "  常规版本只允许在每周二 "))
  assert_eq(quote_matches(content, ""), false)
  assert_eq(quote_matches(content, "   "), false)
  assert_eq(quote_matches(content, "每周三"), false)
  // too short even if it is a substring
  assert_eq(quote_matches(content, "的"), false)
  assert_eq(quote_matches(content, "每周二"), false)
}

///|
test "strict parser rejects fences, extra fields, and refuse with citations" {
  let good = "{\"refuse\":false,\"answer\":\"周二\",\"citations\":[{\"id\":\"a.md#0\",\"quote\":\"周二\"}]}"
  match parse_model_output(good) {
    Parsed(o) => {
      assert_eq(o.refuse, false)
      assert_eq(o.citations.length(), 1)
    }
    _ => assert_true(false)
  }
  let fenced = "```json\n" + good + "\n```"
  assert_true(parse_model_output(fenced) is FormatError(_))
  let extra = "{\"refuse\":false,\"answer\":\"x\",\"citations\":[],\"extra\":1}"
  assert_true(parse_model_output(extra) is FormatError(_))
  let bad_refuse = "{\"refuse\":true,\"answer\":\"\",\"citations\":[{\"id\":\"a#0\",\"quote\":\"x\"}]}"
  assert_true(parse_model_output(bad_refuse) is FormatError(_))
  let bad_type = "{\"refuse\":\"false\",\"answer\":\"x\",\"citations\":[]}"
  assert_true(parse_model_output(bad_type) is FormatError(_))
}

///|
test "verification gates: out-of-scope, fake quote, support fallback" {
  let cands = [
    RetrievalContext::{ id: "a.md#0", content: "发布窗口在周二，灰度指标为 0.5%。" },
  ]
  let raw_out = "{\"refuse\":false,\"answer\":\"周二\",\"citations\":[{\"id\":\"b.md#1\",\"quote\":\"周二\"}]}"
  let r = verify_model_output(raw_out, cands, strict_eval_policy())
  assert_eq(r.format_ok, true)
  assert_eq(r.out_of_scope_count, 1)
  assert_eq(r.valid_citation_ids.length(), 0)
  assert_eq(r.support_failed, true)
  assert_eq(r.final_refused, true)
  assert_eq(r.degraded_out_of_scope, false)
  let raw_runtime = "{\"refuse\":false,\"answer\":\"周二\",\"citations\":[{\"id\":\"a.md#0\",\"quote\":\"周二\"},{\"id\":\"b.md#1\",\"quote\":\"周二\"}]}"
  let rr = verify_model_output(raw_runtime, cands, runtime_ask_policy())
  assert_eq(rr.out_of_scope_count, 1)
  assert_eq(rr.final_refused, true)
  assert_eq(rr.degraded_out_of_scope, true)
  let raw_fake = "{\"refuse\":false,\"answer\":\"周二\",\"citations\":[{\"id\":\"a.md#0\",\"quote\":\"周三\"}]}"
  let rf = verify_model_output(raw_fake, cands, strict_eval_policy())
  assert_eq(rf.quote_verified_count, 0)
  assert_eq(rf.valid_citation_ids.length(), 0)
  assert_eq(rf.final_refused, true)
  let raw_ok = "{\"refuse\":false,\"answer\":\"周二\",\"citations\":[{\"id\":\"a.md#0\",\"quote\":\"发布窗口在周二，灰度指标为 0.5%\"}]}"
  let ro = verify_model_output(raw_ok, cands, strict_eval_policy())
  assert_eq(ro.final_refused, false)
  assert_eq(ro.valid_citation_ids.length(), 1)
  let short_quote = "{\"refuse\":false,\"answer\":\"周二\",\"citations\":[{\"id\":\"a.md#0\",\"quote\":\"的\"}]}"
  let rs = verify_model_output(short_quote, cands, strict_eval_policy())
  assert_eq(rs.quote_verified_count, 0)
  assert_eq(rs.final_refused, true)
  let strict_two = VerificationPolicy::{
    degrade_out_of_scope: false,
    format_failure_is_refusal: true,
    minimum_valid_citations: 2,
  }
  let r2 = verify_model_output(raw_ok, cands, strict_two)
  assert_eq(r2.support_failed, true)
  assert_eq(r2.final_refused, true)
  let lax_format = VerificationPolicy::{
    degrade_out_of_scope: false,
    format_failure_is_refusal: false,
    minimum_valid_citations: 1,
  }
  let rf2 = verify_model_output("not json", cands, lax_format)
  assert_eq(rf2.format_ok, false)
  assert_eq(rf2.final_refused, false)
  let raw_bad = "not json"
  let rb = verify_model_output(raw_bad, cands, strict_eval_policy())
  assert_eq(rb.format_ok, false)
  assert_eq(rb.final_refused, true)
  assert_true(rb.refusal_reason.has_prefix("format_gate"))
}
