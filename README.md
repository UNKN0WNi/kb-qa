# kb-qa

> 一个能对本地文档提问、每条回答都带**可逐字核验引用**、并且能在 CI 里**离线回放回归**的 MoonBit 问答应用。

[![CI](https://github.com/UNKN0WNi/kb-qa/actions/workflows/ci.yml/badge.svg)](https://github.com/UNKN0WNi/kb-qa/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)

## 当前状态：项目骨架（W0 之前）

本仓库当前交付的是**可检查、可编译验证的工程骨架与契约定义**，不是已完成的产品：

- 已建立：`ingest / chunk / index / prompt / llm / verify / eval / cli` 八个模块边界、`cmd/kb` 可执行入口、跨端确定性辅助函数、JSON 契约与 schema、冒烟语料样例、CI 与脚本入口。
- 尚未实现：MoonRetrieve / reqbest 真实依赖接入、完整分块器与摄入器、真实 record/replay 落盘、40 条完整评测集与正式基线跑分、浏览器 wasm-gc 展示。
- 所有代码与 README 指标均以 [`docs/development-plan-v2.md`](docs/development-plan-v2.md) 为唯一计划基线；骨架阶段的函数不会伪装成已完成实现。

**回放优先，不依赖 key**：MVP 与 CI 的正式评测口径永远是本地回放，不需要网络、不需要 API key。`live` 只用于演示和抽样对比。即使 `temperature = 0`，线上模型也不保证逐字可复现。

## 核心差异化

1. **引用可验证**：每条引用带原文逐字摘录 `quote`，程序判定它属于本次 Top-K 检索片段且为 chunk 原文子串；越界是评测红线。
2. **可回放评测**：cassette key 绑定模型参数、提示词版本、规范化问题以及检索到的 chunk id 与 `content_sha8`。检索变了，回放明确报未命中，而不是悄悄返回过期答案。
3. **应用而非又一个库**：以 `kb` CLI 为主；W4 浏览器展示仅为可选项（wasm-gc、只读、只跑回放），评测不全绿就砍掉。

## 快速开始（骨架阶段）

前置：MoonBit 工具链（`moon`）与 Python 3.10+。native 目标另需 C 编译器（Linux 推荐 clang/lld）。

```bash
# 查看 CLI 命令与模块清单
moon run --target native cmd/kb

# 单元测试与跨端静态检查
moon test --target native
moon test --target js
moon check --target native
moon check --target js
moon check --target wasm-gc

# 一键脚本
bash scripts/demo.sh
bash scripts/ci.sh
```

计划中的完整 CLI（W1–W3 逐步实现）：

| 命令 | 计划职责 | 骨架阶段行为 |
|---|---|---|
| `kb ingest <dir>` | 扫描 `md/html/txt`、编码归一、分块、写 `manifest.json` | 输出明确未实现状态与契约说明 |
| `kb ask "<question>"` | 检索 Top-K、生成结构化答案、四道校验、必要时拒答 | 输出明确未实现状态与契约说明 |
| `kb eval` | manifest 漂移检查、回放评测、红线 gate、指标与基线报告 | 输出明确未实现状态与契约说明 |
| `kb replay` | 严格回放 / 补录模式运行 | 输出明确未实现状态；绝不静默回落 live |
| `kb verify-cassette` | 校验 cassette key 与当前检索结果是否一致 | 输出明确未实现状态与 key 契约说明 |

## 架构与模块

```text
src/
  ingest/   目录扫描、文件读取、UTF-8 / BOM / CRLF 归一
  chunk/    自研分块：逻辑 id、1-based 行号、字节 offset、标题面包屑、content_sha8
  index/    检索薄适配层（计划对接 MoonRetrieve，只当 BM25 打分器，可替换）
  prompt/   提示词版本、引用编号注入、严格 JSON 输出契约
  llm/      provider 抽象与 live / record / replay 三态策略
  verify/   四道引用校验、严格解析、运行时拒答降级决策
  eval/     语料加载、manifest 漂移检查、指标、红线 gate、B0/B1/B2 消融
  cli/      kb ingest / ask / eval / replay / verify-cassette 分发
cmd/kb/     可执行入口（跨 native / js 解析命令参数）
tools/      W0 验证脚本、fixture 校验与后续语料 / 录制工具
fixtures/   冒烟语料样例、JSON schema、后续 40 条 qa.jsonl / manifest / cassettes
scripts/    demo.sh、ci.sh（跨平台 bash）
tests/      后续端到端语料回归测试（单元测试与模块同目录 *_test.mbt）
reports/    eval 输出目录（JSON + Markdown 表格）
docs/       开发计划 v2 与详细设计契约
```

详见 [`docs/architecture.md`](docs/architecture.md) 与 [`docs/evaluation-spec.md`](docs/evaluation-spec.md)。

## 关键契约（定稿口径）

### 1. 分块与身份

- Markdown：按标题层级切分，段落聚合到约 400 token（硬上限 600），保留标题面包屑（如 `部署 > 回滚 > 数据库迁移`）作为上下文前缀。
- txt / html：HTML 先转纯文本（保留块级换行），再固定窗口切分，约 50 token 重叠。
- 每个 chunk 记录：`relpath`、`index`、`start_line` / `end_line`（1-based 闭区间）、`start_byte` / `end_byte`、`heading_path`、`content_sha8`。
- 引用 id = `relpath#index`（人可读逻辑 id）。
- **稳定性由 manifest 保证，而非只靠 id**：`manifest.json` 记录 `chunking_version`、每文件 SHA-256、chunk 清单哈希及来源。`kb eval` 启动先做漂移检查；不一致立即报错并列出差异清单，绝不带病跑分。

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
| 1 格式关 | JSON 可解析、字段齐全、类型正确；拒答时引用为空 | 视为拒答；评测计入格式解析失败 |
| 2 存在关 | 每个 `citation.id` 属于本次检索 Top-K 集合 | **越界**：评测计红线失败；`kb ask` 运行时降级拒答并提示 |
| 3 证据关 | `citation.quote` 归一化后是该 chunk 原文的子串 | 该引用作废，不计入有效引用 |
| 4 支撑关 | 作废后有效引用数为 0 | 降级拒答 |

**口径区分**：评测中越界一律计红线失败，不做降级；降级拒答只是 `kb ask` 面向用户的运行时体验策略。

**quote 归一化规则**（实现不得依赖平台 locale）：

1. Unicode NFC；
2. 换行统一为 `\n`；
3. 连续空白折叠为单个空格；
4. 去除首尾空白；
5. 中英文弯引号 / 直引号等引号类字符统一（具体映射表在 W2 固定并做单测）。

### 4. 录制 / 回放

cassette key = `sha256(canonical_json)`，规范化字段固定为：

- `model`
- `temperature`（固定 `0`）
- `system_prompt_version`
- `question_normalized`
- 检索到的 **chunk id 与 `content_sha8` 列表**（按检索顺序或显式规范顺序写入规则固定并写入文档）

未命中策略：`--replay=strict`（CI 默认）未命中即失败并列出缺失 key；`--replay=record` 用于补录；**任何情况下都不静默回落到 live**。

## 评测口径

完整定义见 [`docs/evaluation-spec.md`](docs/evaluation-spec.md)。这里列出不可偷换的指标：

### 红线 gate（任一不达标 CI 直接失败）

- 引用越界数 = 0
- 格式解析失败率 ≤ 5%
- 回放未命中数 = 0（strict 模式）
- 语料 manifest 漂移 = 无

### 质量指标

- **引用精确率** `P = |有效引用 ∩ 期望| / |有效引用|`（有效引用 = 通过存在关 + 证据关）
- **引用召回率** `R = |有效引用 ∩ 期望| / |期望|`
- **引用 F1** `F1 = 2PR / (P + R)`（`P + R = 0` 时记 0）
- **证据可核验率** = 通过证据关的引用数 / 模型给出的引用总数
- **真拒答率** = 应拒答集上正确拒答的比例
- **误拒答率** = 可回答集上错误拒答的比例（**与真拒答率分开报告**，绝不合并）
- **关键词覆盖率** = 答案包含期望关键词的比例（按条平均）
- **端到端通过率（strict pass，README 头条数字）**：一条通过 = 拒答判断正确 ∧ 无越界 ∧ 引用 F1 ≥ 0.5 ∧ 关键词覆盖 ≥ 0.5
- **仅记录**：延迟 p50 / p95、token 用量（回放模式报告的是录制时历史值，必须明确标注）

### 基线与消融（B0 / B1 / B2 / 完整）

| 组 | 配置 | 要证明的事 |
|---|---|---|
| B0 | 无检索闭卷（只给问题） | 检索的必要性 |
| B1 | 检索但不校验（原始引用直接算） | 校验层的价值（预期出现越界引用） |
| B2 | 整篇文档塞入、不分块 | 分块 + 行号定位的必要性 |
| 完整 | 分块 + 检索 + 四道校验 | 主结果 |

### 语料规划（W3 完成）

自写 8–12 篇 Markdown（约 3–5 万字），封闭虚构领域（内部系统运维手册），无版权问题；40 条问题：

- A 可回答·单文件：16 条
- B 可回答·跨文件综合：8 条（需 2–3 个 chunk）
- C 应拒答·主题缺失：8 条
- D 应拒答·近邻干扰：8 条（词在语料中出现、答案不在，防止拒答变送分题）

当前 `fixtures/` 只放少量冒烟样例与 schema，不冒充 40 条正式评测集。

## 跨端一致性（native / js / wasm-gc）

同一语料在四端（含后续 wasm 校验）必须产出相同 chunk 清单、相同 Top-K 顺序、相同校验结论：

- BM25 同分排序键：`(score, chunk_id)`，分数降序、`chunk_id` 字典序升序；
- 不依赖 `Map` / `Set` 迭代顺序，所有输出先显式排序；
- 打分统一 `Double`（f64），跨端分数容差比较 `1e-9`，**排序结果与校验结论严格比较**；
- 文本归一化不依赖平台 locale API。

## W0 go / no-go 闸门与回退

W0 三件事全通才正式铺开 W1（脚本位置预留于 `tools/w0/`，输出记录到 issue）：

1. reqbest 发一次真实 HTTPS 请求并返回 hello；
2. MoonRetrieve 建索引并完成一次 Top-K 检索；
3. 自写分块产出带正确行号的 chunk。

回退条件与动作：

- MoonRetrieve 编译失败 / 四端行为不一致 / 依赖拉取失败 → 自写最小 BM25，W1 压缩为“分块 + 检索”，引用校验前移到 W2 上半；
- 拿不到稳定 OpenAI 兼容 key → 不影响回放主口径；live 只做可选演示；
- W3 结束时评测未全绿 → 砍掉浏览器展示，改录屏 / 终端 GIF。

**砍线顺序（从低到高）**：浏览器展示 → B2 基线 → live 抽样对比。

## 已知边界与明确不做

- 只做纯 BM25 词汇召回，**不做向量 / embedding / rerank / 查询改写**。词汇召回上限是已知局限：同义改写、跨语言语义相似而无共同词形的查询可能召回不足；`src/index/` 的薄适配层保留未来替换检索器的扩展点。
- 不做 agent 框架、多轮对话记忆、流式输出、多用户 / 鉴权、PDF / OCR 摄入。
- 不依赖、不复制、不修改 `moonread` / `content-kit` / `veil` 的内核代码。本项目核心是**引用正确性与可复现评测端到端应用**，与阅读器、内容工具包或上下文内核定位不同。

## 依赖与许可证

| 组件 | 用途 | 当前状态 | 许可证 |
|---|---|---|---|
| 本项目代码与自写语料 | 核心实现与评测语料 | 骨架已入库 | Apache-2.0（语料随仓库同许可发布） |
| MoonBit 工具链 | 编译 / 测试 | 外部工具 | 见 MoonBit 官方项目 |
| MoonRetrieve | 计划 BM25 打分适配 | W0 验证后锁版本 | Apache-2.0（已核实） |
| reqbest | 计划 native HTTPS / JS Fetch | W0 验证 + 许可证核实后接入 | **W0 待核实，核实前不引入** |

第三方包一旦在 `moon.mod` 锁定，需同步更新本表与 `NOTICE`。
