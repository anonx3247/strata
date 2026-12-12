// expect: is ghost state: contracts and laws read it, code does not
contract Ledger {
  ghost balances: List[Int]
  fn total(self) -> Int
}
fn count[T: Ledger](ledger: T) -> Int {
  len(ledger.balances)
}
