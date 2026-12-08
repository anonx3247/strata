use std.io.Console

/// A type with a value parameter: one type per width.
type Padded[width: u8 where it <= 16] = { text: String }

/// Written once over the value parameter.
fn shown[width: u8](padded: Padded[width]) -> String {
  padded.text
}

fn main(cap console: Console) {
  four: Padded[4] = Padded { text: "four" }
  eight: Padded[8] = Padded { text: "eight" }
  console.print(shown(padded: four))
  console.print(shown(padded: eight))
}
