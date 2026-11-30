// expect: the impl gives no `price`
trait Priced {
  fn price(self) -> s64
}
type Item = { cost: s64 }
impl Priced for Item
