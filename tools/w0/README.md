# W0 依赖验证（操作记录与回退结论）

> 骨架初始化不代表 W0 已完成；当前实现按开发计划 §0 的回退路线交付，未伪造外部依赖 W0 通过证据。

## 当前结论

- **reqbest 探针：未执行（未引入依赖）**。live / record 的 HTTP 由 `src/platform` 在 native 目标调用 MoonBit core `async/http` 实现（OpenAI 兼容 `/chat/completions`）；js / wasm-gc 保持显式失败桩。
- **MoonRetrieve Top-K 探针：未引入依赖**。检索层采用 W0 回退方案：`src/index` 自写最小确定性 BM25（k1=1.5, b=0.75；ASCII 小写词 + 非 ASCII 单字/二元组；自写确定性 `ln`；排序键 `(score desc, chunk_id asc)`）。`src/index` 保留薄适配层，未来可整体替换。
- **自研分块行号探针：已通过**。`src/chunk` 产出 `relpath#index`（index 从 0 开始）、1-based 闭区间行号、归一化 UTF-8 半开字节 offset、标题面包屑与 `content_sha8`；单测与 `fixtures/manifest.json` 对账，`chunking_version = v3`。

## 后续如需接入外部依赖

1. 先锁定依赖版本并核实许可证，更新 `moon.mod`、`README.md` 许可证表与 `NOTICE`；
2. reqbest / MoonRetrieve 的探针脚本放在本目录，运行输出记录到 issue；
3. 接入后必须重跑三端 `moon check --target native|js|wasm-gc --deny-warn`、`moon test` 与 `kb eval`，确认 chunk 清单、Top-K 顺序与校验结论一致。
