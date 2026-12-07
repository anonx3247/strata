// expect: is ghost state: contracts, laws and tests read it, code does not
contract Ledger {
  ghost balances: List[Int]
  fn total(self) -> Int
}
fn count[T: Ledger](ledger: T) -> Int {
  len(ledger.balances)
}
