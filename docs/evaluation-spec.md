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
- `quote_verified`：`quote` 按规范归一化后，是该 citation 对应 chunk 原文子串的引用。
- `valid_citations`：同时通过存在关（`id ∈ retrieved_ids`）和证据关（quote 子串成立）的引用 id 集合。

单条严格通过（strict pass）：

```text
(refusal_correct)
AND (out_of_scope == 0)
AND (citation_f1 >= 0.5)
AND (keyword_coverage >= 0.5)
```

其中：

- `refusal_correct`：期望拒答时模型最终拒答；期望可回答时模型最终给出非拒答回答；
- 对期望拒答样本，`citation_f1` 的计算需固定无歧义规则（建议：正确拒答且无有效引用时记 `F1 = 1.0`，若输出引用则按公式正常计 0 或由有效引用集合计算，并在 W3 代码中只保留一种规则、同步测试）。为避免不同实现歧义，**本仓库锁定如下规则**：
  - 模型最终拒答时：若 `raw_citations` 为空且 `expect_answerable == false`，`P = R = F1 = 1.0`；否则 `P = R = F1 = 0.0`。
  - 模型最终非拒答时：按 `|valid ∩ expected|`、`P = hit / |valid|`、`R = hit / |expected|` 计算；分母为 0 时该项记 0。

## 3. 红线 gate

| Gate | 阈值 | 备注 |
|---|---|---|
| 引用越界数 | `== 0` | 评测绝不降级洗白；B1 基线单独报告，不进入主 gate |
| 格式解析失败率 | `<= 0.05` | 40 条时最多 2 条格式失败（2/40 = 5%） |
| 回放未命中数 | `== 0` | `--replay=strict` 默认 |
| manifest 漂移 | 无 | 有差异先失败，根本不进入模型评分 |

## 4. 聚合质量指标

- **引用精确率 P**：对单条引用集合求交，再按问题平均（同时可附 micro-P 供参考，但主口径必须标明 macro/单条平均）。
- **引用召回率 R**：同上。
- **引用 F1**：对单条 F1 求平均（宏平均），报告注明口径。
- **证据可核验率**：全数据集中“通过证据关的引用条数 / 模型给出的引用总条数”；分母为 0 时报告为 `null` 并注明“无引用”，不伪造 1.0。
- **真拒答率**：`C + D` 样本中最终拒答的比例。
- **误拒答率**：`A + B` 样本中最终拒答的比例。
- **关键词覆盖率**：每条 `|answer 中出现的期望关键词| / |expect_keywords|` 的均值（关键词匹配的大小写 / 归一化规则在 W3 固定为 locale-independent 规则）。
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

- 固定 fixture manifest、固定问题、固定 Top-K、固定 cassette；
- native、js、wasm-gc 分别输出 canonical JSON；
- 对账项：chunk 清单、排序后的 `chunk_id` 数组、每个样本的拒答/越界/有效引用集合、strict pass 布尔值 **100% 严格相等**；
- 分数仅在诊断输出中允许 `abs(a - b) <= 1e-9` 容差。
