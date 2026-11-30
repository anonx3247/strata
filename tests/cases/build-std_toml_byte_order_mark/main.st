from std.toml use parse

fn main() {
  print(parse(chr(65279) + "name = \"strata\"\n[package]\nversion = 1\n"))
  print(parse(chr(65279) + "= 1"))
}
