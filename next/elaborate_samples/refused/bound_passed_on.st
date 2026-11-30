// expect: needs a type that meets `Ord`
fn largest[T: Ord](left: T, right: T) -> T {
  if left > right { left } else { right }
}
fn f[T](left: T, right: T) -> T {
  largest(left, right)
}
