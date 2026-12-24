# 架构与模块边界

## 1. 数据流

```text
本地目录 (.md/.txt/.html)
   │ ingest：编码/BOM/换行归一，相对路径规范
   ▼
原始文档 (relpath, normalized_text)
   │ chunk：自研稳定分块（标题感知 / 滑窗）
   ▼
Chunk[] (logical_id, lines, byte offsets, heading_path, content_sha8)
   │ index：MoonRetrieve 薄适配（只作 BM25 打分器）
   ▼
Top-K hits ───────────────► manifest.json（版本 + 文件 sha256 + chunk 清单哈希）
   │
   ▼
prompt：系统模板 + 编号片段 + question → LLM provider
                                         ├─ live（仅演示/抽样）
                                         └─ record / replay（唯一评测口径）
                                                ▼
                                    原始模型输出（只应为 JSON）
                                                ▼
                                    verify：格式 → 存在 → 证据 → 支撑
                                                ▼
                              kb ask（运行时降级） / kb eval（严格红线）
                                                ▼
                              eval：P/R/F1、拒答分离指标、strict pass、报告
```

## 2. 包边界与依赖方向

允许的高层依赖方向（W1–W3 落地时遵守）：

- `src/ingest`：无内部上层依赖；负责文件边界与编码归一。
- `src/chunk`：只依赖归一化后的文本类型；不依赖检索库。保证 chunk 身份不随第三方库内部语义变化。
- `src/index`：依赖 `chunk` 的只读视图；隔离 MoonRetrieve。若 W0 触发回退，只替换本包内部实现为最小 BM25。
- `src/prompt`：依赖检索结果与 chunk 元数据视图；固定 `system_prompt_version`。
- `src/llm`：provider 接口与 cassette 策略；不反向依赖 `cli` 或 `eval`。
- `src/verify`：依赖 chunk / 检索结果视图与模型输出契约；纯函数优先，便于 native/js/wasm-gc 一致性测试。
- `src/eval`：编排上述纯逻辑并计算指标；启动前必须先通过 manifest 漂移检查。
- `src/cli` 与 `cmd/kb`：参数解析、退出码、用户可读输出。不得在 CLI 层复制校验或指标规则。

## 3. MoonRetrieve 与自研分块的隔离

计划复用 MoonRetrieve 是**实现效率决策，不是身份绑定**：

- 分块完全自研，引用 id 为 `relpath#index`，行号与字节 offset 由本项目生成；
- MoonRetrieve 只接收我们给出的 chunk 文本并返回打分 / 排名；
- 结果排序后再次执行 `(score desc, chunk_id asc)` 稳定排序，消除外部库同分顺序差异；
- W0 若出现编译失败、四端不一致或拉取失败，按 §0 回退到自写最小 BM25。

## 4. 编码与行号 / 字节 offset 口径

W1 实现时必须写死并测试：

1. 读取原始字节，剥离 UTF-8 BOM；非 UTF-8 输入的策略（显式报错或显式编码转换）必须记录到 ingest 报告，不能静默替换为 `?`。
2. 换行归一 `\r\n` → `\n`、孤立 `\r` → `\n`。
3. `start_line` / `end_line` 在**归一化文本**上按 1-based 闭区间计数。
4. `start_byte` / `end_byte` 明确采用**归一化 UTF-8 文本的半开区间 `[start_byte, end_byte)`**，在 manifest schema 中固定；README 与测试保持一致，避免读者误读为闭区间。
5. `content_sha8` 是 chunk 规范内容 SHA-256 的前 8 个十六进制字符；哈希碰撞风险仅用于 cassette 指纹与快速人眼对账，正式漂移检测另存完整清单哈希。

## 5. 严格 JSON 解析与 fail-closed

- 禁止提取模型输出里“看起来像 JSON”的子串；
- 拒绝 Markdown 代码围栏、前后寒暄、未知顶层字段或多余字段类型；
- `refuse: true` 且 `citations` 非空 → 格式关失败；
- 格式失败时内部统一映射为拒答结构，但**保留原始失败原因计数**供红线 gate 统计，不能伪装成模型主动拒答。

## 6. Record / Replay 与并发写入

- cassette 文件名由 key 的完整 SHA-256 决定（例如 `<key>.json`），避免可读命名碰撞；
- cassette 内容除模型响应外，建议保存 key 的规范化输入原文，供 `verify-cassette` 二次哈希核验；
- `--replay=strict` 下 miss → 非零退出码；`--replay=record` 显式允许联网生成新 cassette；
- 任何 replay 模式均不读取 live API key，也不允许“找不到回放就顺手调 live”。

## 7. 后续扩展点

- 向量检索：如未来要支持语义召回，只替换 `index` 适配层并提升 `manifest` / cassette 配置版本，不修改四道引用校验；
- 浏览器只读回放：W4 可选项，仅编译纯函数 chunk/verify/eval 子集到 wasm-gc，预置 fixtures 与 cassettes，零网络请求。
