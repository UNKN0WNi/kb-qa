///|
/// Locale-independent lexicographic comparison by Unicode code point.
/// Used everywhere output order matters; avoids UTF-16 code-unit ordering and
/// platform locale differences.
pub fn compare_codepoints(a : String, b : String) -> Int {
  let ca = a.to_array()
  let cb = b.to_array()
  let n = if ca.length() < cb.length() { ca.length() } else { cb.length() }
  let mut i = 0
  while i < n {
    let av = ca[i].to_int()
    let bv = cb[i].to_int()
    if av < bv {
      return -1
    }
    if av > bv {
      return 1
    }
    i += 1
  }
  if ca.length() < cb.length() {
    -1
  } else if ca.length() > cb.length() {
    1
  } else {
    0
  }
}

///|
/// Compare precomputed code-point arrays (cached sort keys) without re-allocating.
pub fn compare_int_arrays(a : Array[Int], b : Array[Int]) -> Int {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  let mut i = 0
  while i < n {
    if a[i] < b[i] {
      return -1
    }
    if a[i] > b[i] {
      return 1
    }
    i += 1
  }
  if a.length() < b.length() {
    -1
  } else if a.length() > b.length() {
    1
  } else {
    0
  }
}

///|
pub fn codepoint_key(s : String) -> Array[Int] {
  let chars = s.to_array()
  let key : Array[Int] = Array::make(chars.length(), 0)
  for i in 0..<chars.length() {
    key[i] = chars[i].to_int()
  }
  key
}

///|
pub fn module_summary() -> String {
  "textcmp: explicit Unicode code-point ordering for deterministic sorts"
}

///|
test "codepoint compare is lexicographic and not length-first" {
  assert_true(compare_codepoints("a", "b") < 0)
  assert_true(compare_codepoints("b", "aa") > 0)
  assert_true(compare_codepoints("a.md#10", "a.md#2") < 0)
  assert_eq(compare_codepoints("abc", "abc"), 0)
  assert_true(compare_codepoints("中", "文") < 0)
}

///|
test "cached codepoint keys compare identically to string compare" {
  let pairs = [("a.md#10", "a.md#2"), ("中", "文"), ("abc", "abc"), ("b", "aa")]
  for p in pairs {
    let a = codepoint_key(p.0)
    let b = codepoint_key(p.1)
    assert_eq(compare_int_arrays(a, b), compare_codepoints(p.0, p.1))
  }
}
