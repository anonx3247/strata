// expect: a lambda can't capture the capability `console`
use std.io.{Console}
fn each(names: List[String], cap console: Console) {
  _ := names.map(name -> console.print(name))
}
