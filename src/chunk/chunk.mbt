///|
/// Bump whenever chunk boundaries or context-prefix rules change.
pub const CHUNKING_VERSION : String = "v1"

///|
/// Coordinates for human-verifiable citation lookup.
/// Lines are 1-based inclusive; byte offsets are half-open [start_byte, end_byte)
/// measured over normalized UTF-8 text.
pub struct ChunkMeta {
  relpath : String
  index : Int
  start_line : Int
  end_line : Int
  start_byte : Int
  end_byte : Int
  heading_path : String
  content_sha8 : String
}

///|
pub fn logical_id(meta : ChunkMeta) -> String {
  meta.relpath + "#" + meta.index.to_string()
}

///|
pub fn module_summary() -> String {
  "chunk: self-owned splitter; version=" + CHUNKING_VERSION
}

///|
test "logical chunk id is relpath#index" {
  let meta = ChunkMeta::{
    relpath: "docs/deploy.md",
    index: 3,
    start_line: 40,
    end_line: 58,
    start_byte: 1024,
    end_byte: 1536,
    heading_path: "部署 > 回滚",
    content_sha8: "0123abcd",
  }
  assert_eq(logical_id(meta), "docs/deploy.md#3")
}
