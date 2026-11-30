extern c fn same(s: CString) -> String

fn main() {
  print(same("a string C hands back as its result, long enough to span blocks"))
}
