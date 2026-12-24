# W0 依赖验证（go / no-go 闸门，尚未执行）

> 骨架初始化不代表 W0 已完成。以下三个探针在接入具体依赖版本时实现，验证输出贴到对应 GitHub issue 后再勾掉。

## 1. reqbest HTTPS 探针

- 目标：native 后端经 reqbest 发出一次真实 HTTPS GET 请求，收到 HTTP 200 且正文包含 `hello`（或探针服务固定 echo）。
- 同步动作：核实 reqbest 仓库 LICENSE 原文与版本，确认可接受后填入 `README.md` 依赖许可证表与 `NOTICE`。
- 计划脚本名：`probe_reqbest.mbt`（或独立临时包运行后移除，避免锁死未验证依赖）。

## 2. MoonRetrieve Top-K 探针

- 目标：对 3 篇 `fixtures/corpus/ops-handbook/*.md` 建 BM25 索引，查询“发布窗口”，断言返回 Top-3 非空并记录排序。
- 同时检查 native / js / wasm-gc（或 wasm 可运行测试目标）结果；验证失败立即按回退方案自写最小 BM25。

## 3. 自研分块行号探针

- 目标：对 `deploy.md` 产出 chunk，断言 `start_line` / `end_line` 为 1-based 闭区间，人工打开文件核对切片文本包含原文证据，`logical_id` 为 `relpath#index`。

## 完成定义

三个可运行脚本齐全 + 输出贴 issue + 依赖许可证核实。任一不通都必须在 issue 记录 go/no-go 结论与采用的回退路线。
