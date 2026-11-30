/// No effect outside its result: fuzzed by `verify`.
extern c pure fn magnitude(x: I64) -> I64
  ensures it >= 0.to_i64()

/// Not marked `pure`: never run by `verify`; its `ensures` is checked after
/// each call instead.
extern c fn counted(x: I64) -> I64
  ensures it >= 0.to_i64()

/// Reaches only a `pure` extern: fuzzed.
pub fn size_of(x: I64) -> I64
  ensures it >= 0.to_i64() {
  magnitude(x)
}

/// Reaches one that isn't: not run.
pub fn count_of(x: I64) -> I64
  ensures it >= 0.to_i64() {
  counted(x)
}
