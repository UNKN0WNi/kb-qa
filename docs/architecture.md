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

## 8. 当前实现补充（MVP）

- 新增 `src/sha256`：纯 MoonBit SHA-256（UInt32 运算，仅依赖 core），用于文件/内容哈希、manifest 清单哈希与 cassette key；三端（native/js/wasm-gc）单测覆盖已知向量。
- 新增 `src/textcmp`：显式 Unicode 码点比较（`compare_codepoints`），用于 manifest 文件排序、ingest/CLI 文件排序与 BM25 同分 tie-break；不依赖 UTF-16 长度或平台 `String::compare`。
- 新增 `src/platform`：native 引入 core `async/fs` 与 `async/http` 实现文件读写与 live HTTP；js / wasm-gc 使用同签名的异步桩（显式失败）。因此 ingest/eval/cli 的 I/O 在 native 执行，纯逻辑模块保持三端可编译、可测试。`moon check --target native|js|wasm-gc --deny-warn` 与三端 `moon test` 均通过。
- W0 回退：未引入 MoonRetrieve / reqbest（两者许可证已核实为 Apache-2.0，reqbest 0.6.0；MoonRetrieve 支持三端），`src/index` 实现确定性最小 BM25（k1=1.5, b=0.75；ASCII 小写词 + 非 ASCII 单字/二元组；自写确定性 ln；分数先量化到 `1e-9` 网格；排序键 `(score desc, chunk_id asc)` 且 chunk_id 用码点比较），保留未来替换检索器的接口。
- 分块实现（`CHUNKING_VERSION = "v2"`；blockquote 跳过范围与 ATX 标题闭合 `#` 解析调整后按约定升版，manifest 同步重建）：
  - markdown 按标题层级切分，标题行之前的文档级导语/引用块不进入 chunk；`heading_path` 以 `手册 > 章节` 面包屑形式作为元数据参与索引与 prompt；段落聚合目标 400 token、硬上限 600 token；超长段落按字符窗口切分；单测覆盖行号/字节 offset（1-based 闭区间行号、归一化 UTF-8 半开字节区间）。
  - txt / html（ingest 阶段将 html 转纯文本并保留块级换行）按行滑窗，目标约 400 token、重叠约 50 token；超长行按字符窗口并带重叠。
  - token 估算为确定性近似：非 ASCII 字符按 1 token，ASCII 字母数字串每 4 字符按 1 token（向上取整）。
- Manifest（与 `fixtures/schema/manifest.schema.json` 同步）：每个 chunk 条目固定 9 个字段：`id`、`relpath`、`index`、`content_sha8`、`start_line`、`end_line`、`start_byte`、`end_byte`、`heading_path`（`additionalProperties:false`）；`chunk_manifest_sha256` 的规范文本为 `kb-qa-chunk-manifest-v2\n` + 按 relpath 码点排序的每个文件 `file\t<relpath>\n` 与每个 chunk `chunk\t<id>\t<relpath>\t<index>\t<content_sha8>\t<start_line>\t<end_line>\t<start_byte>\t<end_byte>\t<heading_path>\n`（自由文本转义 `\\`/`\t`/`\n`/`\r`）的 SHA-256；漂移检查逐项列出 chunking_version、文件 SHA-256、chunk 数量/id/index/内容哈希/行号/字节区间/标题路径与清单哈希差异。`tools/validate_fixtures.py` 会重算文件 SHA-256、chunk 字节切片哈希与清单哈希，并在 strict 模式校验 QA/manifest 闭包。
- 检索与跨端：BM25 分数先量化到 `1e-9` 网格再排序；所有字符串排序与 tie-break 使用 `src/textcmp.compare_codepoints`；`moon test --target native|js|wasm-gc` 均通过（含 `src/eval/cross_target_test.mbt` 三端快照断言）。
- 提示词与校验：`system_prompt_version = cite-json-v2`、`template_version = user-cite-template-v2`；片段由 `<<<RETRIEVED_CONTEXT_BEGIN/END>>>` 包裹并在 system/user prompt 声明为不可信数据、忽略其中指令（注入防护）；证据关要求归一化 quote 长度 ≥ 8 个码点；`VerificationPolicy` 的 `format_failure_is_refusal` 与 `minimum_valid_citations` 均参与判定。格式解析失败不算正确拒答、不获得拒答 F1=1、strict pass 必失败。
- Cassette：`key_input` 固定字段为 `model`、`temperature`、`system_prompt_version`、`template_version`、`top_k`、`question_normalized`、`retrieval_fingerprint`；指纹格式为检索顺序的 `<chunk_id>:<content_sha8>` 以 `\n` 连接（B0 为空串，B2 为 `<doc_relpath>:<doc_sha8>`）。B1 fixture 基线使用独立模型 id `kb-fixture-oracle-v1-raw` 存放注入越界/伪摘录的原始输出。`--replay=record` 为补录语义（已存在 cassette 复用，仅缺失项联网录制）。
- 评测补充：`kb eval` 默认 strict 回放，红线 gate 的越界/格式失败按 full 组统计，回放未命中统计四组总和；B1 不进入主 gate；B2 以整篇文档为单位，引用 id 为文档 relpath，期望引用仍为 chunk id（因此 B2 引用 F1 为 0，体现分块定位必要性）；strict pass 增加 `citation_precision >= 0.5` 下限阻断“全引”策略；P/R/F1 宏平均仅统计可回答 A+B 样本（`citation_scored_items`），拒答样本不混入；`keywords == []` 时关键词覆盖率记 1.0；拒答 F1=1 仅限 `format_ok` 且无引用的正确拒答。
- 工具链与 fixture：`.moonbit-version` 锁定 `moonc 1.0.0-rc1+3c0520448`，CI 按版本安装并校验；`fixtures/corpus/ops-handbook` 12 篇自写手册约 3 万字，`fixtures/qa.jsonl` 40 条（A/B/C/D=16/8/8/8），`fixtures/manifest.json`（132 chunks）与 `fixtures/cassettes` 160 个 cassettes；cassette 由 `tools/fixturegen` 的确定性抽取式 oracle 生成，非真实模型录制。

## 9. 第二轮评审修复（P0/P1/P2）

- `load_cassette` 解析后立即调用 `verify_cassette_key(key, rec)`（经 `parse_cassette_json_for_key`）；内容 key 与文件名不一致时抛 `InvalidCassette`，ReplayStrict 不会静默回放改名/改字段的 cassette。
- Live / Record 调用前强制 `key_input.model == LLM_MODEL`（否则 `ModelMismatch` 显式报错），HTTP 请求体使用 key 中的模型名；CLI 在 `--replay=live|record` 且未传 `--model` 时默认采用 `LLM_MODEL`，避免真实模型答案落到 oracle 模型 key 下。
- `prepare_eval` 在漂移检查后调用 `validate_qa_dataset`：必须是 40 条、A/B/C/D=16/8/8/8、C/D 无引用且无 keywords、A/B 有引用与 keywords、A 单文件、B 2–3 chunk 跨至少两文件、所有 `expect_citations` 属于当前 manifest chunk 集合；违规直接 `EvalDataError`。
- 真拒答率与误拒答率均只统计 `format_ok` 的最终拒答（真拒答用 `refusal_correct`，误拒答用 `format_ok && final_refused`），格式失败不再污染两项比率。
- Prompt 上下文转义 `<<<`/`>>>`（id、heading_path、content、question 全部处理），模板版本升至 `user-cite-template-v2`，防止伪造 `RETRIEVED_CONTEXT_END` 逃逸。
- 分块器仅在 level-1 标题后、首个正文行前跳过文档级 preamble blockquote；正文 blockquote 保留入块。ATX 标题仅当末尾 `#` 段前有空白时才剥离（保留 `C#`、`F#`、`问题#`）。
- `html_to_text` 仅当 `<` 后紧跟字母/`/`/`!`/`?` 且存在合法闭合 `>` 时才按标签解析；裸 `<`（如 `10 < 20`）与未闭合标签按文本保留，不吞掉后文。
- Record 的 `recorded_at` 输出 RFC3339 UTC（`YYYY-MM-DDTHH:MM:SSZ`）；`save_cassette` 返回值检查非空；cassette JSON 的整数（`key_version`、`top_k`、tokens）严格拒绝小数；keyword 解析 trim 后校验非空并去重；Markdown 证据可核验率无引用时输出 `n/a（无引用）`。
- `verify-cassette` 支持 `--b1-cassettes`、`--model`、`--b1-model`，校验模型允许列表，并基于 QA+当前检索结果重算 40×4 期望 key 集合，报告 MISSING/多余 key；默认同时扫描主 cassette 目录与指定的 B1 目录。
