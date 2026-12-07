// expect: `assumed` is written only in capability code
contract Clock: Capability {
  fn now(self) -> Int
    assumed ensures it >= 0
}
