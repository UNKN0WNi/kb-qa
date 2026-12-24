# Cassettes（LLM 录制回放文件）

W2 起，record 模式把真实模型响应保存到这里，文件名使用规范化 cassette key 的完整 SHA-256（`<64-hex>.json`）。

每个 cassette 文件计划包含：

- `key_version`：key 结构版本；
- `key_input`：参与哈希的规范化字段（`model`、`temperature`、`system_prompt_version`、`question_normalized`、chunk id + `content_sha8` 列表）；
- `response`：模型原始文本响应、历史 token 用量（若有）、录制时间。

原则：

1. `kb verify-cassette` 会重算 `sha256(canonical_json(key_input))` 与文件名对账。
2. `--replay=strict` 未命中直接失败；**绝不静默联网补录**。
3. cassette 只是历史输出证据，不能代替引用校验；回放内容仍要过四道校验。
