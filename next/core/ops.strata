//! The operator traits, equality and order (SPEC.md 12.3).

/// `a + b`.
pub trait Add[Right = Self, Output = Self] {
  fn add(self, other: Right) -> Output
}

/// `a - b`.
pub trait Sub[Right = Self, Output = Self] {
  fn sub(self, other: Right) -> Output
}

/// `a * b`.
pub trait Mul[Right = Self, Output = Self] {
  fn mul(self, other: Right) -> Output
}

/// `a / b`.
pub trait Div[Right = Self, Output = Self] {
  fn div(self, other: Right) -> Output
}

/// `a % b`.
pub trait Rem[Right = Self, Output = Self] {
  fn rem(self, other: Right) -> Output
}

/// `a ** b`.
pub trait Pow[Right = Self, Output = Self] {
  fn pow(self, other: Right) -> Output
}

/// `-a`.
pub trait Neg {
  fn neg(self) -> Self
}

/// `a & b`.
pub trait BitAnd[Right = Self, Output = Self] {
  fn bit_and(self, other: Right) -> Output
}

/// `a | b`.
pub trait BitOr[Right = Self, Output = Self] {
  fn bit_or(self, other: Right) -> Output
}

/// `a ^ b`.
pub trait BitXor[Right = Self, Output = Self] {
  fn bit_xor(self, other: Right) -> Output
}

/// `a << b`.
pub trait Shl[Right = Self, Output = Self] {
  fn shl(self, other: Right) -> Output
}

/// `a >> b`.
pub trait Shr[Right = Self, Output = Self] {
  fn shr(self, other: Right) -> Output
}

/// `a == b`. Every type has the structural impl; a type's own impl replaces it.
pub trait Eq {
  fn eq(self, other: Self) -> Bool
}

/// `a < b`, `a <= b`, `a > b`, `a >= b`.
pub trait Ord: Eq {
  fn lt(self, other: Self) -> Bool
  fn le(self, other: Self) -> Bool
  fn gt(self, other: Self) -> Bool
  fn ge(self, other: Self) -> Bool
}

/// `xs[key]` and `mut xs[key] = value`.
pub trait Index[K, V] {
  fn at(self, key: K) -> V
  fn set(mut self, key: K, value: V)
}
