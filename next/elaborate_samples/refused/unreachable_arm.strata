// expect: no value reaches this arm
fn f(value: Option[s64]) -> s64 {
  match value {
    Some(number) => number,
    None => 0,
    Some(_) => 1,
  }
}
