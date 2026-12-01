//! The ladder for one obligation (SPEC.md 8.2, 8.7): the kept verdict when its code hash and stamp stand, else rung 1, else rung 2, by the kept core first when one stamp changed.

use smt_terms.{Terms, TermError, NoSuchTerm, has_term}
use facts.{
  Obligation,
  assertions_of,
  fact_name,
  goal_name,
  origin_stamps,
  stamped_origin,
}
use solver.{ModelValue, ask}
use verdict.{
  Verdict,
  Proven,
  ProvenIfItEnds,
  Refuted,
  Fuzzed,
  Unknown,
  FailedProof,
  Rung,
  Static,
  Solver,
  Kernel,
  NoRungAsked,
  KeptUnknown,
  verdict_of,
}
use proof_cache.{
  ProofCache,
  CachedVerdict,
  CachedKind,
  CachedProven,
  CachedProvenIfItEnds,
  CachedRefuted,
  CachedFuzzed,
  CachedUnknown,
  CachedFailedProof,
  Lookup,
  Reuse,
  Replay,
  look_up,
  record,
  entry_for,
}
use static_rung.{World, StaticProven, StaticRefuted, PassedUp, static_answer}
use static_terms.formula_of

/// How `verify` is asked to prove: the solver's path, a query's budget, the prover's version, and the one rung allowed to decide when `--rung` names one.
pub type Settings = {
  pub solver: String,
  pub budget: Int,
  pub prover: String,
  pub only: Option[Rung],
}

/// How a verdict was reached.
pub type How =
  | FromCache
  | ByStaticPass
  | ByCore { pub sent: Int, pub of: Int }
  | ByFullQuery { pub fell_back: Option[String] }
  | NotAsked

/// An obligation's verdict and how it was reached.
pub type Outcome = { pub verdict: Verdict, pub how: How }

/// A rung's number in the cache: 1 to 3.
pub fn rung_number(_rung: Rung) -> Int where 1 <= it <= 3 {
  match _rung {
    Static => 1,
    Solver => 2,
    Kernel => 3,
  }
}

/// The rung of a number.
fn rung_of(_number: Int) -> Option[Rung] {
  if _number == 1 {
    Static
  } else if _number == 2 {
    Solver
  } else if _number == 3 {
    Kernel
  } else {
    None
  }
}

/// A kept verdict as a verdict, when it can stand without asking again. A refuted one is asked again, for its counterexample.
pub fn kept_verdict(_entry: CachedVerdict) -> Option[Verdict] {
  match _entry.kind {
    CachedProven => Proven {
      rung: rung_of(_entry.rung)?,
      core: _entry.core,
      facts_contradict: false,
    },
    CachedProvenIfItEnds => ProvenIfItEnds {
      rung: rung_of(_entry.rung)?,
      core: _entry.core,
    },
    CachedUnknown => Unknown { reason: KeptUnknown },
    CachedFuzzed => Fuzzed,
    CachedRefuted => None,
    CachedFailedProof => None,
  }
}

/// What the cache keeps of a verdict: its kind, its rung's number and its core.
pub fn kept_form(_verdict: Verdict) -> (CachedKind, Int, List[String]) {
  match _verdict {
    Proven { rung, core, .. } => (CachedProven, rung_number(rung), core),
    ProvenIfItEnds { rung, core } => (
      CachedProvenIfItEnds,
      rung_number(rung),
      core,
    ),
    Refuted { rung, .. } => (CachedRefuted, rung_number(rung), []),
    Fuzzed => (CachedFuzzed, 0, []),
    Unknown { .. } => (CachedUnknown, 0, []),
    FailedProof { .. } => (CachedFailedProof, 3, []),
  }
}

/// Keeps an obligation's verdict in the cache.
fn keep(mut cache: ProofCache, obligation: Obligation, verdict: Verdict) {
  (kind, rung, core) := kept_form(verdict)
  record(
    mut cache,
    entry: CachedVerdict {
      definition: obligation.definition,
      code_hash: obligation.code_hash,
      stamp: obligation.stamp,
      node: obligation.node,
      part: obligation.part,
      what: 0,
      named: "",
      kind,
      rung,
      core,
      origins: origin_stamps(obligation.facts),
    },
  )
}

/// A world's values, in the order of their names.
fn world_values(_world: World) -> List[ModelValue] {
  mut values: List[ModelValue] = []
  for name in _world.integers.keys().sorted() {
    mut values.push(
      ModelValue { name, value: f"{_world.integers.get(name) or 0}" },
    )
  }
  for name in _world.flags.keys().sorted() {
    mut values.push(
      ModelValue { name, value: f"{_world.flags.get(name) or false}" },
    )
  }
  for name in _world.makers.keys().sorted() {
    mut values.push(ModelValue { name, value: _world.makers.get(name) or "" })
  }
  values
}

/// Rung 1's verdict for an obligation, when it decides.
pub fn static_verdict(terms: Terms, obligation: Obligation) -> Option[Verdict]
  requires has_term(terms, id: obligation.goal)
    && obligation.facts.all(fact -> has_term(terms, id: fact.term)) {
  formulas := [formula_of(terms, id: fact.term) for fact in obligation.facts]
  match static_answer(
    facts: formulas,
    goal: formula_of(terms, id: obligation.goal),
  ) {
    StaticProven { facts_contradict } => Proven {
      rung: Static,
      core: [],
      facts_contradict,
    },
    StaticRefuted { world } => Refuted {
      rung: Static,
      model: world_values(world),
    },
    PassedUp => None,
  }
}

/// Whether a rung may decide under the settings.
fn may_decide(settings: Settings, rung: Rung) -> Bool {
  match settings.only {
    Some(only) => only == rung,
    None => true,
  }
}

/// The verdict kept for an obligation, when it stands: found for this code hash and stamp, by a rung that may decide. With it, what the cache gave.
pub fn kept_for(
  settings: Settings,
  cache: ProofCache,
  obligation: Obligation,
) -> (Option[Verdict], Lookup) {
  found := look_up(
    cache,
    prover: settings.prover,
    definition: obligation.definition,
    code_hash: obligation.code_hash,
    stamp: obligation.stamp,
    node: obligation.node,
    part: obligation.part,
    origins: origin_stamps(obligation.facts),
  )
  match found {
    Reuse { entry } => match kept_verdict(entry) {
      Some(kept) => {
        allowed := match rung_of(entry.rung) {
          Some(rung) => may_decide(settings, rung),
          None => settings.only is None,
        }
        if allowed {
          return (Some(kept), found)
        }
      },
      None => (),
    },
    _ => (),
  }
  (None, found)
}

/// One obligation up the ladder. A verdict is kept in the cache whenever a rung gave it.
pub fn decide(
  settings: Settings where it.budget > 0,
  mut terms: Terms,
  mut cache: ProofCache,
  obligation: Obligation,
) -> Result[Outcome, TermError] {
  if !has_term(terms, id: obligation.goal) {
    return NoSuchTerm { id: obligation.goal }
  }
  for fact in obligation.facts {
    if !has_term(terms, id: fact.term) {
      return NoSuchTerm { id: fact.term }
    }
  }
  (kept, found) := kept_for(settings, cache, obligation)
  match kept {
    Some(standing) => return Outcome { verdict: standing, how: FromCache },
    None => (),
  }
  if may_decide(settings, rung: Static) {
    match static_verdict(terms, obligation) {
      Some(decided) => {
        keep(mut cache, obligation, verdict: decided)
        return Outcome { verdict: decided, how: ByStaticPass }
      },
      None => (),
    }
  }
  if !may_decide(settings, rung: Solver) {
    return Outcome { verdict: Unknown { reason: NoRungAsked }, how: NotAsked }
  }
  assertions := assertions_of(
    mut terms,
    facts: obligation.facts,
    goal: obligation.goal,
  )!
  mut fell_back: Option[String] = None
  match found {
    Replay { entry, changed } => {
      changed_names := [fact_name(
        terms,
        fact,
      ) for fact in obligation.facts where changed.contains(
        stamped_origin(fact.origin),
      )]
      part := assertions.filter(
        assertion -> assertion.name == goal_name()
          || entry.core.contains(assertion.name)
          || changed_names.contains(assertion.name),
      )
      replayed := verdict_of(
        answer: ask(
          solver: settings.solver,
          terms,
          assertions: part,
          budget: settings.budget,
        ),
        goal: goal_name(),
        budget: settings.budget,
      )
      if replayed is (Proven { .. }) {
        keep(mut cache, obligation, verdict: replayed)
        return Outcome {
          verdict: replayed,
          how: ByCore { sent: part.len() - 1, of: assertions.len() - 1 },
        }
      }
      fell_back = Some("the kept core and the changed facts did not prove it")
    },
    _ => (),
  }
  decided := verdict_of(
    answer: ask(
      solver: settings.solver,
      terms,
      assertions,
      budget: settings.budget,
    ),
    goal: goal_name(),
    budget: settings.budget,
  )
  keep(mut cache, obligation, verdict: decided)
  Outcome { verdict: decided, how: ByFullQuery { fell_back } }
}

/// How a verdict was reached, as `verify` prints it.
pub fn how_text(_how: How) -> String {
  match _how {
    FromCache => "kept",
    ByStaticPass => "static pass",
    ByCore { sent, of } => f"core replayed: {sent} of {of} facts sent",
    ByFullQuery { fell_back } => match fell_back {
      Some(reason) => f"full query, since {reason}",
      None => "full query",
    },
    NotAsked => "not asked",
  }
}

/// A rung that `--rung` leaves out never decides: with rung 1 alone allowed, a kept verdict that stands is rung 1's.
law only_the_named_rung_stands(
  settings: Settings,
  cache: ProofCache,
  obligation: Obligation,
)
  requires settings.only == Some(Static)
  holds match kept_for(settings, cache, obligation).0 {
    Some(Proven { rung, .. }) => rung == Static,
    Some(ProvenIfItEnds { rung, .. }) => rung == Static,
    Some(_) => false,
    None => true,
  }

/// A verdict from the cache is the one kept for this code hash and stamp (SPEC.md 8.11, `cache_exact`).
law kept_verdicts_are_for_this_code(
  settings: Settings,
  cache: ProofCache,
  obligation: Obligation,
)
  holds match kept_for(settings, cache, obligation).0 {
    Some(_) => match entry_for(
      cache,
      definition: obligation.definition,
      node: obligation.node,
      part: obligation.part,
    ) {
      Some(entry) => entry.code_hash == obligation.code_hash
        && entry.stamp == obligation.stamp
        && cache.prover == settings.prover,
      None => false,
    },
    None => true,
  }
