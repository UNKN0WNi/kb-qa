///|
pub(all) struct EvalOptions {
  corpus_root : String
  prefix : String
  manifest_path : String
  qa_path : String
  cassettes_dir : String
  b1_cassettes_dir : String
  top_k : Int
  model : String
  b1_model : String
  replay_mode : @llm.ProviderMode
  live : @llm.LiveConfig?
}

///|
pub struct LoadedCorpus {
  documents : Array[@ingest.Document]
  chunks : Array[@chunk.Chunk]
  manifest : Manifest
  skipped : Array[@ingest.SkippedFile]
}

///|
pub struct PreparedEval {
  corpus : LoadedCorpus
  expected_manifest : Manifest
  drift : DriftReport
  qa : Array[QAItem]
}

///|
pub async fn load_corpus(root : String, prefix : String, source : String) -> LoadedCorpus raise EvalError {
  let report = try @ingest.scan_directory(root, prefix) catch {
    e => raise EvalIoError(@ingest.IngestError::message(e))
  }
  let documents : Array[@ingest.Document] = []
  let chunks : Array[@chunk.Chunk] = []
  let build_files : Array[ManifestBuildFile] = []
  for sf in report.files {
    let cs = @chunk.chunk_document(sf.doc)
    documents.push(sf.doc)
    for c in cs {
      chunks.push(c)
    }
    build_files.push(ManifestBuildFile::{
      relpath: sf.relpath,
      sha256: sf.source_sha256,
      chunks: cs,
    })
  }
  let manifest = build_manifest(source, build_files)
  LoadedCorpus::{ documents, chunks, manifest, skipped: report.skipped }
}

///|
pub async fn prepare_eval(options : EvalOptions) -> PreparedEval raise EvalError {
  let expected = load_manifest(options.manifest_path)
  let corpus = load_corpus(options.corpus_root, options.prefix, expected.source)
  let drift = check_manifest_drift(expected, corpus.manifest)
  if !drift.ok {
    raise EvalDrift(drift.differences)
  }
  let qa_text = read_text(options.qa_path)
  let qa = parse_qa_jsonl(qa_text)
  let known_ids : Map[String, Bool] = Map([])
  for cid in manifest_all_chunk_ids(expected) {
    known_ids[cid] = true
  }
  validate_qa_dataset(qa, known_ids)
  PreparedEval::{ corpus, expected_manifest: expected, drift, qa }
}

///|
fn make_key_input_for_model(
  model : String,
  top_k : Int,
  item : QAItem,
  fingerprint : String,
) -> @llm.CassetteKeyInput {
  @llm.CassetteKeyInput::{
    model,
    temperature: @llm.TEMPERATURE,
    system_prompt_version: @prompt.SYSTEM_PROMPT_VERSION,
    template_version: @prompt.PROMPT_TEMPLATE_VERSION,
    top_k,
    question_normalized: @llm.normalize_question(item.question),
    retrieval_fingerprint: fingerprint,
  }
}

///|
fn make_key_input(
  options : EvalOptions,
  item : QAItem,
  fingerprint : String,
) -> @llm.CassetteKeyInput {
  make_key_input_for_model(options.model, options.top_k, item, fingerprint)
}

///|
async fn call_provider(
  options : EvalOptions,
  cassette_dir : String,
  key_input : @llm.CassetteKeyInput,
  user_prompt : String,
) -> @llm.CompletionOutcome noraise {
  // Provider failures are reported per item as misses so one failed live
  // request never aborts the whole evaluation without a report.
  try @llm.complete(
    options.replay_mode,
    options.live,
    cassette_dir,
    key_input,
    @prompt.SYSTEM_PROMPT,
    user_prompt,
  ) catch {
    @llm.InvalidCassette(msg) => @llm.Miss("cassette_error: " + msg)
    e => @llm.Miss("provider_error: " + @llm.LlmError::message(e))
  }
}

///|
fn elapsed_ms(t0 : UInt64) -> Int {
  let now = @env.now()
  if now >= t0 {
    (now - t0).to_int()
  } else {
    0
  }
}

///|
fn miss_item(
  group : String,
  item : QAItem,
  key : String,
  latency : Int,
  miss_detail : String,
) -> ItemResult {
  let is_provider = miss_detail.has_prefix("provider_error: ")
  let is_cassette = miss_detail.has_prefix("cassette_error: ")
  let reason = if is_provider || is_cassette {
    miss_detail
  } else {
    "replay_miss"
  }
  score_item(
    group,
    item,
    !is_provider && !is_cassette,
    key,
    false,
    false,
    true,
    reason,
    0,
    0,
    0,
    [],
    "",
    None,
    None,
    true,
    latency,
  )
}

///|
async fn run_full_group(
  options : EvalOptions,
  corpus : LoadedCorpus,
  qa : Array[QAItem],
) -> GroupResult noraise {
  let index = @index.build_index_from_chunks(corpus.chunks)
  let chunk_by_id : Map[String, @chunk.Chunk] = Map([])
  let sha_by_id : Map[String, String] = Map([])
  for c in corpus.chunks {
    let id = @chunk.logical_id(c.meta)
    chunk_by_id[id] = c
    sha_by_id[id] = c.meta.content_sha8
  }
  let items : Array[ItemResult] = []
  for item in qa {
    let t0 = @env.now()
    let hits = @index.search(index, item.question, options.top_k)
    let fp = @index.retrieval_fingerprint(hits, sha_by_id)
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
    let user_prompt = @prompt.build_user_prompt(item.question, pcs)
    let key_input = make_key_input(options, item, fp)
    let key = @llm.cassette_key(key_input)
    let outcome = call_provider(options, options.cassettes_dir, key_input, user_prompt)
    let latency = elapsed_ms(t0)
    match outcome {
      Hit(res) => {
        let v = @verify.verify_model_output(res.text, cands, @verify.strict_eval_policy())
        items.push(score_item(
          "full",
          item,
          false,
          key,
          v.format_ok,
          v.model_refused,
          v.final_refused,
          v.refusal_reason,
          v.out_of_scope_count,
          v.raw_citation_count,
          v.quote_verified_count,
          v.valid_citation_ids,
          v.answer,
          res.input_tokens,
          res.output_tokens,
          res.historical,
          latency,
        ))
      }
      Miss(m) => items.push(miss_item("full", item, key, latency, m))
    }
  }
  let metrics = aggregate_items(items)
  GroupResult::{ group: "full", metrics, items }
}

///|
async fn run_b0_group(
  options : EvalOptions,
  qa : Array[QAItem],
) -> GroupResult noraise {
  let items : Array[ItemResult] = []
  for item in qa {
    let t0 = @env.now()
    let user_prompt = @prompt.build_user_prompt(item.question, [])
    let key_input = make_key_input(options, item, "")
    let key = @llm.cassette_key(key_input)
    let outcome = call_provider(options, options.cassettes_dir, key_input, user_prompt)
    let latency = elapsed_ms(t0)
    match outcome {
      Hit(res) => {
        let v = @verify.verify_model_output(res.text, [], @verify.strict_eval_policy())
        items.push(score_item(
          "b0",
          item,
          false,
          key,
          v.format_ok,
          v.model_refused,
          v.final_refused,
          v.refusal_reason,
          v.out_of_scope_count,
          v.raw_citation_count,
          v.quote_verified_count,
          v.valid_citation_ids,
          v.answer,
          res.input_tokens,
          res.output_tokens,
          res.historical,
          latency,
        ))
      }
      Miss(m) => items.push(miss_item("b0", item, key, latency, m))
    }
  }
  let metrics = aggregate_items(items)
  GroupResult::{ group: "b0", metrics, items }
}

///|
async fn run_b1_group(
  options : EvalOptions,
  corpus : LoadedCorpus,
  qa : Array[QAItem],
) -> GroupResult noraise {
  let index = @index.build_index_from_chunks(corpus.chunks)
  let chunk_by_id : Map[String, @chunk.Chunk] = Map([])
  let sha_by_id : Map[String, String] = Map([])
  for c in corpus.chunks {
    let id = @chunk.logical_id(c.meta)
    chunk_by_id[id] = c
    sha_by_id[id] = c.meta.content_sha8
  }
  let cassettes = if options.b1_cassettes_dir.is_empty() {
    options.cassettes_dir
  } else {
    options.b1_cassettes_dir
  }
  let items : Array[ItemResult] = []
  for item in qa {
    let t0 = @env.now()
    let hits = @index.search(index, item.question, options.top_k)
    let fp = @index.retrieval_fingerprint(hits, sha_by_id)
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
    let user_prompt = @prompt.build_user_prompt(item.question, pcs)
    let key_input = make_key_input_for_model(options.b1_model, options.top_k, item, fp)
    let key = @llm.cassette_key(key_input)
    let outcome = call_provider(options, cassettes, key_input, user_prompt)
    let latency = elapsed_ms(t0)
    match outcome {
      Hit(res) => {
        match @verify.parse_model_output(res.text) {
          Parsed(o) => {
            let audit = @verify.audit_citations(o.citations, cands)
            let raw_ids : Array[String] = []
            for c in o.citations {
              if !raw_ids.contains(c.id) {
                raw_ids.push(c.id)
              }
            }
            let final_refused = o.refuse
            items.push(score_item(
              "b1",
              item,
              false,
              key,
              true,
              o.refuse,
              final_refused,
              if final_refused { "model_refused" } else { "" },
              audit.out_of_scope_count,
              audit.raw_count,
              audit.quote_verified_count,
              raw_ids,
              o.answer,
              res.input_tokens,
              res.output_tokens,
              res.historical,
              latency,
            ))
          }
          FormatError(msg) => {
            items.push(score_item(
              "b1",
              item,
              false,
              key,
              false,
              false,
              true,
              "format_gate: " + msg,
              0,
              0,
              0,
              [],
              "",
              res.input_tokens,
              res.output_tokens,
              res.historical,
              latency,
            ))
          }
        }
      }
      Miss(m) => items.push(miss_item("b1", item, key, latency, m))
    }
  }
  let metrics = aggregate_items(items)
  GroupResult::{ group: "b1", metrics, items }
}

///|
async fn run_b2_group(
  options : EvalOptions,
  corpus : LoadedCorpus,
  qa : Array[QAItem],
) -> GroupResult noraise {
  let docs : Array[@index.IndexDocument] = []
  let doc_by_id : Map[String, @ingest.Document] = Map([])
  let sha_by_id : Map[String, String] = Map([])
  for d in corpus.documents {
    let sha8 = @sha256.sha8_string(d.text)
    docs.push(@index.IndexDocument::{ id: d.relpath, content_sha8: sha8, text: d.text })
    doc_by_id[d.relpath] = d
    sha_by_id[d.relpath] = sha8
  }
  let index = @index.build_index(docs)
  let items : Array[ItemResult] = []
  for item in qa {
    let t0 = @env.now()
    let hits = @index.search(index, item.question, options.top_k)
    let fp = @index.retrieval_fingerprint(hits, sha_by_id)
    let pcs : Array[@prompt.PromptChunk] = []
    let cands : Array[@verify.RetrievalContext] = []
    for h in hits {
      match doc_by_id.get(h.chunk_id) {
        Some(d) => {
          pcs.push(@prompt.PromptChunk::{
            id: d.relpath,
            heading_path: "",
            content: d.text,
          })
          cands.push(@verify.RetrievalContext::{ id: d.relpath, content: d.text })
        }
        None => ()
      }
    }
    let user_prompt = @prompt.build_user_prompt(item.question, pcs)
    let key_input = make_key_input(options, item, fp)
    let key = @llm.cassette_key(key_input)
    let outcome = call_provider(options, options.cassettes_dir, key_input, user_prompt)
    let latency = elapsed_ms(t0)
    match outcome {
      Hit(res) => {
        let v = @verify.verify_model_output(res.text, cands, @verify.strict_eval_policy())
        items.push(score_item(
          "b2",
          item,
          false,
          key,
          v.format_ok,
          v.model_refused,
          v.final_refused,
          v.refusal_reason,
          v.out_of_scope_count,
          v.raw_citation_count,
          v.quote_verified_count,
          v.valid_citation_ids,
          v.answer,
          res.input_tokens,
          res.output_tokens,
          res.historical,
          latency,
        ))
      }
      Miss(m) => items.push(miss_item("b2", item, key, latency, m))
    }
  }
  let metrics = aggregate_items(items)
  GroupResult::{ group: "b2", metrics, items }
}

///|
pub fn replay_mode_label(mode : @llm.ProviderMode) -> String {
  match mode {
    @llm.Live => "live"
    @llm.Record => "record"
    @llm.ReplayStrict => "strict"
    @llm.ReplayRecord => "replay-record"
  }
}

///|
/// Run all four configurations over the same manifest, question order and top-K.
/// Manifest drift aborts before any scoring.
pub async fn run_eval(options : EvalOptions) -> EvalReport raise EvalError {
  let prep = prepare_eval(options)
  let full = run_full_group(options, prep.corpus, prep.qa)
  let b0 = run_b0_group(options, prep.qa)
  let b1 = run_b1_group(options, prep.corpus, prep.qa)
  let b2 = run_b2_group(options, prep.corpus, prep.qa)
  let replay_misses = full.metrics.replay_miss_count +
    b0.metrics.replay_miss_count +
    b1.metrics.replay_miss_count +
    b2.metrics.replay_miss_count
  let provider_errors = full.metrics.provider_error_count +
    b0.metrics.provider_error_count +
    b1.metrics.provider_error_count +
    b2.metrics.provider_error_count
  let cassette_errors = full.metrics.cassette_error_count +
    b0.metrics.cassette_error_count +
    b1.metrics.cassette_error_count +
    b2.metrics.cassette_error_count
  let status = RedlineStatus::{
    out_of_scope_citations: full.metrics.out_of_scope_total,
    format_failure_rate: full.metrics.format_failure_rate,
    replay_misses,
    provider_errors,
    cassette_errors,
    manifest_drift: false,
  }
  let gate = redlines_pass(status) && quality_gates_pass(full.metrics)
  EvalReport::{
    model: options.model,
    b1_model: options.b1_model,
    top_k: options.top_k,
    replay_mode: replay_mode_label(options.replay_mode),
    qa_count: prep.qa.length(),
    manifest_chunking_version: prep.corpus.manifest.chunking_version,
    manifest_chunk_manifest_sha256: prep.corpus.manifest.chunk_manifest_sha256,
    full,
    b0,
    b1,
    b2,
    redlines: status,
    gate_passed: gate,
    manifest_drift_detected: false,
    b1_note: "B1 skips citation verification and is excluded from the main gate".to_string(),
  }
}

///|
test "miss_item is a separate failure state not a refusal or format failure" {
  let item_a = QAItem::{
    id: "A-1", question: "q", expect_answerable: true,
    expect_citations: ["a.md#0"], keywords: ["周二"], category: "A",
  }
  let item_c = QAItem::{
    id: "C-1", question: "q", expect_answerable: false,
    expect_citations: [], keywords: [], category: "C",
  }
  let miss_a = miss_item("full", item_a, "key-a", 7, "key-a")
  let miss_c = miss_item("full", item_c, "key-c", 9, "key-c")
  assert_true(miss_a.replay_miss)
  assert_eq(miss_a.format_ok, false)
  assert_eq(miss_a.final_refused, true)
  assert_eq(miss_a.refusal_reason, "replay_miss")
  assert_eq(miss_a.strict_pass, false)
  assert_eq(miss_a.refusal_correct, false)
  assert_eq(miss_a.f1, 0.0)
  assert_eq(miss_c.refusal_correct, false)
  let m = aggregate_items([miss_a, miss_c])
  assert_eq(m.replay_miss_count, 2)
  assert_eq(m.strict_pass_count, 0)
  assert_eq(m.true_refusal_count, 0)
  assert_eq(m.false_refusal_count, 0)
  assert_eq(m.format_failure_count, 0)
}

///|
test "provider_error_item is counted separately from replay misses and format failures" {
  let item_a = QAItem::{
    id: "A-1", question: "q", expect_answerable: true,
    expect_citations: ["a.md#0"], keywords: ["周二"], category: "A",
  }
  let prov = miss_item("full", item_a, "key-a", 3, "provider_error: HTTP 500")
  assert_true(prov.provider_error)
  assert_eq(prov.replay_miss, false)
  assert_eq(prov.format_ok, false)
  assert_eq(prov.strict_pass, false)
  assert_eq(prov.refusal_correct, false)
  assert_eq(prov.refusal_reason, "provider_error: HTTP 500")
  let m = aggregate_items([prov])
  assert_eq(m.provider_error_count, 1)
  assert_eq(m.replay_miss_count, 0)
  assert_eq(m.format_failure_count, 0)
  assert_eq(m.strict_pass_count, 0)
  let corrupt = miss_item("full", item_a, "key-a", 4, "cassette_error: filename key mismatch")
  assert_true(corrupt.cassette_error)
  assert_eq(corrupt.provider_error, false)
  assert_eq(corrupt.replay_miss, false)
  assert_eq(corrupt.strict_pass, false)
  assert_eq(corrupt.refusal_correct, false)
  let mc = aggregate_items([corrupt])
  assert_eq(mc.cassette_error_count, 1)
  assert_eq(mc.provider_error_count, 0)
  assert_eq(mc.replay_miss_count, 0)
  assert_eq(mc.format_failure_count, 0)
}

///|
test "key input embeds model versions top_k normalized question and fingerprint" {
  let item = QAItem::{
    id: "A-1", question: "  发布   窗口？ ", expect_answerable: true,
    expect_citations: ["a.md#0"], keywords: ["周二"], category: "A",
  }
  let k = make_key_input_for_model("m1", 4, item, "a.md#0:12345678")
  assert_eq(k.model, "m1")
  assert_eq(k.temperature, 0.0)
  assert_eq(k.system_prompt_version, @prompt.SYSTEM_PROMPT_VERSION)
  assert_eq(k.template_version, @prompt.PROMPT_TEMPLATE_VERSION)
  assert_eq(k.top_k, 4)
  assert_eq(k.question_normalized, "发布 窗口？")
  assert_eq(k.retrieval_fingerprint, "a.md#0:12345678")
}
