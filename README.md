# kb-qa

> 一个能对本地文档提问、每条回答都带**可逐字核验引用**、并且能在 CI 里**离线回放回归**的 MoonBit 问答应用。

[![CI](https://github.com/UNKN0WNi/kb-qa/actions/workflows/ci.yml/badge.svg)](https://github.com/UNKN0WNi/kb-qa/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)

## 当前状态：MVP 已完成（W0 回退路线，离线回放评测全绿）

> 测试通过率 / 质量 gate 全部通过；当前结果绑定评测 commit `f8ae6822416a` 与 `fixtures/manifest.json` 的 `chunking_version = v3`、`chunk_manifest_sha256 = f4741337281a4ead1389cf211195c00b3af9ab68cf47279e48e179293e192b1c`（代码或语料变化后必须重跑 `kb eval` 并更新此处）。

本仓库已实现完整的离线问答与可回放评测闭环：

- 已落地：`ingest / chunk / index / prompt / llm / verify / eval / cli` 八个模块，以及跨端辅助包 `src/platform`、`src/sha256`、`src/textcmp` 和 `cmd/kb` 可执行入口；`moon check --target native|js|wasm-gc --deny-warn` 全部通过，三端 `moon test`（native / js / wasm-gc）全部通过（89 个测试）。
- 已实现：目录扫描与 UTF-8/BOM/CRLF 归一、HTML 转纯文本、markdown 标题感知分块与 txt/html 滑窗分块、manifest 漂移检查、确定性最小 BM25、严格 JSON 解析与四道引用校验、cassette record / strict replay、40 条 QA 评测集、B0/B1/B2 消融与 `reports/eval.json` + `reports/eval.md` 报告。
- 已补齐：12 篇自写虚构运维手册（约 3 万字）、`fixtures/qa.jsonl` 40 条（A/B/C/D = 16/8/8/8）、`fixtures/manifest.json`、160 个离线 cassette。cassette 由 `tools/fixturegen` 使用确定性抽取式 oracle 生成，**不是真实 LLM 录制**，仅用于零网络 CI 回归；真实 live / record 走环境变量配置的 OpenAI 兼容端点。
- W0 结论：未引入 MoonRetrieve / reqbest（不以骨架或伪造证据宣称 W0 通过），按开发计划 §0 回退为自写最小 BM25，HTTP 使用 MoonBit core `async/http`。文件与实时 HTTP I/O 仅在 native 目标提供；js / wasm-gc 保留纯逻辑、编译与测试，I/O 调用会显式报错。
- 所有代码与 README 指标仍以 [`docs/development-plan-v2.md`](docs/development-plan-v2.md) 为计划基线；浏览器 wasm-gc 只读展示为可选 W4 项，本版本未构建。

**回放优先，不依赖 key**：MVP 与 CI 的正式评测口径永远是本地回放，不需要网络、不需要 API key。`live` 只用于演示和抽样对比。即使 `temperature = 0`，线上模型也不保证逐字可复现。

## 核心差异化

1. **引用可验证**：每条引用带原文逐字摘录 `quote`，程序判定它属于本次 Top-K 检索片段且为 chunk 原文子串；越界是评测红线。
2. **可回放评测**：cassette key 绑定模型参数、提示词版本、规范化问题以及检索到的 chunk id 与 `content_sha8`。检索变了，回放明确报未命中，而不是悄悄返回过期答案。
3. **应用而非又一个库**：以 `kb` CLI 为主；W4 浏览器展示仅为可选项（wasm-gc、只读、只跑回放），评测不全绿就砍掉。

## 快速开始

前置：MoonBit 工具链（`moon`，版本由仓库根 `.moonbit-version` 锁定为 `moonc 1.0.0-rc1+3c0520448`）与 Python 3.10+。native 目标另需 C 编译器（Linux 推荐 clang/lld）。

```bash
# 查看命令帮助
moon run --target native cmd/kb -- --help

# 重建 manifest（仅在语料或分块规则变化后显式执行，并审阅 git diff）
moon run --target native cmd/kb -- ingest fixtures/corpus --out fixtures/manifest.json --prefix corpus

# 离线回放提问（strict 不需要网络与 key）
moon run --target native cmd/kb -- ask "常规版本的发布窗口是什么时间？"

# 校验 cassette key 与当前检索指纹
moon run --target native cmd/kb -- verify-cassette --check-retrieval

# 严格回放 / 完整离线评测（生成 reports/eval.json 与 reports/eval.md）
moon run --target native cmd/kb -- replay
moon run --target native cmd/kb -- eval

# 单元测试与跨端静态检查
moon test --target native
moon test --target js
moon test --target wasm-gc
moon check --target native --deny-warn
moon check --target js --deny-warn
moon check --target wasm-gc --deny-warn

# 一键脚本
bash scripts/demo.sh
bash scripts/ci.sh
```

完整 CLI（已实现）：

| 命令 | 已实现职责 |
|---|---|
| `kb ingest <dir>` | 扫描 `md/html/txt`、UTF-8/BOM/CRLF 归一、HTML 转纯文本、分块、写 `manifest.json`（含 chunk 清单哈希）；因非法 UTF-8/读失败被跳过的文件会列出并非零退出、不写不完整 manifest；`--strict` 对任何 skipped 文件失败 |
| `kb ask "<question>"` | Top-K 检索、构建编号提示词、strict 回放（或显式 record / live）、四道校验、运行时越界降级拒答 |
| `kb eval` | 先做 manifest 漂移检查（有漂移立即报错并列出清单）、再跑回放评测与 B0/B1/B2 消融、红线 gate、输出 JSON + Markdown 报告 |
| `kb replay` | 严格回放并列出缺失 key、provider 错误与损坏 cassette；任一 non-zero 即退出码 1（不把未命中/损坏项算作 hit）；`--replay=record` 只对缺失项显式联网补录；绝不静默回落 live |
| `kb verify-cassette` | 重算 `sha256(canonical_json(key_input))` 与文件名对账；严格校验顶层/key_input/response 精确字段集、`recorded_at`/`provider` 非空、`response.model == key_input.model`，以及 `response.text` 是严格模型 JSON（录制预期格式失败时可用 `--allow-malformed-output` 跳过）；`--check-retrieval` 按 `(model, question)` 角色校验检索指纹与当前 Top-K 一致；默认目录扫描校验完整期望 key 集合（位置参数模式无法区分主模型 full/B0/B2 组别，因 `key_input` 无 group 字段） |

live / record 需要设置 `LLM_BASE_URL`（远程必须 `https://`，例如 `https://api.example.com/v1`；仅 loopback `http://127.0.0.1` / `http://localhost` / `http://[::1]` 放行 http 以便本机 Ollama/vLLM/LM Studio 联调）、`LLM_API_KEY`、`LLM_MODEL`（OpenAI 兼容 `/chat/completions`，参考 `.env.example`）。`--replay=record` 还必须显式传 `--cassettes <dir>`，不会隐式向默认 `fixtures/cassettes` 写入。`--replay=strict` 与 `kb eval` 默认不读取任何 key、不联网。

## 架构与模块

```text
src/
  ingest/   目录扫描、文件读取、UTF-8 / BOM / CRLF 归一、HTML 转纯文本
  chunk/    自研分块：逻辑 id、1-based 行号、字节 offset、标题面包屑、content_sha8
  index/    确定性最小 BM25 打分器（可替换适配层）
  prompt/   提示词版本、引用编号注入、严格 JSON 输出契约
  llm/      provider 抽象、cassette key / 文件、live / record / strict replay
  verify/   四道引用校验、严格解析、quote 归一化、运行时拒答降级决策
  eval/     语料加载、manifest 漂移检查、指标、红线 gate、B0/B1/B2 消融、报告
  cli/      kb ingest / ask / eval / replay / verify-cassette 分发与参数解析
  platform/ native 文件/HTTP 适配；js / wasm-gc 保持同签名异步桩并显式报错
  sha256/   纯 MoonBit SHA-256（无平台 crypto 依赖，三端一致）
  textcmp/  显式 Unicode 码点比较，统一确定性排序与 BM25 tie-break
cmd/kb/     可执行入口（native / js / wasm-gc 可检查，native 执行完整 I/O）
tools/      validate_fixtures.py、fixturegen（离线 oracle cassette 生成）、w0 记录
fixtures/   12 篇自写语料、40 条 qa.jsonl、manifest.json、160 个 cassette、schema
scripts/    demo.sh、ci.sh（跨平台 bash）
tests/      端到端语料回归说明；模块单元测试与源码同目录
reports/    eval 输出目录（JSON + Markdown 表格）
docs/       开发计划 v2 与详细设计契约
```

详见 [`docs/architecture.md`](docs/architecture.md) 与 [`docs/evaluation-spec.md`](docs/evaluation-spec.md)。

## 关键契约（定稿口径）

### 1. 分块与身份

- Markdown：按标题层级切分，段落聚合到约 400 token（硬上限 600），保留标题面包屑（如 `部署 > 回滚 > 数据库迁移`）作为上下文前缀。
- txt / html：HTML 先转纯文本（保留块级换行），再固定窗口切分，约 50 token 重叠。
- 每个 chunk 及其 manifest 条目记录：`id`、`relpath`、`index`（0 起始）、`content_sha8`、`start_line` / `end_line`（归一化文本 1-based 闭区间）、`start_byte` / `end_byte`（归一化 UTF-8 文本半开区间 `[start_byte, end_byte)`）、`heading_path`。`fixtures/schema/manifest.schema.json` 与实现同步要求上述 9 个字段且 `additionalProperties: false`，不再与 README/architecture 冲突。
- 引用 id = `relpath#index`（人可读逻辑 id）；`relpath` 前缀规则锁定为 `kb ingest <dir>` 默认取目录 basename（可用 `--prefix` 覆盖），fixtures 使用 `corpus/...` 前缀。
- **稳定性由 manifest 保证，而非只靠 id**：`manifest.json` 记录 `chunking_version`、每文件 SHA-256、chunk 清单哈希及来源。`kb eval` 启动先做漂移检查；不一致立即报错并列出差异清单，绝不带病跑分。清单哈希为规范文本 `kb-qa-chunk-manifest-v2` 的 SHA-256（详见 §5）。

### 2. 模型输出契约

模型只能输出一个 JSON 对象，禁止 Markdown 代码围栏或额外解释：

```json
{
  "refuse": false,
  "answer": "……",
  "citations": [
    { "id": "docs/deploy.md#3", "quote": "从 chunk 原文中逐字摘录的一句证据" }
  ]
}
```

规则：只能使用给定编号片段；每条引用必须附逐字摘录；证据不足时必须 `refuse: true` 且 `citations` 为空。严格解析器 fail-closed：JSON 不可解析、字段缺失、类型错误或 `refuse: true` 却带引用，一律判为拒答，**不猜、不修复**。

### 3. 引用四道校验

| 关 | 判定 | 不通过时 |
|---|---|---|
| 1 格式关 | JSON 可解析、字段齐全、类型正确；拒答时引用为空 | 视为拒答；评测计入格式解析失败，**不算正确拒答、不获得拒答 F1=1** |
| 2 存在关 | 每个 `citation.id` 属于本次检索 Top-K 集合 | **越界**：评测计红线失败；`kb ask` 运行时降级拒答并提示 |
| 3 证据关 | `citation.quote` 归一化后长度 ≥ 8 个码点且是该 chunk 原文的子串 | 该引用作废，不计入有效引用 |
| 4 支撑关 | 作废后有效引用数为 0（策略 `minimum_valid_citations`，默认 1） | 降级拒答 |

**口径区分**：评测中越界一律计红线失败，不做降级；降级拒答只是 `kb ask` 面向用户的运行时体验策略。

**quote 归一化规则**（实现不得依赖平台 locale）：

1. Unicode NFC；
2. 换行统一为 `\n`；
3. 连续空白折叠为单个空格；
4. 去除首尾空白；
5. 中英文弯引号 / 直引号等引号类字符统一（具体映射表在 W2 固定并做单测）。

### 4. 录制 / 回放

cassette key = `sha256(canonical_json)`，规范化字段与固定顺序为：

- `model`
- `temperature`（固定 `0`）
- `system_prompt_version`（当前 `cite-json-v2`，含提示词注入防护）
- `template_version`（当前 `user-cite-template-v3`）
- `top_k`
- `question_normalized`
- `retrieval_fingerprint`：按检索顺序的 `<chunk_id>:<content_sha8>` 以换行 `\n` 连接；B0 为空串，B2 为 `<doc_relpath>:<doc_sha8>`

字段顺序固定在 `canonical_key_json` 中（无空白、`temperature` 为 `0`）。未命中策略：`--replay=strict`（CI 默认）未命中即失败并列出缺失 key；`--replay=record` 用于补录且必须显式指定 `--cassettes <dir>`（已有 cassette 复用、仅缺失项联网；默认目录受 git 管理，禁止隐式污染）；**任何情况下都不静默回落到 live**。

### 5. 已实现细节（W0 回退路线）

- 分块：`CHUNKING_VERSION = "v3"`（第三轮修复：围栏需同字符且闭合长度 ≥ 开启长度、文档首个 H1 才拥有 preamble blockquote 跳过、首个标题前的正文保留为空 heading_path 块、超长行/段落重叠按 token 估算而非字符数；manifest 已同步重建）；markdown 按标题层级切分，level-1 标题正下方、首个正文行之前的文档级导语/引用块不作为 chunk（与 smoke fixtures 的 `#0` 起始编号一致），正文中的 blockquote 保留入块；标题面包屑作为 `heading_path` 元数据并参与索引与提示词前缀；段落聚合目标约 400 token、硬上限 600 token；单个长段落/超长行按 token 窗口切分。txt / html（HTML 先转纯文本）按行滑窗，目标约 400 token、重叠约 50 token。token 估算为确定性近似：非 ASCII 字符 1 token，ASCII 字母数字串每 4 字符 1 token。
- chunk 身份：`relpath#index`（index 从 0 开始）；`start_line`/`end_line` 为归一化文本上的 1-based 闭区间；`start_byte`/`end_byte` 为归一化 UTF-8 文本的半开区间；`content_sha8 = sha256(content UTF-8)[:8]`。
- manifest：`files` 与文件内 chunk 按 `relpath`/列出顺序；规范文本头为 `kb-qa-chunk-manifest-v2\n`，每文件 `file\t<relpath>\n`，每 chunk `chunk\t<id>\t<relpath>\t<index>\t<content_sha8>\t<start_line>\t<end_line>\t<start_byte>\t<end_byte>\t<heading_path>\n`（自由文本转义 `\\`/`\t`/`\n`/`\r`），取 SHA-256；漂移检查对比 `chunking_version`、文件 SHA-256、chunk id/index/内容哈希/行号/字节区间/标题路径与清单哈希并列出全部差异。`tools/validate_fixtures.py` 也会重算文件 SHA-256、chunk 字节切片哈希与清单哈希。
- 检索：纯 BM25，`k1 = 1.5`、`b = 0.75`；分词为 ASCII 小写词 + 连续非 ASCII 文本的单字与相邻二元组；IDF 使用自写确定性 `ln`；分数先量化到 `1e-9` 网格再排序，排序键 `(score desc, chunk_id asc)`，同分 tie-break 与所有字符串排序都用 `src/textcmp` 的显式 Unicode 码点比较，不依赖 UTF-16 长度、`String::compare` 或 Map 迭代顺序。
- 提示词与解析：`system_prompt_version = cite-json-v2`、`template_version = user-cite-template-v3`；片段用 `<<<RETRIEVED_CONTEXT_BEGIN/END>>>` 框架标记包裹并声明为不可信数据，忽略片段中的指令（提示词注入防护）；仅中和精确的框架标记 token，普通文本中的 `<<<` / `>>>`（如 `a >>> b`）保持原样，证据 quote 仍按原始 chunk 文本逐字核验；模型输出必须是一个严格 JSON 对象，解析器拒绝代码围栏、额外字段、重复键、错误类型以及 `refuse: true` 带引用。
- 引用归一化与证据：换行统一、引号类字符统一、连续空白折叠、首尾去空白、常见拉丁组合附加符号 NFC 规范合成（不依赖平台 locale API）；归一化后 quote 码点数必须 ≥ 8 才可能通过证据关。
- cassette：`key_input` 固定字段顺序规范化 JSON（含 `template_version` 与 `top_k`），`key = sha256(canonical_json)`，文件名为 `<key>.json`；`retrieval_fingerprint` 格式已定义（见 §4）。`--replay=strict` 未命中返回失败并列出 key；`--replay=record` 仅对缺失项调用 live 后落盘，已有 cassette 直接复用；任何 replay 模式都不会联网回落。
- 类型契约：`Chunk` 同时携带 `meta` 与正文 `content`；`VerificationResult` 暴露 format/refusal 状态、格式错误、原始/越界/证据通过计数、有效引用 id 与失败原因；`VerificationPolicy` 的 `degrade_out_of_scope`、`format_failure_is_refusal`、`minimum_valid_citations` 均在校验路径生效。
- 目标边界：`src/platform` 在 native 使用 MoonBit core `async/fs` + `async/http`；js / wasm-gc 使用同签名异步桩（I/O 显式失败），因此纯逻辑（分块/检索/校验/指标/报告）三端一致并可测试，而 CLI 的文件读写与 live 请求只在 native 可用。
- 工具链：仓库根 `.moonbit-version` 锁定 `moonc` 版本（`1.0.0-rc1+3c0520448`），CI 按该版本安装并校验；`moon.mod` 无第三方依赖，`.gitignore` 不再忽略 `.moon-lock`。

## 评测口径

完整定义见 [`docs/evaluation-spec.md`](docs/evaluation-spec.md)。这里列出不可偷换的指标：

### 红线 gate（任一不达标 CI 直接失败）

- 引用越界数 = 0
- 格式解析失败率 ≤ 5%
- 回放未命中数 = 0（只统计缺失 cassette；live/record 的 provider/HTTP 失败单列在 `provider_errors`；本地 cassette 损坏/key 不符单列在 `cassette_errors`；三者都必须为 0）
- 语料 manifest 漂移 = 无

### 质量 gate（full 组，与红线共同决定 `gate_passed` / 退出码）

- full strict pass rate ≥ 80%
- full 可回答样本（A+B）关键词覆盖率 ≥ 50%（拒答类空关键词不计入该分母）
- 回放未命中处理：未命中是独立状态，不计为正确拒答、strict pass、误拒答或格式失败，只计入 `replay_misses` 红线；live/record 的 provider 失败计入独立的 `provider_errors` 红线；本地 cassette 损坏/文件名 key 不符计入独立的 `cassette_errors` 红线

### 质量指标

- **引用精确率** `P = |有效引用 ∩ 期望| / |有效引用|`（有效引用 = 通过存在关 + 证据关）
- **引用召回率** `R = |有效引用 ∩ 期望| / |期望|`
- **引用 F1** `F1 = 2PR / (P + R)`（`P + R = 0` 时记 0）
- **宏平均口径**：P/R/F1 的宏平均仅统计可回答样本 A+B（`citation_scored_items`），不把 16 条拒答样本的 F1=1.0 混入
- **证据可核验率** = 通过证据关的引用数 / 模型给出的引用总数（分母为 0 报 `null`）
- **真拒答率** = 应拒答集上正确拒答的比例（仅统计 `format_ok` 的最终拒答；格式失败不算正确拒答；拒答 F1=1 仅限 `format_ok` 且无引用）
- **误拒答率** = 可回答集上错误拒答的比例（同样只统计 `format_ok` 的最终拒答，格式失败不虚增；**与真拒答率分开报告**，绝不合并）
- **关键词覆盖率** = 答案包含期望关键词的比例（按条平均）；`keywords` 为空时记 1.0（空集真值），避免 0/0；报告同时给出全样本覆盖率与仅可回答 A+B 覆盖率，质量 gate 使用后者
- **端到端通过率（strict pass，README 头条数字）**：一条通过 = 拒答判断正确 ∧ 格式有效 ∧ 无越界 ∧ 引用 F1 ≥ 0.5 ∧ **引用精确率 ≥ 0.5**（阻断 K=3 全引策略）∧ 关键词覆盖 ≥ 0.5
- **仅记录**：延迟 p50 / p95、token 用量（回放模式报告的是录制时历史值，必须明确标注）

### 基线与消融（B0 / B1 / B2 / 完整）

| 组 | 配置 | 要证明的事 |
|---|---|---|
| B0 | 无检索闭卷（只给问题） | 检索的必要性 |
| B1 | 检索但不校验（原始引用直接算） | 校验层的价值（预期出现越界引用） |
| B2 | 整篇文档塞入、不分块 | 分块 + 行号定位的必要性 |
| 完整 | 分块 + 检索 + 四道校验 | 主结果 |

### 语料与离线评测集（已补齐）

`fixtures/corpus/ops-handbook/` 含 12 篇自写 Markdown（约 3 万字，封闭虚构领域：星舟内部系统运维手册，Apache-2.0）；`fixtures/qa.jsonl` 共 40 条：

- A 可回答·单文件：16 条
- B 可回答·跨文件综合：8 条（每条需 2–3 个 chunk）
- C 应拒答·主题缺失：8 条
- D 应拒答·近邻干扰：8 条（词在语料中出现、答案不在，防止拒答变送分题）

`fixtures/manifest.json` 记录分块版本（`v3`）、每文件 SHA-256、132 个 chunk 元数据与清单哈希（`f4741337281a4ead1389cf211195c00b3af9ab68cf47279e48e179293e192b1c`）；`fixtures/cassettes/` 保存 160 个离线 cassette（full 40 + B0 40 + B2 40 + B1 raw 40）。

**重要口径声明**：以下 fixture 基线由 `tools/fixturegen` 的确定性抽取式 oracle 生成，是**合成回归 fixture，不是真实 LLM 录制，也不能作为真实模型质量或检索/校验真实收益的实证**。full 组 oracle 被构造为引用期望 chunk 与关键词，因此 40/40 只证明流水线（分块/检索/提示词/校验/评分）接线正确；B0 在 fixture 中固定拒答（16/40 只验证拒答类得分与误拒答统计）；B1 用固定 ID 注入 8 条越界引用和 2 条伪摘录以覆盖原始基线计分；B2 引用整篇文档 relpath 与 chunk 期望 id 天然不匹配（P/R/F1=0 只验证文档级粒度的契约差异）。真实对比必须在同一真实模型上用 `--replay=record --cassettes <dir>` 录制 full/B0/B2，并让 B1 用同一模型原始输出（未显式指定 `--b1-model` 时默认与主模型相同 key，仅关闭校验计分）或显式指定独立的 raw 模型 id。

| 组 | strict pass | P / R / F1 (macro) | 证据可核验率 | 越界 | 说明 |
|---|---|---|---|---|---|
| 完整 | 40/40 (100%) | 1.000 / 1.000 / 1.000 | 100% | 0 | 分块 + Top-4 BM25 + 四道校验（合成 oracle） |
| B0 | 16/40 (40%) | 0.000 / 0.000 / 0.000 | n/a | 0 | fixture 固定拒答：仅 C/D 正确拒答；A+B 全部误拒答 |
| B1 | 40/40 (100%) | 0.854 / 1.000 / 0.906 | 75.6% | 8 | 原始输出不计越界扣分（越界单独报告 8 条）；仅报告，不入主 gate |
| B2 | 16/40 (40%) | 0.000 / 0.000 / 0.000 | 100% | 0 | 整篇文档粒度 id 无法匹配 chunk 期望 |

回放模式报告中的 token 为 cassette 中的历史值，延迟包含本地检索与校验开销。`--replay=record` 必须显式传 `--cassettes <dir>`（默认 `fixtures/cassettes` 为受版本管理目录，禁止隐式写入）；已存在的 cassette 复用而不重录，仅缺失 key 调用 live；live 请求要求 `https://`（仅 loopback 可 http）基础地址，60s 单次超时覆盖响应头与完整响应体，最多 3 次瞬时失败/429/5xx 重试并带递增等待；单条 provider 失败会记为 `provider_error`（与 `replay_miss` 分列并继续产出报告，不中止整轮）。

## 跨端一致性（native / js / wasm-gc）

同一语料在三端（native / js / wasm-gc）必须产出相同 chunk 清单、相同 Top-K 顺序、相同校验结论：

- BM25 同分排序键：`(score, chunk_id)`，分数先量化到 `1e-9` 网格，降序；`chunk_id` 使用显式 Unicode 码点比较升序（`src/textcmp`），不依赖 `String::compare` 的长度优先行为；IDF 使用自写确定性对数；
- 不依赖 `Map` / `Set` 迭代顺序，所有输出先显式排序（文件/manifest/CLI 排序同样统一用 `src/textcmp.compare_codepoints`）；
- 打分统一 `Double`（f64）；跨端分数容差比较 `1e-9`，**排序结果与校验结论严格比较**；
- 文本归一化不依赖平台 locale API；SHA-256 为纯 MoonBit 实现；
- `moon test --target native|js|wasm-gc` 均通过全部单元测试（最终数量见状态段），其中 `src/eval/cross_target_test.mbt` 在三端断言相同的 chunk id、Top-K 顺序、内容哈希与四道校验结论。
- CLI 的文件 I/O 与 live HTTP 仅 native 可用（`src/platform` 桩在 js / wasm-gc 显式报错）；浏览器只读展示未在本版本构建。

## W0 go / no-go 闸门与回退

W0 三件事全通才正式铺开 W1（脚本位置预留于 `tools/w0/`，输出记录到 issue）：

1. reqbest 发一次真实 HTTPS 请求并返回 hello；
2. MoonRetrieve 建索引并完成一次 Top-K 检索；
3. 自写分块产出带正确行号的 chunk。

当前实现结论（采用回退路线，不伪造 W0 通过记录）：

- 第 3 项已实现：自研分块器产出带 1-based 行号、UTF-8 字节 offset、标题面包屑与 content_sha8 的 chunk，并有单元测试与真实 fixture 对账。
- 第 1、2 项未引入外部依赖：按下方回退条件改用自写最小确定性 BM25（`src/index/` 保留替换点）与 MoonBit core `async/http`（仅 native 的 live/record）。`tools/w0/` 保留操作说明供后续评估。
- live 为可选演示/补录路径，不阻塞离线回放主口径；浏览器只读展示未构建。

## 已知边界与明确不做

- 只做纯 BM25 词汇召回，**不做向量 / embedding / rerank / 查询改写**。词汇召回上限是已知局限：同义改写、跨语言语义相似而无共同词形的查询可能召回不足；`src/index/` 的薄适配层保留未来替换检索器的扩展点。
- 分块 token 数为确定性启发式估算（非真实 BPE tokenizer）；quote 归一化的 NFC 覆盖常见拉丁组合字符，不包含完整 Unicode 规范化表；Manifest 漂移会直接失败，不会自动重写。
- 不做 agent 框架、多轮对话记忆、流式输出、多用户 / 鉴权、PDF / OCR 摄入。
- 文件 I/O 与 live HTTP 仅在 native 目标提供；js / wasm-gc 仅保证纯逻辑、编译与测试一致，浏览器只读展示未构建。
- 不依赖、不复制、不修改 `moonread` / `content-kit` / `veil` 的内核代码。本项目核心是**引用正确性与可复现评测端到端应用**，与阅读器、内容工具包或上下文内核定位不同。

## 依赖与许可证

| 组件 | 用途 | 当前状态 | 许可证 |
|---|---|---|---|
| 本项目代码与自写语料 | 核心实现与评测语料（12 篇手册、40 条 QA、fixture cassettes） | 已实现并入库 | Apache-2.0（语料随仓库同许可发布） |
| MoonBit 工具链与 core 标准库 | 编译 / 测试 / 平台基础能力 | 外部工具，`moon.mod` 无第三方依赖 | 见 MoonBit 官方项目 |
| MoonRetrieve | 检索打分适配 | **未引入**：许可证已核实为 Apache-2.0 且支持三端；当前 W0 回退为自写最小 BM25，`src/index/` 保留替换点 | Apache-2.0（已核实，未打包） |
| reqbest | native HTTPS / JS Fetch | **未引入**：许可证已核实为 Apache-2.0（0.6.0）；live HTTP 当前使用 MoonBit core `async/http`（仅 native） | Apache-2.0（已核实，未打包） |

第三方包一旦在 `moon.mod` 锁定，需同步更新本表与 `NOTICE`。当前 `moon.mod` 不包含第三方依赖。
