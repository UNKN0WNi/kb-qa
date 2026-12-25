///|
#cfg(not(target = "native"))
pub async fn list_dir(dir : String) -> Array[String] raise PlatformError {
  @async.pause()
  raise PlatformMessage("filesystem I/O is only available in native builds (list " + dir + ")")
}

///|
#cfg(not(target = "native"))
pub async fn file_kind(path : String) -> FileKind raise PlatformError {
  @async.pause()
  raise PlatformMessage("filesystem I/O is only available in native builds (stat " + path + ")")
}

///|
#cfg(not(target = "native"))
pub async fn read_bytes(path : String) -> Bytes raise PlatformError {
  @async.pause()
  raise PlatformMessage("filesystem I/O is only available in native builds (read " + path + ")")
}

///|
#cfg(not(target = "native"))
pub async fn read_text_file(path : String) -> String raise PlatformError {
  @async.pause()
  raise PlatformMessage("filesystem I/O is only available in native builds (read " + path + ")")
}

///|
#cfg(not(target = "native"))
pub async fn path_exists(path : String) -> Bool noraise {
  let _ = path
  @async.pause()
  false
}

///|
#cfg(not(target = "native"))
pub async fn ensure_dir(dir : String) -> Unit raise PlatformError {
  @async.pause()
  raise PlatformMessage("filesystem I/O is only available in native builds (mkdir " + dir + ")")
}

///|
#cfg(not(target = "native"))
pub async fn write_bytes_file(path : String, data : Bytes) -> Unit raise PlatformError {
  let _ = data
  @async.pause()
  raise PlatformMessage("filesystem I/O is only available in native builds (write " + path + ")")
}

///|
#cfg(not(target = "native"))
pub async fn http_post_json(
  url : String,
  body : @json.Json,
  bearer_token : String,
) -> HttpResult raise PlatformError {
  let _ = body
  let _ = bearer_token
  @async.pause()
  raise PlatformMessage("live HTTP is only available in native builds (" + url + ")")
}
