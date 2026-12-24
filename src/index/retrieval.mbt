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
    a.chunk_id < b.chunk_id
  }
}

///|
pub fn module_summary() -> String {
  "index: BM25 adapter slot (MoonRetrieve pending W0; fallback minimal BM25)"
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
