// expect: the impl gives no `ghost balances = …`
trait Ledger {
  ghost balances: List[Int]
  fn total(self) -> Int
}
type Bank = { entries: List[Int] }
impl Ledger for Bank {
  fn total(self) -> Int {
    0
  }
}
