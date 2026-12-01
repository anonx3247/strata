//! The `verify` command's own part (SPEC.md 8.2): its options, each obligation up the ladder, a line for each verdict with its rung, the count for each verdict, and what `--require proven` accepts.

use smt_terms.Terms
use verdict.{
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
  SolverFailed,
  NotEncoded,
  verdict_text,
  is_proven,
}
use proof_cache.ProofCache
use ladder.{Settings, Outcome, NotAsked, decide, how_text}
use obligations.{
  Stated,
  ObligationKind,
  Terminates,
  kind_text,
  final_verdict,
  is_vacuity_check,
  vacuity_finding,
}

/// What `verify` was asked: the one rung allowed to decide, whether every verdict must be proven, whether to list what is assumed, the solver's path.
pub type Options = {
  pub rung: Option[Rung],
  pub require_proven: Bool,
  pub list_assumed: Bool,
  pub z3: Option[String],
}

/// One obligation's line: where, what, its verdict and how it was reached, and a vacuity finding when there is one.
pub type Line = {
  pub definition: String,
  pub node: Int,
  pub kind: ObligationKind,
  pub outcome: Outcome,
  pub finding: Option[String],
}

/// How many obligations got each verdict.
pub type Counts = {
  pub proven: Int where it >= 0,
  pub proven_if_it_ends: Int where it >= 0,
  pub refuted: Int where it >= 0,
  pub fuzzed: Int where it >= 0,
  pub unknown: Int where it >= 0,
  pub failed_proofs: Int where it >= 0,
}

/// The options among a command's arguments: `--rung static|z3|kernel`, `--require proven`, `--assumed`, `--z3 PATH`.
pub fn read_options(_arguments: List[String]) -> Result[Options, String] {
  mut options := Options {
    rung: None,
    require_proven: false,
    list_assumed: false,
    z3: None,
  }
  mut expecting := ""
  for argument in _arguments {
    if expecting == "--rung" {
      rung: Rung = if argument == "static" {
        Static
      } else if argument == "z3" {
        Solver
      } else if argument == "kernel" {
        Kernel
      } else {
        return f"`--rung` takes `static`, `z3` or `kernel`, not `{argument}`"
      }
      options = Options { ...options, rung: rung }
      expecting = ""
    } else if expecting == "--require" {
      if argument != "proven" {
        return f"`--require` takes `proven`, not `{argument}`"
      }
      options = Options { ...options, require_proven: true }
      expecting = ""
    } else if expecting == "--z3" {
      options = Options { ...options, z3: argument }
      expecting = ""
    } else if argument == "--rung"
      || argument == "--require"
      || argument == "--z3" {
      expecting = argument
    } else if argument == "--assumed" {
      options = Options { ...options, list_assumed: true }
    }
  }
  if expecting != "" {
    return f"`{expecting}` needs a value"
  }
  options
}

/// Each obligation up the ladder, in order. An `ensures` proven in a definition whose termination obligation is not proven is proven if it ends. An obligation whose terms the store lacks is unknown, with that reason.
pub fn verify_stated(
  settings: Settings where it.budget > 0,
  mut terms: Terms,
  mut cache: ProofCache,
  stated: List[Stated],
) -> List[Line] {
  mut decided: List[Line] = []
  for stated_ in stated {
    outcome := match stated_.blocked {
      Some(reason) => Ok(
        Outcome {
          verdict: Unknown { reason: NotEncoded { reason } },
          how: NotAsked,
        },
      ),
      None => decide(
        settings,
        mut terms,
        mut cache,
        obligation: stated_.obligation,
      ),
    }
    settled := match outcome {
      Ok(reached) => reached,
      Err(_) => Outcome {
        verdict: Unknown {
          reason: SolverFailed {
            message: "the obligation names a term its store lacks",
          },
        },
        how: NotAsked,
      },
    }
    line := Line {
      definition: stated_.obligation.definition,
      node: stated_.obligation.node,
      kind: stated_.kind,
      outcome: settled,
      finding: vacuity_finding(kind: stated_.kind, verdict: settled.verdict),
    }
    mut decided.push(line)
  }
  mut lines: List[Line] = []
  for line in decided {
    ends := decided.all(
      other -> !(other.definition == line.definition
        && other.kind == Terminates)
        || is_proven(other.outcome.verdict),
    )
    mut lines.push(
      Line {
        ...line,
        outcome: Outcome {
          verdict: final_verdict(
            kind: line.kind,
            verdict: line.outcome.verdict,
            ends,
          ),
          how: line.outcome.how,
        },
      },
    )
  }
  lines
}

/// The count for each verdict. A vacuity check counts only when it finds something: as refuted.
pub fn counts_of(_lines: List[Line]) -> Counts {
  mut counts := Counts {
    proven: 0,
    proven_if_it_ends: 0,
    refuted: 0,
    fuzzed: 0,
    unknown: 0,
    failed_proofs: 0,
  }
  for line in _lines {
    if is_vacuity_check(line.kind) {
      if line.finding is Some(_) {
        counts = Counts { ...counts, refuted: counts.refuted + 1 }
      }
    } else {
      counts = match line.outcome.verdict {
        Proven { .. } => Counts { ...counts, proven: counts.proven + 1 },
        ProvenIfItEnds { .. } => Counts {
          ...counts,
          proven_if_it_ends: counts.proven_if_it_ends + 1,
        },
        Refuted { .. } => Counts { ...counts, refuted: counts.refuted + 1 },
        Fuzzed => Counts { ...counts, fuzzed: counts.fuzzed + 1 },
        Unknown { .. } => Counts { ...counts, unknown: counts.unknown + 1 },
        FailedProof { .. } => Counts {
          ...counts,
          failed_proofs: counts.failed_proofs + 1,
        },
      }
    }
  }
  counts
}

/// Whether `verify` succeeds: nothing refuted and no failed proof, and under `--require proven` nothing but proven.
pub fn accepted(counts: Counts, options: Options) -> Bool {
  if counts.refuted > 0 || counts.failed_proofs > 0 {
    return false
  }
  !options.require_proven
    || counts.proven_if_it_ends == 0
      && counts.fuzzed == 0
      && counts.unknown == 0
}

/// The lines `verify` prints: one for each obligation, then the count for each verdict.
pub fn report(_lines: List[Line]) -> List[String] {
  mut text: List[String] = []
  for line in _lines {
    shown := match line.finding {
      Some(finding) => finding,
      None => if is_vacuity_check(line.kind) {
        "says something"
      } else {
        verdict_text(line.outcome.verdict)
      },
    }
    mut text.push(
      f"{line.definition} node {line.node}, {kind_text(line.kind)}: {shown} ({how_text(line.outcome.how)})",
    )
  }
  counts := counts_of(_lines)
  mut text.push(
    f"{counts.proven} proven, {counts.proven_if_it_ends} proven if they end, {counts.refuted} refuted, {counts.fuzzed} fuzzed, {counts.unknown} unknown, {counts.failed_proofs} failed proofs",
  )
  text
}

/// `--require proven` accepts nothing but proven.
law require_proven_accepts_only_proven(counts: Counts, options: Options)
  requires options.require_proven && accepted(counts, options)
  holds counts.proven_if_it_ends == 0
    && counts.refuted == 0
    && counts.fuzzed == 0
    && counts.unknown == 0
    && counts.failed_proofs == 0

/// Every obligation is counted once, but a vacuity check that found nothing.
law every_verdict_is_counted(lines: List[Line])
  holds {
    counts := counts_of(lines)
    counts.proven
      + counts.proven_if_it_ends
      + counts.refuted
      + counts.fuzzed
      + counts.unknown
      + counts.failed_proofs
      == lines.filter(
        line -> !is_vacuity_check(line.kind) || line.finding is Some(_),
      ).len()
  }
