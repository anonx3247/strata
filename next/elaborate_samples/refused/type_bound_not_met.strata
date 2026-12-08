// expect: `Sorted` needs a type that meets `Ord`
type Point = { x: Int }
type Sorted[T: Ord] = { items: List[T] }
fn f(sorted: Sorted[Point]) -> Int {
  len(sorted.items)
}
