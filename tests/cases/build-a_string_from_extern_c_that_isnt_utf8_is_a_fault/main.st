extern c fn good() -> String

extern c fn bad() -> String

fn main() {
  print(good())
  print(bad())
}
