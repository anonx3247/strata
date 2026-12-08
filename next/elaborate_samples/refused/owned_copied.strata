// expect: `buffer` is `Owned`: write `move buffer` to give it away
fn f() -> Int {
  buffer := owned([1, 2])
  alias := buffer
  len(alias.held())
}
