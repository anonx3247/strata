// N calls into the regex crate through its binding: `captures_len` (a field
// read in Rust), or `is_match` on a short text (MODE=match).

from std.process use Process

from regex use RegexLibrary

fn main(process: Process, rx: RegexLibrary) {
  n := parse_int(process.var("N") ?? "0") ?? 0
  matching := (process.var("MODE") ?? "") == "match"
  re := match rx.regex_new("[a-z]+[0-9]") {
    Ok(r) => r,
    Err(_) => return,
  }
  mut total := 0
  for _ in 0..n {
    total = total + if matching {
      if re.is_match("abc1") { 1 } else { 0 }
    } else {
      re.captures_len().to_int()
    }
  }
  print(total)
}
