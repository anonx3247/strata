// expect: a lambda can't assign `sum`
fn f(numbers: List[s64]) -> s64 {
  mut sum: s64 = 0
  _ := numbers.map(number -> {
    sum = sum + number
    number
  })
  sum
}
