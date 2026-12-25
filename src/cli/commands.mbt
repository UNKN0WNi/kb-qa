///|
const DEF_CORPUS : String = "fixtures/corpus"

///|
const DEF_PREFIX : String = "corpus"

///|
const DEF_MANIFEST : String = "fixtures/manifest.json"

///|
const DEF_QA : String = "fixtures/qa.jsonl"

///|
const DEF_CASSETTES : String = "fixtures/cassettes"

///|
const DEF_OUT_DIR : String = "reports"

///|
priv struct ParsedArgs {
  positionals : Array[String]
  options : Map[String, String]
  flags : Map[String, Bool]
  error : String?
}

///|
fn parse_cli_args(
  args : Array[String],
  value_opts : Array[String],
  flag_opts : Array[String],
) -> ParsedArgs {
  let positionals : Array[String] = []
  let options : Map[String, String] = Map([])
  let flags : Map[String, Bool] = Map([])
  let mut error : String? = None
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if a == "--" {
      i += 1
      while i < args.length() {
        positionals.push(args[i])
        i += 1
      }
      break
    }
    if a.has_prefix("--") {
      let body = a[2:].to_owned()
      let mut key = body
      let mut inline_val : String? = None
      match body.find("=") {
        Some(idx) => {
          key = body[:idx].to_owned()
          inline_val = Some(body[idx + 1:].to_owned())
        }
        None => ()
      }
      let opt_name = "--" + key
      if value_opts.contains(opt_name) {
        match inline_val {
          Some(v) => options[opt_name] = v
          None => {
            if i + 1 >= args.length() {
              error = Some("missing value for " + opt_name)
              break
            }
            options[opt_name] = args[i + 1]
            i += 1
          }
        }
      } else if flag_opts.contains(opt_name) {
        match inline_val {
          Some(_) => {
            error = Some(opt_name + " does not take a value")
            break
          }
          None => flags[opt_name] = true
        }
      } else {
        error = Some("unknown option " + opt_name)
        break
      }
    } else {
      positionals.push(a)
    }
    i += 1
  }
  ParsedArgs::{ positionals, options, flags, error }
}

///|
fn opt_or(p : ParsedArgs, name : String, default : String) -> String {
  match p.options.get(name) {
    Some(v) => v
    None => default
  }
}

///|
fn has_flag(p : ParsedArgs, name : String) -> Bool {
  match p.flags.get(name) {
    Some(_) => true
    None => false
  }
}

///|
fn parse_positive_int(s : String) -> Int? {
  if s.is_empty() {
    return None
  }
  let max_top_k = 1000
  let mut value = 0
  for ch in s.to_array() {
    if ch < '0' || ch > '9' {
      return None
    }
    let digit = ch.to_int() - 48
    // Overflow guard (32-bit Int) plus a practical upper bound so huge
    // --top-k values fail loudly instead of wrapping to a small int.
    if value > (2147483647 - digit) / 10 {
      return None
    }
    value = value * 10 + digit
    if value > max_top_k {
      return None
    }
  }
  if value <= 0 {
    None
  } else {
    Some(value)
  }
}

///|
fn join_path(a : String, b : String) -> String {
  if a == "/" || a == "\\" {
    return a + b
  }
  let mut left = a
  while left.has_suffix("/") || left.has_suffix("\\") {
    left = left[:left.length() - 1].to_owned()
  }
  if left.is_empty() {
    b
  } else if left == "/" || left == "\\" {
    left + b
  } else {
    left + "/" + b
  }
}

///|
fn basename(path : String) -> String {
  let s = path.replace_all(old="\\", new="/")
  let mut trimmed = s
  while trimmed.has_suffix("/") && trimmed.length() > 0 {
    trimmed = trimmed[:trimmed.length() - 1].to_owned()
  }
  match trimmed.rev_find("/") {
    Some(idx) => trimmed[idx + 1:].to_owned()
    None => trimmed
  }
}

///|
fn strip_json_ext(name : String) -> String {
  if name.has_suffix(".json") {
    name[:name.length() - 5].to_owned()
  } else {
    name
  }
}

///|
fn do_parse_int_or(
  p : ParsedArgs,
  name : String,
  default : Int,
) -> (Int, String?) {
  match p.options.get(name) {
    None => (default, None)
    Some(v) =>
      match parse_positive_int(v) {
        Some(n) => (n, None)
        None => (default, Some(name + " must be a positive integer, got " + v))
      }
  }
}

///|
fn refusal_text(v : @verify.VerificationResult) -> String {
  if !v.format_ok {
    "输出格式校验失败: " + v.format_error
  } else if v.refusal_reason == "model_refused" {
    "模型判断给定片段证据不足"
  } else if v.refusal_reason == "degraded_out_of_scope" {
    "模型引用了越界片段，已按运行时策略降级为拒答"
  } else if v.refusal_reason == "support_gate" {
    "没有通过存在关与证据关的有效引用，降级为拒答"
  } else {
    v.refusal_reason
  }
}

///|
fn print_drift_diffs(diffs : Array[String]) -> Unit {
  println("ERROR: manifest drift detected; refusing to evaluate stale chunks.")
  println("Run `kb ingest` explicitly to rebuild the manifest and review the diff:")
  for d in diffs {
    println("  - " + d)
  }
}

///|
fn join_strings(parts : Array[String], sep : String) -> String {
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
async fn cmd_ingest(args : Array[String]) -> Int {
  let p = parse_cli_args(
    args,
    ["--out", "--prefix", "--source"],
    ["--help", "--strict"],
  )
  match p.error {
    Some(msg) => {
      println("ingest: " + msg)
      return 2
    }
    None => ()
  }
  if has_flag(p, "--help") {
    println(command_usage("ingest"))
    return 0
  }
  if p.positionals.length() != 1 {
    println("usage: kb ingest <dir> [--out manifest.json] [--prefix <relpath-prefix>] [--source <note>] [--strict]")
    return 2
  }
  let dir = p.positionals[0]
  let prefix = opt_or(p, "--prefix", basename(dir))
  let out = opt_or(p, "--out", join_path(dir, "manifest.json"))
  let source = opt_or(p, "--source", "self-authored corpus (Apache-2.0)")
  let loaded = try @eval.load_corpus(dir, prefix, source) catch {
    e => {
      println("ingest failed: " + @eval.EvalError::message(e))
      return 1
    }
  }
  if loaded.skipped.length() > 0 {
    println("skipped " + loaded.skipped.length().to_string() + " file(s):")
    for s in loaded.skipped {
      println("  skip " + s.relpath + "  reason=" + s.reason)
    }
  }
  let mut corrupt_skipped = false
  for s in loaded.skipped {
    if s.reason.has_prefix("invalid UTF-8") || s.reason.has_prefix("I/O failure") {
      corrupt_skipped = true
    }
  }
  let strict = has_flag(p, "--strict")
  if corrupt_skipped || (strict && loaded.skipped.length() > 0) {
    println(
      "ingest failed: skipped corpus file(s) would produce an incomplete manifest; refusing to write " +
      out +
      " (fix the files, or remove --strict to allow non-corrupt skipped files)",
    )
    return 1
  }
  try @eval.save_manifest(out, loaded.manifest) catch {
    e => {
      println("ingest failed: " + @eval.EvalError::message(e))
      return 1
    }
  }
  println(
    "ingested " +
    loaded.manifest.files.length().to_string() +
    " files, " +
    loaded.chunks.length().to_string() +
    " chunks",
  )
  for f in loaded.manifest.files {
    println(
      "  " +
      f.relpath +
      "  chunks=" +
      f.chunks.length().to_string() +
      "  sha256=" +
      f.sha256[:12].to_owned(),
    )
  }
  println("wrote " + out)
  println("chunking_version: " + loaded.manifest.chunking_version)
  println("chunk_manifest_sha256: " + loaded.manifest.chunk_manifest_sha256)
  return 0
}

///|
fn make_live_config() -> @llm.LiveConfig? {
  @llm.live_config_from_env()
}

///|
async fn cmd_ask(args : Array[String]) -> Int {
  let p = parse_cli_args(
    args,
    [
      "--corpus", "--prefix", "--manifest", "--cassettes", "--top-k", "--model",
      "--replay",
    ],
    ["--help"],
  )
  match p.error {
    Some(msg) => {
      println("ask: " + msg)
      return 2
    }
    None => ()
  }
  if has_flag(p, "--help") {
    println(command_usage("ask"))
    return 0
  }
  if p.positionals.length() == 0 {
    println("usage: kb ask \"<question>\" [options]")
    return 2
  }
  let question = join_strings(p.positionals, " ")
  let (top_k, top_err) = do_parse_int_or(p, "--top-k", 4)
  match top_err {
    Some(m) => {
      println("ask: " + m)
      return 2
    }
    None => ()
  }
  let mode_str = opt_or(p, "--replay", "strict")
  let mode = match @llm.mode_from_flag(mode_str) {
    Some(m) => m
    None => {
      println("ask: invalid --replay value " + mode_str + " (use strict|record|live)")
      return 2
    }
  }
  match mode {
    @llm.Record =>
      match p.options.get("--cassettes") {
        None => {
          println("ask: --replay=record requires an explicit --cassettes <dir> (never writes into the default tracked fixtures/cassettes implicitly)")
          return 2
        }
        Some(d) =>
          if d.is_empty() {
            println("ask: --cassettes must not be empty")
            return 2
          }
      }
    _ => ()
  }
  let corpus_root = opt_or(p, "--corpus", DEF_CORPUS)
  let prefix = opt_or(p, "--prefix", DEF_PREFIX)
  let manifest_path = opt_or(p, "--manifest", DEF_MANIFEST)
  let cassettes_dir = opt_or(p, "--cassettes", DEF_CASSETTES)
  let live_cfg = make_live_config()
  let model = match p.options.get("--model") {
    Some(m) => m
    None => {
      let env_model = match mode {
        @llm.Live | @llm.Record =>
          match live_cfg {
            Some(cfg) => Some(cfg.model)
            None => None
          }
        _ => None
      }
      match env_model {
        Some(m) => m
        None => @llm.DEFAULT_MODEL
      }
    }
  }
  let expected = try @eval.load_manifest(manifest_path) catch {
    e => {
      println("ask failed: " + @eval.EvalError::message(e))
      return 2
    }
  }
  let corpus = try @eval.load_corpus(corpus_root, prefix, expected.source) catch {
    e => {
      println("ask failed: " + @eval.EvalError::message(e))
      return 2
    }
  }
  let drift = @eval.check_manifest_drift(expected, corpus.manifest)
  if !drift.ok {
    print_drift_diffs(drift.differences)
    return 2
  }
  let index = @index.build_index_from_chunks(corpus.chunks)
  let chunk_by_id : Map[String, @chunk.Chunk] = Map([])
  let sha_by_id : Map[String, String] = Map([])
  for c in corpus.chunks {
    let id = @chunk.logical_id(c.meta)
    chunk_by_id[id] = c
    sha_by_id[id] = c.meta.content_sha8
  }
  let hits = @index.search(index, question, top_k)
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
  let user_prompt = @prompt.build_user_prompt(question, pcs)
  let key_input = @llm.CassetteKeyInput::{
    model,
    temperature: @llm.TEMPERATURE,
    system_prompt_version: @prompt.SYSTEM_PROMPT_VERSION,
    template_version: @prompt.PROMPT_TEMPLATE_VERSION,
    top_k,
    question_normalized: @llm.normalize_question(question),
    retrieval_fingerprint: fp,
  }
  let key = @llm.cassette_key(key_input)
  let outcome = try @llm.complete(
    mode,
    live_cfg,
    cassettes_dir,
    key_input,
    @prompt.SYSTEM_PROMPT,
    user_prompt,
  ) catch {
    e => {
      println("ask failed: " + @llm.LlmError::message(e))
      return 2
    }
  }
  match outcome {
    Miss(miss_key) => {
      println(
        "replay miss: no cassette for key " +
        miss_key +
        " (strict mode never falls back to live).",
      )
      println("Record it explicitly with --replay=record and LLM_BASE_URL/LLM_API_KEY/LLM_MODEL, or demo with --replay=live.")
      return 2
    }
    Hit(res) => {
      let v = @verify.verify_model_output(res.text, cands, @verify.runtime_ask_policy())
      println("retrieved top-" + top_k.to_string() + ": " + fp.replace_all(old="\n", new=", "))
      if v.final_refused {
        println("拒答: " + refusal_text(v))
        if v.degraded_out_of_scope {
          println("提示：模型给出的引用中有 " + v.out_of_scope_count.to_string() + " 条不属于本次检索片段，已降级拒答。")
        }
        if !v.answer.is_empty() {
          println("模型说明: " + v.answer)
        }
      } else {
        println("回答: " + v.answer)
        println("引用:")
        for chk in v.checks {
          match chunk_by_id.get(chk.id) {
            Some(c) => {
              if chk.valid {
                println(
                  "  [" +
                  chk.id +
                  "] 行 " +
                  c.meta.start_line.to_string() +
                  "-" +
                  c.meta.end_line.to_string() +
                  " 摘录：「" +
                  chk.quote +
                  "」",
                )
              } else if !chk.in_scope {
                println("  ! 越界（作废）: " + chk.id)
              } else {
                println("  ! 摘录未通过证据核验（作废）: " + chk.id + " 「" + chk.quote + "」")
              }
            }
            None => ()
          }
        }
      }
      println("(source=" + res.source + ", historical=" + res.historical.to_string() + ", key=" + key + ")")
      return 0
    }
  }
}

///|
fn eval_options_from_parsed(
  p : ParsedArgs,
  allow_live : Bool,
) -> (@eval.EvalOptions?, String?) {
  let (top_k, top_err) = do_parse_int_or(p, "--top-k", 4)
  match top_err {
    Some(m) => return (None, Some(m))
    None => ()
  }
  let mode_str = opt_or(p, "--replay", "strict")
  let mode = match @llm.mode_from_flag(mode_str) {
    Some(m) => m
    None => return (None, Some("invalid --replay value " + mode_str))
  }
  match mode {
    @llm.Record =>
      match p.options.get("--cassettes") {
        None => return (None, Some("--replay=record requires an explicit --cassettes <dir> (never writes into default tracked fixtures/cassettes implicitly)"))
        Some(d) =>
          if d.is_empty() {
            return (None, Some("--cassettes must not be empty"))
          }
      }
    _ => ()
  }
  if !allow_live {
    match mode {
      @llm.Live | @llm.ReplayRecord => return (None, Some("replay supports only --replay=strict|record"))
      _ => ()
    }
  }
  let live = make_live_config()
  let model = match p.options.get("--model") {
    Some(m) => m
    None => {
      let env_model = match mode {
        @llm.Live | @llm.Record =>
          match live {
            Some(cfg) => Some(cfg.model)
            None => None
          }
        _ => None
      }
      match env_model {
        Some(m) => m
        None => @llm.DEFAULT_MODEL
      }
    }
  }
  let default_b1 = if model == @llm.DEFAULT_MODEL {
    @llm.DEFAULT_B1_MODEL
  } else {
    model
  }
  let b1_model = opt_or(p, "--b1-model", default_b1)
  let options = @eval.EvalOptions::{
    corpus_root: opt_or(p, "--corpus", DEF_CORPUS),
    prefix: opt_or(p, "--prefix", DEF_PREFIX),
    manifest_path: opt_or(p, "--manifest", DEF_MANIFEST),
    qa_path: opt_or(p, "--qa", DEF_QA),
    cassettes_dir: opt_or(p, "--cassettes", DEF_CASSETTES),
    b1_cassettes_dir: opt_or(p, "--b1-cassettes", ""),
    top_k,
    model,
    b1_model,
    replay_mode: mode,
    live,
  }
  (Some(options), None)
}

///|
async fn cmd_eval(args : Array[String]) -> Int {
  let p = parse_cli_args(
    args,
    [
      "--qa", "--manifest", "--corpus", "--prefix", "--cassettes", "--b1-cassettes",
      "--out-dir", "--top-k", "--model", "--b1-model", "--replay",
    ],
    ["--help"],
  )
  match p.error {
    Some(msg) => {
      println("eval: " + msg)
      return 2
    }
    None => ()
  }
  if has_flag(p, "--help") {
    println(command_usage("eval"))
    return 0
  }
  let (opts_opt, err) = eval_options_from_parsed(p, true)
  match err {
    Some(m) => {
      println("eval: " + m)
      return 2
    }
    None => ()
  }
  let options = match opts_opt {
    Some(o) => o
    None => return 2
  }
  match options.replay_mode {
    @llm.Record => println("record mode: existing cassettes are reused; only missing keys are requested from live and written to " + options.cassettes_dir)
    _ => ()
  }
  let report = try @eval.run_eval(options) catch {
    EvalDrift(diffs) => {
      print_drift_diffs(diffs)
      return 2
    }
    e => {
      println("eval failed: " + @eval.EvalError::message(e))
      return 1
    }
  }
  let out_dir = opt_or(p, "--out-dir", DEF_OUT_DIR)
  let json_path = join_path(out_dir, "eval.json")
  let md_path = join_path(out_dir, "eval.md")
  let json_text = @eval.report_to_json(report)
  let md_text = @eval.report_to_markdown(report)
  try @eval.write_text(json_path, json_text) catch {
    e => {
      println("eval: cannot write report: " + @eval.EvalError::message(e))
      return 1
    }
  }
  try @eval.write_text(md_path, md_text) catch {
    e => {
      println("eval: cannot write report: " + @eval.EvalError::message(e))
      return 1
    }
  }
  println(md_text)
  println("reports written: " + json_path + " and " + md_path)
  if report.gate_passed {
    0
  } else {
    1
  }
}

///|
async fn cmd_replay(args : Array[String]) -> Int {
  let p = parse_cli_args(
    args,
    [
      "--qa", "--manifest", "--corpus", "--prefix", "--cassettes", "--b1-cassettes",
      "--top-k", "--model", "--b1-model", "--replay",
    ],
    ["--help"],
  )
  match p.error {
    Some(msg) => {
      println("replay: " + msg)
      return 2
    }
    None => ()
  }
  if has_flag(p, "--help") {
    println(command_usage("replay"))
    return 0
  }
  let (opts_opt, err) = eval_options_from_parsed(p, false)
  match err {
    Some(m) => {
      println("replay: " + m)
      return 2
    }
    None => ()
  }
  let options = match opts_opt {
    Some(o) => o
    None => return 2
  }
  match options.replay_mode {
    @llm.Record => println("record mode: existing cassettes are reused; only missing keys are requested from live and written to " + options.cassettes_dir)
    _ => ()
  }
  let report = try @eval.run_eval(options) catch {
    EvalDrift(diffs) => {
      print_drift_diffs(diffs)
      return 2
    }
    e => {
      println("replay failed: " + @eval.EvalError::message(e))
      return 1
    }
  }
  println("replay mode: " + report.replay_mode + " (model=" + report.model + ", b1_model=" + report.b1_model + ")")
  let groups = [report.full, report.b0, report.b1, report.b2]
  let mut misses = 0
  let mut provider_errors = 0
  let mut cassette_errors = 0
  for g in groups {
    let hit = g.metrics.total -
      g.metrics.replay_miss_count -
      g.metrics.provider_error_count -
      g.metrics.cassette_error_count
    println(
      "  " +
      g.group +
      ": hits " +
      hit.to_string() +
      "/" +
      g.metrics.total.to_string() +
      ", misses " +
      g.metrics.replay_miss_count.to_string() +
      ", provider errors " +
      g.metrics.provider_error_count.to_string() +
      ", cassette errors " +
      g.metrics.cassette_error_count.to_string(),
    )
    for it in g.items {
      if it.replay_miss {
        misses += 1
        println("  MISS " + g.group + " " + it.id + " key=" + it.replay_key)
      } else if it.provider_error {
        provider_errors += 1
        println(
          "  PROVIDER_ERROR " +
          g.group +
          " " +
          it.id +
          " key=" +
          it.replay_key +
          " reason=" +
          it.refusal_reason,
        )
      } else if it.cassette_error {
        cassette_errors += 1
        println(
          "  CASSETTE_ERROR " +
          g.group +
          " " +
          it.id +
          " key=" +
          it.replay_key +
          " reason=" +
          it.refusal_reason,
        )
      }
    }
  }
  replay_exit_code(misses, provider_errors, cassette_errors)
}

///|
fn replay_exit_code(misses : Int, provider_errors : Int, cassette_errors : Int) -> Int {
  if misses == 0 && provider_errors == 0 && cassette_errors == 0 {
    0
  } else {
    println(
      "replay failed: misses=" +
      misses.to_string() +
      ", provider_errors=" +
      provider_errors.to_string() +
      ", cassette_errors=" +
      cassette_errors.to_string(),
    )
    1
  }
}

///|
fn cassette_key_for(
  model : String,
  question_normalized : String,
  fingerprint : String,
  top_k : Int,
) -> String {
  @llm.cassette_key(@llm.CassetteKeyInput::{
    model,
    temperature: @llm.TEMPERATURE,
    system_prompt_version: @prompt.SYSTEM_PROMPT_VERSION,
    template_version: @prompt.PROMPT_TEMPLATE_VERSION,
    top_k,
    question_normalized,
    retrieval_fingerprint: fingerprint,
  })
}

///|
async fn list_json_files(dir : String, out : Array[String]) -> Unit raise @eval.EvalError {
  let names = try @platform.list_dir(dir) catch {
    _ => raise @eval.eval_io_error("cannot list directory " + dir)
  }
  names.sort_by(fn(a, b) { @textcmp.compare_codepoints(a, b) })
  for name in names {
    let path = join_path(dir, name)
    let kind = try @platform.file_kind(path) catch { _ => continue }
    match kind {
      Dir => list_json_files(path, out)
      Reg => {
        if name.to_lower().has_suffix(".json") {
          out.push(path)
        }
      }
      _ => ()
    }
  }
}

///|
fn allow_fp(allowed : Map[String, Array[String]], m : String, qn : String, fp : String) -> Unit {
  let ck = m + "\n" + qn
  match allowed.get(ck) {
    Some(arr) => if !arr.contains(fp) { arr.push(fp) }
    None => allowed[ck] = [fp]
  }
}

///|
async fn cmd_verify_cassette(args : Array[String]) -> Int {
  let p = parse_cli_args(
    args,
    [
      "--cassettes", "--b1-cassettes", "--qa", "--manifest", "--corpus", "--prefix",
      "--top-k", "--model", "--b1-model",
    ],
    ["--help", "--check-retrieval", "--allow-malformed-output"],
  )
  match p.error {
    Some(msg) => {
      println("verify-cassette: " + msg)
      return 2
    }
    None => ()
  }
  if has_flag(p, "--help") {
    println(command_usage("verify-cassette"))
    return 0
  }
  let files : Array[String] = []
  let default_scan = p.positionals.length() == 0
  if !default_scan {
    for path in p.positionals {
      files.push(path)
    }
  } else {
    let dir = opt_or(p, "--cassettes", DEF_CASSETTES)
    try list_json_files(dir, files) catch {
      e => {
        println("verify-cassette failed: " + @eval.EvalError::message(e))
        return 2
      }
    }
    let b1_dir = opt_or(p, "--b1-cassettes", "")
    if !b1_dir.is_empty() && b1_dir != dir {
      try list_json_files(b1_dir, files) catch {
        e => {
          println("verify-cassette failed: " + @eval.EvalError::message(e))
          return 2
        }
      }
    }
  }
  files.sort_by(fn(a, b) { @textcmp.compare_codepoints(a, b) })
  if files.length() == 0 {
    println("verify-cassette: no cassette JSON files found")
    return 1
  }
  let (top_k, top_err) = do_parse_int_or(p, "--top-k", 4)
  match top_err {
    Some(m) => {
      println("verify-cassette: " + m)
      return 2
    }
    None => ()
  }
  let check_retrieval = has_flag(p, "--check-retrieval")
  let allow_malformed_output = has_flag(p, "--allow-malformed-output")
  let model = opt_or(p, "--model", @llm.DEFAULT_MODEL)
  let default_b1 = if model == @llm.DEFAULT_MODEL {
    @llm.DEFAULT_B1_MODEL
  } else {
    model
  }
  let b1_model = opt_or(p, "--b1-model", default_b1)
  let allowed : Map[String, Array[String]] = Map([])
  let expected_keys : Map[String, String] = Map([])
  let manifest_path = opt_or(p, "--manifest", DEF_MANIFEST)
  let qa_path = opt_or(p, "--qa", DEF_QA)
  let corpus_root = opt_or(p, "--corpus", DEF_CORPUS)
  let prefix = opt_or(p, "--prefix", DEF_PREFIX)
  let expected = try @eval.load_manifest(manifest_path) catch {
    e => {
      println("verify-cassette failed: " + @eval.EvalError::message(e))
      return 2
    }
  }
  let corpus = try @eval.load_corpus(corpus_root, prefix, expected.source) catch {
    e => {
      println("verify-cassette failed: " + @eval.EvalError::message(e))
      return 2
    }
  }
  let drift = @eval.check_manifest_drift(expected, corpus.manifest)
  if !drift.ok {
    print_drift_diffs(drift.differences)
    return 2
  }
  let qa_text = try @eval.read_text(qa_path) catch {
    e => {
      println("verify-cassette failed: " + @eval.EvalError::message(e))
      return 2
    }
  }
  let qa = try @eval.parse_qa_jsonl(qa_text) catch {
    e => {
      println("verify-cassette failed: " + @eval.EvalError::message(e))
      return 2
    }
  }
  let known_ids : Map[String, Bool] = Map([])
  for cid in @eval.manifest_all_chunk_ids(expected) {
    known_ids[cid] = true
  }
  try @eval.validate_qa_dataset(qa, known_ids) catch {
    e => {
      println("verify-cassette failed: " + @eval.EvalError::message(e))
      return 2
    }
  }
  let index = @index.build_index_from_chunks(corpus.chunks)
  let chunk_sha : Map[String, String] = Map([])
  for c in corpus.chunks {
    chunk_sha[@chunk.logical_id(c.meta)] = c.meta.content_sha8
  }
  let docs : Array[@index.IndexDocument] = []
  let doc_sha : Map[String, String] = Map([])
  for d in corpus.documents {
    let sha8 = @sha256.sha8_string(d.text)
    docs.push(@index.IndexDocument::{ id: d.relpath, content_sha8: sha8, text: d.text })
    doc_sha[d.relpath] = sha8
  }
  let doc_index = @index.build_index(docs)
  for item in qa {
    let full_hits = @index.search(index, item.question, top_k)
    let fp_full = @index.retrieval_fingerprint(full_hits, chunk_sha)
    let doc_hits = @index.search(doc_index, item.question, top_k)
    let fp_b2 = @index.retrieval_fingerprint(doc_hits, doc_sha)
    let qn = @llm.normalize_question(item.question)
    // Allow retrieval fingerprints per (model, question) role: main model covers
    // full/b0/b2; B1 raw model may only use the chunk-retrieval fingerprint.
    allow_fp(allowed, model, qn, fp_full)
    allow_fp(allowed, model, qn, fp_b2)
    allow_fp(allowed, model, qn, "")
    allow_fp(allowed, b1_model, qn, fp_full)
    expected_keys[cassette_key_for(model, qn, fp_full, top_k)] = item.id + ":full"
    expected_keys[cassette_key_for(model, qn, fp_b2, top_k)] = item.id + ":b2"
    expected_keys[cassette_key_for(model, qn, "", top_k)] = item.id + ":b0"
    expected_keys[cassette_key_for(b1_model, qn, fp_full, top_k)] = item.id + ":b1"
  }
  let mut failures = 0
  let seen_stems : Map[String, Bool] = Map([])
  for path in files {
    let stem = strip_json_ext(basename(path))
    let text = try @eval.read_text(path) catch {
      e => {
        println("FAIL " + path + ": " + @eval.EvalError::message(e))
        failures += 1
        continue
      }
    }
    let rec = try @llm.parse_cassette_json(text) catch {
      e => {
        println("FAIL " + path + ": " + @llm.LlmError::message(e))
        failures += 1
        continue
      }
    }
    let mut reason : String? = None
    match @llm.verify_cassette_key(stem, rec) {
      Some(m) => reason = Some(m)
      None => ()
    }
    if rec.key_input.model != model && rec.key_input.model != b1_model {
      reason = Some(
        "model " +
        rec.key_input.model +
        " is not in allowed [" +
        model +
        ", " +
        b1_model +
        "]",
      )
    }
    if rec.key_input.temperature != 0.0 {
      reason = Some("temperature must be 0")
    }
    if rec.key_input.system_prompt_version != @prompt.SYSTEM_PROMPT_VERSION {
      reason = Some(
        "system_prompt_version " +
        rec.key_input.system_prompt_version +
        " != current " +
        @prompt.SYSTEM_PROMPT_VERSION,
      )
    }
    if rec.key_input.template_version != @prompt.PROMPT_TEMPLATE_VERSION {
      reason = Some(
        "template_version " +
        rec.key_input.template_version +
        " != current " +
        @prompt.PROMPT_TEMPLATE_VERSION,
      )
    }
    if rec.key_input.top_k != top_k {
      reason = Some(
        "top_k " + rec.key_input.top_k.to_string() + " != current " + top_k.to_string(),
      )
    }
    if check_retrieval {
      let ck = rec.key_input.model + "\n" + rec.key_input.question_normalized
      match allowed.get(ck) {
        None => reason = Some("question_normalized/model pair is not in the QA set")
        Some(fps) => {
          if !fps.contains(rec.key_input.retrieval_fingerprint) {
            reason = Some(
              "retrieval fingerprint does not match current retrieval Top-K for model " +
              rec.key_input.model,
            )
          }
        }
      }
    }
    match reason {
      None => {
        if !allow_malformed_output {
          match @verify.parse_model_output(rec.response.text) {
            Parsed(_) => ()
            FormatError(msg) =>
              reason = Some("response.text is not valid strict model JSON: " + msg)
          }
        }
      }
      Some(_) => ()
    }
    match reason {
      Some(m) => {
        println("FAIL " + path + ": " + m)
        failures += 1
      }
      None => {
        seen_stems[stem] = true
      }
    }
  }
  let mut coverage_failures = 0
  if default_scan {
    let exp_keys : Array[String] = []
    for k, _ in expected_keys {
      exp_keys.push(k)
    }
    exp_keys.sort_by(fn(a, b) { @textcmp.compare_codepoints(a, b) })
    for k in exp_keys {
      if seen_stems.get(k) is None {
        let desc = expected_keys.get(k).unwrap_or("")
        println("MISSING cassette key " + k + " (" + desc + ")")
        coverage_failures += 1
      }
    }
    let seen_keys : Array[String] = []
    for k, _ in seen_stems {
      seen_keys.push(k)
    }
    seen_keys.sort_by(fn(a, b) { @textcmp.compare_codepoints(a, b) })
    for k in seen_keys {
      if expected_keys.get(k) is None {
        println("FAIL unexpected cassette key " + k)
        coverage_failures += 1
      }
    }
  }
  let ok = files.length() - failures
  let total_problems = failures + coverage_failures
  if total_problems == 0 {
    let suffix = if default_scan {
      " (all expected keys present)"
    } else {
      " (positional file mode; completeness and group role not checked; use default scan to enforce all expected keys)"
    }
    println("OK: " + ok.to_string() + " cassettes verified" + suffix)
    0
  } else {
    println(
      "cassette verification failed: " +
      total_problems.to_string() +
      " problem(s); file failures=" +
      failures.to_string() +
      " coverage failures=" +
      coverage_failures.to_string(),
    )
    1
  }
}

///|
pub async fn run_cli(args : Array[String]) -> Int {
  if args.length() == 0 {
    println(help_text())
    return 0
  }
  let command = args[0]
  let rest : Array[String] = []
  let mut idx = 1
  while idx < args.length() {
    rest.push(args[idx])
    idx += 1
  }
  match command {
    "help" | "--help" | "-h" => {
      println(help_text())
      0
    }
    "ingest" => cmd_ingest(rest)
    "ask" => cmd_ask(rest)
    "eval" => cmd_eval(rest)
    "replay" => cmd_replay(rest)
    "verify-cassette" => cmd_verify_cassette(rest)
    _ => {
      println("unknown command: " + command + "\n\n" + help_text())
      2
    }
  }
}
///|
test "parse_cli_args handles --k=v, separate values, flags and errors" {
  let p = parse_cli_args(
    ["--replay=strict", "--top-k", "4", "--help", "hello", "world"],
    ["--replay", "--top-k"],
    ["--help"],
  )
  assert_eq(p.error, None)
  assert_eq(p.options.get("--replay"), Some("strict"))
  assert_eq(p.options.get("--top-k"), Some("4"))
  assert_eq(has_flag(p, "--help"), true)
  assert_eq(p.positionals, ["hello", "world"])
  let bad = parse_cli_args(["--unknown"], [], [])
  assert_true(bad.error is Some(_))
  let missing = parse_cli_args(["--top-k"], ["--top-k"], [])
  assert_true(missing.error is Some(_))
  let bad_flag = parse_cli_args(["--help=1"], [], ["--help"])
  assert_true(bad_flag.error is Some(_))
}

///|
test "cli path and integer helpers" {
  assert_eq(basename("fixtures/corpus/"), "corpus")
  assert_eq(basename("a\\b\\c.md"), "c.md")
  assert_eq(join_path("reports/", "eval.json"), "reports/eval.json")
  assert_eq(strip_json_ext("abc.json"), "abc")
  assert_eq(parse_positive_int("4"), Some(4))
  assert_eq(parse_positive_int("0"), None)
  assert_eq(parse_positive_int("x"), None)
}

///|
test "command usage distinguishes commands" {
  assert_true(command_usage("eval") != command_usage("replay"))
  assert_true(command_usage("ask").contains("--replay=strict|record|live"))
  assert_true(command_usage("verify-cassette").contains("--check-retrieval"))
}

///|
test "unix root path is preserved by join_path" {
  assert_eq(join_path("/", "eval.json"), "/eval.json")
  assert_eq(join_path("/tmp/", "eval.json"), "/tmp/eval.json")
  assert_eq(join_path("", "eval.json"), "eval.json")
}

///|
test "parse_positive_int rejects overflow and oversized top-k" {
  assert_eq(parse_positive_int("4294967297"), None)
  assert_eq(parse_positive_int("99999999999999999999"), None)
  assert_eq(parse_positive_int("2147483648"), None)
  assert_eq(parse_positive_int("1001"), None)
  assert_eq(parse_positive_int("1000"), Some(1000))
  assert_eq(parse_positive_int("4"), Some(4))
  assert_eq(parse_positive_int("0"), None)
}

///|
test "replay exit code fails on misses provider errors and cassette errors" {
  assert_eq(replay_exit_code(0, 0, 0), 0)
  assert_eq(replay_exit_code(1, 0, 0), 1)
  assert_eq(replay_exit_code(0, 1, 0), 1)
  assert_eq(replay_exit_code(0, 0, 1), 1)
}
