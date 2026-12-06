//! A record pattern reads a field: a private one only in its own module.

use shapes

fn opened(_sealed: shapes.Sealed) -> s64 {
  match _sealed {
    shapes.Sealed { inside } => inside,
  }
}
