//! Obligations as `verify` states them (SPEC.md 8.1): each a kind at a node of a definition, with the facts and the goal the encoder gives it; whether a callee's body may be read (REBUILD.md, issue 7); the vacuity checks (issue 10).
//! The walk that makes them from a stored definition comes with the stored tree.

use facts.{Obligation, Origin, CalleeContract, CalleeBody}
use verdict.{Verdict, Proven, with_termination}

/// What an obligation is about.
pub type ObligationKind =
  | CalleeRequires { pub callee: String }
  | EnsuresAtReturn
  | RefinementGiven { pub refined: String }
  | Asserted
  | InvariantOnEntry
  | InvariantAfterPass
  | LawHolds
  | TraitLawAtImpl { pub stated: String }
  | MockContract { pub method: String }
  | IntegerInRange
  | DivisorNotZero
  | FloatBelowOverflow
  | IndexInRange
  | PanicUnreachable
  | ExternRequires { pub callee: String }
  | Terminates
  | RequiresCanBeMet
  | EnsuresSaysSomething

/// An obligation with its kind. `blocked` says why the encoder could not state its goal: it is then unknown, and no rung is asked.
pub type Stated = {
  pub kind: ObligationKind,
  pub obligation: Obligation,
  pub blocked: Option[String],
}

/// How a function's termination is known (SPEC.md 8.3), in the order it is tried.
pub type Termination =
  | NotRecursive
  | StructuralRecursion
  | InferredMeasure
  | WrittenDecreases
  | NotProven

/// Whether a proof may read a callee's body: only once the callee is known to end.
pub fn body_may_be_read(_termination: Termination) -> Bool {
  !(_termination is NotProven)
}

/// The origin of what a call gives a proof: the callee's body when it may be read and the proof asks for it, else its contract.
pub fn callee_origin(
  callee: String,
  termination: Termination,
  wanted: Bool,
) -> Origin {
  if wanted && body_may_be_read(termination) {
    CalleeBody { callee }
  } else {
    CalleeContract { callee }
  }
}

/// Whether a kind is a vacuity check: its goal is `false` under the `requires` alone, or the `ensures` under the types alone, and a proof of it is the finding.
pub fn is_vacuity_check(_kind: ObligationKind) -> Bool {
  _kind is RequiresCanBeMet || _kind is EnsuresSaysSomething
}

/// Whether a kind's proof also needs the function to end (SPEC.md 8.1, "correctness is total").
pub fn needs_the_end(_kind: ObligationKind) -> Bool {
  _kind is EnsuresAtReturn
}

/// A kind as `verify` prints it.
pub fn kind_text(_kind: ObligationKind) -> String {
  match _kind {
    CalleeRequires { callee } => f"requires of {callee}",
    EnsuresAtReturn => "ensures",
    RefinementGiven { refined } => f"refinement {refined}",
    Asserted => "assert",
    InvariantOnEntry => "invariant on entry",
    InvariantAfterPass => "invariant after a pass",
    LawHolds => "law",
    TraitLawAtImpl { stated } => f"trait law {stated}",
    MockContract { method } => f"mock's {method}",
    IntegerInRange => "integer in range",
    DivisorNotZero => "divisor not zero",
    FloatBelowOverflow => "float below overflow",
    IndexInRange => "index in range",
    PanicUnreachable => "panic unreachable",
    ExternRequires { callee } => f"requires of extern {callee}",
    Terminates => "termination",
    RequiresCanBeMet => "requires can be met",
    EnsuresSaysSomething => "ensures says something",
  }
}

/// The verdict an obligation gets once its definition's termination is known: an `ensures` proven in a function not known to end is proven if it ends.
pub fn final_verdict(
  kind: ObligationKind,
  verdict: Verdict,
  ends: Bool,
) -> Verdict {
  if needs_the_end(kind) {
    with_termination(verdict, ends)
  } else {
    verdict
  }
}

/// What a vacuity check found: a `requires` no value meets, or an `ensures` the types alone imply. Both say nothing.
pub fn vacuity_finding(
  kind: ObligationKind,
  verdict: Verdict,
) -> Option[String] {
  if !(verdict is Proven { .. }) {
    return None
  }
  match kind {
    RequiresCanBeMet => "no value meets this `requires`",
    EnsuresSaysSomething => "the types alone imply this `ensures`",
    _ => None,
  }
}

/// A body is read only once its termination is proven.
law unproven_bodies_stay_closed(callee: String, wanted: Bool)
  holds callee_origin(callee, termination: NotProven, wanted)
    == CalleeContract { callee }

/// An `ensures` is proven outright only in a function that ends.
law ensures_needs_the_end(verdict: Verdict)
  holds !(final_verdict(
    kind: EnsuresAtReturn,
    verdict,
    ends: false,
  ) is Proven { .. })

/// A kind as the proof cache keeps it: its number and what it names.
pub fn kind_code(_kind: ObligationKind) -> (Int, String) {
  match _kind {
    CalleeRequires { callee } => (0, callee),
    EnsuresAtReturn => (1, ""),
    RefinementGiven { refined } => (2, refined),
    Asserted => (3, ""),
    InvariantOnEntry => (4, ""),
    InvariantAfterPass => (5, ""),
    LawHolds => (6, ""),
    TraitLawAtImpl { stated } => (7, stated),
    MockContract { method } => (8, method),
    IntegerInRange => (9, ""),
    DivisorNotZero => (10, ""),
    FloatBelowOverflow => (11, ""),
    IndexInRange => (12, ""),
    PanicUnreachable => (13, ""),
    ExternRequires { callee } => (14, callee),
    Terminates => (15, ""),
    RequiresCanBeMet => (16, ""),
    EnsuresSaysSomething => (17, ""),
  }
}

/// The kind of a number and what it names, when the number is a kind's.
pub fn kind_from(number: Int, named: String) -> Option[ObligationKind] {
  if number == 0 {
    CalleeRequires { callee: named }
  } else if number == 1 {
    EnsuresAtReturn
  } else if number == 2 {
    RefinementGiven { refined: named }
  } else if number == 3 {
    Asserted
  } else if number == 4 {
    InvariantOnEntry
  } else if number == 5 {
    InvariantAfterPass
  } else if number == 6 {
    LawHolds
  } else if number == 7 {
    TraitLawAtImpl { stated: named }
  } else if number == 8 {
    MockContract { method: named }
  } else if number == 9 {
    IntegerInRange
  } else if number == 10 {
    DivisorNotZero
  } else if number == 11 {
    FloatBelowOverflow
  } else if number == 12 {
    IndexInRange
  } else if number == 13 {
    PanicUnreachable
  } else if number == 14 {
    ExternRequires { callee: named }
  } else if number == 15 {
    Terminates
  } else if number == 16 {
    RequiresCanBeMet
  } else if number == 17 {
    EnsuresSaysSomething
  } else {
    None
  }
}

/// A kind's code names the kind.
law kind_codes_round_trip(kind: ObligationKind)
  holds kind_from(number: kind_code(kind).0, named: kind_code(kind).1)
    == Some(kind)
