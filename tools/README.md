# tools

- `validate_fixtures.py`：零第三方依赖 fixture 校验脚本，CI 当前执行；W3 后加 `--strict-plan` 校验 40 条配额、manifest 与期望引用闭包。
- `w0/`：W0 三项依赖验证脚本的位置与操作说明（尚未运行，不伪造通过证据）。
- 后续规划：`record_cassettes`（显式录制）、`generate_manifest`（显式更新 manifest）、`render_report`（从 JSON 结果渲染表格）等工具。
