///|
pub suberror EvalError {
  EvalIoError(String)
  EvalDataError(String)
  EvalDrift(Array[String])
}

///|
pub fn eval_io_error(msg : String) -> EvalError {
  EvalIoError(msg)
}

///|
pub fn eval_drift_error(diffs : Array[String]) -> EvalError {
  EvalDrift(diffs)
}

///|
pub fn eval_io_error_message(e : EvalError) -> String {
  EvalError::message(e)
}

///|
pub fn EvalError::message(self : EvalError) -> String {
  match self {
    EvalIoError(m) => "I/O error: " + m
    EvalDataError(m) => "data error: " + m
    EvalDrift(diffs) => {
      let sb = StringBuilder()
      sb.write_string("manifest drift detected (run `kb ingest` explicitly to rebuild):")
      for d in diffs {
        sb.write_string("\n  - ")
        sb.write_string(d)
      }
      sb.to_string()
    }
  }
}

///|
async fn ensure_parent_dir(path : String) -> Unit raise EvalError {
  let mut sep = -1
  let chars = path.to_array()
  for i in 0..<chars.length() {
    if chars[i] == '/' || chars[i] == '\\' {
      sep = i
    }
  }
  if sep <= 0 {
    return
  }
  let dir = String::from_array(chars[0:sep])
  if dir.is_empty() {
    return
  }
  let exists = @platform.path_exists(dir)
  if !exists {
    try @platform.ensure_dir(dir) catch {
      _ => raise EvalIoError("cannot create directory " + dir)
    }
  }
}

///|
pub async fn read_text(path : String) -> String raise EvalError {
  let exists = @platform.path_exists(path)
  if !exists {
    raise EvalIoError("file not found: " + path)
  }
  let text = try @platform.read_text_file(path) catch {
    _ => raise EvalIoError("cannot read " + path)
  }
  // Strip a UTF-8 BOM if a platform reader preserves it; JSONL/JSON parsers
  // must not fail on BOM-prefixed tracked fixtures.
  if text.has_prefix("\u{FEFF}") {
    String::from_array(text.to_array()[1:])
  } else {
    text
  }
}

///|
pub async fn write_text(path : String, content : String) -> Unit raise EvalError {
  ensure_parent_dir(path)
  try @platform.write_bytes_file(path, @utf8.encode(content)) catch {
    _ => raise EvalIoError("cannot create " + path)
  }
}

///|
pub async fn path_exists(path : String) -> Bool {
  @platform.path_exists(path)
}
