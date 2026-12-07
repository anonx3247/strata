// expect: `assumed` is written only in capability code
trait Clock: Capability {
  fn now(self) -> Int
    assumed ensures it >= 0
}
