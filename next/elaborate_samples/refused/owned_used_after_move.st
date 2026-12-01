// expect: `buffer` was moved: it can't be used after its `move`
fn f(results: Sender[Owned[List[Int]]]) -> Int {
  buffer := owned([1, 2])
  _ := results.send(move buffer)
  len(buffer.held())
}
