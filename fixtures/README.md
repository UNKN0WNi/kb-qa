# fixtures

本目录保存随仓库版本管理的离线评测输入。禁止放入私有文档、API key 或用户隐私数据。

## 当前文件（骨架冒烟样例）

- `corpus/ops-handbook/`：虚构运维手册的 3 篇最小样例，用来打通 W0–W1 分块与行号定位，不是正式 8–12 篇语料。
- `qa.smoke.jsonl`：4 条覆盖 A/B/C/D 类别的冒烟问题样例，字段与正式 40 条一致。
- `schema/qa.schema.json`：单条 QA 的 JSON Schema。
- `schema/manifest.schema.json`：`manifest.json` 的 JSON Schema（W1 生成正式文件时必须通过）。
- `cassettes/`：后续录制的 LLM 响应，按规范化请求哈希命名；此处不放伪造的“已验证回放结果”。

## 正式评测集（W3 补齐）

正式文件为：

- `qa.jsonl`：40 条，A/B/C/D = 16/8/8/8；
- `manifest.json`：`chunking_version`、每文件 `sha256`、来源、chunk 清单哈希及 chunk 元数据；
- 完整自写运维手册 Markdown（8–12 篇，约 3–5 万字），许可为 Apache-2.0。

**红线**：正式评测前 `kb eval` 必须检查 manifest 漂移；不一致时报错并列出差异清单，不自动重写 manifest 继续跑分。更新 manifest 必须是开发者显式执行的重录/重建动作并进入 git diff。
