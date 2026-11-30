// expect: is a capability: declare it `cap console`
use std.io.{Console}
fn loud(console: Console) {
  console.print("x")
}
