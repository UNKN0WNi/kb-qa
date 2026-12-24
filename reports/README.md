# reports

`kb eval` 输出目录：

- `reports/eval.json`：结构化评测报告（机器可读，CI 归档 artifact）；
- `reports/eval.md`：人类可读表格（含四组消融 B0 / B1 / B2 / 完整、红线 gate、P/R/F1、分开的真拒答率与误拒答率、strict pass）。

默认 `.gitignore` 忽略生成的 `.json` 和 `.md` 报告，避免构建产物污染提交历史。里程碑验收需要固化的报告应使用带日期与 commit 前缀的文件名并显式 `git add -f`，同时在文件名或首行注明代码 commit、manifest hash 和回放口径。
