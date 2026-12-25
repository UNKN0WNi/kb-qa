///|
pub fn command_usage(command : String) -> String {
  match command {
    "ingest" =>
      "usage: kb ingest <dir> [--out manifest.json] [--prefix <relpath-prefix>] [--source <note>] [--strict]\nScans md/html/txt, normalizes UTF-8/BOM/CRLF, chunks, and writes manifest.json (default <dir>/manifest.json). Files skipped for invalid UTF-8/I/O failure cause a non-zero exit without writing an incomplete manifest; --strict fails on any skipped file."
    "ask" =>
      "usage: kb ask \"<question>\" [--corpus fixtures/corpus] [--prefix corpus] [--manifest fixtures/manifest.json] [--cassettes fixtures/cassettes] [--top-k 4] [--model kb-fixture-oracle-v1] [--replay=strict|record|live]\nRetrieves Top-K chunks, replays (or records/live-calls) the model, verifies 4 gates and degrades out-of-scope at runtime."
    "eval" =>
      "usage: kb eval [--qa fixtures/qa.jsonl] [--manifest fixtures/manifest.json] [--corpus fixtures/corpus] [--prefix corpus] [--cassettes fixtures/cassettes] [--b1-cassettes <dir>] [--out-dir reports] [--top-k 4] [--model kb-fixture-oracle-v1] [--b1-model kb-fixture-oracle-v1-raw] [--replay=strict|record|live]\nRuns drift check + replay evaluation for full and B0/B1/B2 ablations; writes reports/eval.json and reports/eval.md."
    "replay" =>
      "usage: kb replay [--qa fixtures/qa.jsonl] [--manifest fixtures/manifest.json] [--corpus fixtures/corpus] [--prefix corpus] [--cassettes fixtures/cassettes] [--b1-cassettes <dir>] [--top-k 4] [--model kb-fixture-oracle-v1] [--b1-model kb-fixture-oracle-v1-raw] [--replay=strict|record]\nStrict replay fails and lists missing keys; --replay=record fills missing cassettes via live mode and never silently falls back."
    "verify-cassette" =>
      "usage: kb verify-cassette [--cassettes fixtures/cassettes] [--b1-cassettes <dir>] [--check-retrieval] [--allow-malformed-output] [--qa fixtures/qa.jsonl] [--manifest fixtures/manifest.json] [--corpus fixtures/corpus] [--prefix corpus] [--top-k 4] [--model kb-fixture-oracle-v1] [--b1-model kb-fixture-oracle-v1-raw] [cassette.json ...]\nRecomputes sha256(canonical_json(key_input)), checks filename binding, model allowlist, prompt/template version, top_k, response metadata (exact fields, non-empty recorded_at/provider, response.model == key_input.model), and that response.text is valid strict model JSON (override with --allow-malformed-output when recording expected format failures); default scan checks all expected QA x group keys are present; --check-retrieval also binds retrieval_fingerprint to current Top-K per model role. Positional file mode checks key/model/fingerprint allowlist only: it cannot prove completeness or distinguish which group (full/B0/B2) produced a main-model key because key_input has no group field; use the default directory scan to enforce the full expected key set."
    _ => "usage: kb <ingest|ask|eval|replay|verify-cassette> [options]"
  }
}

///|
pub fn help_text() -> String {
  let lines = [
    "kb-qa: local KB QA with verifiable citations and offline replayable evaluation",
    "usage: kb <command> [options]",
    "commands:",
    "  ingest <dir>        scan md/html/txt, normalize, chunk, write manifest.json",
    "  ask <question>      retrieve Top-K, replay/record/live model, 4-gate verify, runtime degrade",
    "  eval                manifest drift check + strict replay eval + B0/B1/B2 baselines + reports",
    "  replay              strict replay or explicit --replay=record fill-missing (never silent live)",
    "  verify-cassette     re-hash cassette keys and optionally check bound retrieval fingerprint",
    "Strict replay needs no network and no API key. Run `kb <command> --help` for options.",
    "Run with no command or --help to print this message.",
  ]
  join_lines(lines)
}

///|
pub fn join_lines(lines : Array[String]) -> String {
  let mut out = ""
  for i in 0..<lines.length() {
    if i > 0 {
      out = out + "\n"
    }
    out = out + lines[i]
  }
  out
}

///|
/// Pure dispatcher returning output text so unit tests and cross-target checks
/// do not need filesystem or network access. The async `run_cli` returns the
/// process exit code and cmd/kb passes it to `@env.exit`.
pub fn run_command(command : String) -> String {
  if command == "" || command == "help" || command == "--help" || command == "-h" {
    return help_text()
  }
  let known = command == "ingest" ||
    command == "ask" ||
    command == "eval" ||
    command == "replay" ||
    command == "verify-cassette"
  if !known {
    return "unknown command: " + command + "\n\n" + help_text()
  }
  command_usage(command)
}

///|
pub fn architecture_modules() -> String {
  let lines = [
    @ingest.module_summary(),
    @chunk.module_summary(),
    @index.module_summary(),
    @prompt.module_summary(),
    @llm.module_summary(),
    @verify.module_summary(),
    @eval.module_summary(),
    @platform.module_summary(),
    @sha256.module_summary(),
  ]
  join_lines(lines)
}

///|
test "help text matches default command" {
  assert_eq(run_command("--help"), help_text())
  assert_eq(run_command(""), help_text())
  assert_true(help_text().length() > 100)
}

///|
test "command help and usage are distinct" {
  assert_true(run_command("eval") != help_text())
  assert_eq(run_command("eval") == run_command("replay"), false)
  assert_true(run_command("bogus").contains("unknown command"))
}
