//! Linear integer arithmetic: our own procedure, which decides the easy cases and builds the kernel term from the integer axioms. Untrusted: `kernel_core` checks the term.
use kernel_core.{Term}
use names.{Library, ProofError, Goal, failed}

/// The proof of `goal`, a linear equality or inequality over the integers that follows from the goal's linear hypotheses.
pub fn linear(_library: Library, _goal: Goal) -> Result[Term, ProofError] {
  Err(failed(_library, "arithmetic", _goal, "not built yet"))
}
