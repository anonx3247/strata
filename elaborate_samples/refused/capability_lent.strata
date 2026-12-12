// expect: `ledger` is lent to a task
contract Ledger: Capability {
  fn add(mut self, _amount: Int)
}

fn both(cap ledger: Ledger) {
  scope {
    spawn ledger.add(1)
    spawn ledger.add(2)
  }
}
