///|
/// One evaluation question row (fixtures/qa.jsonl contract).
pub struct QAItem {
  id : String
  question : String
  expect_answerable : Bool
  expect_citations : Array[String]
  keywords : Array[String]
  category : String
}

///|
fn is_logical_citation_id(s : String) -> Bool {
  let chars = s.to_array()
  let mut hash_pos = -1
  for i in 0..<chars.length() {
    if chars[i] == '#' {
      hash_pos = i
    }
  }
  if hash_pos <= 0 || hash_pos >= chars.length() - 1 {
    return false
  }
  let mut i = hash_pos + 1
  while i < chars.length() {
    let c = chars[i]
    if c < '0' || c > '9' {
      return false
    }
    i += 1
  }
  true
}

///|
fn qa_string(map : Map[String, Json], key : String) -> String? {
  match map.get(key) {
    Some(String(s)) => Some(s)
    _ => None
  }
}

///|
fn parse_qa_row(line : String, line_no : Int) -> QAItem raise EvalError {
  let at = "qa line " + line_no.to_string()
  let parsed = @json.parse(line, reject_duplicate_keys=true) catch {
    _ => raise EvalDataError(at + ": invalid JSON")
  }
  let obj = match parsed {
    Object(m) => m
    _ => raise EvalDataError(at + ": row must be an object")
  }
  let required = ["id", "question", "expect_answerable", "expect_citations", "keywords", "category"]
  if obj.length() != required.length() {
    raise EvalDataError(at + ": keys must be exactly the 6 QA fields")
  }
  for k in required {
    match obj.get(k) {
      None => raise EvalDataError(at + ": missing key " + k)
      _ => ()
    }
  }
  let id = match qa_string(obj, "id") {
    Some(s) if !s.trim().is_empty() => s
    _ => raise EvalDataError(at + ": id must be a non-empty string")
  }
  let question = match qa_string(obj, "question") {
    Some(s) if !s.trim().is_empty() => s
    _ => raise EvalDataError(at + ": question must be a non-empty string")
  }
  let expect_answerable = match obj.get("expect_answerable") {
    Some(True) => true
    Some(False) => false
    _ => raise EvalDataError(at + ": expect_answerable must be a boolean")
  }
  let expect_citations = match obj.get("expect_citations") {
    Some(Array(arr)) => {
      let out : Array[String] = []
      for item in arr {
        match item {
          String(s) => out.push(s)
          _ => raise EvalDataError(at + ": expect_citations must be strings")
        }
      }
      out
    }
    _ => raise EvalDataError(at + ": expect_citations must be an array")
  }
  let keywords = match obj.get("keywords") {
    Some(Array(arr)) => {
      let out : Array[String] = []
      for item in arr {
        match item {
          String(s) => out.push(s)
          _ => raise EvalDataError(at + ": keywords must be strings")
        }
      }
      out
    }
    _ => raise EvalDataError(at + ": keywords must be an array")
  }
  let category = match qa_string(obj, "category") {
    Some(s) => s
    None => raise EvalDataError(at + ": category must be a string")
  }
  if category != "A" && category != "B" && category != "C" && category != "D" {
    raise EvalDataError(at + ": invalid category " + category)
  }
  let seen_cit : Map[String, Bool] = Map([])
  for cid in expect_citations {
    match seen_cit.get(cid) {
      Some(_) => raise EvalDataError(at + ": duplicate expect_citations entry")
      None => ()
    }
    seen_cit[cid] = true
    if !is_logical_citation_id(cid) {
      raise EvalDataError(at + ": invalid logical chunk id " + cid)
    }
  }
  let clean_keywords : Array[String] = []
  let seen_kw : Map[String, Bool] = Map([])
  for kw in keywords {
    let trimmed = kw.trim().to_owned()
    if trimmed.is_empty() {
      raise EvalDataError(at + ": keyword must be non-empty after trim")
    }
    match seen_kw.get(trimmed) {
      Some(_) => raise EvalDataError(at + ": duplicate keyword")
      None => ()
    }
    seen_kw[trimmed] = true
    clean_keywords.push(trimmed)
  }
  if category == "C" || category == "D" {
    if expect_answerable {
      raise EvalDataError(at + ": refusal category must have expect_answerable=false")
    }
    if expect_citations.length() > 0 {
      raise EvalDataError(at + ": refusal category must have empty expect_citations")
    }
  } else {
    if !expect_answerable || expect_citations.length() == 0 {
      raise EvalDataError(at + ": answerable category requires true and citations")
    }
  }
  QAItem::{ id, question, expect_answerable, expect_citations, keywords: clean_keywords, category }
}

///|
pub fn parse_qa_jsonl(text : String) -> Array[QAItem] raise EvalError {
  let items : Array[QAItem] = []
  let ids : Map[String, Bool] = Map([])
  let lines = text.split("\n")
  let mut line_no = 0
  for line_v in lines {
    line_no += 1
    let owned = line_v.to_owned()
    let line = owned.trim().to_owned()
    if line.is_empty() {
      continue
    }
    let item = parse_qa_row(line, line_no)
    match ids.get(item.id) {
      Some(_) => raise EvalDataError("duplicate question id " + item.id)
      None => ()
    }
    ids[item.id] = true
    items.push(item)
  }
  items
}

///|
pub fn qa_is_refusal_category(item : QAItem) -> Bool {
  item.category == "C" || item.category == "D"
}

///|
test "qa parser validates rows and quotas fields" {
  let line = "{\"id\":\"A-001\",\"question\":\"问题\",\"expect_answerable\":true,\"expect_citations\":[\"corpus/a.md#0\"],\"keywords\":[\"周二\"],\"category\":\"A\"}"
  let items = parse_qa_jsonl(line) catch { _ => [] }
  assert_eq(items.length(), 1)
  assert_eq(items[0].id, "A-001")
  assert_eq(items[0].expect_citations.length(), 1)
  let mut bad = false
  try {
    let _ = parse_qa_jsonl("{\"id\":\"C-001\",\"question\":\"q\",\"expect_answerable\":true,\"expect_citations\":[],\"keywords\":[],\"category\":\"C\"}")
  } catch {
    EvalDataError(_) => bad = true
    _ => ()
  }
  assert_true(bad)
  // Whitespace-only or whitespace-padded keyword is normalized/rejected cleanly.
  let mut ws_bad = false
  try {
    let _ = parse_qa_jsonl("{\"id\":\"A-002\",\"question\":\"q\",\"expect_answerable\":true,\"expect_citations\":[\"corpus/a.md#0\"],\"keywords\":[\"   \"],\"category\":\"A\"}")
  } catch {
    EvalDataError(_) => ws_bad = true
    _ => ()
  }
  assert_true(ws_bad)
  let trimmed = parse_qa_jsonl("{\"id\":\"A-003\",\"question\":\"q\",\"expect_answerable\":true,\"expect_citations\":[\"corpus/a.md#0\"],\"keywords\":[\" 周二 \"],\"category\":\"A\"}") catch { _ => [] }
  assert_eq(trimmed.length(), 1)
  assert_eq(trimmed[0].keywords, ["周二"])
}

///|
test "logical citation ids require hash digits" {
  assert_true(is_logical_citation_id("corpus/ops-handbook/deploy.md#0"))
  assert_eq(is_logical_citation_id("corpus/deploy.md"), false)
  assert_eq(is_logical_citation_id("#1"), false)
  assert_eq(is_logical_citation_id("a#"), false)
  assert_eq(is_logical_citation_id("a#x"), false)
}

///|
fn qa_chunk_file(cid : String) -> String {
  match cid.find("#") {
    Some(idx) => cid[:idx].to_owned()
    None => cid
  }
}

///|
/// Full dataset contract check before scoring (evaluation-spec §1):
/// 40 rows, A/B/C/D = 16/8/8/8, refusal classes have no citations/keywords,
/// answerable classes have citations/keywords, A is single-file, B spans 2..3
/// chunks across at least 2 files, and every expected citation exists in the
/// manifest chunk list.
pub fn validate_qa_dataset(
  qa : Array[QAItem],
  known_ids : Map[String, Bool],
) -> Unit raise EvalError {
  if qa.length() != 40 {
    raise EvalDataError("qa dataset must contain 40 items, got " + qa.length().to_string())
  }
  let counts : Map[String, Int] = Map([])
  for cat in ["A", "B", "C", "D"] {
    counts[cat] = 0
  }
  for item in qa {
    let prev = counts.get(item.category).unwrap_or(0)
    counts[item.category] = prev + 1
    if item.category == "C" || item.category == "D" {
      if item.expect_answerable || item.expect_citations.length() > 0 || item.keywords.length() > 0 {
        raise EvalDataError(
          "question " +
          item.id +
          ": refusal categories require expect_answerable=false, empty expect_citations and empty keywords",
        )
      }
    } else {
      if !item.expect_answerable || item.expect_citations.length() == 0 || item.keywords.length() == 0 {
        raise EvalDataError(
          "question " +
          item.id +
          ": answerable categories require expect_answerable=true, citations and keywords",
        )
      }
      let files : Map[String, Bool] = Map([])
      for cid in item.expect_citations {
        files[qa_chunk_file(cid)] = true
      }
      if item.category == "A" && files.length() != 1 {
        raise EvalDataError("question " + item.id + ": category A citations must come from one file")
      }
      if item.category == "B" {
        let n = item.expect_citations.length()
        if n < 2 || n > 3 || files.length() < 2 {
          raise EvalDataError(
            "question " + item.id + ": category B must cite 2..3 chunks across at least 2 files",
          )
        }
      }
    }
    for cid in item.expect_citations {
      match known_ids.get(cid) {
        Some(_) => ()
        None => raise EvalDataError("question " + item.id + " references unknown chunk " + cid)
      }
    }
  }
  let expect : Array[(String, Int)] = [("A", 16), ("B", 8), ("C", 8), ("D", 8)]
  for pair in expect {
    let got = counts.get(pair.0).unwrap_or(0)
    if got != pair.1 {
      raise EvalDataError(
        "qa category quota mismatch: " +
        pair.0 +
        " expected " +
        pair.1.to_string() +
        " got " +
        got.to_string(),
      )
    }
  }
}

///|
test "validate_qa_dataset enforces full contract" {
  let known : Map[String, Bool] = Map([])
  known["corpus/a.md#0"] = true
  known["corpus/b.md#0"] = true
  let items : Array[QAItem] = []
  for i in 0..<16 {
    items.push(QAItem::{
      id: "A-" + i.to_string(), question: "q", expect_answerable: true,
      expect_citations: ["corpus/a.md#0"], keywords: ["k"], category: "A",
    })
  }
  for i in 0..<8 {
    items.push(QAItem::{
      id: "B-" + i.to_string(), question: "q", expect_answerable: true,
      expect_citations: ["corpus/a.md#0", "corpus/b.md#0"], keywords: ["k"], category: "B",
    })
  }
  for i in 0..<8 {
    items.push(QAItem::{
      id: "C-" + i.to_string(), question: "q", expect_answerable: false,
      expect_citations: [], keywords: [], category: "C",
    })
  }
  for i in 0..<8 {
    items.push(QAItem::{
      id: "D-" + i.to_string(), question: "q", expect_answerable: false,
      expect_citations: [], keywords: [], category: "D",
    })
  }
  let mut ok = true
  try {
    validate_qa_dataset(items, known)
  } catch {
    _ => ok = false
  }
  assert_true(ok)
  // Unknown citation must fail before scoring.
  let bad = items.copy()
  bad[0] = QAItem::{
    id: "A-0", question: "q", expect_answerable: true,
    expect_citations: ["corpus/a.md#9"], keywords: ["k"], category: "A",
  }
  let mut rejected = false
  try {
    validate_qa_dataset(bad, known)
  } catch {
    EvalDataError(_) => rejected = true
    _ => ()
  }
  assert_true(rejected)
  // Quota / count mismatch must fail.
  let short : Array[QAItem] = []
  for i in 0..<39 {
    short.push(items[i])
  }
  let mut short_rejected = false
  try {
    validate_qa_dataset(short, known)
  } catch {
    EvalDataError(_) => short_rejected = true
    _ => ()
  }
  assert_true(short_rejected)
}
