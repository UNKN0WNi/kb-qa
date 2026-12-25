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
pub(all) struct CassetteKeyInput {
  model : String
  temperature : Double
  system_prompt_version : String
  template_version : String
  top_k : Int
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
  let key = CassetteKeyInput::{
    model: "demo-model",
    temperature: TEMPERATURE,
    system_prompt_version: "cite-json-v2",
    template_version: "user-cite-template-v1",
    top_k: 4,
    question_normalized: "发布窗口",
    retrieval_fingerprint: "docs/deploy.md#0:0123abcd",
  }
  assert_eq(key.temperature, 0.0)
  assert_eq(key.model, "demo-model")
  assert_eq(key.system_prompt_version, "cite-json-v2")
  assert_eq(key.template_version, "user-cite-template-v1")
  assert_eq(key.top_k, 4)
  assert_eq(key.question_normalized, "发布窗口")
  assert_true(key.retrieval_fingerprint.length() > 0)
}
///|
pub const CASSETTE_KEY_VERSION : Int = 1

///|
pub const DEFAULT_MODEL : String = "kb-fixture-oracle-v1"

///|
pub const DEFAULT_B1_MODEL : String = "kb-fixture-oracle-v1-raw"

///|
pub suberror LlmError {
  MissingKey(String)
  InvalidCassette(String)
  LiveNotConfigured(String)
  ModelMismatch(String, String)
  HttpFailure(String)
  ApiError(String)
}

///|
pub fn LlmError::message(self : LlmError) -> String {
  match self {
    MissingKey(k) => "cassette miss for key " + k + " (strict replay never falls back to live)"
    InvalidCassette(m) => "invalid cassette: " + m
    LiveNotConfigured(m) => "live/record mode is not configured: " + m
    ModelMismatch(key_model, cfg_model) =>
      "model mismatch: key_input.model=" +
      key_model +
      " but LLM_MODEL=" +
      cfg_model +
      " (pass a matching --model or set LLM_MODEL accordingly)"
    HttpFailure(m) => "HTTP failure: " + m
    ApiError(m) => "LLM API error: " + m
  }
}

///|
pub fn missing_key_error(key : String) -> LlmError {
  MissingKey(key)
}

///|
fn is_ws(ch : Char) -> Bool {
  ch == ' ' ||
  ch == '\t' ||
  ch == '\n' ||
  ch == '\r' ||
  ch == '\u{00A0}' ||
  ch == '\u{3000}'
}

///|
/// Normalization used for cassette key `question_normalized`:
/// trim and collapse runs of whitespace to a single ASCII space.
pub fn normalize_question(q : String) -> String {
  let chars = q.to_array()
  let sb = StringBuilder()
  let mut pending_space = false
  let mut wrote = false
  for ch in chars {
    if is_ws(ch) {
      if wrote {
        pending_space = true
      }
    } else {
      if pending_space {
        sb.write_char(' ')
        pending_space = false
      }
      sb.write_char(ch)
      wrote = true
    }
  }
  sb.to_string()
}

///|
/// Minimal canonical JSON string literal escaping (UTF-8 passthrough, control chars escaped).
pub fn json_escape(s : String) -> String {
  let sb = StringBuilder()
  sb.write_char('"')
  for ch in s.to_array() {
    let v = ch.to_int()
    if ch == '"' {
      sb.write_string("\\\"")
    } else if ch == '\\' {
      sb.write_string("\\\\")
    } else if ch == '\n' {
      sb.write_string("\\n")
    } else if ch == '\r' {
      sb.write_string("\\r")
    } else if ch == '\t' {
      sb.write_string("\\t")
    } else if v < 0x20 {
      sb.write_string("\\u00")
      let hi = v / 16
      let lo = v % 16
      sb.write_char(if hi < 10 { Int::unsafe_to_char(48 + hi) } else { Int::unsafe_to_char(87 + hi) })
      sb.write_char(if lo < 10 { Int::unsafe_to_char(48 + lo) } else { Int::unsafe_to_char(87 + lo) })
    } else {
      sb.write_char(ch)
    }
  }
  sb.write_char('"')
  sb.to_string()
}

///|
/// Retrieval fingerprint: ordered `chunk_id:content_sha8` pairs joined by '\n'.
pub fn retrieval_fingerprint(pairs : Array[(String, String)]) -> String {
  let sb = StringBuilder()
  for i in 0..<pairs.length() {
    if i > 0 {
      sb.write_char('\n')
    }
    sb.write_string(pairs[i].0)
    sb.write_char(':')
    sb.write_string(pairs[i].1)
  }
  sb.to_string()
}

///|
/// Canonical key JSON: fixed field order, no whitespace, temperature fixed 0.
pub fn canonical_key_json(key : CassetteKeyInput) -> String {
  let sb = StringBuilder()
  sb.write_string("{\"model\":")
  sb.write_string(json_escape(key.model))
  sb.write_string(",\"temperature\":")
  if key.temperature == 0.0 {
    sb.write_string("0")
  } else {
    sb.write_string(key.temperature.to_string())
  }
  sb.write_string(",\"system_prompt_version\":")
  sb.write_string(json_escape(key.system_prompt_version))
  sb.write_string(",\"template_version\":")
  sb.write_string(json_escape(key.template_version))
  sb.write_string(",\"top_k\":")
  sb.write_string(key.top_k.to_string())
  sb.write_string(",\"question_normalized\":")
  sb.write_string(json_escape(key.question_normalized))
  sb.write_string(",\"retrieval_fingerprint\":")
  sb.write_string(json_escape(key.retrieval_fingerprint))
  sb.write_string("}")
  sb.to_string()
}

///|
/// Cassette key = sha256(canonical_json(key_input)).
pub fn cassette_key(key : CassetteKeyInput) -> String {
  @sha256.sha256_hex_string(canonical_key_json(key))
}

///|
pub(all) struct CassetteResponse {
  text : String
  input_tokens : Int?
  output_tokens : Int?
  recorded_at : String
  provider : String
  model : String
}

///|
pub(all) struct CassetteRecord {
  key_version : Int
  key_input : CassetteKeyInput
  response : CassetteResponse
}

///|
fn write_opt_int(sb : StringBuilder, name : String, value : Int?) -> Unit {
  sb.write_string(",\"")
  sb.write_string(name)
  sb.write_string("\":")
  match value {
    Some(v) => sb.write_string(v.to_string())
    None => sb.write_string("null")
  }
}

///|
/// Deterministic pretty JSON for a cassette file (fixed key order).
pub fn cassette_to_json(rec : CassetteRecord) -> String {
  let k = rec.key_input
  let r = rec.response
  let sb = StringBuilder()
  sb.write_string("{\n")
  sb.write_string("  \"key_version\": ")
  sb.write_string(rec.key_version.to_string())
  sb.write_string(",\n")
  sb.write_string("  \"key_input\": {\n")
  sb.write_string("    \"model\": ")
  sb.write_string(json_escape(k.model))
  sb.write_string(",\n")
  sb.write_string("    \"temperature\": ")
  if k.temperature == 0.0 {
    sb.write_string("0")
  } else {
    sb.write_string(k.temperature.to_string())
  }
  sb.write_string(",\n")
  sb.write_string("    \"system_prompt_version\": ")
  sb.write_string(json_escape(k.system_prompt_version))
  sb.write_string(",\n")
  sb.write_string("    \"template_version\": ")
  sb.write_string(json_escape(k.template_version))
  sb.write_string(",\n")
  sb.write_string("    \"top_k\": ")
  sb.write_string(k.top_k.to_string())
  sb.write_string(",\n")
  sb.write_string("    \"question_normalized\": ")
  sb.write_string(json_escape(k.question_normalized))
  sb.write_string(",\n")
  sb.write_string("    \"retrieval_fingerprint\": ")
  sb.write_string(json_escape(k.retrieval_fingerprint))
  sb.write_string("\n  },\n")
  sb.write_string("  \"response\": {\n")
  sb.write_string("    \"text\": ")
  sb.write_string(json_escape(r.text))
  write_opt_int(sb, "input_tokens", r.input_tokens)
  sb.write_string(",\n")
  sb.write_string("    \"output_tokens\": ")
  match r.output_tokens {
    Some(v) => sb.write_string(v.to_string())
    None => sb.write_string("null")
  }
  sb.write_string(",\n")
  sb.write_string("    \"recorded_at\": ")
  sb.write_string(json_escape(r.recorded_at))
  sb.write_string(",\n")
  sb.write_string("    \"provider\": ")
  sb.write_string(json_escape(r.provider))
  sb.write_string(",\n")
  sb.write_string("    \"model\": ")
  sb.write_string(json_escape(r.model))
  sb.write_string("\n  }\n")
  sb.write_string("}\n")
  sb.to_string()
}

///|
fn get_obj(map : Map[String, Json], key : String) -> Map[String, Json]? {
  match map.get(key) {
    Some(Object(m)) => Some(m)
    _ => None
  }
}

///|
fn get_string(map : Map[String, Json], key : String) -> String? {
  match map.get(key) {
    Some(String(s)) => Some(s)
    _ => None
  }
}

///|
fn strict_nonneg_int_from_double(n : Double) -> Int? {
  if n < 0.0 || n > 2147483647.0 {
    return None
  }
  let i = n.to_int()
  if i.to_double() == n {
    Some(i)
  } else {
    None
  }
}

///|
fn get_int_opt(map : Map[String, Json], key : String) -> Int?? {
  match map.get(key) {
    None => Some(None)
    Some(Null) => Some(None)
    Some(Number(n, ..)) =>
      match strict_nonneg_int_from_double(n) {
        Some(i) => Some(Some(i))
        None => None
      }
    _ => None
  }
}

///|
fn require_exact_fields(
  m : Map[String, Json],
  expected : Array[String],
  what : String,
) -> Unit raise LlmError {
  if m.length() != expected.length() {
    raise InvalidCassette(what + " must have exactly the expected fields")
  }
  for k in expected {
    if m.get(k) is None {
      raise InvalidCassette(what + " is missing field " + k)
    }
  }
}

///|
pub fn parse_cassette_json(text : String) -> CassetteRecord raise LlmError {
  let root = @json.parse(text, reject_duplicate_keys=true) catch {
    _ => raise InvalidCassette("not valid JSON")
  }
  let obj = match root {
    Object(m) => m
    _ => raise InvalidCassette("top-level must be an object")
  }
  require_exact_fields(obj, ["key_version", "key_input", "response"], "top-level")
  let key_version = match obj.get("key_version") {
    Some(Number(n, ..)) =>
      match strict_nonneg_int_from_double(n) {
        Some(i) => i
        None => raise InvalidCassette("key_version must be an integer")
      }
    _ => raise InvalidCassette("missing or invalid key_version")
  }
  if key_version != CASSETTE_KEY_VERSION {
    raise InvalidCassette("unsupported key_version " + key_version.to_string())
  }
  let ki = match get_obj(obj, "key_input") {
    Some(m) => m
    None => raise InvalidCassette("missing key_input object")
  }
  require_exact_fields(
    ki,
    [
      "model", "temperature", "system_prompt_version", "template_version", "top_k",
      "question_normalized", "retrieval_fingerprint",
    ],
    "key_input",
  )
  let model = match get_string(ki, "model") {
    Some(s) => s
    None => raise InvalidCassette("key_input.model must be string")
  }
  let temperature = match ki.get("temperature") {
    Some(Number(n, ..)) => n
    _ => raise InvalidCassette("key_input.temperature must be number")
  }
  let spv = match get_string(ki, "system_prompt_version") {
    Some(s) => s
    None => raise InvalidCassette("key_input.system_prompt_version must be string")
  }
  let tv = match get_string(ki, "template_version") {
    Some(s) => s
    None => raise InvalidCassette("key_input.template_version must be string")
  }
  let tk = match ki.get("top_k") {
    Some(Number(n, ..)) =>
      match strict_nonneg_int_from_double(n) {
        Some(i) => i
        None => raise InvalidCassette("key_input.top_k must be an integer")
      }
    _ => raise InvalidCassette("key_input.top_k must be an integer")
  }
  if tk <= 0 {
    raise InvalidCassette("key_input.top_k must be > 0")
  }
  let qn = match get_string(ki, "question_normalized") {
    Some(s) => s
    None => raise InvalidCassette("key_input.question_normalized must be string")
  }
  let rf = match get_string(ki, "retrieval_fingerprint") {
    Some(s) => s
    None => raise InvalidCassette("key_input.retrieval_fingerprint must be string")
  }
  let key_input = CassetteKeyInput::{
    model,
    temperature,
    system_prompt_version: spv,
    template_version: tv,
    top_k: tk,
    question_normalized: qn,
    retrieval_fingerprint: rf,
  }
  let resp = match get_obj(obj, "response") {
    Some(m) => m
    None => raise InvalidCassette("missing response object")
  }
  require_exact_fields(
    resp,
    ["text", "input_tokens", "output_tokens", "recorded_at", "provider", "model"],
    "response",
  )
  let text = match get_string(resp, "text") {
    Some(s) => s
    None => raise InvalidCassette("response.text must be string")
  }
  let input_tokens = match get_int_opt(resp, "input_tokens") {
    Some(v) => v
    None => raise InvalidCassette("response.input_tokens must be integer or null")
  }
  let output_tokens = match get_int_opt(resp, "output_tokens") {
    Some(v) => v
    None => raise InvalidCassette("response.output_tokens must be integer or null")
  }
  let recorded_at = match get_string(resp, "recorded_at") {
    Some(s) if !s.is_empty() => s
    _ => raise InvalidCassette("response.recorded_at must be a non-empty string")
  }
  let provider = match get_string(resp, "provider") {
    Some(s) if !s.is_empty() => s
    _ => raise InvalidCassette("response.provider must be a non-empty string")
  }
  let rmodel = match get_string(resp, "model") {
    Some(s) if s == model => s
    Some(s) =>
      raise InvalidCassette(
        "response.model " + s + " does not match key_input.model " + model,
      )
    None => raise InvalidCassette("response.model must be string")
  }
  let response = CassetteResponse::{
    text,
    input_tokens,
    output_tokens,
    recorded_at,
    provider,
    model: rmodel,
  }
  CassetteRecord::{ key_version, key_input, response }
}

///|
/// Recomputes the key hash from key_input and compares with the filename stem.
pub fn verify_cassette_key(filename_stem : String, rec : CassetteRecord) -> String? {
  let expected = cassette_key(rec.key_input)
  if expected == filename_stem {
    None
  } else {
    Some("filename key " + filename_stem + " != recomputed " + expected)
  }
}

///|
/// Parse a cassette and immediately verify its content key against the filename key.
pub fn parse_cassette_json_for_key(
  filename_stem : String,
  text : String,
) -> CassetteRecord raise LlmError {
  let rec = parse_cassette_json(text)
  match verify_cassette_key(filename_stem, rec) {
    None => rec
    Some(m) => raise InvalidCassette("cassette content key mismatch: " + m)
  }
}

///|
pub fn cassette_path(dir : String, key : String) -> String {
  if dir == "/" || dir == "\\" {
    return dir + key + ".json"
  }
  let mut d = dir
  while d.has_suffix("/") || d.has_suffix("\\") {
    d = d[:d.length() - 1].to_owned()
  }
  if d.is_empty() {
    key + ".json"
  } else if d == "/" || d == "\\" {
    d + key + ".json"
  } else {
    d + "/" + key + ".json"
  }
}

///|
fn strip_utf8_bom(text : String) -> String {
  if text.has_prefix("\u{FEFF}") {
    String::from_array(text.to_array()[1:])
  } else {
    text
  }
}

///|
async fn ensure_dir(dir : String) -> Unit raise LlmError {
  if dir.is_empty() {
    return
  }
  let exists = @platform.path_exists(dir)
  if !exists {
    try @platform.ensure_dir(dir) catch {
      _ => raise InvalidCassette("cannot create cassette directory " + dir)
    }
  }
}

///|
pub async fn load_cassette(dir : String, key : String) -> CassetteRecord? raise LlmError {
  let path = cassette_path(dir, key)
  let exists = @platform.path_exists(path)
  if !exists {
    return None
  }
  let text = try @platform.read_text_file(path) catch {
    _ => raise InvalidCassette("cannot read " + path)
  }
  Some(parse_cassette_json_for_key(key, strip_utf8_bom(text)))
}

///|
pub async fn save_cassette(dir : String, rec : CassetteRecord) -> String raise LlmError {
  ensure_dir(dir)
  let key = cassette_key(rec.key_input)
  let path = cassette_path(dir, key)
  let data = @utf8.encode(cassette_to_json(rec))
  try @platform.write_bytes_file(path, data) catch {
    _ => raise InvalidCassette("cannot write " + path)
  }
  path
}

///|
fn pad_uint(value : Int64, width : Int) -> String {
  let raw = value.to_string()
  let sb = StringBuilder()
  let zeros = width - raw.length()
  let mut i = 0
  while i < zeros {
    sb.write_char('0')
    i += 1
  }
  sb.write_string(raw)
  sb.to_string()
}

///|
/// Format epoch milliseconds as RFC3339/ISO-8601 UTC (`YYYY-MM-DDTHH:MM:SSZ`).
pub fn format_utc_iso8601_epoch_ms(epoch_ms : Int64) -> String {
  let total_seconds = if epoch_ms >= 0L { epoch_ms / 1000L } else { 0L }
  let days = total_seconds / 86400L
  let sod = total_seconds % 86400L
  let hour = sod / 3600L
  let minute = (sod % 3600L) / 60L
  let second = sod % 60L
  // Howard Hinnant civil_from_days algorithm (days since 1970-01-01).
  let z = days + 719468L
  let era = (if z >= 0L { z } else { z - 146096L }) / 146097L
  let doe = z - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let y = yoe + era * 400L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let d = doy - (153L * mp + 2L) / 5L + 1L
  let m = if mp < 10L { mp + 3L } else { mp - 9L }
  let year = if m <= 2L { y + 1L } else { y }
  pad_uint(year, 4) +
  "-" +
  pad_uint(m, 2) +
  "-" +
  pad_uint(d, 2) +
  "T" +
  pad_uint(hour, 2) +
  ":" +
  pad_uint(minute, 2) +
  ":" +
  pad_uint(second, 2) +
  "Z"
}

///|
pub fn now_iso8601_utc() -> String {
  format_utc_iso8601_epoch_ms(@env.now().reinterpret_as_int64())
}

///|
/// Enforce that the live endpoint model matches the model embedded in key_input.
pub fn check_live_model_match(key_model : String, cfg_model : String) -> Unit raise LlmError {
  if key_model != cfg_model {
    raise ModelMismatch(key_model, cfg_model)
  }
}

///|
/// Live endpoint configuration read from LLM_BASE_URL / LLM_API_KEY / LLM_MODEL.
pub(all) struct LiveConfig {
  base_url : String
  api_key : String
  model : String
}

///|
pub fn live_config_from_env() -> LiveConfig? {
  let base = @env.get_env_var("LLM_BASE_URL").unwrap_or("")
  let key = @env.get_env_var("LLM_API_KEY").unwrap_or("")
  let model = @env.get_env_var("LLM_MODEL").unwrap_or("")
  if base.is_empty() || key.is_empty() || model.is_empty() {
    None
  } else {
    Some(LiveConfig::{ base_url: base, api_key: key, model })
  }
}

///|
pub(all) struct CompletionResult {
  text : String
  input_tokens : Int?
  output_tokens : Int?
  recorded_at : String
  provider : String
  model : String
  historical : Bool
  source : String
}

///|
pub(all) enum CompletionOutcome {
  Hit(CompletionResult)
  Miss(String)
}

///|
fn chat_completions_url(base : String) -> String {
  let mut b = base
  while b.has_suffix("/") {
    b = b[:b.length() - 1].to_owned()
  }
  if b.has_suffix("/chat/completions") {
    b
  } else {
    b + "/chat/completions"
  }
}

///|
fn url_has_host_prefix(url : String, prefix : String) -> Bool {
  if !url.has_prefix(prefix) {
    return false
  }
  let chars = url.to_array()
  let idx = prefix.length()
  if idx >= chars.length() {
    return true
  }
  let c = chars[idx]
  c == ':' || c == '/' || c == '?'
}

///|
/// https is required for remote endpoints; plain http is allowed only for
/// loopback hosts (local Ollama / vLLM / LM Studio debugging).
fn live_url_scheme_allowed(url : String) -> Bool {
  url.has_prefix("https://") ||
  url_has_host_prefix(url, "http://127.0.0.1") ||
  url_has_host_prefix(url, "http://localhost") ||
  url_has_host_prefix(url, "http://[::1]")
}

///|
#warnings("-unused_try")
async fn retry_backoff(attempt : Int) -> Unit noraise {
  try {
    @async.sleep(500 * attempt)
  } catch {
    _ => ()
  }
}

///|
async fn call_live(
  config : LiveConfig,
  system_prompt : String,
  user_prompt : String,
) -> CompletionResult raise LlmError {
  let url = chat_completions_url(config.base_url)
  if !live_url_scheme_allowed(url) {
    raise LiveNotConfigured(
      "LLM_BASE_URL must use https:// (or http:// loopback for local debugging): " +
      config.base_url,
    )
  }
  let msgs = @json.Json::array([
    @json.Json::object({
      "role": @json.Json::string("system"),
      "content": @json.Json::string(system_prompt),
    }),
    @json.Json::object({
      "role": @json.Json::string("user"),
      "content": @json.Json::string(user_prompt),
    }),
  ])
  let body = @json.Json::object({
    "model": @json.Json::string(config.model),
    "temperature": @json.Json::number(0.0),
    "stream": @json.Json::boolean(false),
    "messages": msgs,
  })
  // Bounded retry for transient transport failures and retryable HTTP status
  // (429 / 5xx). Each request has a platform-level timeout.
  let mut attempt = 0
  let mut final_response : @platform.HttpResult? = None
  let mut last_failure = "request to " + url + " failed"
  while attempt < 3 && final_response is None {
    attempt += 1
    let resp_opt : @platform.HttpResult? = try {
      Some(@platform.http_post_json(url, body, config.api_key))
    } catch {
      _ => None
    }
    match resp_opt {
      Some(resp) => {
        if resp.code >= 200 && resp.code < 300 {
          final_response = Some(resp)
        } else if (resp.code == 429 || resp.code >= 500) && attempt < 3 {
          last_failure = "HTTP " + resp.code.to_string() + ": " + resp.body_text[:300].to_owned()
          retry_backoff(attempt)
        } else {
          raise ApiError("HTTP " + resp.code.to_string() + ": " + resp.body_text[:500].to_owned())
        }
      }
      None => {
        last_failure = "request to " + url + " failed"
        if attempt < 3 {
          retry_backoff(attempt)
        }
      }
    }
  }
  let response = match final_response {
    Some(r) => r
    None => raise HttpFailure(last_failure)
  }
  let text = response.body_text
  let parsed = @json.parse(text, reject_duplicate_keys=true) catch {
    _ => raise ApiError("response is not JSON")
  }
  let obj = match parsed {
    Object(m) => m
    _ => raise ApiError("response JSON is not an object")
  }
  let choices = match obj.get("choices") {
    Some(Array(a)) => a
    _ => raise ApiError("response missing choices array")
  }
  if choices.length() == 0 {
    raise ApiError("response choices array is empty")
  }
  let content = match choices[0] {
    Object(cm) =>
      match cm.get("message") {
        Some(Object(mm)) =>
          match mm.get("content") {
            Some(String(s)) => s
            _ => raise ApiError("choices[0].message.content is not a string")
          }
        _ => raise ApiError("choices[0].message is missing")
      }
    _ => raise ApiError("choices[0] is not an object")
  }
  let mut input_tokens : Int? = None
  let mut output_tokens : Int? = None
  match obj.get("usage") {
    Some(Object(um)) => {
      match um.get("prompt_tokens") {
        Some(Number(n, ..)) =>
          match strict_nonneg_int_from_double(n) {
            Some(i) => input_tokens = Some(i)
            None => ()
          }
        _ => ()
      }
      match um.get("completion_tokens") {
        Some(Number(n, ..)) =>
          match strict_nonneg_int_from_double(n) {
            Some(i) => output_tokens = Some(i)
            None => ()
          }
        _ => ()
      }
    }
    _ => ()
  }
  CompletionResult::{
    text: content,
    input_tokens,
    output_tokens,
    recorded_at: now_iso8601_utc(),
    provider: "openai-compatible",
    model: config.model,
    historical: false,
    source: "live",
  }
}

///|
/// Provider policy:
/// - Live: network only, never reads/writes cassettes.
/// - Record: 补录 semantics — existing cassette is reused; missing key calls
///   live (requires env config) and writes the cassette.
/// - ReplayStrict: cassette only; miss returns Miss(key), never network.
/// - ReplayRecord: cassette only; miss returns Miss(key), never network
///   (the CLI `--replay=record` uses Record mode; see allows_network).
pub async fn complete(
  mode : ProviderMode,
  live : LiveConfig?,
  cassette_dir : String,
  key_input : CassetteKeyInput,
  system_prompt : String,
  user_prompt : String,
) -> CompletionOutcome raise LlmError {
  let key = cassette_key(key_input)
  match mode {
    Live => {
      match live {
        Some(cfg) => {
          check_live_model_match(key_input.model, cfg.model)
          let effective = LiveConfig::{
            base_url: cfg.base_url,
            api_key: cfg.api_key,
            model: key_input.model,
          }
          let res = call_live(effective, system_prompt, user_prompt)
          Hit(res)
        }
        None => raise LiveNotConfigured("set LLM_BASE_URL, LLM_API_KEY and LLM_MODEL")
      }
    }
    Record => {
      // 补录 semantics: reuse an existing cassette, only call live for misses.
      match load_cassette(cassette_dir, key) {
        Some(rec) => {
          Hit(CompletionResult::{
            text: rec.response.text,
            input_tokens: rec.response.input_tokens,
            output_tokens: rec.response.output_tokens,
            recorded_at: rec.response.recorded_at,
            provider: rec.response.provider,
            model: rec.response.model,
            historical: true,
            source: "replay",
          })
        }
        None => {
          match live {
            Some(cfg) => {
              check_live_model_match(key_input.model, cfg.model)
              let effective = LiveConfig::{
                base_url: cfg.base_url,
                api_key: cfg.api_key,
                model: key_input.model,
              }
              let res = call_live(effective, system_prompt, user_prompt)
              let rec = CassetteRecord::{
                key_version: CASSETTE_KEY_VERSION,
                key_input,
                response: CassetteResponse::{
                  text: res.text,
                  input_tokens: res.input_tokens,
                  output_tokens: res.output_tokens,
                  recorded_at: res.recorded_at,
                  provider: res.provider,
                  model: res.model,
                },
              }
              let saved_path = save_cassette(cassette_dir, rec)
              if saved_path.is_empty() {
                raise InvalidCassette("save_cassette returned an empty path")
              }
              Hit(CompletionResult::{
                text: res.text,
                input_tokens: res.input_tokens,
                output_tokens: res.output_tokens,
                recorded_at: res.recorded_at,
                provider: res.provider,
                model: res.model,
                historical: false,
                source: "record",
              })
            }
            None => raise LiveNotConfigured("set LLM_BASE_URL, LLM_API_KEY and LLM_MODEL")
          }
        }
      }
    }
    ReplayStrict | ReplayRecord => {
      match load_cassette(cassette_dir, key) {
        Some(rec) => {
          Hit(CompletionResult::{
            text: rec.response.text,
            input_tokens: rec.response.input_tokens,
            output_tokens: rec.response.output_tokens,
            recorded_at: rec.response.recorded_at,
            provider: rec.response.provider,
            model: rec.response.model,
            historical: true,
            source: "replay",
          })
        }
        None => Miss(key)
      }
    }
  }
}

///|
pub fn mode_from_flag(flag : String) -> ProviderMode? {
  match flag {
    "strict" => Some(ReplayStrict)
    "record" => Some(Record)
    "live" => Some(Live)
    "replay-record" => Some(ReplayRecord)
    _ => None
  }
}

///|
test "canonical key JSON is fixed order and stable" {
  let key = CassetteKeyInput::{
    model: "demo-model",
    temperature: 0.0,
    system_prompt_version: "cite-json-v2",
    template_version: "user-cite-template-v1",
    top_k: 4,
    question_normalized: "发布窗口",
    retrieval_fingerprint: "docs/deploy.md#0:0123abcd",
  }
  let canon = canonical_key_json(key)
  assert_eq(
    canon,
    "{\"model\":\"demo-model\",\"temperature\":0,\"system_prompt_version\":\"cite-json-v2\",\"template_version\":\"user-cite-template-v1\",\"top_k\":4,\"question_normalized\":\"发布窗口\",\"retrieval_fingerprint\":\"docs/deploy.md#0:0123abcd\"}",
  )
  assert_eq(cassette_key(key).length(), 64)
  assert_eq(cassette_key(key), @sha256.sha256_hex_string(canon))
}

///|
test "question normalization collapses whitespace" {
  assert_eq(normalize_question("  什么时候\n发布\t？ "), "什么时候 发布 ？")
  assert_eq(normalize_question(""), "")
}

///|
test "cassette json round trips and validates filename key" {
  let key = CassetteKeyInput::{
    model: "m",
    temperature: 0.0,
    system_prompt_version: "v",
    template_version: "t",
    top_k: 4,
    question_normalized: "q",
    retrieval_fingerprint: "a#0:12345678",
  }
  let rec = CassetteRecord::{
    key_version: 1,
    key_input: key,
    response: CassetteResponse::{
      text: "{\"refuse\":true,\"answer\":\"\",\"citations\":[]}",
      input_tokens: Some(10),
      output_tokens: None,
      recorded_at: "2026-01-01T00:00:00Z",
      provider: "test",
      model: "m",
    },
  }
  let text = cassette_to_json(rec)
  let parsed = parse_cassette_json(text) catch { _ => { assert_true(false); return } }
  assert_eq(cassette_key(parsed.key_input), cassette_key(key))
  assert_eq(parsed.response.text, rec.response.text)
  assert_eq(parsed.response.input_tokens, Some(10))
  assert_eq(parsed.response.output_tokens, None)
  assert_eq(verify_cassette_key(cassette_key(key), parsed), None)
  assert_true(verify_cassette_key("deadbeef", parsed) is Some(_))
}

///|
test "invalid cassette JSON is rejected" {
  let mut rejected = false
  try {
    let _ = parse_cassette_json("{not json")
  } catch {
    InvalidCassette(_) => rejected = true
    _ => ()
  }
  assert_true(rejected)
  let mut rejected2 = false
  try {
    let _ = parse_cassette_json("{\"key_version\":1}")
  } catch {
    InvalidCassette(_) => rejected2 = true
    _ => ()
  }
  assert_true(rejected2)
}

///|
test "mode flag parsing never maps strict to record" {
  assert_eq(mode_from_flag("strict"), Some(ReplayStrict))
  assert_eq(mode_from_flag("record"), Some(Record))
  assert_eq(mode_from_flag("live"), Some(Live))
  assert_eq(mode_from_flag("nope"), None)
}

///|
test "utc iso8601 formatting matches known epochs" {
  assert_eq(format_utc_iso8601_epoch_ms(0L), "1970-01-01T00:00:00Z")
  assert_eq(format_utc_iso8601_epoch_ms(1735689600000L), "2025-01-01T00:00:00Z")
  assert_eq(format_utc_iso8601_epoch_ms(1767225600000L), "2026-01-01T00:00:00Z")
}

///|
test "cassette content key is verified and non-integer numbers are rejected" {
  let key = CassetteKeyInput::{
    model: "m",
    temperature: 0.0,
    system_prompt_version: "v",
    template_version: "t",
    top_k: 4,
    question_normalized: "q",
    retrieval_fingerprint: "a#0:12345678",
  }
  let rec = CassetteRecord::{
    key_version: 1,
    key_input: key,
    response: CassetteResponse::{
      text: "{}",
      input_tokens: Some(3),
      output_tokens: None,
      recorded_at: "2026-01-01T00:00:00Z",
      provider: "test",
      model: "m",
    },
  }
  let text = cassette_to_json(rec)
  let good_key = cassette_key(key)
  let ok = parse_cassette_json_for_key(good_key, text) catch { _ => { assert_true(false); return } }
  assert_eq(cassette_key(ok.key_input), good_key)
  let mut mismatch = false
  try {
    let _ = parse_cassette_json_for_key("deadbeef", text)
  } catch {
    InvalidCassette(_) => mismatch = true
    _ => ()
  }
  assert_true(mismatch)
  let bad_top_k = text.replace_all(old="\"top_k\": 4", new="\"top_k\": 4.9")
  let mut bad_tk = false
  try {
    let _ = parse_cassette_json(bad_top_k)
  } catch {
    InvalidCassette(_) => bad_tk = true
    _ => ()
  }
  assert_true(bad_tk)
  let bad_version = text.replace_all(old="\"key_version\": 1", new="\"key_version\": 1.9")
  let mut bad_v = false
  try {
    let _ = parse_cassette_json(bad_version)
  } catch {
    InvalidCassette(_) => bad_v = true
    _ => ()
  }
  assert_true(bad_v)
  let bad_tokens = text.replace_all(old="\"input_tokens\":3", new="\"input_tokens\":3.5")
  let mut bad_tok = false
  try {
    let _ = parse_cassette_json(bad_tokens)
  } catch {
    InvalidCassette(_) => bad_tok = true
    _ => ()
  }
  assert_true(bad_tok)
}

///|
test "live model mismatch is rejected before recording" {
  let mut caught = false
  try {
    check_live_model_match("oracle-model", "deepseek-chat")
  } catch {
    ModelMismatch(_, _) => caught = true
    _ => ()
  }
  assert_true(caught)
  let mut caught2 = false
  try {
    check_live_model_match("same", "same")
  } catch {
    _ => caught2 = true
  }
  assert_eq(caught2, false)
}

///|
test "cassette loader strips utf8 bom and live scheme restricts plaintext to loopback" {
  assert_eq(strip_utf8_bom("\u{FEFF}{\"a\":1}"), "{\"a\":1}")
  assert_eq(strip_utf8_bom("plain"), "plain")
  assert_true(live_url_scheme_allowed("https://api.example.com/v1/chat/completions"))
  assert_true(live_url_scheme_allowed("http://localhost:11434/v1/chat/completions"))
  assert_true(live_url_scheme_allowed("http://127.0.0.1:8000/v1/chat/completions"))
  assert_true(live_url_scheme_allowed("http://[::1]:8000/v1/chat/completions"))
  assert_eq(live_url_scheme_allowed("http://api.example.com/v1/chat/completions"), false)
  assert_eq(live_url_scheme_allowed("http://localhost.evil.com/v1/chat/completions"), false)
  assert_eq(live_url_scheme_allowed("http://127.0.0.1.evil.com/v1/chat/completions"), false)
}

///|
test "cassette path preserves unix root" {
  assert_eq(cassette_path("/", "abc"), "/abc.json")
  assert_eq(cassette_path("dir/", "abc"), "dir/abc.json")
  assert_eq(cassette_path("", "abc"), "abc.json")
}

///|
fn cassette_parse_is_rejected(text : String) -> Bool {
  try {
    let _ = parse_cassette_json(text)
    false
  } catch {
    InvalidCassette(_) => true
    _ => false
  }
}

///|
test "cassette parser enforces exact fields metadata and response model" {
  let key = CassetteKeyInput::{
    model: "m",
    temperature: 0.0,
    system_prompt_version: "v",
    template_version: "t",
    top_k: 4,
    question_normalized: "q",
    retrieval_fingerprint: "a#0:12345678",
  }
  let rec = CassetteRecord::{
    key_version: 1,
    key_input: key,
    response: CassetteResponse::{
      text: "{\"refuse\":true,\"answer\":\"\",\"citations\":[]}",
      input_tokens: Some(10),
      output_tokens: Some(5),
      recorded_at: "2026-01-01T00:00:00Z",
      provider: "test",
      model: "m",
    },
  }
  let json = cassette_to_json(rec)
  assert_eq(cassette_parse_is_rejected(json), false)
  let top_extra = json.replace_all(
    old="  \"key_input\": {",
    new="  \"evil_extra\": 1,\n  \"key_input\": {",
  )
  assert_true(cassette_parse_is_rejected(top_extra))
  let key_extra = json.replace_all(
    old="    \"question_normalized\": \"q\",",
    new="    \"question_normalized\": \"q\",\n    \"evil\": 1,",
  )
  assert_true(cassette_parse_is_rejected(key_extra))
  let response_extra = json.replace_all(
    old="    \"provider\": \"test\",",
    new="    \"provider\": \"test\",\n    \"evil\": 2,",
  )
  assert_true(cassette_parse_is_rejected(response_extra))
  let missing_recorded = json.replace_all(
    old="    \"recorded_at\": \"2026-01-01T00:00:00Z\",\n",
    new="",
  )
  assert_true(cassette_parse_is_rejected(missing_recorded))
  let empty_recorded = json.replace_all(
    old="\"recorded_at\": \"2026-01-01T00:00:00Z\"",
    new="\"recorded_at\": \"\"",
  )
  assert_true(cassette_parse_is_rejected(empty_recorded))
  let missing_provider = json.replace_all(
    old="    \"provider\": \"test\",\n",
    new="",
  )
  assert_true(cassette_parse_is_rejected(missing_provider))
  let empty_provider = json.replace_all(
    old="\"provider\": \"test\"",
    new="\"provider\": \"\"",
  )
  assert_true(cassette_parse_is_rejected(empty_provider))
  let wrong_model = json.replace_all(
    old="    \"provider\": \"test\",\n    \"model\": \"m\"",
    new="    \"provider\": \"test\",\n    \"model\": \"gpt-4o\"",
  )
  assert_true(cassette_parse_is_rejected(wrong_model))
}
