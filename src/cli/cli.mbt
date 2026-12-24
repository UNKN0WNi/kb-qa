///|
pub fn help_text() -> String {
  let lines = [
    "kb-qa (skeleton pre-W0/W1)",
    "usage: kb <command> [options]",
    "commands:",
    "  ingest <dir>        scan md/html/txt, chunk, write manifest.json (planned W1)",
    "  ask <question>      retrieve, generate cited answer, verify 4 gates (planned W1/W2)",
    "  eval                drift check + strict replay evaluation + baselines (planned W2/W3)",
    "  replay              replay cassettes (--replay=strict|record; never silent live) (planned W2)",
    "  verify-cassette     verify cassette key hash and bound retrieval fingerprint (planned W2)",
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
/// do not need filesystem or network access. Exit-code mapping lives in cmd/kb.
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
  "kb " + command + " is not implemented in the project skeleton (see docs/development-plan-v2.md)."
}

///|
pub fn is_success_command(command : String) -> Bool {
  command == "" ||
  command == "help" ||
  command == "--help" ||
  command == "-h" ||
  command == "ingest" ||
  command == "ask" ||
  command == "eval" ||
  command == "replay" ||
  command == "verify-cassette"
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
test "module skeleton refuses to fake command success" {
  assert_true(is_success_command("--help"))
  assert_eq(is_success_command("bogus"), false)
  assert_true(run_command("eval") != help_text())
  assert_eq(run_command("eval") == run_command("replay"), false)
}
