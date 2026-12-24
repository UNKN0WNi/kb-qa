///|
#derive(Debug, Eq)
pub enum ProviderMode {
  Live
  Record
  ReplayStrict
  ReplayRecord
}

///|
/// Fields hashed (canonical JSON, then SHA-256) into a cassette key.
/// Retrieval is fingerprinted as ordered chunk_id + content_sha8 pairs.
pub struct CassetteKeyInput {
  model : String
  temperature : Double
  system_prompt_version : String
  question_normalized : String
  retrieval_fingerprint : String
}

///|
pub const TEMPERATURE : Double = 0.0

///|
/// Returns whether this mode may open a network connection to a live LLM endpoint.
pub fn allows_network(mode : ProviderMode) -> Bool {
  match mode {
    Live | Record => true
    ReplayStrict | ReplayRecord => false
  }
}

///|
pub fn module_summary() -> String {
  "llm: live/record/replay modes; replay never falls back to live; temperature=0"
}

///|
test "replay modes never allow live network calls" {
  assert_true(allows_network(Live))
  assert_true(allows_network(Record))
  assert_eq(allows_network(ReplayStrict), false)
  assert_eq(allows_network(ReplayRecord), false)
}
