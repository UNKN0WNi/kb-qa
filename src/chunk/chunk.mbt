///|
/// Bump whenever chunk boundaries or context-prefix rules change.
pub const CHUNKING_VERSION : String = "v3"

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
///|
pub const MD_TARGET_TOKENS : Int = 400
pub const MD_MAX_TOKENS : Int = 600
pub const WINDOW_TARGET_TOKENS : Int = 400
pub const WINDOW_OVERLAP_TOKENS : Int = 50

///|
/// A chunk carries its metadata plus the exact normalized text slice.
pub struct Chunk {
  meta : ChunkMeta
  content : String
}

///|
pub fn chunk_id(chunk : Chunk) -> String {
  logical_id(chunk.meta)
}

///|
fn is_ws_char(ch : Char) -> Bool {
  ch == ' ' ||
  ch == '\t' ||
  ch == '\n' ||
  ch == '\r' ||
  ch == '\u{00A0}' ||
  ch == '\u{3000}'
}

///|
fn utf8_len_of_char(ch : Char) -> Int {
  let v = ch.to_int()
  if v < 0x80 {
    1
  } else if v < 0x800 {
    2
  } else if v < 0x10000 {
    3
  } else {
    4
  }
}

///|
/// Counts a deterministic token approximation:
/// - every non-ASCII character counts as 1 token (CJK ≈ 1 token/char);
/// - ASCII alphanumeric runs count ceil(run / 4);
/// - ASCII punctuation/whitespace separates runs and costs nothing.
fn is_ascii_alnum(ch : Char) -> Bool {
  (ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
}

///|
fn step_tokens(ch : Char, ascii_run : Int, tokens : Int) -> (Int, Int) {
  if is_ascii_alnum(ch) {
    (ascii_run + 1, tokens)
  } else if ch.to_int() < 128 || is_ws_char(ch) {
    let t = tokens + (ascii_run + 3) / 4
    (0, t)
  } else {
    let t = tokens + (ascii_run + 3) / 4 + 1
    (0, t)
  }
}

///|
pub fn count_tokens_chars(chars : Array[Char], start : Int, end : Int) -> Int {
  let mut i = start
  let mut ascii_run = 0
  let mut tokens = 0
  while i < end {
    let (ar, t) = step_tokens(chars[i], ascii_run, tokens)
    ascii_run = ar
    tokens = t
    i += 1
  }
  tokens + (ascii_run + 3) / 4
}

///|
pub fn estimate_tokens(s : String) -> Int {
  let chars = s.to_array()
  count_tokens_chars(chars, 0, chars.length())
}

///|
fn slice_chars(chars : Array[Char], start : Int, end : Int) -> String {
  if end <= start {
    ""
  } else {
    String::from_array(chars[start:end])
  }
}

///|
fn trim_range(chars : Array[Char], start : Int, end : Int) -> (Int, Int) {
  let mut s = start
  let mut e = end
  while s < e && is_ws_char(chars[s]) {
    s += 1
  }
  while e > s && is_ws_char(chars[e - 1]) {
    e -= 1
  }
  (s, e)
}

///|
priv struct Line {
  start : Int
  end : Int
  text : String
}

///|
fn split_lines(chars : Array[Char]) -> Array[Line] {
  let out : Array[Line] = []
  let n = chars.length()
  let mut start = 0
  let mut i = 0
  while i < n {
    if chars[i] == '\n' {
      out.push(Line::{ start, end: i, text: slice_chars(chars, start, i) })
      start = i + 1
    }
    i += 1
  }
  if start < n {
    out.push(Line::{ start, end: n, text: slice_chars(chars, start, n) })
  }
  out
}

///|
fn line_number_at(lines : Array[Line], pos : Int) -> Int {
  let mut lo = 0
  let mut hi = lines.length() - 1
  let mut ans = 0
  while lo <= hi {
    let mid = (lo + hi) / 2
    if lines[mid].start <= pos {
      ans = mid
      lo = mid + 1
    } else {
      hi = mid - 1
    }
  }
  ans + 1
}

///|
fn utf8_prefix(chars : Array[Char]) -> Array[Int] {
  let prefix : Array[Int] = Array::make(chars.length() + 1, 0)
  for i in 0..<chars.length() {
    prefix[i + 1] = prefix[i] + utf8_len_of_char(chars[i])
  }
  prefix
}

///|
fn make_chunk(
  relpath : String,
  chars : Array[Char],
  prefix_bytes : Array[Int],
  lines : Array[Line],
  index : Int,
  start : Int,
  end : Int,
  heading_path : String,
) -> Chunk? {
  let (s, e) = trim_range(chars, start, end)
  if e <= s {
    return None
  }
  let content = slice_chars(chars, s, e)
  let meta = ChunkMeta::{
    relpath,
    index,
    start_line: line_number_at(lines, s),
    end_line: line_number_at(lines, e - 1),
    start_byte: prefix_bytes[s],
    end_byte: prefix_bytes[e],
    heading_path,
    content_sha8: @sha256.sha8_string(content),
  }
  Some(Chunk::{ meta, content })
}

///|
priv struct Range {
  start : Int
  end : Int
}

///|
fn push_chunk(
  relpath : String,
  chars : Array[Char],
  prefix_bytes : Array[Int],
  lines : Array[Line],
  chunks : Array[Chunk],
  start : Int,
  end : Int,
  heading_path : String,
) -> Unit {
  match make_chunk(
    relpath,
    chars,
    prefix_bytes,
    lines,
    chunks.length(),
    start,
    end,
    heading_path,
  ) {
    Some(c) => chunks.push(c)
    None => ()
  }
}

///|
/// Split a char range into windows of approximately `target` tokens with a
/// deterministic overlap of `overlap` tokens (character based).
fn split_range(
  chars : Array[Char],
  start : Int,
  end : Int,
  target : Int,
  overlap : Int,
) -> Array[Range] {
  let out : Array[Range] = []
  if end <= start {
    return out
  }
  let target = if target < 1 { 1 } else { target }
  let mut s = start
  while s < end {
    let (_, ts) = trim_range(chars, s, end)
    if ts <= s {
      break
    }
    let mut win_start = s
    while win_start < end && is_ws_char(chars[win_start]) {
      win_start += 1
    }
    if win_start >= end {
      break
    }
    let mut e = win_start
    let mut ascii_run = 0
    let mut tokens = 0
    while e < end {
      let (ar, t) = step_tokens(chars[e], ascii_run, tokens)
      ascii_run = ar
      tokens = t
      e += 1
      if tokens + (ascii_run + 3) / 4 >= target {
        break
      }
    }
    if e <= win_start {
      e = win_start + 1
    }
    out.push(Range::{ start: win_start, end: e })
    if e >= end {
      break
    }
    if overlap <= 0 {
      s = e
    } else {
      // Walk backwards accumulating approx tokens (not raw characters):
      // non-ASCII characters cost 1 token, ASCII alnum runs cost ceil(run/4).
      let mut back = e
      let mut ov = 0
      let mut run = 0
      while back > win_start + 1 {
        let c = chars[back - 1]
        let mut add = 0
        if is_ascii_alnum(c) {
          run += 1
          if run % 4 == 1 {
            add = 1
          }
        } else if !is_ws_char(c) && c.to_int() >= 128 {
          run = 0
          add = 1
        } else {
          run = 0
        }
        if add > 0 && ov + add > overlap {
          break
        }
        ov += add
        back -= 1
      }
      let next = if back > win_start { back } else { e }
      s = if next > s { next } else { e }
    }
  }
  out
}

///|
fn parse_heading(text : String) -> (Int, String)? {
  let chars = text.to_array()
  let n = chars.length()
  let mut i = 0
  while i < n && i < 3 && chars[i] == ' ' {
    i += 1
  }
  let hash_start = i
  while i < n && chars[i] == '#' {
    i += 1
  }
  let level = i - hash_start
  if level < 1 || level > 6 {
    return None
  }
  if i < n && chars[i] != ' ' && chars[i] != '\t' {
    return None
  }
  let mut title = slice_chars(chars, i, n).trim().to_owned()
  let tc = title.to_array()
  let mut hash_start = tc.length()
  while hash_start > 0 && tc[hash_start - 1] == '#' {
    hash_start -= 1
  }
  // Only strip an ATX closing sequence when preceded by whitespace; keep C# / F#.
  if hash_start < tc.length() &&
    hash_start > 0 &&
    (tc[hash_start - 1] == ' ' || tc[hash_start - 1] == '\t') {
    title = slice_chars(tc, 0, hash_start).trim().to_owned()
  }
  Some((level, title))
}

///|
fn stack_path(stack : Array[(Int, String)]) -> String {
  let sb = StringBuilder()
  for i in 0..<stack.length() {
    if i > 0 {
      sb.write_string(" > ")
    }
    sb.write_string(stack[i].1)
  }
  sb.to_string()
}

///|
fn is_blank_line(line : Line) -> Bool {
  line.text.trim().is_empty()
}

///|
fn flush_section(
  relpath : String,
  chars : Array[Char],
  prefix_bytes : Array[Int],
  lines : Array[Line],
  chunks : Array[Chunk],
  path : String,
  section_lines : Array[Line],
) -> Unit {
  let paras : Array[Range] = []
  let mut p_start = -1
  let mut p_end = -1
  for line in section_lines {
    if is_blank_line(line) {
      if p_start >= 0 {
        paras.push(Range::{ start: p_start, end: p_end })
        p_start = -1
        p_end = -1
      }
    } else {
      if p_start < 0 {
        p_start = line.start
      }
      p_end = line.end
    }
  }
  if p_start >= 0 {
    paras.push(Range::{ start: p_start, end: p_end })
  }
  let mut cur_start = -1
  let mut cur_end = -1
  let mut cur_tokens = 0
  for para in paras {
    let ptokens = count_tokens_chars(chars, para.start, para.end)
    if ptokens > MD_MAX_TOKENS {
      if cur_start >= 0 {
        push_chunk(relpath, chars, prefix_bytes, lines, chunks, cur_start, cur_end, path)
        cur_start = -1
        cur_end = -1
        cur_tokens = 0
      }
      let wins = split_range(chars, para.start, para.end, MD_TARGET_TOKENS, 0)
      for w in wins {
        push_chunk(relpath, chars, prefix_bytes, lines, chunks, w.start, w.end, path)
      }
    } else if cur_start < 0 {
      cur_start = para.start
      cur_end = para.end
      cur_tokens = ptokens
    } else if cur_tokens + ptokens > MD_TARGET_TOKENS {
      push_chunk(relpath, chars, prefix_bytes, lines, chunks, cur_start, cur_end, path)
      cur_start = para.start
      cur_end = para.end
      cur_tokens = ptokens
    } else {
      cur_end = para.end
      cur_tokens += ptokens
    }
  }
  if cur_start >= 0 {
    push_chunk(relpath, chars, prefix_bytes, lines, chunks, cur_start, cur_end, path)
  }
}

///|
fn chunk_plain_into(
  relpath : String,
  chars : Array[Char],
  lines : Array[Line],
  prefix_bytes : Array[Int],
  chunks : Array[Chunk],
) -> Unit {
  let n = lines.length()
  let mut li = 0
  while li < n {
    while li < n && is_blank_line(lines[li]) {
      li += 1
    }
    if li >= n {
      break
    }
    let line_tokens = count_tokens_chars(chars, lines[li].start, lines[li].end)
    if line_tokens > WINDOW_TARGET_TOKENS {
      let wins = split_range(
        chars,
        lines[li].start,
        lines[li].end,
        WINDOW_TARGET_TOKENS,
        WINDOW_OVERLAP_TOKENS,
      )
      for w in wins {
        push_chunk(relpath, chars, prefix_bytes, lines, chunks, w.start, w.end, "")
      }
      li += 1
      continue
    }
    let start_idx = li
    let mut end_idx = li
    let mut tokens = 0
    while end_idx < n {
      let lt = count_tokens_chars(chars, lines[end_idx].start, lines[end_idx].end)
      if end_idx > start_idx && tokens + lt > WINDOW_TARGET_TOKENS {
        break
      }
      tokens += lt
      end_idx += 1
      if tokens >= WINDOW_TARGET_TOKENS {
        break
      }
    }
    let mut last = end_idx - 1
    while last > start_idx && is_blank_line(lines[last]) {
      last -= 1
    }
    push_chunk(relpath, chars, prefix_bytes, lines, chunks, lines[start_idx].start, lines[last].end, "")
    if end_idx >= n {
      break
    }
    let mut next = end_idx
    let mut ov = 0
    while next > start_idx + 1 {
      let lt = count_tokens_chars(chars, lines[next - 1].start, lines[next - 1].end)
      if ov + lt > WINDOW_OVERLAP_TOKENS {
        break
      }
      ov += lt
      next -= 1
    }
    li = if next > start_idx { next } else { end_idx }
  }
}

///|
/// Parse a fence line: up to 3 leading spaces, 3+ identical ` or ~ chars.
/// Returns (fence_char, fence_length, only_trailing_whitespace).
fn fence_info(text : String) -> (Char, Int, Bool)? {
  let chars = text.to_array()
  let n = chars.length()
  let mut i = 0
  while i < n && i < 3 && chars[i] == ' ' {
    i += 1
  }
  if i >= n {
    return None
  }
  let ch = chars[i]
  if ch != '`' && ch != '~' {
    return None
  }
  let start = i
  while i < n && chars[i] == ch {
    i += 1
  }
  let len = i - start
  if len < 3 {
    return None
  }
  let mut only_ws = true
  while i < n {
    let c = chars[i]
    if c != ' ' && c != '\t' && c != '\r' {
      only_ws = false
      break
    }
    i += 1
  }
  Some((ch, len, only_ws))
}

///|
fn chunk_markdown_internal(relpath : String, text : String) -> Array[Chunk] {
  let chars = text.to_array()
  let lines = split_lines(chars)
  let prefix_bytes = utf8_prefix(chars)
  let chunks : Array[Chunk] = []
  let mut has_heading = false
  let mut scan_in_fence = false
  let mut scan_char = '`'
  let mut scan_len = 3
  for line in lines {
    match fence_info(line.text) {
      Some((ch, len, only_ws)) => {
        if !scan_in_fence {
          scan_in_fence = true
          scan_char = ch
          scan_len = len
        } else if ch == scan_char && len >= scan_len && only_ws {
          scan_in_fence = false
        }
        continue
      }
      None => ()
    }
    if !scan_in_fence {
      match parse_heading(line.text) {
        Some(_) => {
          has_heading = true
          break
        }
        None => ()
      }
    }
  }
  if !has_heading {
    chunk_plain_into(relpath, chars, lines, prefix_bytes, chunks)
    return chunks
  }
  let stack : Array[(Int, String)] = []
  let mut cur_path = ""
  let mut cur_lines : Array[Line] = []
  let mut in_fence = false
  let mut fence_char = '`'
  let mut fence_len = 3
  let mut seen_heading = false
  let mut in_title_preamble = false
  for line in lines {
    let fence = fence_info(line.text)
    match fence {
      Some((ch, len, only_ws)) => {
        if !in_fence {
          in_fence = true
          fence_char = ch
          fence_len = len
          cur_lines.push(line)
          continue
        } else if ch == fence_char && len >= fence_len && only_ws {
          in_fence = false
          cur_lines.push(line)
          continue
        }
      }
      None => ()
    }
    let heading = if in_fence { None } else { parse_heading(line.text) }
    match heading {
      Some((level, title)) => {
        if cur_lines.length() > 0 {
          flush_section(relpath, chars, prefix_bytes, lines, chunks, cur_path, cur_lines)
          cur_lines = []
        }
        while stack.length() > 0 && stack[stack.length() - 1].0 >= level {
          let _ = stack.pop()
        }
        stack.push((level, title))
        cur_path = stack_path(stack)
        // Only a document's first level-1 title may own a preamble blockquote;
        // a later H1 must not swallow blockquotes that are real evidence.
        in_title_preamble = !seen_heading && level == 1
        seen_heading = true
      }
      None => {
        let t = line.text.trim().to_owned()
        if !seen_heading {
          // Pre-heading body is kept (with empty heading_path); only blank
          // lines and blockquotes before the first heading are title preamble.
          if t.is_empty() || t.has_prefix(">") {
            continue
          }
          cur_lines.push(line)
        } else {
          if in_title_preamble {
            if t.is_empty() || t.has_prefix(">") {
              continue
            } else {
              in_title_preamble = false
            }
          }
          cur_lines.push(line)
        }
      }
    }
  }
  if cur_lines.length() > 0 {
    flush_section(relpath, chars, prefix_bytes, lines, chunks, cur_path, cur_lines)
  }
  chunks
}

///|
pub fn chunk_markdown(relpath : String, text : String) -> Array[Chunk] {
  chunk_markdown_internal(relpath, text)
}

///|
pub fn chunk_plain(relpath : String, text : String) -> Array[Chunk] {
  let chars = text.to_array()
  let lines = split_lines(chars)
  let prefix_bytes = utf8_prefix(chars)
  let chunks : Array[Chunk] = []
  chunk_plain_into(relpath, chars, lines, prefix_bytes, chunks)
  chunks
}

///|
pub fn chunk_document(doc : @ingest.Document) -> Array[Chunk] {
  match doc.kind {
    @ingest.Markdown => chunk_markdown(doc.relpath, doc.text)
    _ => chunk_plain(doc.relpath, doc.text)
  }
}

///|
pub fn module_summary_v2() -> String {
  "chunk: markdown headings + txt/html window; version=" + CHUNKING_VERSION
}

///|
test "markdown skips preamble and numbers heading sections from zero" {
  let text = "# 手册\n\n> note\n\n## 发布窗口\n\n周二发布。\n\n## 预检清单\n\n检查签名。\n"
  let chunks = chunk_markdown("corpus/deploy.md", text)
  assert_eq(chunks.length(), 2)
  assert_eq(logical_id(chunks[0].meta), "corpus/deploy.md#0")
  assert_eq(chunks[0].meta.heading_path, "手册 > 发布窗口")
  assert_eq(chunks[0].content, "周二发布。")
  assert_eq(chunks[0].meta.start_line, 7)
  assert_eq(chunks[0].meta.end_line, 7)
  assert_eq(logical_id(chunks[1].meta), "corpus/deploy.md#1")
  assert_eq(chunks[1].meta.heading_path, "手册 > 预检清单")
  let bytes = @utf8.encode(text)
  let slice = @utf8.decode(bytes[chunks[0].meta.start_byte:chunks[0].meta.end_byte]) catch { _ => "" }
  assert_eq(slice, "周二发布。")
}

///|
test "chunk content sha8 is sha256 prefix of content" {
  let chunks = chunk_markdown("a.md", "# H\n\n内容内容\n")
  assert_eq(chunks.length(), 1)
  let expected = @sha256.sha8_string("内容内容")
  assert_eq(chunks[0].meta.content_sha8, expected)
}

///|
test "long markdown section is split under hard limit" {
  let para = "这是一个很长的段落，用来验证分块器在超过四百个 token 时会继续切分。".repeat(30)
  let text = "# 长章节\n\n" + para + "\n"
  let chunks = chunk_markdown("long.md", text)
  assert_true(chunks.length() > 1)
  for c in chunks {
    assert_true(estimate_tokens(c.content) <= MD_MAX_TOKENS)
    assert_eq(c.meta.heading_path, "长章节")
  }
}

///|
test "plain text window keeps overlap and valid line numbers" {
  let line = "0123456789 abcdefghij klmnopqrst uvwxyz\n"
  let text = line.repeat(80)
  let chunks = chunk_plain("a.txt", text)
  assert_true(chunks.length() > 1)
  for c in chunks {
    assert_true(estimate_tokens(c.content) <= WINDOW_TARGET_TOKENS + 10)
    assert_true(c.meta.start_line >= 1)
    assert_true(c.meta.end_line >= c.meta.start_line)
  }
}

///|
test "blockquotes in section body are kept, title preamble blockquotes skipped" {
  let text1 = "## 概述\n\n> 注意：保留此提示\n\n正文段落内容足够长。\n"
  let c1 = chunk_markdown("a.md", text1)
  assert_eq(c1.length(), 1)
  assert_true(c1[0].content.contains("注意：保留此提示"))
  let text2 = "# 手册\n\n正文第一段内容。\n\n> 正文中的提示保留\n"
  let c2 = chunk_markdown("b.md", text2)
  assert_eq(c2.length(), 1)
  assert_true(c2[0].content.contains("正文中的提示保留"))
  let text3 = "# 手册\n\n> 文档级引用说明\n\n## 章节\n\n章节正文内容。\n"
  let c3 = chunk_markdown("c.md", text3)
  assert_eq(c3.length(), 1)
  assert_eq(c3[0].meta.heading_path, "手册 > 章节")
  assert_eq(c3[0].content.contains("文档级引用说明"), false)
}

///|
test "heading closing hashes need preceding whitespace" {
  let text = "# C# 指南\n\n内容一。\n\n## 问题#\n\n内容二。\n\n## 标题 ##\n\n内容三。\n"
  let chunks = chunk_markdown("h.md", text)
  assert_eq(chunks.length(), 3)
  assert_eq(chunks[0].meta.heading_path, "C# 指南")
  assert_eq(chunks[1].meta.heading_path, "C# 指南 > 问题#")
  assert_eq(chunks[2].meta.heading_path, "C# 指南 > 标题")
}

///|
test "chunking version is bumped for boundary rule changes" {
  assert_eq(CHUNKING_VERSION, "v3")
}

///|
test "fence matching requires same char and at least opening length" {
  let text = "# T\n\n## S\n\n````\n```\n# not a heading\n```\n````\n\n正文\n"
  let chunks = chunk_markdown("f.md", text)
  assert_eq(chunks.length(), 1)
  assert_eq(chunks[0].meta.heading_path, "T > S")
  assert_true(chunks[0].content.contains("# not a heading"))
  assert_true(chunks[0].content.contains("正文"))
}

///|
test "pre-heading body is kept as an empty-heading chunk" {
  let text = "前言段落\n\n# T\n\n正文\n"
  let chunks = chunk_markdown("p.md", text)
  assert_eq(chunks.length(), 2)
  assert_eq(chunks[0].meta.heading_path, "")
  assert_eq(chunks[0].content, "前言段落")
  assert_eq(chunks[1].meta.heading_path, "T")
  assert_eq(chunks[1].content, "正文")
}

///|
test "later level-1 heading does not drop following blockquotes" {
  let text = "# 一\n\n正文一\n\n# 二\n\n> 引用保留\n"
  let chunks = chunk_markdown("q.md", text)
  assert_eq(chunks.length(), 2)
  assert_eq(chunks[0].content, "正文一")
  assert_eq(chunks[1].meta.heading_path, "二")
  assert_true(chunks[1].content.contains("引用保留"))
}

///|
test "window overlap counts approximate tokens not non-whitespace chars" {
  let line = "abcdefghij ".repeat(400)
  let chars = line.to_array()
  let ranges = split_range(chars, 0, chars.length(), 400, 50)
  assert_true(ranges.length() > 1)
  let r1 = ranges[0]
  let r2 = ranges[1]
  assert_true(r2.start < r1.end)
  let overlap_tokens = count_tokens_chars(chars, r2.start, r1.end)
  assert_true(overlap_tokens <= 50)
  // 50 tokens of ASCII words is far more than 50 characters.
  assert_true(r1.end - r2.start > 60)
}
