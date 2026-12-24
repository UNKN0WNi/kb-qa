///|
/// File formats admitted by the ingestion boundary.
#derive(Debug, Eq)
pub enum SourceKind {
  Markdown
  PlainText
  Html
}

///|
/// Normalized text document ready for chunking. `relpath` uses forward slashes
/// relative to the ingested root directory.
pub struct Document {
  relpath : String
  text : String
  kind : SourceKind
}

///|
pub const ENCODING_POLICY : String = "utf-8; strip UTF-8 BOM; CRLF and CR to LF; reject unsupported encodings"

///|
pub fn module_summary() -> String {
  "ingest: md/html/txt boundary; policy=" + ENCODING_POLICY
}

///|
test "all source kinds and document contract are constructible" {
  let kinds = [Markdown, PlainText, Html]
  assert_eq(kinds.length(), 3)
  let doc = Document::{
    relpath: "corpus/ops-handbook/deploy.md",
    text: "# 发布窗口\n",
    kind: Markdown,
  }
  assert_eq(doc.kind, Markdown)
  assert_eq(doc.relpath, "corpus/ops-handbook/deploy.md")
  assert_eq(doc.text.length() > 0, true)
}
