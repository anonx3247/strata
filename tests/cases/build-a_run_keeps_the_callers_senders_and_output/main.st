extern c fn run_nothing() -> I64

extern c fn test_nothing() -> I64

fn main() {
  (tx, rx) := channel(1)
  r := run_nothing()
  tx.send(5) except { () }
  tx.close()
  for v in rx {
    print(f"{r} {v}")
  }
}

test "what a test prints after a run inside it is still kept" {
  print("before")
  r := test_nothing()
  print(f"after {r}")
  assert false
}
