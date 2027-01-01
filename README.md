# kb-qa

> 本地知识库问答应用：每条回答都带**可逐字核验的引用**，评测可**离线回放**并在 CI/本地一键回归。

[![CI](https://github.com/UNKN0WNi/kb-qa/actions/workflows/ci.yml/badge.svg)](https://github.com/UNKN0WNi/kb-qa/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)

## 介绍视频

<video src="https://raw.githubusercontent.com/UNKN0WNi/kb-qa/main/docs/kbqa-promo.mp4" controls preload="metadata" width="720" playsinline></video>

[在 GitHub 中在线播放](docs/kbqa-promo.mp4) · [直接下载 MP4](https://raw.githubusercontent.com/UNKN0WNi/kb-qa/main/docs/kbqa-promo.mp4)

> 视频源文件：[`docs/kbqa-promo.mp4`](docs/kbqa-promo.mp4)（H.264 / 4.6 MB）。如果上方内嵌播放器未显示，可点击「在 GitHub 中在线播放」直接观看。

kb-qa 使用 MoonBit 实现，以 `kb` CLI 为主体，提供从文档摄入、稳定分块、确定性 BM25 检索、编号提示词、严格 JSON 解析、四道引用校验，到可回放评测与报告生成的完整闭环。

## 核心特性

- **引用可验证**：每条引用必须给出原文逐字摘录 `quote`；程序检查引用 id 属于本次 Top-K 检索片段，且归一化后的摘录是 chunk 原文子串（不少于 8 个码点）。越界引用是评测红线。
- **回放可复现**：cassette key 绑定模型名、温度、系统提示词版本、模板版本、top-k、规范化问题以及检索顺序上的 `<chunk_id>:<content_sha8>`。检索结果一变，回放明确报 miss，不会悄悄返回过期答案。
- **评测可落地**：40 条 QA（A/B/C/D = 16/8/8/8）覆盖单文件回答、跨文件综合与两类拒答；红线 gate 与质量 gate 共同决定 `gate_passed` 和退出码；输出等价的 `reports/eval.json` 与 `reports/eval.md`。
- **离线优先**：strict 回放与 `kb eval` 不需要网络、不需要 API key；live / record 仅为显式可选的演示与补录路径。
- **三端可验证**：纯逻辑模块（分块、检索、校验、指标、报告）在 native / js / wasm-gc 上保持一致并有同一套测试；文件与 HTTP I/O 仅 native 提供，非 native 目标显式报错。

## 当前状态

| 项目 | 状态 |
|---|---|
| 阶段 | W0 回退路线下的完整 MVP（自研分块 + 自写确定性 BM25，未引入外部检索依赖） |
| 工具链 | `moonc 1.0.0-rc3+59b6157b9`（`.moonbit-version` 锁定；要求 `>= 1.0.0-rc3`） |
| 单元测试 | 89 个测试，`native / js / wasm-gc` 三端全部通过；`moon check --target native\|js\|wasm-gc --deny-warn` 通过 |
| 持续集成 | GitHub Actions：fixture 契约与脚本校验 + native/js/wasm-gc 矩阵 `check` / `build` / `test` + 离线回放评测与最小示例 |
| 发布 | [mooncakes.io: UNKN0WNi/kb-qa@0.1.0](https://mooncakes.io/docs/UNKN0WNi/kb-qa) |
| 离线评测 | `kb eval` 默认 strict 回放，`gate_passed = true`（合成 fixture 口径，见下方声明） |
| 语料与数据集 | 12 篇自写虚构运维手册、40 条 QA、132 个 chunk |
| Manifest | `chunking_version = v3`，`chunk_manifest_sha256 = f4741337281a4ead1389cf211195c00b3af9ab68cf47279e48e179293e192b1c` |
| 提示词版本 | `system_prompt_version = cite-json-v2`，`template_version = user-cite-template-v3` |
| Cassette | 160 个离线 fixture（full 40 / B0 40 / B2 40 / B1 raw 40） |
| 评测代码 commit | `a59c818ca10e`（其后仅 CI/文档提交；代码或语料变化后必须重跑 `kb eval` 并更新状态） |

> **重要声明**：`fixtures/cassettes/` 中的 cassette 由 `tools/fixturegen` 的确定性抽取式 oracle 生成，是**合成回归 fixture，不是真实 LLM 录制，也不能作为真实模型质量或检索/校验真实收益的实证**。真实模型对比需通过 `--replay=record --cassettes <dir>` 接入 OpenAI 兼容端点重新录制。

## 快速开始

前置条件：

- MoonBit 工具链（`moon`；版本由仓库根 `.moonbit-version` 锁定为 `moonc 1.0.0-rc3+59b6157b9`，满足验收要求 `>= 1.0.0-rc3`）
- Python 3.10+（仅用于 `tools/validate_fixtures.py`）
- native 目标需要 C 编译器（Linux 推荐 clang / lld）

### 安装

- **从源码运行（完整 CLI、评测与离线回归）**：

  ```bash
  git clone https://github.com/UNKN0WNi/kb-qa.git
  cd kb-qa
  ```

- **通过 mooncakes.io 作为 MoonBit 库依赖**：

  ```bash
  moon add UNKN0WNi/kb-qa
  ```

  模块页面：<https://mooncakes.io/docs/UNKN0WNi/kb-qa>

```bash
# 在仓库根目录运行（克隆后）
# git clone https://github.com/UNKN0WNi/kb-qa.git && cd kb-qa

# 最小可运行示例：离线 strict 回放提问
bash examples/ask_replay.sh

# 查看帮助
moon run --target native cmd/kb -- --help

# 离线提问（strict 回放，不需要网络和 API key）
moon run --target native cmd/kb -- ask "常规版本的发布窗口是什么时间？"

# 校验 cassette key、元数据与当前检索指纹
moon run --target native cmd/kb -- verify-cassette --check-retrieval

# 严格回放与完整离线评测（生成 reports/eval.json 和 reports/eval.md）
moon run --target native cmd/kb -- replay
moon run --target native cmd/kb -- eval

# 仅在语料或分块规则变化后显式重建 manifest，并审阅 git diff
moon run --target native cmd/kb -- ingest fixtures/corpus --out fixtures/manifest.json --prefix corpus

# 静态检查与三端测试
moon check --target native --deny-warn
moon check --target js --deny-warn
moon check --target wasm-gc --deny-warn
moon test --target native
moon test --target js
moon test --target wasm-gc

# 一键脚本
bash scripts/demo.sh
bash scripts/ci.sh
```

## 最小可运行示例与演示

- [`examples/ask_replay.sh`](examples/ask_replay.sh)：最小可运行样例，使用仓库自带 manifest 与 cassette 执行一次离线 strict 回放提问，不需要网络与 API key。
- [`scripts/demo.sh`](scripts/demo.sh)：完整离线演示（fixture 校验、help、strict ask、verify-cassette、replay、eval）。
- [`scripts/ci.sh`](scripts/ci.sh)：与 CI 等价的本地检查（fixture 校验、三端 check/build/test、最小示例、离线 verify/replay/eval、js 冒烟）。

## CLI 参考

| 命令 | 关键选项 | 行为 |
|---|---|---|
| `kb ingest <dir>` | `--out`、`--prefix`、`--source`、`--strict` | 扫描 `md/html/txt`，归一 UTF-8/BOM/CRLF，HTML 转纯文本，分块并写 manifest。跳过非法 UTF-8 或读取失败文件时列出 skipped、拒绝写不完整 manifest 并返回非零；`--strict` 对任意 skipped 文件失败。 |
| `kb ask "<question>"` | `--corpus`、`--prefix`、`--manifest`、`--cassettes`、`--top-k`、`--model`、`--replay=strict\|record\|live` | 检索 Top-K，构建编号提示词，获取模型响应（默认 strict 回放），执行四道校验；运行时策略会把越界/无有效引用的回答降级为拒答并给出提示。 |
| `kb eval` | `--qa`、`--manifest`、`--corpus`、`--prefix`、`--cassettes`、`--b1-cassettes`、`--out-dir`、`--top-k`、`--model`、`--b1-model`、`--replay=strict\|record\|live` | 先做 manifest 漂移检查，再跑 full 与 B0/B1/B2 消融，计算红线 gate、质量 gate 与指标，写 JSON + Markdown 报告；gate 失败时退出码非零。 |
| `kb replay` | 同 `kb eval`（不写报告） | 严格回放并打印每组 hits / misses / provider errors / cassette errors 与明细；任一类非零退出码 1；`--replay=record` 只对缺失 key 显式联网补录，绝不静默回落 live。 |
| `kb verify-cassette` | `--cassettes`、`--b1-cassettes`、`--check-retrieval`、`--allow-malformed-output`、`--qa`、`--manifest`、`--corpus`、`--prefix`、`--top-k`、`--model`、`--b1-model`、`[cassette.json ...]` | 重算 `sha256(canonical_json(key_input))` 与文件名对账；校验顶层/key_input/response 精确字段集、`recorded_at`/`provider` 非空、`response.model == key_input.model`，并默认要求 `response.text` 是严格模型 JSON；`--check-retrieval` 按 `(model, question)` 角色校验检索指纹。默认目录扫描校验完整期望 key 集合。 |

补充约定：

- `--top-k` 必须是 `1..1000` 的整数；溢出或超限（如 `4294967297`、`2147483648`、`1001`）按参数错误处理（退出码 2），不会静默回绕。
- `--replay=record` 必须显式传入 `--cassettes <dir>`，默认 `fixtures/cassettes` 为受版本管理目录，禁止隐式写入；已存在的 cassette 会复用而不重录。
- live / record 需要设置 `LLM_BASE_URL`、`LLM_API_KEY`、`LLM_MODEL`（OpenAI 兼容 `/chat/completions`，参考 `.env.example`）。远程地址必须 `https://`；`http://127.0.0.1`、`http://localhost`、`http://[::1]` 例外放行以便本地 Ollama/vLLM/LM Studio 联调。单次请求 60s 超时（覆盖响应头与完整响应体），429/5xx 与传输失败最多重试 3 次。
- 回放/评测中三类失败严格分列：`replay_miss`（缺失 cassette）、`provider_error`（live/record 的 HTTP/API/配置失败）、`cassette_error`（本地 cassette 损坏、非法 JSON、key 不符）。三者都不计为拒答/strict pass，且都使 gate 失败。
- `verify-cassette` 位置参数单文件模式只能检查 key/model/指纹允许集，无法证明完整性，也无法区分同模型同问题下 full/B0/B2 的角色（`key_input` 无 group 字段）；完整性由默认目录扫描兜底。`--allow-malformed-output` 仅用于录制预期格式失败样本时跳过 `response.text` 检查。

## 项目结构

```text
src/
  ingest/    目录扫描、UTF-8/BOM/CRLF 归一、HTML 转纯文本
  chunk/     自研分块：逻辑 id、1-based 行号、UTF-8 字节 offset、heading_path、content_sha8
  index/     确定性 BM25 打分器（可替换适配层）
  prompt/    系统提示词/模板版本、引用编号提示词、严格 JSON 输出契约
  llm/       provider 抽象、cassette key/文件解析、live/record/strict replay
  verify/    四道引用校验、严格解析、quote 归一化、运行时降级策略
  eval/      语料加载、manifest 漂移检查、指标、gate、消融、报告
  cli/       kb 命令分发、参数解析与输出
  platform/  native 文件/HTTP 适配；js/wasm-gc 同签名异步桩（显式失败）
  sha256/    纯 MoonBit SHA-256
  textcmp/   显式 Unicode 码点比较与缓存排序键
cmd/kb/      可执行入口
examples/    最小可运行示例（ask_replay.sh）
tools/       validate_fixtures.py、fixturegen（离线 oracle cassette 生成）、w0 说明
fixtures/    12 篇语料、40 条 qa.jsonl、manifest.json、160 个 cassette、schema
scripts/     demo.sh、ci.sh
tests/       端到端回归说明；单元测试与源码同目录
reports/     kb eval 输出目录（默认被 git 忽略）
docs/        架构、评测规范、开发计划
```

## 核心契约

### 输入与分块

- 文件读取策略：严格 UTF-8（剥离 UTF-8 BOM），`\r\n` / 孤立 `\r` 统一为 `\n`；非法 UTF-8 不静默替换，按 skipped 文件报告。
- Markdown：`CHUNKING_VERSION = v3`。按标题层级切分，段落聚合到约 400 token（硬上限 600）；标题面包屑（如 `发布手册 > 回滚 > 数据库迁移`）作为 `heading_path` 元数据并参与索引和提示词前缀。
  - 只有文档**首个 level-1 标题**之后、首个正文行之前的文档级导语/引用块会作为 preamble 跳过；正文中的 blockquote 保留。
  - 首个标题之前的正文保留为空 `heading_path` 的块。
  - 围栏要求相同字符且闭合长度不少于开启长度；仅当 ATX 标题末尾 `#` 段前有空白时才剥离（保留 `C#`、`问题#`）。
  - 超长段落/超长行按 token 窗口切分，重叠也按 token 估算。
- txt / html：HTML 先转纯文本（保留块级换行、丢弃 script/style、解码常见实体），再按行滑窗，目标约 400 token、重叠约 50 token。
- token 估算为确定性近似：非 ASCII 字符 1 token，ASCII 字母数字串每 4 字符 1 token。
- 每个 chunk 记录：`id`、`relpath`、`index`（0 起）、`content_sha8`、`start_line`/`end_line`（归一化文本 1-based 闭区间）、`start_byte`/`end_byte`（归一化 UTF-8 半开区间 `[start_byte, end_byte)`）、`heading_path`。引用逻辑 id 为 `relpath#index`。

### Manifest 与漂移检测

- `manifest.json` 记录 `chunking_version`、`source`、每个文件的 SHA-256 与 chunk 列表，以及 `chunk_manifest_sha256`。
- 清单哈希取规范文本的 SHA-256：头为 `kb-qa-chunk-manifest-v2`，每文件一行 `file\t<relpath>`，每 chunk 一行 `chunk\t<id>\t<relpath>\t<index>\t<content_sha8>\t<start_line>\t<end_line>\t<start_byte>\t<end_byte>\t<heading_path>`（自由文本转义 `\\`/`\t`/`\n`/`\r`）。
- 解析器严格校验整数（拒绝小数/越界）、字段精确键集、重复文件 relpath、重复 chunk id、chunk relpath 一致性、index 从 0 连续、行号/字节区间合法性，并重算 `chunk_manifest_sha256` 与存储值对账。
- `kb eval` / `kb replay` / `kb ask` / `kb verify-cassette` 启动前都做漂移检查；出现差异立即报错并列出完整差异，不自动重写 manifest、不带病评分。

### 检索

- 纯 BM25，`k1 = 1.5`、`b = 0.75`；不做向量、embedding、rerank 或查询改写。
- 确定性分词：ASCII 字母数字串转小写；连续非 ASCII 文本输出单字与相邻二元组；标点与空白分隔。
- 自写确定性 `ln` 计算 IDF；分数量化到 `1e-9` 网格后排序。
- 排序键固定为 `(score desc, chunk_id asc)`；`chunk_id` 使用 `src/textcmp` 的显式 Unicode 码点比较，同分比较使用缓存的码点排序键，不依赖 `Map` 迭代顺序或平台 locale。

### 提示词与模型输出

- 版本：`system_prompt_version = cite-json-v2`、`template_version = user-cite-template-v3`。
- 片段用 `<<<RETRIEVED_CONTEXT_BEGIN>>>` / `<<<RETRIEVED_CONTEXT_END>>>` 框架标记包裹，并在系统/用户提示词中声明片段是不可信数据、忽略其中指令。
- 转义只中和**精确的框架标记 token**；普通文本中的 `<<<` / `>>>`（例如 `a >>> b`）保持原样，因此 quote 仍按原始 chunk 文本逐字核验。
- 模型必须输出单个严格 JSON 对象，禁止代码围栏、额外文字、未知字段、重复键、错误类型以及 `refuse: true` 却带引用：

```json
{
  "refuse": false,
  "answer": "……",
  "citations": [
    { "id": "docs/deploy.md#3", "quote": "从 chunk 原文中逐字摘录的一句证据" }
  ]
}
```

### 四道引用校验

| 关 | 判定 | 不通过时 |
|---|---|---|
| 1 格式关 | 严格 JSON 可解析、字段齐全、类型正确；`refuse: true` 时引用为空 | 视为拒答；评测计入格式失败，**不算正确拒答、不获得拒答 F1=1** |
| 2 存在关 | 每个 `citation.id` 属于本次 Top-K 检索集合 | 评测计为越界红线；`kb ask` 运行时降级拒答并提示 |
| 3 证据关 | `quote` 归一化后不少于 8 个码点，且是该 chunk 原文子串 | 该引用作废，不计入有效引用 |
| 4 支撑关 | 作废后有效引用数达到 `minimum_valid_citations`（默认 1） | 降级拒答 |

- 归一化规则与 locale 无关：换行统一为 `\n`、连续空白折叠、去首尾空白、中英文引号统一、常见拉丁组合字符 NFC 合成、ASCII 大小写折叠（关键词匹配时）。
- **口径区分**：评测中越界一律计红线失败，不做降级；降级拒答只是 `kb ask` 的运行时体验策略。

### Cassette 与回放

- cassette key = `sha256(canonical_json(key_input))`，字段顺序固定：

| 字段 | 说明 |
|---|---|
| `model` | 模型名 |
| `temperature` | 固定 `0` |
| `system_prompt_version` | 当前 `cite-json-v2` |
| `template_version` | 当前 `user-cite-template-v3` |
| `top_k` | Top-K |
| `question_normalized` | 规范化问题（去首尾、空白折叠） |
| `retrieval_fingerprint` | 按检索顺序的 `<chunk_id>:<content_sha8>` 以 `\n` 连接；B0 为空串，B2 为 `<doc_relpath>:<doc_sha8>` |

- 文件名即 `<key>.json`。解析器要求顶层（`key_version`、`key_input`、`response`）、`key_input` 7 字段与 `response` 6 字段的精确键集；`recorded_at`/`provider` 非空；`response.model == key_input.model`；读取时剥离 UTF-8 BOM。
- 模式语义：
  - `strict`：只读本地 cassette；未命中返回 miss，绝不联网。
  - `record`：必须显式指定 `--cassettes <dir>`；已有 cassette 复用，仅缺失 key 调用 live 并落盘。
  - `live`：直接调用配置的 OpenAI 兼容端点，不读写 cassette。
  - 任何 replay 模式都不会静默回落到 live。
- `kb verify-cassette` 默认还把 `response.text` 校验为严格模型 JSON；若需录制预期格式失败样本，使用 `--allow-malformed-output`。
- `--replay=record` / `--replay=live` 调用前强制 `key_input.model == LLM_MODEL`（否则 `ModelMismatch`）；CLI 未传 `--model` 时默认采用 `LLM_MODEL`。

### 跨端一致性

- native、js、wasm-gc 运行同一套纯逻辑测试；`src/eval/cross_target_test.mbt` 在三端断言相同的 chunk id、内容哈希、Top-K 顺序、prompt 原文保持、四道校验结论、`strict_pass` 布尔判定与 SHA-256 已知向量。
- 分数先在 `1e-9` 网格量化再排序，排序结果与校验结论严格一致；`Map`/`Set` 迭代顺序不参与任何输出顺序。
- CLI 文件 I/O 与 live HTTP 只在 native 实现；js / wasm-gc 的同签名异步桩显式失败，保证纯逻辑可编译、可测试。

## 评测体系

完整契约见 [`docs/evaluation-spec.md`](docs/evaluation-spec.md)。

### 数据集

`fixtures/qa.jsonl` 共 40 条，字段为 `id`、`question`、`expect_answerable`、`expect_citations`、`keywords`、`category`：

- A 可回答·单文件：16 条
- B 可回答·跨文件综合：8 条（每条 2–3 个 chunk，跨至少 2 个文件）
- C 应拒答·主题缺失：8 条
- D 应拒答·近邻干扰：8 条

`kb eval` 评分前校验完整数据集契约：40 条、配额 16/8/8/8、C/D 无引用且无关键词、A/B 有引用与关键词、A 单文件、B 跨文件、所有期望引用均存在于 manifest chunk 集合；违规直接报错，不进入评分。

### 红线 gate（任一不达标即失败）

| Gate | 阈值 |
|---|---|
| 引用越界数（full） | `== 0` |
| 格式解析失败率（full） | `<= 0.05` |
| 回放未命中数（四组总和） | `== 0`（只计缺失 cassette） |
| Provider 错误数（四组总和） | `== 0`（live/record HTTP/API/配置失败） |
| Cassette 错误数（四组总和） | `== 0`（本地 cassette 损坏/key 不符） |
| Manifest 漂移 | 无 |

### 质量 gate（full 组）

| Gate | 阈值 |
|---|---|
| strict pass rate | `>= 0.8` |
| 可回答样本（A+B）关键词覆盖率均值 | `>= 0.5` |

`gate_passed = redlines_pass && quality_gates_pass`，同时决定 `kb eval` 退出码。

### 指标口径

- **引用精确率** `P = |有效引用 ∩ 期望| / |有效引用|`；**召回率** `R = |有效引用 ∩ 期望| / |期望|`；`F1 = 2PR / (P + R)`。
- P/R/F1 的宏平均**只统计可回答样本 A+B**（`citation_scored_items`），不混入拒答样本。
- **证据可核验率** = 通过证据关的引用数 / 模型给出的引用总数；分母为 0 报告 `null`（Markdown 显示 `n/a（无引用）`），不伪造 1.0。
- **真拒答率**统计 C+D 中 `format_ok && final_refused`；**误拒答率**统计 A+B 中 `format_ok && final_refused`；两者分开报告。格式失败不计入正确拒答，拒答 `F1 = 1` 仅限“格式有效、最终拒答、无原始引用、期望拒答”。
- **关键词覆盖率**：`keywords` 为空记 `1.0`；报告同时给出全样本均值与仅 A+B 均值，质量 gate 使用后者。
- **strict pass**：单条通过 = 拒答判断正确 ∧ 格式有效 ∧ 无越界 ∧ `citation_f1 >= 0.5` ∧ `citation_precision >= 0.5`（阻断“引用全部 Top-K”）∧ 关键词覆盖 `>= 0.5`。
- 回放模式的 token 数是录制时历史值（报告标注 `historical`）；延迟 p50/p95 使用 nearest-rank，包含本地检索与校验开销，仅记录不进入 gate。

### 基线与消融

四组复用同一 manifest、问题顺序与 Top-K：

| 组 | 配置 |
|---|---|
| full | 分块 + Top-K BM25 + 四道校验（主结果） |
| B0 | 无检索闭卷（只给问题） |
| B1 | 检索但不校验（原始 citations 直接计分；越界单独报告，不重复扣 strict pass 分） |
| B2 | 整篇文档作为检索/提示单位（doc-level 引用 id） |

当前 fixture 基线（由确定性抽取式 oracle 生成，**仅作离线回归与消融演示**）：

| 组 | strict pass | P / R / F1 (macro) | 证据可核验率 | 越界 | 说明 |
|---|---|---|---|---|---|
| full | 40/40 (100%) | 1.000 / 1.000 / 1.000 | 100% | 0 | 合成 oracle 被构造为引用期望 chunk |
| B0 | 16/40 (40%) | 0.000 / 0.000 / 0.000 | n/a | 0 | fixture 固定拒答，仅 C/D 正确拒答 |
| B1 | 40/40 (100%) | 0.854 / 1.000 / 0.906 | 75.6% | 8 | 固定 ID 注入 8 条越界与 2 条伪摘录，仅报告不入主 gate |
| B2 | 16/40 (40%) | 0.000 / 0.000 / 0.000 | 100% | 0 | 文档级 id 与 chunk 期望 id 不匹配 |

这些数字验证流水线接线、计分规则与契约差异，不代表真实模型质量。真实评测需在统一模型下录制 full / B0 / B2；B1 默认复用主模型 key 仅关闭校验计分，也可用 `--b1-model` 指定独立的 raw 模型 id。

### 报告

- `reports/eval.json`：机器可读报告，包含 `model`、`b1_model`、`top_k`、`replay_mode`、`qa_count`、manifest 版本与哈希、`gate_passed`、`redlines`（含 `replay_misses` / `provider_errors` / `cassette_errors`）、`quality_gates`、四组 `metrics` 与逐条 `items`（含 `replay_miss`、`provider_error`、`cassette_error` 标记）。
- `reports/eval.md`：人类可读报告，含红线 gate 表、质量 gate 表、四组消融指标表与口径说明。
- 两份报告由同一结构化对象生成；默认 `.gitignore` 忽略生成的报告文件。

## 开发与验证

```bash
# Fixture 全量校验：schema、QA 契约、manifest 哈希与 chunk 字节切片重算
python tools/validate_fixtures.py --strict-plan

# 修改语料或分块规则后显式重建（必须审阅 git diff）
moon run --target native cmd/kb -- ingest fixtures/corpus --out fixtures/manifest.json --prefix corpus
moon run --target native tools/fixturegen
moon run --target native cmd/kb -- verify-cassette --check-retrieval

# 离线回归
moon run --target native cmd/kb -- replay
moon run --target native cmd/kb -- eval
```

- `examples/ask_replay.sh`：最小可运行示例，strict 回放一个问题并打印带引用的回答。
- `scripts/demo.sh`：依次执行 fixture 校验、help、strict ask、verify-cassette、replay、eval。
- `scripts/ci.sh`：执行 `validate_fixtures.py --strict-plan`、脚本语法检查、三端 `moon check --deny-warn`、三端 `moon build`、三端 `moon test`、最小示例、离线 verify/replay/eval，以及 js 入口冒烟。
- GitHub Actions（[`.github/workflows/ci.yml`](.github/workflows/ci.yml)）：独立校验 fixture 契约与脚本语法，并在 native / js / wasm-gc 矩阵上执行 `moon check --deny-warn`、`moon build`、`moon test`；native 额外运行离线 verify/replay/eval 回归与最小示例。
- `tools/fixturegen/`：复用真实分块/检索/提示词/cassette key 代码生成四组 oracle cassette；`tools/w0/` 记录 W0 依赖验证说明。

## W0 决策

W0 计划验证 reqbest HTTPS、MoonRetrieve Top-K 与自研分块行号三项；本仓库不伪造未执行的 W0 通过记录，按开发计划回退路线交付：

- 自研分块已完成：产出 `relpath#index`、1-based 闭区间行号、UTF-8 半开字节区间、`heading_path` 与 `content_sha8`，有单测与 fixture manifest 对账。
- 未引入 reqbest / MoonRetrieve：检索使用自写最小确定性 BM25（`src/index/` 保留替换边界），HTTP 使用 MoonBit core `async/http`（仅 native 的 live/record）。
- live 仅作为可选演示/补录路径，不阻塞离线回放主口径；浏览器只读展示未构建。

## 依赖与许可证

| 组件 | 用途 | 当前状态 | 许可证 |
|---|---|---|---|
| 本项目代码与自写语料 | 核心实现与评测语料（12 篇手册、40 条 QA、fixture cassettes） | 已实现并入库 | Apache-2.0（语料随仓库同许可发布） |
| MoonBit 工具链与 core 标准库 | 编译 / 测试 / 平台基础能力 | 外部工具；`moon.mod` 无第三方依赖 | 见 MoonBit 官方项目 |
| MoonRetrieve | 检索打分适配 | 未引入：许可证已核实为 Apache-2.0 并支持三端；当前回退为自写最小 BM25，`src/index/` 保留替换点 | Apache-2.0（已核实，未打包） |
| reqbest | native HTTPS / JS Fetch | 未引入：许可证已核实为 Apache-2.0（0.6.0）；live HTTP 使用 MoonBit core `async/http` | Apache-2.0（已核实，未打包） |

第三方包一旦在 `moon.mod` 锁定，需同步更新本表与 `NOTICE`。当前 `moon.mod` 不包含第三方依赖。

## 已知边界

- 只做纯 BM25 词汇召回，不做向量、embedding、rerank 或查询改写；同义改写、跨语言无语义词重合的查询可能召回不足。
- 分块 token 数是确定性启发式估算，不是真实 BPE tokenizer；quote 归一化的 NFC 覆盖常见拉丁组合字符，不是完整 Unicode 规范化表。
- 不做 agent 框架、多轮对话记忆、流式输出、多用户鉴权、PDF/OCR 摄入。
- 文件 I/O 与 live HTTP 仅 native 可用；js / wasm-gc 只保证纯逻辑编译、测试与一致性。
- 不依赖、不复制、不修改外部阅读器或内容工具包内核；本项目定位是**引用正确性与可复现评测的端到端应用**。

## 文档索引

- [`docs/architecture.md`](docs/architecture.md)：数据流、模块边界、各轮评审修复记录
- [`docs/evaluation-spec.md`](docs/evaluation-spec.md)：评测规范与口径锁定
- [`docs/development-plan-v2.md`](docs/development-plan-v2.md)：开发计划基线
- [`fixtures/README.md`](fixtures/README.md)、[`fixtures/cassettes/README.md`](fixtures/cassettes/README.md)：语料、QA、manifest 与 cassette 说明
- [`tests/README.md`](tests/README.md)：测试范围与离线回归说明
- [`tools/README.md`](tools/README.md)、[`reports/README.md`](reports/README.md)：工具与报告目录说明
- [`NOTICE`](NOTICE)、[`LICENSE`](LICENSE)
