// expect: `break` leaves more loops than enclose it
fn f(numbers: List[Int]) {
  scope {
    for number in numbers {
      spawn {
        if number > 0 {
          break
        }
      }
    }
  }
}
