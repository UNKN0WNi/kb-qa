# tests

- **单元测试**：与各 MoonBit 包同目录，随 `moon test --target native|js|wasm-gc` 运行（当前 65 个测试，三端全绿）。覆盖：
  1. `src/verify`：四道校验边界（越界 id、伪造 quote、空白/引号归一化、`refuse:true` 带引用、代码围栏、额外字段）、严格 JSON 解析与运行时降级；
  2. `src/llm`：cassette key 规范化与回放/录制/严格模式策略（replay 永不联网）、cassette 解析与文件名哈希对账；
  3. `src/chunk`、`src/ingest`、`src/index`、`src/textcmp`：BOM/CRLF 归一、HTML 转纯文本、markdown 行号/字节 offset、分块硬上限、BM25 排序与码点 tie-break、分数 1e-9 量化、确定性对数；
  4. `src/eval`：QA/manifest 解析（新 chunk 字段）、manifest 漂移清单、P/R/F1（仅统计 A+B 的宏平均）、格式失败不计正确拒答、精度下限、分开的真拒答率/误拒答率、strict pass、报告 JSON/Markdown；
  5. `src/eval/cross_target_test.mbt`：在 native / js / wasm-gc 三端断言相同的 chunk id、Top-K 顺序、内容哈希与校验结论；
  6. `src/cli`：命令帮助与参数解析辅助函数。
- **端到端离线回归**：`fixtures/qa.jsonl` 40 条 + `fixtures/manifest.json` + 160 个合成 oracle cassette，由 `moon run --target native cmd/kb -- eval`、`replay`、`verify-cassette --check-retrieval` 执行；CI 与 `scripts/ci.sh` 均运行这些回归。
- **注意**：fixture cassettes 是确定性抽取式 oracle 生成的合成回归数据，不是真实 LLM 录制；真实模型质量需要用 `--replay=record` / `--replay=live` 接入端点后重新录制评测。
