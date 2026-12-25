///|
/// Cross-target consistency snapshot: this test runs on native, js and wasm-gc.
/// Chunk ids, Top-K ordering, content hashes and verification conclusions must
/// be identical on every target.
test "cross-target chunk/index/verify snapshot" {
  let c1 = @chunk.chunk_markdown("corpus/a.md", "# 手册\n\n## 发布窗口\n\n常规版本在周二发布。\n")[0]
  let c2 = @chunk.chunk_markdown("corpus/b.md", "# 手册\n\n## 回滚\n\n回滚前确认数据库迁移可逆。\n")[0]
  assert_eq(@chunk.logical_id(c1.meta), "corpus/a.md#0")
  assert_eq(@chunk.logical_id(c2.meta), "corpus/b.md#0")
  assert_eq(c1.meta.content_sha8, @sha256.sha8_string("常规版本在周二发布。"))
  let idx = @index.build_index_from_chunks([c1, c2])
  let hits = @index.search(idx, "发布窗口周二", 4)
  assert_eq(hits.length(), 1)
  assert_eq(hits[0].chunk_id, "corpus/a.md#0")
  let cands = [
    @verify.RetrievalContext::{ id: "corpus/a.md#0", content: c1.content },
    @verify.RetrievalContext::{ id: "corpus/b.md#0", content: c2.content },
  ]
  let raw = "{\"refuse\":false,\"answer\":\"周二发布\",\"citations\":[{\"id\":\"corpus/a.md#0\",\"quote\":\"常规版本在周二发布\"},{\"id\":\"corpus/a.md#1\",\"quote\":\"越界\"}]}"
  let v = @verify.verify_model_output(raw, cands, @verify.strict_eval_policy())
  assert_eq(v.format_ok, true)
  assert_eq(v.out_of_scope_count, 1)
  assert_eq(v.quote_verified_count, 1)
  assert_eq(v.valid_citation_ids, ["corpus/a.md#0"])
  assert_eq(v.final_refused, false)
  let runtime = @verify.verify_model_output(raw, cands, @verify.runtime_ask_policy())
  assert_eq(runtime.final_refused, true)
  assert_eq(runtime.degraded_out_of_scope, true)
  // Tie-break is (score desc, chunk_id asc), independent of insertion order.
  let tie_a = @index.IndexDocument::{ id: "corpus/a.md#0", content_sha8: "aaaaaaaa", text: "相同词" }
  let tie_b = @index.IndexDocument::{ id: "corpus/b.md#0", content_sha8: "bbbbbbbb", text: "相同词" }
  let tie = @index.build_index([tie_b, tie_a])
  let th = @index.search(tie, "相同", 4)
  assert_eq(th.length(), 2)
  assert_eq(th[0].chunk_id, "corpus/a.md#0")
  assert_eq(th[1].chunk_id, "corpus/b.md#0")
}

///|
/// Cross-target consistency: prompt framing leaves ordinary evidence text
/// byte-identical so raw-chunk quote verification succeeds on every target.
test "cross-target prompt framing preserves raw evidence text" {
  let content = "表达式 a >>> b 与 c <<< d 都是普通文本。"
  let chunks = [
    @prompt.PromptChunk::{ id: "corpus/x.md#0", heading_path: "X >>> Y", content },
  ]
  let user_prompt = @prompt.build_user_prompt("a >>> b 是什么？", chunks)
  assert_true(user_prompt.contains(content))
  let raw = "{\"refuse\":false,\"answer\":\"a >>> b\",\"citations\":[{\"id\":\"corpus/x.md#0\",\"quote\":\"表达式 a >>> b 与 c <<< d\"}]}"
  let cands = [@verify.RetrievalContext::{ id: "corpus/x.md#0", content }]
  let v = @verify.verify_model_output(raw, cands, @verify.strict_eval_policy())
  assert_eq(v.quote_verified_count, 1)
  assert_eq(v.final_refused, false)
  assert_eq(v.valid_citation_ids, ["corpus/x.md#0"])
  assert_eq(
    @sha256.sha256_hex_string("abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
}

///|
/// Cross-target strict-pass boolean snapshot (same predicate inputs on all targets).
test "cross-target strict pass boolean snapshot" {
  assert_true(@eval.strict_pass(true, 0, 1.0, 1.0, 1.0))
  assert_true(@eval.strict_pass(true, 0, 0.5, 0.5, 0.5))
  assert_eq(@eval.strict_pass(false, 0, 1.0, 1.0, 1.0), false)
  assert_eq(@eval.strict_pass(true, 1, 1.0, 1.0, 1.0), false)
  assert_eq(@eval.strict_pass(true, 0, 0.5, 0.3333333333, 1.0), false)
}
