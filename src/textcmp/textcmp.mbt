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
