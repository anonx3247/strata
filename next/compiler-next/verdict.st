//! Verdicts, and the one function that makes a verdict from a solver's answer (REBUILD.md, issue 8).

use solver.{
  SolverAnswer,
  Unsatisfiable,
  Satisfiable,
  Undecided,
  Failed,
  ModelValue,
}

/// A rung of the ladder (SPEC.md 8.2).
pub type Rung =
  | Static
  | Solver
  | Kernel

/// Why no rung decided an obligation.
pub type UnknownReason =
  | BudgetSpent { pub units: Int }
  | SolverGaveUp { pub reason: String }
  | SolverFailed { pub message: String }
  | NoRungAsked
  | KeptUnknown
  | NotEncoded { pub reason: String }
  | NeedsKernel

/// What `verify` found for one obligation.
pub type Verdict =
  | Proven {
    pub rung: Rung,
    pub core: List[String],
    pub facts_contradict: Bool,
  }
  | ProvenIfItEnds { pub rung: Rung, pub core: List[String] }
  | Refuted { pub rung: Rung, pub model: List[ModelValue] }
  | Fuzzed
  | Unknown { pub reason: UnknownReason }
  | FailedProof { pub step: String, pub goal: String, pub reason: String }

/// The verdict a solver's answer gives for a query whose assertions are the facts and the negated goal, named `goal`. Proven only on `unsat`, refuted only on `sat`, unknown on everything else.
pub fn verdict_of(answer: SolverAnswer, goal: String, budget: Int) -> Verdict {
  match answer {
    Unsatisfiable { core, .. } => Proven {
      rung: Solver,
      core: core.filter(name -> name != goal),
      facts_contradict: !core.contains(goal),
    },
    Satisfiable { model, .. } => Refuted { rung: Solver, model },
    Undecided { reason, units } => if units >= budget {
      Unknown { reason: BudgetSpent { units } }
    } else {
      Unknown { reason: SolverGaveUp { reason } }
    },
    Failed { message } => Unknown { reason: SolverFailed { message } },
  }
}

/// A verdict about a function's `ensures`, given whether the function's termination is proven (SPEC.md 8.1).
pub fn with_termination(verdict: Verdict, ends: Bool) -> Verdict {
  match verdict {
    Proven { rung, core, .. } => if ends {
      verdict
    } else {
      ProvenIfItEnds { rung, core }
    },
    _ => verdict,
  }
}

/// Whether `--require proven` accepts a verdict.
pub fn is_proven(_verdict: Verdict) -> Bool {
  _verdict is Proven { .. }
}

/// The name `verify` prints a rung by.
pub fn rung_text(_rung: Rung) -> String {
  match _rung {
    Static => "static",
    Solver => "z3",
    Kernel => "kernel",
  }
}

/// One line for a verdict, as `verify` prints it.
pub fn verdict_text(_verdict: Verdict) -> String {
  match _verdict {
    Proven { rung, core, facts_contradict } => {
      note := if facts_contradict {
        ", its facts contradict each other"
      } else {
        ""
      }
      used := if rung == Solver {
        f" by {core.len()} facts"
      } else {
        ""
      }
      f"proven [{rung_text(rung)}]{used}{note}"
    },
    ProvenIfItEnds { rung, .. } => f"proven if it ends [{rung_text(rung)}]",
    Refuted { rung, model } => {
      values := join(
        parts: [f"{value.name} = {value.value}" for value in model],
        separator: ", ",
      )
      f"refuted [{rung_text(rung)}] when {values}"
    },
    Fuzzed => "fuzzed",
    Unknown { reason } => match reason {
      BudgetSpent { units } => f"unknown: the budget is spent ({units} units)",
      SolverGaveUp { reason: given } => f"unknown: the solver gave up ({given})",
      SolverFailed { message } => f"unknown: the solver failed ({message})",
      NoRungAsked => "unknown: no rung was asked",
      KeptUnknown => "unknown, as before",
      NotEncoded { reason: why } => f"unknown: not encoded ({why})",
      NeedsKernel => "unknown: its written proof goes to the kernel",
    },
    FailedProof { step, goal, reason } => f"failed proof at `{step}`: {reason}; goal {goal}",
  }
}

/// No default yes: a proven verdict comes from `unsat` alone (REBUILD.md, rule 10).
law proven_only_from_unsat(answer: SolverAnswer, goal: String, budget: Int)
  requires verdict_of(answer, goal, budget) is Proven { .. }
  holds answer is Unsatisfiable { .. }

/// A refuted verdict comes from `sat` alone, and carries its model.
law refuted_only_from_sat(answer: SolverAnswer, goal: String, budget: Int)
  requires verdict_of(answer, goal, budget) is Refuted { .. }
  holds answer is Satisfiable { .. }

/// Every other answer is unknown.
law undecided_is_unknown(answer: SolverAnswer, goal: String, budget: Int)
  requires answer is Undecided { .. } || answer is Failed { .. }
  holds verdict_of(answer, goal, budget) is Unknown { .. }

/// A proven verdict's core never names the goal.
law core_leaves_the_goal_out(answer: SolverAnswer, goal: String, budget: Int)
  holds match verdict_of(answer, goal, budget) {
    Proven { core, .. } => !core.contains(goal),
    _ => true,
  }

/// An unproven termination never leaves a verdict proven.
law unproven_termination_is_not_proven(verdict: Verdict)
  holds !is_proven(with_termination(verdict, ends: false))
