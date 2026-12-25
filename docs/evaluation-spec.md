# 评测规范（口径锁定）

> 本文是 `kb eval` 的实现契约。任何指标公式、红线阈值或拒答口径变更都必须显式修改本文与测试，不得在代码里悄悄改口径。

## 1. 数据集契约

正式 `fixtures/qa.jsonl` 共 40 行，每行一个 JSON 对象：

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | string | 全局唯一，例如 `A-001` |
| `question` | string | 用户问题 |
| `expect_answerable` | boolean | 是否应给出非拒答回答 |
| `expect_citations` | string[] | 期望 chunk 的逻辑 id 列表（如 `docs/deploy.md#3`） |
| `keywords` | string[] | 期望答案覆盖的关键词 |
| `category` | `"A" | "B" | "C" | "D"` | 四类配额：16 / 8 / 8 / 8 |

约束：

- C、D 类 `expect_answerable = false`，`expect_citations` 应为空数组；
- A、B 类 `expect_answerable = true`，`expect_citations` 非空；
- 所有 `expect_citations` 必须存在于当前 manifest 的 chunk 清单；
- manifest 漂移检查先于任何评测：文件 SHA-256、`chunking_version`、chunk 清单哈希任一变化，直接非零退出并打印差异列表。

## 2. 有效引用与单条判定

对一条样本：

- `retrieved_ids`：本次检索 Top-K 的 chunk id 集合。
- `raw_citations`：模型输出 JSON 中的 `citations`（若格式关失败则没有可接受的模型引用）。
- `out_of_scope`：不在 `retrieved_ids` 中的 citation id 数量（按引用条目计）。
- `quote_verified`：`quote` 按规范归一化后，长度不少于 **8 个 Unicode 码点**，且是该 citation 对应 chunk 原文子串的引用；过短（如单个“的”）一律作废，防止无支撑答案蒙混过关。
- `valid_citations`：同时通过存在关（`id ∈ retrieved_ids`）和证据关（quote 长度与子串成立）的引用 id 集合。

单条严格通过（strict pass）：

```text
(refusal_correct)
AND (out_of_scope == 0)
AND (citation_f1 >= 0.5)
AND (citation_precision >= 0.5)
AND (keyword_coverage >= 0.5)
```

其中：

- `refusal_correct`：仅在 `format_ok == true` 且非 `replay_miss` 时成立；期望拒答时模型最终拒答，期望可回答时模型最终给出非拒答回答。格式解析失败即使被 fail-closed 映射为拒答，也**不算正确拒答**，不得进入 strict pass。
- `replay_miss`：缺失 cassette / provider 失败是独立状态（`format_ok = false` 但 `replay_miss = true`），不计正确拒答、不计 strict pass、不计误拒答、不计格式失败，只计入回放未命中红线。
- `citation_precision >= 0.5` 是对“全引 Top-K”策略的封堵：例如 K=3、期望 1 条时全部引用得到 `P=1/3, R=1, F1=0.5`，不得因 F1 恰好 0.5 而通过。
- 对期望拒答样本，`citation_f1` 的计算锁定如下规则：
  - 仅当 `format_ok == true` 且模型最终拒答、`raw_citations` 为空且 `expect_answerable == false` 时，`P = R = F1 = 1.0`；格式失败、带引用或期望可回答时一律 `P = R = F1 = 0.0`。
  - 模型最终非拒答时：按 `|valid ∩ expected|`、`P = hit / |valid|`、`R = hit / |expected|` 计算；分母为 0 时该项记 0。
- **关键词覆盖率空集规则**：`keywords == []` 时该条覆盖率记为 `1.0`（空集真值，避免 0/0）；`keywords` 非空时 `|answer 中出现的期望关键词| / |expect_keywords|`。否则拒答样本会因 0/0 永远无法通过 strict pass。

## 3. 红线 gate

| Gate | 阈值 | 备注 |
|---|---|---|
| 引用越界数 | `== 0` | 评测绝不降级洗白；B1 基线单独报告，不进入主 gate |
| 格式解析失败率 | `<= 0.05` | 40 条时最多 2 条格式失败（2/40 = 5%） |
| 回放未命中数 | `== 0` | 仅计缺失 cassette（`--replay=strict` 默认）；provider/HTTP 失败另计 `provider_errors` |
| provider 错误数 | `== 0` | live/record 的 HTTP/API/配置失败；单条失败记为 `provider_error` 并继续生成完整报告，不伪装成 replay miss |
| cassette 错误数 | `== 0` | 本地 cassette 非法 JSON/无法读取/文件名 key 不符；单列 `cassette_error`，不混入 replay miss 或 provider error |
| manifest 漂移 | 无 | 有差异先失败，根本不进入模型评分 |

### 3.1 质量 gate（full 组，与红线共同决定 `gate_passed`）

| Gate | 阈值 | 备注 |
|---|---|---|
| strict pass rate | `>= 0.8` | full 组 40 条中至少 32 条严格通过 |
| 可回答关键词覆盖率均值 | `>= 0.5` | 只统计 A+B（24 条）；C/D 空关键词的 1.0 不参与该 gate |

## 4. 聚合质量指标

- **引用精确率 P**：对单条引用集合求交，再按问题平均（主口径为 macro / 单条平均）；宏平均**只统计可回答样本 A + B**，不得把拒答样本的 `F1 = 1.0` 混入抬高指标；报告中注明 `citation_scored_items`。
- **引用召回率 R**：同上，仅统计 A + B。
- **引用 F1**：对单条 F1 求平均（宏平均），仅统计 A + B，报告注明口径。
- **证据可核验率**：全数据集中“通过证据关的引用条数 / 模型给出的引用总条数”；分母为 0 时报告为 `null` 并注明“无引用”，不伪造 1.0。
- **真拒答率**：`C + D` 样本中 `format_ok && final_refused`（`refusal_correct`）的比例；格式失败不计。
- **误拒答率**：`A + B` 样本中 `format_ok && final_refused` 的比例；格式失败同样不计入误拒答率。
- **关键词覆盖率**：每条 `|answer 中出现的期望关键词| / |expect_keywords|` 的均值；空 `keywords` 记为 `1.0`（见 §2）；报告同时输出全样本均值与仅可回答 A+B 均值（`keyword_coverage_answerable_mean`），质量 gate 仅使用后者；关键词匹配的大小写 / 归一化规则固定为 locale-independent。
- **端到端通过率 strict pass**：通过上述单条 strict pass 的样本比例；README 头条展示该数字与对应 commit hash / manifest hash。
- **仅记录**：延迟 p50 / p95（回放模式含本地检索与校验开销，需注明测量口径）；token 用量（回放模式显示录制时保存的历史 token，并在表头写 `historical`）。

## 5. 基线与消融

四组必须复用同一 manifest、同一问题顺序、同一 Top-K 参数：

- **B0**：不检索，prompt 不含 chunk。由于无检索上下文，引用存在关天然无候选；单独报告拒答与回答表现。
- **B1**：检索 Top-K，但把模型原始 `citations` 未经四道校验直接纳入引用统计；**单独展示其越界数与伪摘录比例**，用于量化校验层价值，不触发主分支 gate 混淆。
- **B2**：以整篇文档为检索与提示单元（不分块），引用定位粒度退化为文档。
- **完整**：自研分块 + BM25 Top-K + 四道校验。

报告输出两份等价内容：`reports/eval.json`（机器可读）与 `reports/eval.md`（Markdown 表格）。两者必须来自同一个结构化结果对象生成。

## 6. 跨端一致性测试口径

- native 端运行完整 fixture manifest / 问题 / Top-K / cassette 的离线回归；
- native、js、wasm-gc 三端共同运行纯逻辑内联快照（不依赖文件 I/O），固定内联 chunk 文本、问题、Top-K 与模型输出：核对 chunk id / content_sha8、排序后的 `chunk_id` 数组、每样本的拒答/越界/有效引用集合、strict pass 布尔值、prompt 框架保持原文、SHA-256 已知向量 **100% 严格相等**；
- 分数仅在诊断输出中允许 `abs(a - b) <= 1e-9` 容差；文件与 live HTTP I/O 仅 native 可用，因此完整 fixture CLI 回归在 native 执行（CI 三端 `moon check`/`moon test` 仍覆盖全部纯逻辑包）。

## 7. 实现口径补充（MVP）

- 关键词匹配：`normalize_quote`（换行/引号/空白归一 + 常见拉丁 NFC 合成）后再做 ASCII 大小写折叠；`keywords` 为空时该条关键词覆盖率记为 `1.0`（空集真值），与代码/测试/报告一致。
- 证据关最小长度：quote 归一化后码点数 `< 8` 时证据关失败（`MIN_QUOTE_CODEPOINTS = 8`），该引用作废；不可仅凭单字/短词通过。
- 格式失败处理：`fail-closed` 对用户输出映射为拒答，但评测中 `refusal_correct = false`、拒答 `P=R=F1=0.0`、strict pass 为 false，并计入格式失败率 redline；不允许在 C/D 样本上靠格式失败拿分。
- 严格拒答规则按 §2 锁定实现：`format_ok && final_refused && raw_citations == 0 && expect_answerable == false` 时才 `P=R=F1=1.0`，否则 0。strict pass 另加 `citation_precision >= 0.5` 精度下限。
- 宏平均口径：P/R/F1 仅统计可回答样本 A+B（`citation_scored_items`），拒答样本不混入；真拒答率与误拒答率继续分开报告。
- 引用越界与格式失败 redline 按 full 组统计；回放未命中按 full + B0 + B1 + B2 总和统计；B1 的宽口径原始引用统计单独报告，不进入主 gate。
- B2 组的引用 id 为文档 relpath，`expect_citations` 仍使用 chunk 逻辑 id，因此 B2 在可回答样本上的引用 P/R/F1 为 0，strict pass 只可能通过拒答类样本；这体现文档级定位无法满足 chunk 级引用契约。
- Fixture cassette 由确定性抽取式 oracle 生成（full/B0/B2 使用 `kb-fixture-oracle-v1`，B1 raw 使用 `kb-fixture-oracle-v1-raw`），属于合成回归 fixture，不代表真实模型质量。`--replay=record` 为补录语义：已有 cassette 复用，仅缺失项调用 live 并落盘。
- Cassette key 字段：`model`、`temperature`、`system_prompt_version`（当前 `cite-json-v2`）、`template_version`（当前 `user-cite-template-v3`）、`top_k`、`question_normalized`、`retrieval_fingerprint`；指纹格式固定为按检索顺序的 `<chunk_id>:<content_sha8>` 以 `\n` 连接（B0 为空串，B2 为 `<doc_relpath>:<doc_sha8>`），`key = sha256(canonical_json)`。
- 报告中 token 字段在回放模式下标注 historical；延迟 p50/p95 使用 nearest-rank，包含本地检索与校验开销，仅作记录不进入 gate。
- 跨端一致性：BM25 分数先量化到 `1e-9` 网格再排序；字符串排序与同分 tie-break 使用显式 Unicode 码点比较（`src/textcmp`），不依赖 UTF-16 长度或平台 locale；`moon test --target native|js|wasm-gc` 均覆盖同一快照断言（chunk id/内容哈希/Top-K 顺序/prompt 原文保持/四道校验结论/strict pass 布尔判定/SHA-256 已知向量）。

## 8. 数据集前置校验与统计口径（第二轮评审）

- `prepare_eval` 在任何评分前执行完整 QA 契约校验：40 行、A/B/C/D=16/8/8/8、C/D 类 `expect_answerable=false` 且 `expect_citations=[]`/`keywords=[]`、A/B 类非空、A 类引用来自单文件、B 类 2–3 个 chunk 跨至少 2 文件、所有 `expect_citations` 均存在于当前 manifest chunk 集合；违规直接抛 `EvalDataError`，不进入评分。
- `keywords` 解析前先 trim，trim 后必须非空且唯一。
- 真拒答率 = `C+D` 中 `format_ok && final_refused`（`refusal_correct`）比例；误拒答率 = `A+B` 中 `format_ok && final_refused` 比例；格式解析失败不计入二者。
- Cassette 内容 key 必须与文件名一致（`load_cassette` 强制校验）；Live/Record 必须满足 `LLM_MODEL == key_input.model`；`verify-cassette` 校验模型允许列表、prompt/template 版本、`top_k`、检索指纹以及 QA×各组期望 key 集合完整性。
- Prompt 上下文仅中和精确框架标记 token（模板版本 `user-cite-template-v3`），普通证据文本（如 `a >>> b`）保持原样；证据关最小长度 8 码点；拒绝小数形式整数。

## 9. 第三轮评审口径补齐

- 质量 gate 与红线 gate 共同决定 `gate_passed` 和 `kb eval` 退出码；报告 JSON 输出 `quality_gates`，Markdown 输出质量 gate 表与 `keyword coverage (A+B)` 列。
- replay miss 独立语义：miss 不计正确拒答/strict pass/误拒答/格式失败；单条 provider 失败单列 `provider_error` / `provider_errors` 并继续生成完整报告，不混入 `replay_misses`。
- B1 raw filter：B1 的 strict pass 不因 `out_of_scope_count` 重复扣分（越界单独报告），其余指标仍按原始引用计分。
- Manifest 解析严格化：拒绝小数/越界整数、重复文件/chunk、错误 relpath/index 连续性/行号区间/字节区间，并重算规范清单哈希对账。
- `--replay=record` 必须显式 `--cassettes <dir>`；live 远程要求 https（仅 loopback 放行 http）、60s 超时覆盖完整响应体、最多 3 次瞬时重试并带递增等待（500ms/1000ms）；cassette 读取去 UTF-8 BOM（`load_cassette` 与 verify-cassette 一致）。
- 分块规则变更升 `CHUNKING_VERSION = v3`；fixture cassette 对应模板 `user-cite-template-v3`；README/报告数字只能绑定当前 manifest hash 与对应 commit，且明确标注 fixture 消融为合成 oracle，不是真实模型质量评测。

## 10. 第四轮评审口径补齐

- `verify-cassette` 位置参数单文件模式仅可校验 key/model/检索指纹允许集，因 `key_input` 无组别字段，无法区分同模型同问题下的 full/B0/B2 角色；默认目录扫描校验完整 QA×四组期望 key 集合与缺失/多余 key，作为 CI 兜底（帮助与成功文案已明确标注）。
- `kb ingest` 遇非法 UTF-8/读取失败文件时列出 skipped 并返回非零、拒绝写不完整 manifest；`--strict` 对任意 skipped 文件失败。
- 跨端快照补上 `strict_pass` 布尔判定断言，与文档口径一致。

## 11. 第五轮评审口径补齐

- 本地 cassette 损坏/文件名 key 不符（`InvalidCassette`）在 runner 中归类为 `cassette_error`（不是 `provider_error` 也不是 `replay_miss`），报告新增 `cassette_error_count` / `cassette_errors` 与红线 `cassette_errors == 0`。
- `kb replay` 的命中数改为 `total - replay_miss_count - provider_error_count - cassette_error_count`，分别打印 `MISS` / `PROVIDER_ERROR` / `CASSETTE_ERROR` 明细；任一类非零即退出码 1（`replay_exit_code` 有单测覆盖）。

## 12. 第六轮评审口径补齐

- `--top-k` 参数解析拒绝 32 位整数溢出及大于 1000 的值（错误退出码 2，不再静默回绕为小 top-k 导致批量 miss）。
- Cassette JSON 解析要求精确键集（顶层/ key_input / response）、`recorded_at`/`provider` 非空、`response.model == key_input.model`；`verify-cassette` 默认校验 `response.text` 为严格模型 JSON，`--allow-malformed-output` 可显式跳过以支持录制预期格式失败样本；eval 仍以格式失败率红线计分。
