# reports

`kb eval` 输出目录：

- `reports/eval.json`：结构化评测报告（机器可读，CI 归档 artifact），包含 redline gate（含 `provider_errors`、`cassette_errors`）、四组消融的 metrics（含 `keyword_coverage_answerable_mean`、`provider_error_count`、`cassette_error_count`）与逐条 item 结果；
- `reports/eval.md`：人类可读表格（红线 gate、full / B0 / B1 / B2 四组、P/R/F1、分开的真拒答率与误拒答率、证据可核验率、keyword coverage、strict pass、延迟与 token 口径说明）。

默认 `.gitignore` 忽略生成的 `.json` 和 `.md` 报告，避免构建产物污染提交历史。里程碑验收需要固化的报告应使用带日期与 commit 前缀的文件名并显式 `git add -f`，同时在文件名或首行注明代码 commit、manifest hash 和回放口径。

当前 fixture 回放（合成 oracle cassette，manifest chunking_version v3、模板 user-cite-template-v3、manifest hash `f4741337281a4ead1389cf211195c00b3af9ab68cf47279e48e179293e192b1c`）基线：full 40/40 strict pass，B0 16/40，B1 40/40（原始基线；越界 8 单独报告，不入主 gate），B2 16/40；红线 gate 与质量 gate 全绿且 replay miss = 0、provider error = 0、cassette error = 0。P/R/F1 宏平均仅统计可回答 A+B 样本：full 1.000/1.000/1.000，B0 0.000/0.000/0.000，B1 0.854/1.000/0.906，B2 0.000/0.000/0.000。真实模型指标需重新录制后生成，不能把合成 fixture 分数当作模型质量结论。
