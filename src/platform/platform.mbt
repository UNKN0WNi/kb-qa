///|
pub suberror PlatformError {
  PlatformMessage(String)
}

///|
pub fn PlatformError::message(self : PlatformError) -> String {
  match self {
    PlatformMessage(m) => m
  }
}

///|
#derive(Debug, Eq)
#warnings("-unused_constructor")
pub enum FileKind {
  Dir
  Reg
  Other
}

///|
pub(all) struct HttpResult {
  code : Int
  body_text : String
}

///|
pub fn module_summary() -> String {
  "platform: native fs/http; non-native stubs fail explicitly (pure modules stay cross-target)"
}
