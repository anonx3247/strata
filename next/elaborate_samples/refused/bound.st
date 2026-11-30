// expect: bounds on a type parameter: not built yet
fn largest[T: Ord](items: List[T]) -> Option[T] {
  items.get(0)
}
