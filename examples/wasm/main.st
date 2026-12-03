// Strata functions called from TypeScript: `strata build --target wasm32`
// makes stats.wasm and stats.ts, which test.ts imports. Values cross as
// JSON; a broken contract is a fault, thrown in TypeScript as a StrataError.

from std.ffi use TypeScript

from std.json use Json

/// What `summary` finds in a list of scores.
derive Json for
pub type Summary = { count: Natural, mean: Float, best: Int }

/// The ways a score can be graded.
derive Json for
pub type Grade =
  | Pass { margin: Natural }
  | Fail { short_by: Natural }
  | Absent

/// `x` kept between `lo` and `hi`.
derive TypeScript for
pub fn clamp(x: Int, lo: Int, hi: Int) -> Int
  requires lo <= hi
  ensures lo <= it && it <= hi {
  if x < lo {
    lo
  } else if x > hi {
    hi
  } else {
    x
  }
}

/// The count, mean and best of `scores`; an error for none.
derive TypeScript for
pub fn summary(scores: List[Int]) -> Result[Summary, String] {
  match scores {
    [] => Err("no scores"),
    [first, ..] => {
      mut total := 0
      mut best := first
      for s in scores {
        total += s
        if s > best {
          best = s
        }
      }
      Ok(Summary {
        count: len(scores),
        mean: float(total) / float(len(scores)),
        best,
      })
    },
  }
}

/// A score against the pass mark (none: absent).
derive TypeScript for
pub fn grade(score: Option[Natural], pass_mark: Natural) -> Grade {
  match score {
    None => Absent,
    Some(s) => if s >= pass_mark {
      Pass { margin: s - pass_mark }
    } else {
      Fail { short_by: pass_mark - s }
    },
  }
}

test "clamp keeps a value in range" {
  assert clamp(15, 0, 10) == 10
  assert clamp(-3, 0, 10) == 0
}
