# tests

- **单元测试**：与各 MoonBit 包同目录，命名 `*_test.mbt`（例如 `src/verify/*_test.mbt`），随 `moon test` 运行。
- **本目录职责（W2–W3）**：跨包端到端回归与语料级测试，包括：
  1. 四道校验边界（越界 id、伪造 quote、纯空白差异 quote、`refuse:true` 带引用、代码围栏包裹 JSON）；
  2. cassette strict miss 必须失败且绝不联网回落；
  3. manifest 单字节改动触发漂移清单并中止评测；
  4. 40 条正式 QA 与 A/B/C/D 配额、期望引用属于 manifest chunk 集合；
  5. native / js / wasm-gc 输出的 chunk 清单、Top-K 顺序、校验结论逐字一致。
