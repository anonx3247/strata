// The regex crate in this process, through its binding: no JSON.

from regex use RegexLibrary, Regex, Match

fn main(rx: RegexLibrary) {
  match rx.regex_new("([a-z]+)([0-9]+)") {
    Ok(re) => {
      print(f"{re.as_str()}: {re.captures_len()} groups")
      print(re.is_match("abc123"))
      match re.find("  xyz42 ") {
        Some(m) => print(f"found at {m.start}..{m.end}"),
        None => print("no match"),
      }
      print(re.shortest_match("ab12"))
    },
    Err(e) => print(f"error {e.code}: {e.message}"),
  }
  match rx.regex_new("(") {
    Ok(_) => print("compiled?"),
    Err(e) => print(f"error {e.code}: {first_line(e.message)}"),
  }
  print(rx.escape("a.b*c"))
}

fn first_line(s: String) -> String {
  match lines(s) {
    [first, ..] => first,
    [] => s,
  }
}
