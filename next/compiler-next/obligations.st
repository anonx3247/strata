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
pub type Stated = { pub kind: ObligationKind, pub obligation: Obligation, pub blocked: Option[String] }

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
pub fn callee_origin(_callee: String, _termination: Termination, wanted: Bool) -> Origin {
  if wanted && body_may_be_read(_termination) {
    CalleeBody { callee: _callee }
  } else {
    CalleeContract { callee: _callee }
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
pub fn final_verdict(_kind: ObligationKind, _verdict: Verdict, ends: Bool) -> Verdict {
  if needs_the_end(_kind) {
    with_termination(_verdict, ends)
  } else {
    _verdict
  }
}

/// What a vacuity check found: a `requires` no value meets, or an `ensures` the types alone imply. Both say nothing.
pub fn vacuity_finding(_kind: ObligationKind, _verdict: Verdict) -> Option[String] {
  if !(_verdict is Proven { .. }) {
    return None
  }
  match _kind {
    RequiresCanBeMet => Some("no value meets this `requires`"),
    EnsuresSaysSomething => Some("the types alone imply this `ensures`"),
    _ => None,
  }
}

/// A body is read only once its termination is proven.
law unproven_bodies_stay_closed(callee: String, wanted: Bool)
  holds callee_origin(callee, NotProven, wanted) == CalleeContract { callee }

/// An `ensures` is proven outright only in a function that ends.
law ensures_needs_the_end(verdict: Verdict)
  holds !(final_verdict(EnsuresAtReturn, verdict, ends: false) is Proven { .. })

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
pub fn kind_from(_number: Int, _named: String) -> Option[ObligationKind] {
  if _number == 0 {
    Some(CalleeRequires { callee: _named })
  } else if _number == 1 {
    Some(EnsuresAtReturn)
  } else if _number == 2 {
    Some(RefinementGiven { refined: _named })
  } else if _number == 3 {
    Some(Asserted)
  } else if _number == 4 {
    Some(InvariantOnEntry)
  } else if _number == 5 {
    Some(InvariantAfterPass)
  } else if _number == 6 {
    Some(LawHolds)
  } else if _number == 7 {
    Some(TraitLawAtImpl { stated: _named })
  } else if _number == 8 {
    Some(MockContract { method: _named })
  } else if _number == 9 {
    Some(IntegerInRange)
  } else if _number == 10 {
    Some(DivisorNotZero)
  } else if _number == 11 {
    Some(FloatBelowOverflow)
  } else if _number == 12 {
    Some(IndexInRange)
  } else if _number == 13 {
    Some(PanicUnreachable)
  } else if _number == 14 {
    Some(ExternRequires { callee: _named })
  } else if _number == 15 {
    Some(Terminates)
  } else if _number == 16 {
    Some(RequiresCanBeMet)
  } else if _number == 17 {
    Some(EnsuresSaysSomething)
  } else {
    None
  }
}

/// A kind's code names the kind.
law kind_codes_round_trip(kind: ObligationKind)
  holds kind_from(kind_code(kind).0, kind_code(kind).1) == Some(kind)
