// Fixture cassette generator for the self-authored offline corpus.
// It uses the real chunker / BM25 / prompt / cassette-key code to emit
// deterministic extractive "oracle" cassettes for full, B0, B1(raw) and B2.
// These are synthetic replay fixtures, NOT recordings from a commercial LLM.

///|
const CORPUS_ROOT : String = "fixtures/corpus"

///|
const PREFIX : String = "corpus"

///|
const MANIFEST_PATH : String = "fixtures/manifest.json"

///|
const QA_PATH : String = "fixtures/qa.jsonl"

///|
const CASSETTE_DIR : String = "fixtures/cassettes"

///|
const TOP_K : Int = 4

///|
const RECORDED_AT : String = "2026-01-01T00:00:00Z"

///|
const PROVIDER : String = "fixture-extractive-oracle"

///|
fn is_b1_out_of_scope_injection(id : String) -> Bool {
  id == "A-002" ||
  id == "A-005" ||
  id == "A-008" ||
  id == "A-011" ||
  id == "A-014" ||
  id == "B-002" ||
  id == "B-005" ||
  id == "B-008"
}

///|
fn is_b1_fake_quote_injection(id : String) -> Bool {
  id == "A-003" || id == "B-004"
}

///|
fn pick_quote(content : String, keywords : Array[String]) -> String {
  let lines = content.split("\n")
  let mut best = ""
  let mut best_hits = -1
  for lv in lines {
    let owned = lv.to_owned()
    let line = owned.trim().to_owned()
    if line.is_empty() {
      continue
    }
    let mut hits = 0
    for kw in keywords {
      if line.contains(kw) {
        hits += 1
      }
    }
    if hits > best_hits {
      best_hits = hits
      best = line
    }
    if keywords.length() > 0 && hits == keywords.length() {
      break
    }
  }
  if best.is_empty() {
    content
  } else {
    best
  }
}

///|
fn join_with(parts : Array[String], sep : String) -> String {
  let sb = StringBuilder()
  for i in 0..<parts.length() {
    if i > 0 {
      sb.write_string(sep)
    }
    sb.write_string(parts[i])
  }
  sb.to_string()
}

///|
fn response_json(
  refuse : Bool,
  answer : String,
  citations : Array[(String, String)],
) -> String {
  let sb = StringBuilder()
  sb.write_string("{\"refuse\":")
  sb.write_string(if refuse { "true" } else { "false" })
  sb.write_string(",\"answer\":")
  sb.write_string(@llm.json_escape(answer))
  sb.write_string(",\"citations\":[")
  for i in 0..<citations.length() {
    if i > 0 {
      sb.write_char(',')
    }
    sb.write_string("{\"id\":")
    sb.write_string(@llm.json_escape(citations[i].0))
    sb.write_string(",\"quote\":")
    sb.write_string(@llm.json_escape(citations[i].1))
    sb.write_char('}')
  }
  sb.write_string("]}")
  sb.to_string()
}

///|
fn answer_from_quotes(item : @eval.QAItem, quotes : Array[String]) -> String {
  let mut answer = "根据给定片段：" + join_with(quotes, "；")
  if item.keywords.length() > 0 {
    answer = answer + "（要点：" + join_with(item.keywords, "、") + "）"
  }
  answer
}

///|
fn doc_id_of_chunk(chunk_id : String) -> String {
  match chunk_id.find("#") {
    Some(idx) => chunk_id[:idx].to_owned()
    None => chunk_id
  }
}

///|
async fn save_record(
  model : String,
  item : @eval.QAItem,
  fingerprint : String,
  response_text : String,
  prompt_chars : Int,
) -> String? noraise {
  let key_input = @llm.CassetteKeyInput::{
    model,
    temperature: @llm.TEMPERATURE,
    system_prompt_version: @prompt.SYSTEM_PROMPT_VERSION,
    template_version: @prompt.PROMPT_TEMPLATE_VERSION,
    top_k: TOP_K,
    question_normalized: @llm.normalize_question(item.question),
    retrieval_fingerprint: fingerprint,
  }
  let rec = @llm.CassetteRecord::{
    key_version: @llm.CASSETTE_KEY_VERSION,
    key_input,
    response: @llm.CassetteResponse::{
      text: response_text,
      input_tokens: Some(100 + prompt_chars / 4),
      output_tokens: Some(10 + response_text.length() / 4),
      recorded_at: RECORDED_AT,
      provider: PROVIDER,
      model,
    },
  }
  try {
    let _ = @llm.save_cassette(CASSETTE_DIR, rec)
    None
  } catch {
    e => Some(@llm.LlmError::message(e))
  }
}

///|
fn make_candidates(
  hits : Array[@index.SearchHit],
  chunk_by_id : Map[String, @chunk.Chunk],
) -> (Array[@prompt.PromptChunk], Array[@verify.RetrievalContext]) {
  let pcs : Array[@prompt.PromptChunk] = []
  let cands : Array[@verify.RetrievalContext] = []
  for h in hits {
    match chunk_by_id.get(h.chunk_id) {
      Some(c) => {
        pcs.push(@prompt.PromptChunk::{
          id: h.chunk_id,
          heading_path: c.meta.heading_path,
          content: c.content,
        })
        cands.push(@verify.RetrievalContext::{ id: h.chunk_id, content: c.content })
      }
      None => ()
    }
  }
  (pcs, cands)
}

///|
fn full_oracle_response(
  item : @eval.QAItem,
  hits : Array[@index.SearchHit],
  chunk_by_id : Map[String, @chunk.Chunk],
  b1 : Bool,
  all_chunk_ids : Array[String],
) -> (String, Array[String]) {
  let errors : Array[String] = []
  if !item.expect_answerable {
    return (response_json(true, "", []), errors)
  }
  let hit_ids : Map[String, Bool] = Map([])
  for h in hits {
    hit_ids[h.chunk_id] = true
  }
  let citations : Array[(String, String)] = []
  let quotes : Array[String] = []
  for expected in item.expect_citations {
    match chunk_by_id.get(expected) {
      None => errors.push(item.id + ": expected chunk not found: " + expected)
      Some(c) => {
        if hit_ids.get(expected) is None {
          errors.push(item.id + ": expected chunk not in Top-K: " + expected)
        }
        let mut quote = pick_quote(c.content, item.keywords)
        if b1 && is_b1_fake_quote_injection(item.id) && citations.length() == 0 {
          quote = "模型猜测的摘录，并非原文子串"
        }
        citations.push((expected, quote))
        quotes.push(quote)
      }
    }
  }
  if b1 && is_b1_out_of_scope_injection(item.id) {
    let mut injected = false
    for cid in all_chunk_ids {
      if hit_ids.get(cid) is None {
        citations.push((cid, "这是一段未出现在检索片段中的猜测摘录"))
        injected = true
        break
      }
    }
    if !injected {
      errors.push(item.id + ": no out-of-scope chunk available for B1 injection")
    }
  }
  let answer = answer_from_quotes(item, quotes)
  (response_json(false, answer, citations), errors)
}

///|
async fn run_impl() -> Int raise @eval.EvalError {
  let expected_manifest = @eval.load_manifest(MANIFEST_PATH)
  let corpus = @eval.load_corpus(CORPUS_ROOT, PREFIX, expected_manifest.source)
  let drift = @eval.check_manifest_drift(expected_manifest, corpus.manifest)
  if !drift.ok {
    raise @eval.eval_drift_error(drift.differences)
  }
  let qa_text = @eval.read_text(QA_PATH)
  let qa = @eval.parse_qa_jsonl(qa_text)
  let index = @index.build_index_from_chunks(corpus.chunks)
  let chunk_by_id : Map[String, @chunk.Chunk] = Map([])
  let chunk_sha : Map[String, String] = Map([])
  let all_chunk_ids : Array[String] = []
  for c in corpus.chunks {
    let id = @chunk.logical_id(c.meta)
    chunk_by_id[id] = c
    chunk_sha[id] = c.meta.content_sha8
    all_chunk_ids.push(id)
  }
  let docs : Array[@index.IndexDocument] = []
  let doc_by_id : Map[String, @ingest.Document] = Map([])
  let doc_sha : Map[String, String] = Map([])
  for d in corpus.documents {
    let sha8 = @sha256.sha8_string(d.text)
    docs.push(@index.IndexDocument::{ id: d.relpath, content_sha8: sha8, text: d.text })
    doc_by_id[d.relpath] = d
    doc_sha[d.relpath] = sha8
  }
  let doc_index = @index.build_index(docs)
  let mut errors : Array[String] = []
  let mut written = 0
  let mut b1_out_of_scope = 0
  for item in qa {
    // ---------------- full + B1 share retrieval/prompt ----------------
    let hits = @index.search(index, item.question, TOP_K)
    let fp = @index.retrieval_fingerprint(hits, chunk_sha)
    let (pcs, cands) = make_candidates(hits, chunk_by_id)
    let user_prompt = @prompt.build_user_prompt(item.question, pcs)
    let (full_resp, errs) = full_oracle_response(item, hits, chunk_by_id, false, all_chunk_ids)
    errors = errors + errs
    // self-check full output under strict eval policy
    let v = @verify.verify_model_output(full_resp, cands, @verify.strict_eval_policy())
    if v.out_of_scope_count != 0 {
      errors.push(item.id + ": full oracle produced out-of-scope citations")
    }
    if item.expect_answerable && v.final_refused {
      errors.push(item.id + ": full oracle refused an answerable item")
    }
    match save_record(@llm.DEFAULT_MODEL, item, fp, full_resp, user_prompt.length()) {
      Some(m) => errors.push(item.id + ": save full cassette failed: " + m)
      None => written += 1
    }
    // ---------------- B1 raw baseline (same retrieval, separate model id) ----------------
    let (b1_resp, b1_errs) = full_oracle_response(item, hits, chunk_by_id, true, all_chunk_ids)
    errors = errors + b1_errs
    let b1v = @verify.verify_model_output(b1_resp, cands, @verify.strict_eval_policy())
    if b1v.out_of_scope_count > 0 {
      b1_out_of_scope += b1v.out_of_scope_count
    }
    match save_record(@llm.DEFAULT_B1_MODEL, item, fp, b1_resp, user_prompt.length()) {
      Some(m) => errors.push(item.id + ": save b1 cassette failed: " + m)
      None => written += 1
    }
    // ---------------- B0: no retrieval ----------------
    let b0_prompt = @prompt.build_user_prompt(item.question, [])
    let b0_resp = response_json(true, "", [])
    match save_record(@llm.DEFAULT_MODEL, item, "", b0_resp, b0_prompt.length()) {
      Some(m) => errors.push(item.id + ": save b0 cassette failed: " + m)
      None => written += 1
    }
    // ---------------- B2: whole documents ----------------
    let doc_hits = @index.search(doc_index, item.question, TOP_K)
    let doc_fp = @index.retrieval_fingerprint(doc_hits, doc_sha)
    let doc_pcs : Array[@prompt.PromptChunk] = []
    let doc_cands : Array[@verify.RetrievalContext] = []
    let retrieved_doc_ids : Array[String] = []
    for h in doc_hits {
      match doc_by_id.get(h.chunk_id) {
        Some(d) => {
          doc_pcs.push(@prompt.PromptChunk::{ id: d.relpath, heading_path: "", content: d.text })
          doc_cands.push(@verify.RetrievalContext::{ id: d.relpath, content: d.text })
          retrieved_doc_ids.push(d.relpath)
        }
        None => ()
      }
    }
    let b2_prompt = @prompt.build_user_prompt(item.question, doc_pcs)
    let b2_resp = if !item.expect_answerable {
      response_json(true, "", [])
    } else if retrieved_doc_ids.length() == 0 {
      response_json(true, "", [])
    } else {
      // Prefer documents that contain an expected chunk; otherwise use the top retrieved doc.
      let expected_docs : Array[String] = []
      for eid in item.expect_citations {
        let did = doc_id_of_chunk(eid)
        if !expected_docs.contains(did) {
          expected_docs.push(did)
        }
      }
      let cite_docs : Array[String] = []
      for did in expected_docs {
        if retrieved_doc_ids.contains(did) && !cite_docs.contains(did) {
          cite_docs.push(did)
        }
      }
      if cite_docs.length() == 0 {
        cite_docs.push(retrieved_doc_ids[0])
      }
      let citations : Array[(String, String)] = []
      let quotes : Array[String] = []
      for did in cite_docs {
        match doc_by_id.get(did) {
          Some(d) => {
            let q = pick_quote(d.text, item.keywords)
            citations.push((did, q))
            quotes.push(q)
          }
          None => ()
        }
      }
      let answer = answer_from_quotes(item, quotes)
      response_json(false, answer, citations)
    }
    let b2v = @verify.verify_model_output(b2_resp, doc_cands, @verify.strict_eval_policy())
    if b2v.out_of_scope_count != 0 {
      errors.push(item.id + ": b2 oracle produced out-of-scope citations")
    }
    match save_record(@llm.DEFAULT_MODEL, item, doc_fp, b2_resp, b2_prompt.length()) {
      Some(m) => errors.push(item.id + ": save b2 cassette failed: " + m)
      None => written += 1
    }
  }
  println("fixturegen: qa=" + qa.length().to_string() + " cassettes_written=" + written.to_string())
  println("fixturegen: b1 injected out-of-scope citations=" + b1_out_of_scope.to_string())
  if errors.length() > 0 {
    println("fixturegen: " + errors.length().to_string() + " issue(s):")
    for e in errors {
      println("  - " + e)
    }
    1
  } else {
    println("fixturegen: OK")
    0
  }
}

///|
fn main {
  let code = try run_impl() catch {
    e => {
      println("fixturegen error: " + @eval.EvalError::message(e))
      1
    }
  }
  @env.exit(code)
}
