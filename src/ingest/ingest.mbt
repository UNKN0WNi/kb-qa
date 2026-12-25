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
///|
pub suberror IngestError {
  InvalidUtf8(String)
  IoFailure(String)
}

///|
pub fn IngestError::message(self : IngestError) -> String {
  match self {
    InvalidUtf8(m) => "invalid UTF-8 input: " + m
    IoFailure(m) => "I/O failure: " + m
  }
}

///|
pub fn kind_from_path(path : String) -> SourceKind? {
  let lower = path.to_lower()
  if lower.has_suffix(".md") || lower.has_suffix(".markdown") {
    Some(Markdown)
  } else if lower.has_suffix(".txt") {
    Some(PlainText)
  } else if lower.has_suffix(".html") || lower.has_suffix(".htm") {
    Some(Html)
  } else {
    None
  }
}

///|
pub fn kind_label(kind : SourceKind) -> String {
  match kind {
    Markdown => "markdown"
    PlainText => "plain_text"
    Html => "html"
  }
}

///|
fn bytes_starts_with_bom(raw : Bytes) -> Bool {
  raw.length() >= 3 &&
  raw[0].to_int() == 0xEF &&
  raw[1].to_int() == 0xBB &&
  raw[2].to_int() == 0xBF
}

///|
/// Normalize line endings: CRLF and lone CR both become LF. Locale independent.
pub fn normalize_newlines(text : String) -> String {
  let chars = text.to_array()
  let sb = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    let ch = chars[i]
    if ch == '\r' {
      if i + 1 < chars.length() && chars[i + 1] == '\n' {
        i += 1
      }
      sb.write_char('\n')
    } else {
      sb.write_char(ch)
    }
    i += 1
  }
  sb.to_string()
}

///|
fn has_nul_byte(raw : Bytes) -> Bool {
  for i in 0..<raw.length() {
    if raw[i].to_int() == 0 {
      return true
    }
  }
  false
}

///|
/// Decode raw bytes as strict UTF-8 (BOM stripped), normalize newlines.
/// Invalid UTF-8 is rejected, never silently replaced with '?'.
pub fn normalize_text(raw : Bytes) -> String raise IngestError {
  if has_nul_byte(raw) {
    raise InvalidUtf8("input contains NUL byte (binary file?)")
  }
  let start = if bytes_starts_with_bom(raw) { 3 } else { 0 }
  let decoded = @utf8.decode(raw[start:], ignore_bom=true) catch {
    _ => raise InvalidUtf8("malformed UTF-8 byte sequence")
  }
  normalize_newlines(decoded)
}

///|
fn is_block_tag(tag : String) -> Bool {
  if tag.length() == 2 && tag[0] == 'h' && tag[1] >= '1' && tag[1] <= '6' {
    return true
  }
  tag == "p" ||
  tag == "div" ||
  tag == "br" ||
  tag == "hr" ||
  tag == "li" ||
  tag == "ul" ||
  tag == "ol" ||
  tag == "tr" ||
  tag == "td" ||
  tag == "th" ||
  tag == "table" ||
  tag == "thead" ||
  tag == "tbody" ||
  tag == "tfoot" ||
  tag == "section" ||
  tag == "article" ||
  tag == "header" ||
  tag == "footer" ||
  tag == "nav" ||
  tag == "aside" ||
  tag == "main" ||
  tag == "blockquote" ||
  tag == "pre" ||
  tag == "figure" ||
  tag == "figcaption" ||
  tag == "dt" ||
  tag == "dd"
}

///|
fn ascii_lower(ch : Char) -> Char {
  if ch >= 'A' && ch <= 'Z' {
    Int::unsafe_to_char(ch.to_int() + 32)
  } else {
    ch
  }
}

///|
fn ascii_lower_string(s : String) -> String {
  let chars = s.to_array()
  let out = Array(capacity=chars.length())
  for ch in chars {
    out.push(ascii_lower(ch))
  }
  String::from_array(out)
}

///|
fn decode_entity(entity : String) -> String? {
  if entity == "amp" {
    return Some("&")
  }
  if entity == "lt" {
    return Some("<")
  }
  if entity == "gt" {
    return Some(">")
  }
  if entity == "quot" {
    return Some("\"")
  }
  if entity == "apos" {
    return Some("'")
  }
  if entity == "nbsp" {
    return Some(" ")
  }
  if entity.length() >= 2 && entity[0] == '#' {
    let mut value = 0
    if entity.length() >= 3 && (entity[1] == 'x' || entity[1] == 'X') {
      for i in 2..<entity.length() {
        let c = entity[i]
        let d = if c >= '0' && c <= '9' {
          c.to_int() - 48
        } else if c >= 'a' && c <= 'f' {
          c.to_int() - 87
        } else if c >= 'A' && c <= 'F' {
          c.to_int() - 55
        } else {
          return None
        }
        value = value * 16 + d
        if value > 0x10FFFF {
          return None
        }
      }
    } else {
      for i in 1..<entity.length() {
        let c = entity[i]
        if c < '0' || c > '9' {
          return None
        }
        value = value * 10 + (c.to_int() - 48)
        if value > 0x10FFFF {
          return None
        }
      }
    }
    if value == 0 {
      return None
    }
    match Int::to_char(value) {
      Some(ch) => Some(ch.to_string())
      None => None
    }
  } else {
    None
  }
}

///|
fn tidy_html_text(s : String) -> String {
  // Collapse spaces/tabs on each line, trim line ends, collapse blank lines.
  let chars = s.to_array()
  let lines : Array[String] = []
  let cur = StringBuilder()
  let mut last_space = false
  let mut i = 0
  while i <= chars.length() {
    if i == chars.length() || chars[i] == '\n' {
      let line = cur.to_string().trim().to_owned()
      lines.push(line)
      cur.reset()
      last_space = false
    } else {
      let ch = chars[i]
      if ch == ' ' || ch == '\t' || ch == '\u{00A0}' {
        if !cur.is_empty() && !last_space {
          cur.write_char(' ')
          last_space = true
        }
      } else {
        cur.write_char(ch)
        last_space = false
      }
    }
    i += 1
  }
  let out = StringBuilder()
  let mut blank_run = 0
  let mut wrote_any = false
  for line in lines {
    if line.is_empty() {
      if wrote_any {
        blank_run += 1
        if blank_run <= 1 {
          out.write_char('\n')
        }
      }
    } else {
      if wrote_any && blank_run == 0 {
        out.write_char('\n')
      }
      out.write_string(line)
      blank_run = 0
      wrote_any = true
    }
  }
  out.to_string().trim().to_owned()
}

///|
/// Convert a small well-formed subset of HTML to plain text while keeping
/// block-level line breaks. Scripts/styles are dropped and common entities decoded.
pub fn html_to_text(html : String) -> String {
  let chars = html.to_array()
  let sb = StringBuilder()
  let n = chars.length()
  let mut i = 0
  let mut skip_tag : String? = None
  while i < n {
    let ch = chars[i]
    match skip_tag {
      Some(tag) => {
        // Look for the matching closing tag "</tag".
        if ch == '<' && i + 1 < n && chars[i + 1] == '/' {
          let mut j = i + 2
          while j < n && (chars[j] == ' ' || chars[j] == '\t') {
            j += 1
          }
          let start = j
          while j < n && ascii_lower(chars[j]) >= 'a' && ascii_lower(chars[j]) <= 'z' {
            j += 1
          }
          let name = ascii_lower_string(String::from_array(chars[start:j]))
          if name == tag {
            let mut k = j
            while k < n && chars[k] != '>' {
              k += 1
            }
            i = k + 1
            skip_tag = None
            continue
          }
        }
        i += 1
        continue
      }
      None => ()
    }
    if ch == '<' {
      // Comment? Preserve the rest as text if an unterminated comment is found.
      if i + 3 < n && chars[i + 1] == '!' && chars[i + 2] == '-' && chars[i + 3] == '-' {
        let mut j = i + 4
        let mut found = false
        while j + 2 < n {
          if chars[j] == '-' && chars[j + 1] == '-' && chars[j + 2] == '>' {
            found = true
            break
          }
          j += 1
        }
        if found {
          i = j + 3
          continue
        }
        sb.write_char('<')
        i += 1
        continue
      }
      // Only treat '<' as a tag opener when followed by a letter, '/', '!' or '?'.
      let tag_like = if i + 1 < n {
        let c = chars[i + 1]
        let lc = ascii_lower(c)
        (lc >= 'a' && lc <= 'z') || c == '/' || c == '!' || c == '?'
      } else {
        false
      }
      if !tag_like {
        sb.write_char('<')
        i += 1
        continue
      }
      let mut j = i + 1
      let closing = j < n && chars[j] == '/'
      if closing {
        j += 1
      }
      while j < n && (chars[j] == ' ' || chars[j] == '\t' || chars[j] == '\n') {
        j += 1
      }
      let start = j
      while j < n && ascii_lower(chars[j]) >= 'a' && ascii_lower(chars[j]) <= 'z' {
        j += 1
      }
      let name = ascii_lower_string(String::from_array(chars[start:j]))
      let mut k = j
      while k < n && chars[k] != '>' && chars[k] != '<' {
        k += 1
      }
      if k >= n || chars[k] != '>' {
        // Unterminated tag: treat this '<' as literal text, never swallow the rest.
        sb.write_char('<')
        i += 1
        continue
      }
      let self_closing = k > 0 && chars[k - 1] == '/'
      i = k + 1
      if (name == "script" || name == "style") && !closing && !self_closing {
        skip_tag = Some(name)
      } else if is_block_tag(name) || name == "br" {
        sb.write_char('\n')
      }
      continue
    }
    if ch == '&' {
      let mut j = i + 1
      let limit = if i + 12 < n { i + 12 } else { n }
      while j < limit && chars[j] != ';' && chars[j] != '<' && chars[j] != ' ' {
        j += 1
      }
      if j < limit && chars[j] == ';' {
        let ent = String::from_array(chars[i + 1:j])
        match decode_entity(ent) {
          Some(decoded) => {
            sb.write_string(decoded)
            i = j + 1
            continue
          }
          None => ()
        }
      }
    }
    sb.write_char(ch)
    i += 1
  }
  tidy_html_text(sb.to_string())
}

///|
/// One accepted source file with provenance hashes.
pub struct ScannedFile {
  relpath : String
  source_sha256 : String
  byte_len : Int
  doc : Document
}

///|
pub struct SkippedFile {
  relpath : String
  reason : String
}

///|
pub struct ScanReport {
  files : Array[ScannedFile]
  skipped : Array[SkippedFile]
}

///|
pub fn make_document(relpath : String, raw : Bytes, kind : SourceKind) -> Document raise IngestError {
  let text = normalize_text(raw)
  let text = match kind {
    Html => html_to_text(text)
    _ => text
  }
  Document::{ relpath, text, kind }
}

///|
fn join_abs(dir : String, name : String) -> String {
  if dir.has_suffix("/") || dir.has_suffix("\\") {
    dir + name
  } else {
    dir + "/" + name
  }
}

///|
fn join_rel(prefix : String, name : String) -> String {
  if prefix.is_empty() {
    name
  } else if prefix.has_suffix("/") {
    prefix + name
  } else {
    prefix + "/" + name
  }
}

///|
pub fn trim_prefix(prefix : String) -> String {
  let s = prefix.replace_all(old="\\", new="/")
  let mut p = s
  while p.has_prefix("./") {
    p = p[2:].to_owned()
  }
  while p.has_prefix("/") {
    p = p[1:].to_owned()
  }
  while p.has_suffix("/") {
    p = p[:p.length() - 1].to_owned()
  }
  p
}

///|
async fn scan_walk(
  dir_abs : String,
  rel_prefix : String,
  files : Array[ScannedFile],
  skipped : Array[SkippedFile],
) -> Unit raise IngestError {
  let raw_names = try @platform.list_dir(dir_abs) catch {
    _ => raise IoFailure("cannot list directory " + dir_abs)
  }
  let names : Array[String] = raw_names
  names.sort_by(fn(a, b) { @textcmp.compare_codepoints(a, b) })
  for name in names {
    if name == "_build" || name == "node_modules" || name.has_prefix(".") {
      continue
    }
    let path = join_abs(dir_abs, name)
    let rel = join_rel(rel_prefix, name)
    let kind = try @platform.file_kind(path) catch {
      _ => {
        skipped.push(SkippedFile::{ relpath: rel, reason: "unknown file kind" })
        continue
      }
    }
    match kind {
      Dir => scan_walk(path, rel, files, skipped)
      Reg => {
        match kind_from_path(name) {
          Some(kind) => {
            let raw = try @platform.read_bytes(path) catch {
              _ => {
                skipped.push(SkippedFile::{
                  relpath: rel,
                  reason: "I/O failure: cannot read file",
                })
                continue
              }
            }
            let sha = @sha256.sha256_hex_bytes(raw)
            let doc = try make_document(rel, raw, kind) catch {
              e => {
                skipped.push(SkippedFile::{ relpath: rel, reason: e.message() })
                continue
              }
            }
            files.push(ScannedFile::{
              relpath: rel,
              source_sha256: sha,
              byte_len: raw.length(),
              doc,
            })
          }
          None => skipped.push(SkippedFile::{ relpath: rel, reason: "unsupported extension" })
        }
      }
      _ => skipped.push(SkippedFile::{ relpath: rel, reason: "not a regular file" })
    }
  }
}

///|
/// Recursively scan `root` for md/html/txt files. `prefix` is prepended to every
/// relpath (forward slashes); pass the directory basename to get `corpus/...`
/// style ids as used by the smoke fixtures.
pub async fn scan_directory(root : String, prefix : String) -> ScanReport raise IngestError {
  let files : Array[ScannedFile] = []
  let skipped : Array[SkippedFile] = []
  let norm_prefix = trim_prefix(prefix)
  scan_walk(root, norm_prefix, files, skipped)
  let sorted = files.copy()
  sorted.sort_by(fn(a, b) { @textcmp.compare_codepoints(a.relpath, b.relpath) })
  let sorted_skipped = skipped.copy()
  sorted_skipped.sort_by(fn(a, b) { @textcmp.compare_codepoints(a.relpath, b.relpath) })
  ScanReport::{ files: sorted, skipped: sorted_skipped }
}

///|
test "encoding normalization strips BOM and normalizes CRLF/CR" {
  let raw = b"\xEF\xBB\xBFa\r\nb\rc\n"
  let text = normalize_text(raw) catch { _ => "" }
  assert_eq(text, "a\nb\nc\n")
  let no_bom = normalize_text(b"plain") catch { _ => "" }
  assert_eq(no_bom, "plain")
}

///|
test "invalid UTF-8 is rejected instead of replaced" {
  let bad = b"ok\xFF\xFE"
  let mut rejected = false
  try {
    let _ = normalize_text(bad)
  } catch {
    InvalidUtf8(_) => rejected = true
    _ => ()
  }
  assert_true(rejected)
}

///|
test "html conversion keeps block breaks and decodes entities" {
  let html = "<html><head><title>T</title><style>p{color:red}</style></head><body><h1>标题 &amp; 说明</h1><p>第一段<br>换行</p><script>alert(1)</script><p>第二段&nbsp;&#x4E2D;</p></body></html>"
  let text = html_to_text(html)
  assert_true(text.contains("标题 & 说明"))
  assert_true(text.contains("第一段\n换行"))
  assert_true(text.contains("第二段 中"))
  assert_eq(text.contains("alert"), false)
  assert_eq(text.contains("color:red"), false)
}

///|
test "source kind detection is extension based" {
  assert_eq(kind_from_path("a/b.md"), Some(Markdown))
  assert_eq(kind_from_path("a/b.HTML"), Some(Html))
  assert_eq(kind_from_path("a/b.txt"), Some(PlainText))
  assert_eq(kind_from_path("a/b.pdf"), None)
}

///|
test "prefix trimming normalizes separators" {
  assert_eq(trim_prefix("./corpus/"), "corpus")
  assert_eq(trim_prefix("a\\b\\"), "a/b")
  assert_eq(trim_prefix(""), "")
}

///|
test "html keeps bare less-than and unterminated tags" {
  let t1 = html_to_text("<p>阈值 10 < 20 正常</p><p>第二段</p>")
  assert_true(t1.contains("10 < 20"))
  assert_true(t1.contains("第二段"))
  let t2 = html_to_text("<p>未闭合 <b 文本仍保留</p><p>下一段</p>")
  assert_true(t2.contains("未闭合 <b 文本仍保留"))
  assert_true(t2.contains("下一段"))
  let t3 = html_to_text("<p>a < b 且 c <d 没有闭合")
  assert_true(t3.contains("a < b"))
  assert_true(t3.contains("c <d 没有闭合"))
}
