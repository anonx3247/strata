/// Producers spread over the carriers send on one buffered channel and one
/// unbuffered one; consumers on other carriers take them with `select`.
fn spread(producers: Int, each: Int) -> Int {
  scope {
    (small, small_rx) := channel(2)
    (bare, bare_rx) := channel()
    (totals, totals_rx) := channel()
    for p in 0..producers {
      spawn {
        for i in 0..each {
          if i % 2 == 0 {
            small.send(p * each + i) except break
          } else {
            bare.send(p * each + i) except break
          }
        }
      }
    }
    for _ in 0..4 {
      spawn {
        mut sum := 0
        mut open := 2
        while open > 0 {
          select {
            small_rx.recv() as v => match v {
              Some(x) => { sum += x },
              None => { open -= 1 },
            },
            bare_rx.recv() as v => match v {
              Some(x) => { sum += x },
              None => { open -= 1 },
            },
          }
        }
        totals.send(sum) except { () }
      }
    }
    small.close()
    bare.close()
    totals.close()
    mut all := 0
    for t in totals_rx {
      all += t
    }
    all
  }
}

/// Pairs on different carriers answer each other: a lost wake hangs one.
fn pairs(n: Int, rounds: Int) -> Int {
  scope {
    (done, done_rx) := channel()
    for _ in 0..n {
      (ask, asks) := channel()
      (answer, answers) := channel()
      spawn {
        for v in asks {
          answer.send(v + 1) except break
        }
      }
      spawn {
        mut got := 0
        for i in 0..rounds {
          ask.send(i) except break
          match answers.recv() {
            Some(v) => { got += v - i },
            None => (),
          }
        }
        ask.close()
        done.send(got) except { () }
      }
      ask.close()
      answer.close()
    }
    done.close()
    mut all := 0
    for g in done_rx {
      all += g
    }
    all
  }
}

fn main() {
  producers := 24
  each := 2000
  n := producers * each
  print(spread(producers, each) == n * (n - 1) / 2)
  print(pairs(16, 2000))
}
