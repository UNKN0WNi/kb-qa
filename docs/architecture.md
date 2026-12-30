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
   │ index：确定性 BM25（自写，可替换适配层；W0 回退路线）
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

## 3. 检索器隔离与自研分块（W0 回退路线）

原计划复用 MoonRetrieve 作为打分器（实现效率决策，不是身份绑定）；W0 未引入外部依赖，当前已按回退路线实现确定性 BM25，但保留隔离边界：

- 分块完全自研，引用 id 为 `relpath#index`，行号与字节 offset 由本项目生成；
- `src/index` 只接收我们给出的 chunk/文档文本并返回打分 / 排名，未来可整体替换为外部库；
- 结果排序后始终按 `(score desc, chunk_id asc)` 排序，消除外部库同分顺序差异；
- 若未来引入外部检索库出现编译失败、三端不一致或拉取失败，仍按 §0 回退到自写最小 BM25。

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
- 分块实现（`CHUNKING_VERSION = "v3"`；第三轮修复后按约定升版，manifest 同步重建）：
  - markdown 按标题层级切分，仅文档第一个 level-1 标题后、首个正文行前的文档级导语/引用块不进入 chunk；正文 blockquote 保留；首个标题之前的正文保留为空 `heading_path` 块；围栏需相同字符且闭合长度 ≥ 开启长度（含 info string 的开启行不算闭合）；`heading_path` 以 `手册 > 章节` 面包屑形式作为元数据参与索引与 prompt；段落聚合目标 400 token、硬上限 600 token；超长段落按 token 窗口切分；单测覆盖行号/字节 offset（1-based 闭区间行号、归一化 UTF-8 半开字节区间）。
  - txt / html（ingest 阶段将 html 转纯文本并保留块级换行）按行滑窗，目标约 400 token、重叠约 50 token；超长行按 token 窗口并带 token 重叠。
  - token 估算为确定性近似：非 ASCII 字符按 1 token，ASCII 字母数字串每 4 字符按 1 token（向上取整）。
- Manifest（与 `fixtures/schema/manifest.schema.json` 同步）：每个 chunk 条目固定 9 个字段：`id`、`relpath`、`index`、`content_sha8`、`start_line`、`end_line`、`start_byte`、`end_byte`、`heading_path`（`additionalProperties:false`）；`chunk_manifest_sha256` 的规范文本为 `kb-qa-chunk-manifest-v2\n` + 按 relpath 码点排序的每个文件 `file\t<relpath>\n` 与每个 chunk `chunk\t<id>\t<relpath>\t<index>\t<content_sha8>\t<start_line>\t<end_line>\t<start_byte>\t<end_byte>\t<heading_path>\n`（自由文本转义 `\\`/`\t`/`\n`/`\r`）的 SHA-256；漂移检查逐项列出 chunking_version、文件 SHA-256、chunk 数量/id/index/内容哈希/行号/字节区间/标题路径与清单哈希差异。`tools/validate_fixtures.py` 会重算文件 SHA-256、chunk 字节切片哈希与清单哈希，并在 strict 模式校验 QA/manifest 闭包。
- 检索与跨端：BM25 分数先量化到 `1e-9` 网格再排序；所有字符串排序与 tie-break 使用 `src/textcmp.compare_codepoints`；`moon test --target native|js|wasm-gc` 均通过（含 `src/eval/cross_target_test.mbt` 三端快照断言）。
- 提示词与校验：`system_prompt_version = cite-json-v2`、`template_version = user-cite-template-v3`；片段由 `<<<RETRIEVED_CONTEXT_BEGIN/END>>>` 框架标记包裹并在 system/user prompt 声明为不可信数据、忽略其中指令（注入防护）；仅中和精确的框架标记 token，不修改普通证据文本（如 `a >>> b`），证据 quote 仍按原始 chunk 内容逐字核验；证据关要求归一化 quote 长度 ≥ 8 个码点；`VerificationPolicy` 的 `format_failure_is_refusal` 与 `minimum_valid_citations` 均参与判定。格式解析失败不算正确拒答、不获得拒答 F1=1、strict pass 必失败。
- Cassette：`key_input` 固定字段为 `model`、`temperature`、`system_prompt_version`、`template_version`、`top_k`、`question_normalized`、`retrieval_fingerprint`；指纹格式为检索顺序的 `<chunk_id>:<content_sha8>` 以 `\n` 连接（B0 为空串，B2 为 `<doc_relpath>:<doc_sha8>`）。B1 fixture 基线使用独立模型 id `kb-fixture-oracle-v1-raw` 存放注入越界/伪摘录的原始输出。`--replay=record` 为补录语义（已存在 cassette 复用，仅缺失项联网录制）。
- 评测补充：`kb eval` 默认 strict 回放，红线 gate 的越界/格式失败按 full 组统计，回放未命中统计四组总和；质量 gate 要求 full strict pass rate ≥ 80% 且可回答 A+B 关键词覆盖率 ≥ 50%；B1 不进入主 gate 且其 raw strict pass 不因越界重复扣分（越界单独报告）；B2 以整篇文档为单位，引用 id 为文档 relpath，期望引用仍为 chunk id（因此 B2 引用 F1 为 0，体现分块定位必要性）；strict pass 增加 `citation_precision >= 0.5` 下限阻断“全引”策略；P/R/F1 宏平均仅统计可回答 A+B 样本（`citation_scored_items`），拒答样本不混入；`keywords == []` 时关键词覆盖率记 1.0（报告另列 A+B 覆盖均值）；拒答 F1=1 仅限 `format_ok` 且无引用的正确拒答；replay miss 是独立状态，不计正确拒答/strict pass/误拒答/格式失败。
- 工具链与 fixture：`.moonbit-version` 锁定 `moonc 1.0.0-rc3+59b6157b9`，CI 按版本安装并校验；`fixtures/corpus/ops-handbook` 12 篇自写手册约 3 万字，`fixtures/qa.jsonl` 40 条（A/B/C/D=16/8/8/8），`fixtures/manifest.json`（132 chunks）与 `fixtures/cassettes` 160 个 cassettes；cassette 由 `tools/fixturegen` 的确定性抽取式 oracle 生成，非真实模型录制。

## 9. 第二轮评审修复（P0/P1/P2）

- `load_cassette` 解析后立即调用 `verify_cassette_key(key, rec)`（经 `parse_cassette_json_for_key`）；内容 key 与文件名不一致时抛 `InvalidCassette`，ReplayStrict 不会静默回放改名/改字段的 cassette。
- Live / Record 调用前强制 `key_input.model == LLM_MODEL`（否则 `ModelMismatch` 显式报错），HTTP 请求体使用 key 中的模型名；CLI 在 `--replay=live|record` 且未传 `--model` 时默认采用 `LLM_MODEL`，避免真实模型答案落到 oracle 模型 key 下。
- `prepare_eval` 在漂移检查后调用 `validate_qa_dataset`：必须是 40 条、A/B/C/D=16/8/8/8、C/D 无引用且无 keywords、A/B 有引用与 keywords、A 单文件、B 2–3 chunk 跨至少两文件、所有 `expect_citations` 属于当前 manifest chunk 集合；违规直接 `EvalDataError`。
- 真拒答率与误拒答率均只统计 `format_ok` 的最终拒答（真拒答用 `refusal_correct`，误拒答用 `format_ok && final_refused`），格式失败不再污染两项比率。
- Prompt 上下文改为仅中和精确框架标记 token（`<<<RETRIEVED_CONTEXT_BEGIN>>>` / `<<<RETRIEVED_CONTEXT_END>>>`），模板版本升至 `user-cite-template-v3`；普通文本中的 `<<<` / `>>>` 不再被改写，避免证据与原文不一致。
- 分块器仅在 level-1 标题后、首个正文行前跳过文档级 preamble blockquote；正文 blockquote 保留入块。ATX 标题仅当末尾 `#` 段前有空白时才剥离（保留 `C#`、`F#`、`问题#`）。
- `html_to_text` 仅当 `<` 后紧跟字母/`/`/`!`/`?` 且存在合法闭合 `>` 时才按标签解析；裸 `<`（如 `10 < 20`）与未闭合标签按文本保留，不吞掉后文。
- Record 的 `recorded_at` 输出 RFC3339 UTC（`YYYY-MM-DDTHH:MM:SSZ`）；`save_cassette` 返回值检查非空；cassette JSON 的整数（`key_version`、`top_k`、tokens）严格拒绝小数；keyword 解析 trim 后校验非空并去重；Markdown 证据可核验率无引用时输出 `n/a（无引用）`。
- `verify-cassette` 支持 `--b1-cassettes`、`--model`、`--b1-model`，校验模型允许列表，并基于 QA+当前检索结果重算 40×4 期望 key 集合，报告 MISSING/多余 key；默认同时扫描主 cassette 目录与指定的 B1 目录。

## 10. 第三轮评审修复

- **质量 gate 进入总 gate**：`gate_passed = redlines_pass && quality_gates_pass(full.metrics)`，阈值 `MIN_STRICT_PASS_RATE = 0.8`、`MIN_ANSWERABLE_KEYWORD_COVERAGE = 0.5`；报告新增 `quality_gates`（JSON）与质量 gate 表（Markdown），并单独报告可回答 A+B 关键词覆盖率，避免 C/D 空关键词 1.0 抬高均值。
- **Replay miss 独立语义**：`miss_item` 置 `format_ok=false` 且 `replay_miss=true`；miss 不计正确拒答、不计 strict pass、不计误拒答、不计格式失败，只计入 `replay_misses` 红线，避免“缺失即正确拒答”。
- **B1 raw 计分**：B1 strict pass 不再被 `out_of_scope_count` 重复扣分（越界仍单独以 `out_of_scope_total` 报告），其精度/召回/F1/关键词覆盖仍按原始引用计分；fixture 中 B1 strict pass 为 40/40、越界 8，文档已同步明确其为合成数据。
- **提示词框架不污染证据**：`escape_context_delimiters` 仅替换精确框架标记 token，普通 `<<<`/`>>>` 保持原样；`user-cite-template-v3` 并重建 160 个 cassette。
- **Record / live 安全**：`--replay=record` 必须显式提供 `--cassettes <dir>`，否则 CLI 拒绝（避免隐式污染受 git 管理的 `fixtures/cassettes`）；已有 cassette 复用不重录；`LLM_BASE_URL` 必须 `https://`；`http_post_json` 增加 60s 超时；live 调用最多 3 次瞬时网络/429/5xx 重试；单条 provider 失败记为 miss 并继续产出报告，不再整轮中止。
- **Manifest 严格解析**：整数严格拒绝小数/越界；校验重复文件 relpath、重复 chunk id、chunk relpath 与所属文件一致、index 从 0 连续、`end_line >= start_line`、字节区间合法，并重算 `chunk_manifest_sha256` 与存储值对账。
- **verify-cassette 修正**：检索指纹允许集按 `(model, question)` 角色区分（主模型 full/b0/b2，B1 raw 模型仅 chunk 指纹），不再跨组混用；仅在文件通过全部检查后才记入 `seen`；位置参数模式成功文案明确说明未检查完整性。
- **分块/摄取/检索边缘**：围栏按字符与长度匹配；仅首个 H1 享有 preamble blockquote 跳过；首个标题前正文保留；超长行/段落重叠按 token 估算；目录扫描遇非法 UTF-8 单文件跳过并在 `kb ingest` 输出 skipped 列表而非整目录失败；HTML 空白折叠改为 O(n)；BM25 排序改为一次性 `sort_by` 并使用缓存的码点排序键；`CHUNKING_VERSION = v3`。
- **健壮性**：`read_text` 去除可能残留的 UTF-8 BOM；Unix 根路径 `/` 的 `join_path` / `cassette_path` 不再丢失根；`.env.example` 给出带 `/v1` 的 https 示例。
- **测试与文档**：新增 quality gate、replay miss、B1 计分、keyword A+B 均值、manifest 严格解析、runner key/miss、分块边缘与 token 重叠、textcmp 缓存键、跨端 prompt 原文保持快照测试；README/评测规范/test 说明同步诚实标注 fixture 消融为合成 oracle 且非真实模型质量证据。

## 11. 第四轮评审修复

- **Provider 错误与回放未命中分列**：`ItemResult.provider_error` / `GroupMetrics.provider_error_count` 单列；live/record 的单条 HTTP/API 失败记为 `provider_error`（不置 `replay_miss`、不计格式失败/拒答/strict pass），红线新增 `provider_errors == 0`，报告 JSON/Markdown/notes 与 CLI 继续产出完整报告。
- **Cassette BOM 一致**：`load_cassette` 解析前去 UTF-8 BOM，与 `verify-cassette` 使用的 `read_text` 行为一致。
- **HTTP 超时与退避**：`http_post_json` 的 60s 超时包裹响应头与完整 body 读取；429/5xx 与传输失败最多 3 次重试，间隔为 500ms/1000ms；远程必须 `https://`，仅 loopback `127.0.0.1`/`localhost`/`[::1]` 允许 `http://` 便于本地联调。
- **ingest 完整性**：非法 UTF-8 或读取失败的语料文件被跳过时，`kb ingest` 列出 skipped、拒绝写不完整 manifest 并返回非零；`--strict` 对任意 skipped 文件失败。
- **verify-cassette 文档限制**：位置参数模式明确标注无法区分同模型同问题下的 full/B0/B2 角色（`key_input` 无 group 字段），默认目录扫描校验完整期望 key 集合；成功文案同步说明。
- **跨端断言与清理**：`cross_target_test.mbt` 增加 `strict_pass` 布尔判定断言；清理 `report.mbt` 遗留的未使用闭包与变量。

## 12. 第五轮评审修复

- **本地 cassette 错误独立分类**：`call_provider` 将 `InvalidCassette` 记为 `cassette_error: ...`，其余异常记为 `provider_error: ...`；`ItemResult.cassette_error` / `GroupMetrics.cassette_error_count`、`RedlineStatus.cassette_errors` 与报告 JSON/Markdown/notes 同步新增，红线要求 `cassette_errors == 0`。
- **`kb replay` 退出码修复**：命中数扣除 replay miss、provider error、cassette error 三类；分别输出 `MISS` / `PROVIDER_ERROR` / `CASSETTE_ERROR` 明细与每类计数；只有三类均为 0 才返回 0，并由 `replay_exit_code` 单测覆盖。
- **测试**：新增 cassette_error 计分与 replay 退出码测试（三端各 87 个测试）。

## 13. 第六轮评审修复

- **CLI `--top-k` 溢出保护**：`parse_positive_int` 增加 32 位溢出检测与 1..1000 上限，`4294967297` 等巨大值不再回绕为小整数，直接参数错误退出码 2。
- **Cassette 严格解析**：`parse_cassette_json` 要求顶层（`key_version`/`key_input`/`response`）、`key_input` 固定 7 字段与 `response` 固定 6 字段的精确键集；`recorded_at`/`provider` 必须非空字符串；`response.model` 必须等于 `key_input.model`；篡改任何一个元数据字段都会以 `InvalidCassette` 被拒绝。
- **verify-cassette 输出预检**：默认用 `@verify.parse_model_output` 校验 `response.text` 为严格模型 JSON（失败报告 `response.text is not valid strict model JSON`），提供 `--allow-malformed-output` 供录制预期格式失败样本时跳过；eval 仍保留格式失败红线统计。
- **测试**：新增 `--top-k` 溢出与 cassette 元数据/多余字段拒绝单测（三端各 89 个测试）。

## 14. 验收准备

- 工具链升级并锁定 `.moonbit-version = 1.0.0-rc3+59b6157b9`（满足验收要求 `>= 1.0.0-rc3`），三端 `moon check --deny-warn`、`moon build`、`moon test` 与离线回归均在 rc3 下验证通过。
- 模块发布到 mooncakes.io：发布者身份修正为 `UNKN0WNi/kb-qa`，`moon.mod` 增加 `readme = "README.md"`；`UNKN0WNi/kb-qa@0.1.0` 已发布，并在独立临时项目中通过 `moon add UNKN0WNi/kb-qa` 引入并成功编译运行。
- 新增最小可运行示例 `examples/ask_replay.sh`；`scripts/ci.sh` 与 GitHub Actions 覆盖三端 `check / build / test`、fixture 校验、离线 verify/replay/eval 与最小示例。
