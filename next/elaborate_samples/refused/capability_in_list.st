// expect: a list can't hold a capability
trait Ledger: Capability {
  fn note(self, _line: String)
}

fn all(cap ledger: Ledger) -> Int {
  held := [ledger]
  held.len()
}
