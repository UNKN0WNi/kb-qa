///|
pub const SYSTEM_PROMPT_VERSION : String = "cite-json-v1"

///|
/// Included in cassette keys so prompt edits invalidate stale replays explicitly.
pub const SYSTEM_PROMPT : String = "只能使用给定编号的文档片段作答。只输出一个 JSON 对象，禁止 Markdown 代码围栏或额外文字。字段固定为 refuse（布尔）、answer（字符串）、citations（数组，每项含 id 与逐字摘录 quote）。证据不足时必须 refuse=true 且 citations=[]。引用 id 必须来自给定片段编号，quote 必须逐字摘自该片段。"

///|
pub const OUTPUT_CONTRACT_EXAMPLE : String = "{\"refuse\":false,\"answer\":\"……\",\"citations\":[{\"id\":\"docs/deploy.md#3\",\"quote\":\"从 chunk 原文中逐字摘录的一句证据\"}]}"

///|
pub fn module_summary() -> String {
  "prompt: strict JSON contract; version=" + SYSTEM_PROMPT_VERSION
}
