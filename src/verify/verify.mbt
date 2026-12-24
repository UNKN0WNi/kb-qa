///|
#derive(Debug, Eq)
pub enum GateKind {
  FormatGate
  ExistenceGate
  EvidenceGate
  SupportGate
}

///|
pub struct Citation {
  id : String
  quote : String
}

///|
pub struct ModelOutput {
  refuse : Bool
  answer : String
  citations : Array[Citation]
}

///|
/// Evaluation and runtime differ only on out-of-scope degradation:
/// - strict eval: out-of-scope is a redline and never hidden by degradation;
/// - `kb ask` runtime UX: degrade an out-of-scope answer into a refusal with notice.
pub struct VerificationPolicy {
  degrade_out_of_scope : Bool
  format_failure_is_refusal : Bool
  minimum_valid_citations : Int
}

///|
pub fn strict_eval_policy() -> VerificationPolicy {
  VerificationPolicy::{
    degrade_out_of_scope: false,
    format_failure_is_refusal: true,
    minimum_valid_citations: 1,
  }
}

///|
pub fn runtime_ask_policy() -> VerificationPolicy {
  VerificationPolicy::{
    degrade_out_of_scope: true,
    format_failure_is_refusal: true,
    minimum_valid_citations: 1,
  }
}

///|
/// Gate 4: after invalid quotes are discarded, zero valid citations forces refusal.
pub fn passes_support_gate(valid_citation_count : Int) -> Bool {
  valid_citation_count >= 1
}

///|
pub fn module_summary() -> String {
  "verify: 4 gates (format/existence/evidence/support); eval redline != runtime degrade"
}

///|
test "eval policy never hides out-of-scope citations" {
  assert_eq(strict_eval_policy().degrade_out_of_scope, false)
  assert_true(runtime_ask_policy().degrade_out_of_scope)
  assert_eq(passes_support_gate(0), false)
  assert_true(passes_support_gate(1))
}
