///|
/// BM25-only retrieval hit. Vector/embedding dependencies are intentionally out of scope.
pub struct SearchHit {
  chunk_id : String
  score : Double
}

///|
/// Deterministic ordering: higher f64 score first; ties broken by ascending
/// logical chunk_id, never by container iteration order.
pub fn comes_before(a : SearchHit, b : SearchHit) -> Bool {
  if a.score > b.score {
    true
  } else if a.score < b.score {
    false
  } else {
    @textcmp.compare_codepoints(a.chunk_id, b.chunk_id) < 0
  }
}

///|
pub fn module_summary() -> String {
  "index: deterministic BM25 (k1=1.5, b=0.75) with explicit code-point tie-break"
}

///|
test "BM25 ties break by chunk_id ascending" {
  let a = SearchHit::{ chunk_id: "docs/a.md#0", score: 2.5 }
  let b = SearchHit::{ chunk_id: "docs/b.md#0", score: 2.5 }
  assert_true(comes_before(a, b))
  assert_eq(comes_before(b, a), false)
}

///|
test "higher BM25 score ranks first" {
  let high = SearchHit::{ chunk_id: "docs/z.md#0", score: 3.0 }
  let low = SearchHit::{ chunk_id: "docs/a.md#0", score: 1.0 }
  assert_true(comes_before(high, low))
  assert_eq(comes_before(low, high), false)
}
///|
pub const BM25_K1 : Double = 1.5
pub const BM25_B : Double = 0.75

///|
/// Retrieval unit: either a chunk (full / B1) or a whole document (B2).
pub(all) struct IndexDocument {
  id : String
  content_sha8 : String
  text : String
}

///|
pub struct IndexEntry {
  doc : IndexDocument
  tf : Map[String, Int]
  length : Int
}

///|
/// BM25 index. Iteration over Map is never used to produce output order.
pub struct Bm25Index {
  entries : Array[IndexEntry]
  df : Map[String, Int]
  avgdl : Double
}

///|
fn ascii_lower_char(ch : Char) -> Char {
  if ch >= 'A' && ch <= 'Z' {
    Int::unsafe_to_char(ch.to_int() + 32)
  } else {
    ch
  }
}

///|
fn is_ascii_alnum(ch : Char) -> Bool {
  (ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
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
fn is_non_ascii_punct(ch : Char) -> Bool {
  ch == '，' ||
  ch == '。' ||
  ch == '！' ||
  ch == '？' ||
  ch == '；' ||
  ch == '：' ||
  ch == '、' ||
  ch == '（' ||
  ch == '）' ||
  ch == '【' ||
  ch == '】' ||
  ch == '《' ||
  ch == '》' ||
  ch == '“' ||
  ch == '”' ||
  ch == '‘' ||
  ch == '’' ||
  ch == '「' ||
  ch == '」' ||
  ch == '『' ||
  ch == '』' ||
  ch == '—' ||
  ch == '…' ||
  ch == '·' ||
  ch == '～' ||
  ch == '＋' ||
  ch == '－' ||
  ch == '＝' ||
  ch == '　'
}

///|
/// Deterministic locale-independent tokenizer:
/// - ASCII alphanumeric runs are lowercased words;
/// - contiguous non-ASCII token runs emit each unigram plus adjacent bigrams;
/// - punctuation and whitespace separate runs and emit nothing.
pub fn tokenize(text : String) -> Array[String] {
  let chars = text.to_array()
  let tokens : Array[String] = []
  let n = chars.length()
  let mut i = 0
  let ascii = StringBuilder()
  let mut ascii_len = 0
  let run : Array[Char] = []
  while i < n {
    let ch = chars[i]
    if is_ascii_alnum(ch) {
      ascii.write_char(ascii_lower_char(ch))
      ascii_len += 1
      i += 1
      continue
    }
    if ascii_len > 0 {
      tokens.push(ascii.to_string())
      ascii.reset()
      ascii_len = 0
    }
    if ch.to_int() >= 128 && !is_ws_char(ch) && !is_non_ascii_punct(ch) {
      if run.length() > 0 {
        run.clear()
      }
      while i < n {
        let c = chars[i]
        if c.to_int() >= 128 && !is_ws_char(c) && !is_non_ascii_punct(c) {
          run.push(c)
          i += 1
        } else {
          break
        }
      }
      for j in 0..<run.length() {
        tokens.push(run[j].to_string())
        if j + 1 < run.length() {
          let pair = StringBuilder()
          pair.write_char(run[j])
          pair.write_char(run[j + 1])
          tokens.push(pair.to_string())
        }
      }
      continue
    }
    i += 1
  }
  if ascii_len > 0 {
    tokens.push(ascii.to_string())
  }
  tokens
}

///|
/// Deterministic natural log built from IEEE Double arithmetic only.
fn det_ln(x : Double) -> Double {
  if x <= 0.0 {
    return 0.0
  }
  let mut y = x
  let mut k = 0
  while y >= 2.0 {
    y = y / 2.0
    k += 1
  }
  while y < 1.0 {
    y = y * 2.0
    k -= 1
  }
  let z = (y - 1.0) / (y + 1.0)
  let z2 = z * z
  let mut term = z
  let mut sum = 0.0
  let mut denom = 1.0
  for _ in 0..<14 {
    sum = sum + term / denom
    term = term * z2
    denom = denom + 2.0
  }
  2.0 * sum + k.to_double() * 0.6931471805599453
}

///|
/// Scores are quantized to 9 decimal places before ranking so libm / FMA
/// differences on different backends cannot reorder near-equal scores; ties are
/// then broken by explicit Unicode code-point chunk_id order.
pub const SCORE_QUANTUM : Double = 0.000000001

///|
fn quantize_score(score : Double) -> Double {
  if score <= 0.0 {
    return 0.0
  }
  let scaled = (score / SCORE_QUANTUM + 0.5).to_int64()
  scaled.to_double() * SCORE_QUANTUM
}

///|
pub fn build_index(docs : Array[IndexDocument]) -> Bm25Index {
  let entries : Array[IndexEntry] = []
  let df : Map[String, Int] = Map([])
  let mut total_len = 0
  for doc in docs {
    let toks = tokenize(doc.text)
    let tf : Map[String, Int] = Map([])
    for tok in toks {
      let prev = tf.get(tok).unwrap_or(0)
      tf[tok] = prev + 1
    }
    for key, _ in tf {
      let prev = df.get(key).unwrap_or(0)
      df[key] = prev + 1
    }
    entries.push(IndexEntry::{ doc, tf, length: toks.length() })
    total_len += toks.length()
  }
  let avgdl = if entries.length() > 0 {
    total_len.to_double() / entries.length().to_double()
  } else {
    0.0
  }
  Bm25Index::{ entries, df, avgdl }
}

///|
pub fn build_index_from_chunks(chunks : Array[@chunk.Chunk]) -> Bm25Index {
  let docs : Array[IndexDocument] = []
  for c in chunks {
    let id = @chunk.logical_id(c.meta)
    docs.push(IndexDocument::{
      id,
      content_sha8: c.meta.content_sha8,
      text: c.meta.heading_path + "\n" + c.content,
    })
  }
  build_index(docs)
}

///|
pub fn idx_doc_count(index : Bm25Index) -> Int {
  index.entries.length()
}

///|
pub fn search(index : Bm25Index, query : String, top_k : Int) -> Array[SearchHit] {
  let hits : Array[SearchHit] = []
  let n = index.entries.length()
  if n == 0 || top_k <= 0 {
    return hits
  }
  let qtokens = tokenize(query)
  if qtokens.length() == 0 {
    return hits
  }
  let avgdl = if index.avgdl <= 0.0 { 1.0 } else { index.avgdl }
  let nd = n.to_double()
  for entry in index.entries {
    let dl = entry.length.to_double()
    let mut score = 0.0
    for qtok in qtokens {
      match entry.tf.get(qtok) {
        Some(f_int) => {
          let df_int = index.df.get(qtok).unwrap_or(1)
          let df = df_int.to_double()
          let idf = det_ln(1.0 + (nd - df + 0.5) / (df + 0.5))
          let f = f_int.to_double()
          let denom = f + BM25_K1 * (1.0 - BM25_B + BM25_B * dl / avgdl)
          score = score + idf * (f * (BM25_K1 + 1.0) / denom)
        }
        None => ()
      }
    }
    if score > 0.0 {
      hits.push(SearchHit::{ chunk_id: entry.doc.id, score: quantize_score(score) })
    }
  }
  // Decorate with cached code-point keys so tie-break comparisons never
  // allocate char arrays, then sort once with the explicit comparator.
  let keyed : Array[(SearchHit, Array[Int])] = []
  for h in hits {
    keyed.push((h, @textcmp.codepoint_key(h.chunk_id)))
  }
  keyed.sort_by(fn(a, b) {
    if a.0.score > b.0.score {
      -1
    } else if a.0.score < b.0.score {
      1
    } else {
      @textcmp.compare_int_arrays(a.1, b.1)
    }
  })
  let limit = if top_k < keyed.length() { top_k } else { keyed.length() }
  let out : Array[SearchHit] = []
  for i in 0..<limit {
    out.push(keyed[i].0)
  }
  out
}

///|
/// Retrieval fingerprint: ordered `id:content_sha8` lines in retrieval order.
pub fn retrieval_fingerprint(
  hits : Array[SearchHit],
  sha8_by_id : Map[String, String],
) -> String {
  let sb = StringBuilder()
  for i in 0..<hits.length() {
    if i > 0 {
      sb.write_char('\n')
    }
    sb.write_string(hits[i].chunk_id)
    sb.write_char(':')
    sb.write_string(sha8_by_id.get(hits[i].chunk_id).unwrap_or(""))
  }
  sb.to_string()
}

///|
test "tokenizer emits ascii words and chinese uni/bigrams" {
  let toks = tokenize("发布窗口 P95 0.5%")
  assert_true(toks.contains("发"))
  assert_true(toks.contains("发布"))
  assert_true(toks.contains("窗口"))
  assert_true(toks.contains("p95"))
  assert_true(toks.contains("0"))
  assert_true(toks.contains("5"))
}

///|
test "bm25 ranks matching chunk first and empty query returns nothing" {
  let docs = [
    IndexDocument::{ id: "a.md#0", content_sha8: "aaaaaaaa", text: "发布窗口在周二" },
    IndexDocument::{ id: "b.md#0", content_sha8: "bbbbbbbb", text: "数据库迁移可逆" },
  ]
  let idx = build_index(docs)
  let hits = search(idx, "发布窗口", 4)
  assert_eq(hits.length(), 1)
  assert_eq(hits[0].chunk_id, "a.md#0")
  assert_true(hits[0].score > 0.0)
  assert_eq(search(idx, "   ", 4).length(), 0)
}

///|
test "deterministic ln matches known values closely" {
  let v = det_ln(2.0)
  let dv = v - 0.6931471805599453
  assert_true(dv < 0.000000000001 && dv > -0.000000000001)
  let w = det_ln(10.0)
  let dw = w - 2.302585092994046
  assert_true(dw < 0.000000000001 && dw > -0.000000000001)
}

///|
test "fingerprint is ordered id sha pairs" {
  let hits = [
    SearchHit::{ chunk_id: "a.md#0", score: 2.0 },
    SearchHit::{ chunk_id: "b.md#1", score: 1.0 },
  ]
  let sha : Map[String, String] = { "a.md#0": "12345678", "b.md#1": "abcdef01" }
  assert_eq(retrieval_fingerprint(hits, sha), "a.md#0:12345678\nb.md#1:abcdef01")
}

///|
test "tie-break uses code-point order, not length or UTF-16 units" {
  let a = SearchHit::{ chunk_id: "a.md#10", score: 1.0 }
  let b = SearchHit::{ chunk_id: "a.md#2", score: 1.0 }
  assert_true(comes_before(a, b))
  assert_eq(comes_before(b, a), false)
  let zh_a = SearchHit::{ chunk_id: "中文/a.md#0", score: 1.0 }
  let zh_b = SearchHit::{ chunk_id: "中/a.md#0", score: 1.0 }
  // "中" is a prefix of "中文", shorter string sorts first by code point.
  assert_true(comes_before(zh_b, zh_a))
}

///|
test "bm25 scores are quantized to 1e-9 grid" {
  let docs = [
    IndexDocument::{ id: "a.md#0", content_sha8: "aaaaaaaa", text: "发布窗口在周二" },
    IndexDocument::{ id: "b.md#0", content_sha8: "bbbbbbbb", text: "数据库迁移可逆" },
  ]
  let idx = build_index(docs)
  let hits = search(idx, "发布窗口", 4)
  let s = hits[0].score
  let q = (s / SCORE_QUANTUM).to_int64()
  assert_true((s - q.to_double() * SCORE_QUANTUM) < 0.000000001)
  assert_true((s - q.to_double() * SCORE_QUANTUM) > -0.000000001)
}
