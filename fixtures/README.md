# fixtures

本目录保存随仓库版本管理的离线评测输入。禁止放入私有文档、API key 或用户隐私数据。

## 当前文件（完整离线评测集）

- `corpus/ops-handbook/`：12 篇自写虚构运维手册（约 3 万字，Apache-2.0），封闭虚构领域，无版权问题；覆盖发布、回滚、权限、监控、事故、备份、安全、变更、网络、值班、数据治理与容量规划。
- `qa.jsonl`：40 条正式评测问题，A/B/C/D = 16/8/8/8；字段与 `schema/qa.schema.json` 一致。`qa.smoke.jsonl` 保留为 4 条冒烟样例。
- `manifest.json`：由 `kb ingest fixtures/corpus --out fixtures/manifest.json --prefix corpus` 生成，包含 `chunking_version`、每文件 `sha256`、chunk 元数据（`id`、`relpath`、`index`、`content_sha8`、`start_line`、`end_line`、`start_byte`、`end_byte`、`heading_path` 九个字段）与 `chunk_manifest_sha256`，必须通过 `schema/manifest.schema.json`；`validate_fixtures.py` 会重算文件 SHA-256、chunk 字节切片哈希与清单哈希。
- `schema/qa.schema.json`、`schema/manifest.schema.json`：JSON Schema 契约。
- `cassettes/`：160 个离线回放 cassette（full 40、B0 40、B2 40、B1 raw 40），由 `tools/fixturegen` 的确定性抽取式 oracle 生成（当前 prompt 版本 `cite-json-v2`、模板版本 `user-cite-template-v3`、`top_k=4`，manifest `chunking_version = v3`）；详见 `cassettes/README.md`。

## 维护红线

正式评测前 `kb eval` 必须先检查 manifest 漂移；不一致时报错并列出差异清单，不自动重写 manifest 继续跑分。更新 manifest 与 cassette 必须显式重建并进入 git diff：

```bash
moon run --target native cmd/kb -- ingest fixtures/corpus --out fixtures/manifest.json --prefix corpus
moon run --target native tools/fixturegen
moon run --target native cmd/kb -- verify-cassette --check-retrieval
python tools/validate_fixtures.py --strict-plan
```

cassette 只是历史/合成输出证据，不能代替引用校验；回放内容仍要过四道校验。真实模型演示或录制通过 `LLM_BASE_URL` / `LLM_API_KEY` / `LLM_MODEL` 执行 `--replay=record` 或 `--replay=live`。
