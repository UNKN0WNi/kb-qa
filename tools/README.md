# tools

- `validate_fixtures.py`：零第三方依赖 fixture 校验脚本。校验 schema、QA 字段/唯一性/A-B 语义、manifest 9 字段结构，并**重算**文件 SHA-256、chunk 规范字节切片 `content_sha8` 与 `chunk_manifest_sha256`；`--strict-plan` 额外要求 40 条配额（A/B/C/D=16/8/8/8）、8–12 篇 Markdown 文档与期望引用闭包；结构异常以干净错误退出而不是 KeyError 崩溃。
- `fixturegen/`：MoonBit 可执行工具，复用 `src/` 的真实分块/BM25/提示词/cassette key 代码（key 含 `template_version`/`top_k`/`retrieval_fingerprint`），为 fixtures 语料生成 full / B0 / B2 / B1 raw 四组确定性抽取式 oracle cassette（`moon run --target native tools/fixturegen`）。生成前会做 manifest 漂移检查并自检 full 输出无越界；这些 cassette 是合成回归 fixture，不是真实 LLM 录制。
- `w0/`：W0 外部依赖验证的操作说明；当前实现采用开发计划回退路线（自写最小 BM25 + core `async/http`），未引入外部包，也不伪造 W0 通过证据。
