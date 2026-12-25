# Cassettes（离线回放文件）

本目录包含 160 个随仓库版本管理的离线回放 cassette，文件名是规范化 cassette key 的完整 SHA-256（`<64-hex>.json`）。它们由 `tools/fixturegen` 使用真实的 `chunk / index / prompt / llm` 代码生成：

- full（模型 `kb-fixture-oracle-v1`）：40 个，分块检索 + 四道校验主配置；
- B0（模型 `kb-fixture-oracle-v1`，检索指纹为空）：40 个，无检索闭卷；
- B2（模型 `kb-fixture-oracle-v1`，检索指纹为整篇文档）：40 个；
- B1 raw（模型 `kb-fixture-oracle-v1-raw`）：40 个，原始输出注入部分越界引用与伪摘录，仅用于 B1 基线，不进入主 gate。

**诚实声明**：这些 cassette 是确定性抽取式 oracle 生成的**合成回放 fixture**，用于零网络、无 API key 的 CI 回归与基线消融演示，不是真实 LLM 的历史录制，也不代表真实模型质量。真实模型质量需用 `--replay=record`（或 `--replay=live`）接入 OpenAI 兼容端点后重新录制，并在 README/报告中注明口径。

每个 cassette 文件包含：

- `key_version`：key 结构版本（当前为 1）；
- `key_input`：参与哈希的规范化字段（`model`、`temperature`、`system_prompt_version`（当前 `cite-json-v2`）、`template_version`（当前 `user-cite-template-v3`）、`top_k`、`question_normalized`、`retrieval_fingerprint`）；`retrieval_fingerprint` 为按检索顺序的 `<chunk_id>:<content_sha8>` 以 `\n` 连接（B0 为空串，B2 为 `<doc_relpath>:<doc_sha8>`）；
- `response`：模型原始文本响应、历史 token 用量、录制时间、provider 与 model。

原则：

1. `kb verify-cassette` 重算 `sha256(canonical_json(key_input))` 并与文件名对账；解析器要求顶层/key_input/response 精确字段集、`recorded_at`/`provider` 非空且 `response.model == key_input.model`；verify-cassette 默认还要求 `response.text` 是严格模型 JSON（`--allow-malformed-output` 用于录制预期格式失败）；`--check-retrieval` 还会按 `(model, question)` 角色校验 `retrieval_fingerprint` 是否与当前 Top-K 检索结果一致。默认目录扫描额外验证完整 QA × 四组期望 key 集合；位置参数单文件模式只验证 key/model/指纹允许集，无法区分主模型 full/B0/B2 组别（`key_input` 不含 group 字段）。BOM 前缀的 cassette 在 `load_cassette` 与 verify-cassette 中都会被剔除后解析。
2. `--replay=strict` 未命中直接失败并列出缺失 key；**绝不静默联网补录**。`--replay=record` 必须显式传 `--cassettes <dir>`，只对缺失 key 调用 live 后落盘，已有 cassette 复用而不重录，绝不会隐式写入本默认目录。
3. cassette 不能代替引用校验；回放内容仍要过四道校验。
4. 语料或分块规则变化后需显式重建 manifest 并重新生成 cassette；`kb eval` 的 manifest 漂移检查会先于评分中止。提示词/模板规则变化必须同步提升 `system_prompt_version` / `template_version`（当前 system `cite-json-v2`、template `user-cite-template-v3`），否则旧 key 仍可能被回放。
