///|
#cfg(target = "native")
pub async fn list_dir(dir : String) -> Array[String] raise PlatformError {
  try @fs.readdir(dir, include_hidden=false) catch {
    _ => raise PlatformMessage("cannot list directory " + dir)
  }
}

///|
#cfg(target = "native")
pub async fn file_kind(path : String) -> FileKind raise PlatformError {
  let k = try @fs.kind(path, follow_symlink=false) catch {
    _ => raise PlatformMessage("cannot stat " + path)
  }
  match k {
    Directory => Dir
    Regular => Reg
    _ => Other
  }
}

///|
#cfg(target = "native")
pub async fn read_bytes(path : String) -> Bytes raise PlatformError {
  try @fs.read_binary(path) catch {
    _ => raise PlatformMessage("cannot read " + path)
  }
}

///|
#cfg(target = "native")
pub async fn read_text_file(path : String) -> String raise PlatformError {
  try @fs.read_text(path) catch {
    _ => raise PlatformMessage("cannot read " + path)
  }
}

///|
#cfg(target = "native")
pub async fn path_exists(path : String) -> Bool noraise {
  try @fs.exists(path) catch { _ => false }
}

///|
#cfg(target = "native")
pub async fn ensure_dir(dir : String) -> Unit raise PlatformError {
  if dir.is_empty() {
    return
  }
  let exists = try @fs.exists(dir) catch { _ => false }
  if !exists {
    try @fs.mkdir(dir, recursive=true, allow_existing=true) catch {
      _ => raise PlatformMessage("cannot create directory " + dir)
    }
  }
}

///|
#cfg(target = "native")
pub async fn write_bytes_file(path : String, data : Bytes) -> Unit raise PlatformError {
  let f = try @fs.create(path, allow_existing=true) catch {
    _ => raise PlatformMessage("cannot create " + path)
  }
  try f.write(data) catch {
    _ => {
      f.close()
      raise PlatformMessage("cannot write " + path)
    }
  }
  f.close()
}

///|
#cfg(target = "native")
pub async fn http_post_json(
  url : String,
  body : @json.Json,
  bearer_token : String,
) -> HttpResult raise PlatformError {
  // The timeout covers both response headers and reading the full body.
  let reply = try @async.with_timeout_opt(60_000, () => {
    let (resp, msg) = @http.post_json(url, body, headers={
      "Content-Type": "application/json",
      "Authorization": "Bearer " + bearer_token,
    })
    let text = try msg.text() catch {
      _ => raise PlatformMessage("cannot read HTTP response body")
    }
    (resp, text)
  }) catch {
    _ => raise PlatformMessage("HTTP request to " + url + " failed")
  }
  let (resp, text) = match reply {
    Some(pair) => pair
    None => raise PlatformMessage("HTTP request to " + url + " timed out after 60s (including response body)")
  }
  HttpResult::{ code: resp.code.to_int(), body_text: text }
}
