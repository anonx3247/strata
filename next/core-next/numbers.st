//! The numbers: `Int`, `Real`, the machine integers and the floats, their arithmetic, the conversions between them, and the refinements of `Int` (SPEC.md 12.2, 12.4).
//! Each integer operation is a `?primitive` the backend lowers to a call of the C runtime, which panics when a result is outside its type. The floats and `Real` have no code yet. Until `Int` has any size, a backend holds it in 64 bits and panics past them.

/// The integers, of any size.
pub type Int = ?primitive

/// The exact rationals.
pub type Real = ?primitive

/// The integers from -2^7 to 2^7 - 1.
pub type s8 = ?primitive

/// The integers from 0 to 2^8 - 1.
pub type u8 = ?primitive

/// The integers from -2^15 to 2^15 - 1.
pub type s16 = ?primitive

/// The integers from 0 to 2^16 - 1.
pub type u16 = ?primitive

/// The integers from -2^31 to 2^31 - 1.
pub type s32 = ?primitive

/// The integers from 0 to 2^32 - 1.
pub type u32 = ?primitive

/// The integers from -2^63 to 2^63 - 1.
pub type s64 = ?primitive

/// The integers from 0 to 2^64 - 1.
pub type u64 = ?primitive

/// The finite 32-bit floats.
pub type f32 = ?primitive

/// The finite 64-bit floats.
pub type f64 = ?primitive

/// 0, 1, 2, …
pub type Natural = Int where it >= 0

/// 1, 2, 3, …
pub type Positive = Int where it > 0

/// -1, -2, …
pub type Negative = Int where it < 0

/// Every integer but 0.
pub type NonZero = Int where it != 0

/// A number made from a value, the same for equal values. Every type has the structural impl; a type's own impl replaces it.
pub trait Hash: Eq {
  fn hash(self) -> u64
}

/// What a conversion gives for a value its target type doesn't hold.
pub type ConversionError =
  | OutOfRange

/// `s64(x)`, `Int(x)`, `f64(x)`: the conversion to `Self` from `Source`. `Output` is `Self` when every `Source` fits, and `Result[Self, OutOfRange]` otherwise.
pub trait Conversion[Source, Output] {
  fn convert(_value: Source) -> Output
}

impl Add for Int {
  fn add(self, other: Int) -> Int {
    ?primitive
  }
}

impl Sub for Int {
  fn sub(self, other: Int) -> Int {
    ?primitive
  }
}

impl Mul for Int {
  fn mul(self, other: Int) -> Int {
    ?primitive
  }
}

impl Div for Int {
  fn div(self, other: Int) -> Int {
    ?primitive
  }
}

impl Rem for Int {
  fn rem(self, other: Int) -> Int {
    ?primitive
  }
}

impl Pow for Int {
  fn pow(self, other: Int) -> Int {
    ?primitive
  }
}

impl Neg for Int {
  fn neg(self) -> Int {
    ?primitive
  }
}

impl Ord for Int {
  fn lt(self, other: Int) -> Bool {
    ?primitive
  }
  fn le(self, other: Int) -> Bool {
    ?primitive
  }
  fn gt(self, other: Int) -> Bool {
    ?primitive
  }
  fn ge(self, other: Int) -> Bool {
    ?primitive
  }
}

impl BitAnd for Int {
  fn bit_and(self, other: Int) -> Int {
    ?primitive
  }
}

impl BitOr for Int {
  fn bit_or(self, other: Int) -> Int {
    ?primitive
  }
}

impl BitXor for Int {
  fn bit_xor(self, other: Int) -> Int {
    ?primitive
  }
}

impl Shl for Int {
  fn shl(self, other: Int) -> Int {
    ?primitive
  }
}

impl Shr for Int {
  fn shr(self, other: Int) -> Int {
    ?primitive
  }
}

impl Int {
  /// The smaller of two.
  pub fn min(self, _other: Int) -> Int {
    ?primitive
  }
  /// The larger of two.
  pub fn max(self, _other: Int) -> Int {
    ?primitive
  }
  /// The distance from 0.
  pub fn abs(self) -> Natural {
    ?primitive
  }
}

impl Add for Real {
  fn add(self, other: Real) -> Real {
    ?primitive
  }
}

impl Sub for Real {
  fn sub(self, other: Real) -> Real {
    ?primitive
  }
}

impl Mul for Real {
  fn mul(self, other: Real) -> Real {
    ?primitive
  }
}

impl Div for Real {
  fn div(self, other: Real) -> Real {
    ?primitive
  }
}

impl Neg for Real {
  fn neg(self) -> Real {
    ?primitive
  }
}

impl Ord for Real {
  fn lt(self, other: Real) -> Bool {
    ?primitive
  }
  fn le(self, other: Real) -> Bool {
    ?primitive
  }
  fn gt(self, other: Real) -> Bool {
    ?primitive
  }
  fn ge(self, other: Real) -> Bool {
    ?primitive
  }
}

impl Real {
  /// The smaller of two.
  pub fn min(self, _other: Real) -> Real {
    ?primitive
  }
  /// The larger of two.
  pub fn max(self, _other: Real) -> Real {
    ?primitive
  }
}

impl Add for f32 {
  fn add(self, other: f32) -> f32 {
    ?primitive
  }
}

impl Sub for f32 {
  fn sub(self, other: f32) -> f32 {
    ?primitive
  }
}

impl Mul for f32 {
  fn mul(self, other: f32) -> f32 {
    ?primitive
  }
}

impl Div for f32 {
  fn div(self, other: f32) -> f32 {
    ?primitive
  }
}

impl Neg for f32 {
  fn neg(self) -> f32 {
    ?primitive
  }
}

impl Ord for f32 {
  fn lt(self, other: f32) -> Bool {
    ?primitive
  }
  fn le(self, other: f32) -> Bool {
    ?primitive
  }
  fn gt(self, other: f32) -> Bool {
    ?primitive
  }
  fn ge(self, other: f32) -> Bool {
    ?primitive
  }
}

impl f32 {
  /// The smaller of two.
  pub fn min(self, _other: f32) -> f32 {
    ?primitive
  }
  /// The larger of two.
  pub fn max(self, _other: f32) -> f32 {
    ?primitive
  }
}

impl Add for f64 {
  fn add(self, other: f64) -> f64 {
    ?primitive
  }
}

impl Sub for f64 {
  fn sub(self, other: f64) -> f64 {
    ?primitive
  }
}

impl Mul for f64 {
  fn mul(self, other: f64) -> f64 {
    ?primitive
  }
}

impl Div for f64 {
  fn div(self, other: f64) -> f64 {
    ?primitive
  }
}

impl Neg for f64 {
  fn neg(self) -> f64 {
    ?primitive
  }
}

impl Ord for f64 {
  fn lt(self, other: f64) -> Bool {
    ?primitive
  }
  fn le(self, other: f64) -> Bool {
    ?primitive
  }
  fn gt(self, other: f64) -> Bool {
    ?primitive
  }
  fn ge(self, other: f64) -> Bool {
    ?primitive
  }
}

impl f64 {
  /// The smaller of two.
  pub fn min(self, _other: f64) -> f64 {
    ?primitive
  }
  /// The larger of two.
  pub fn max(self, _other: f64) -> f64 {
    ?primitive
  }
}

impl Add for s8 {
  fn add(self, other: s8) -> s8 {
    ?primitive
  }
}

impl Sub for s8 {
  fn sub(self, other: s8) -> s8 {
    ?primitive
  }
}

impl Mul for s8 {
  fn mul(self, other: s8) -> s8 {
    ?primitive
  }
}

impl Div for s8 {
  fn div(self, other: s8) -> s8 {
    ?primitive
  }
}

impl Rem for s8 {
  fn rem(self, other: s8) -> s8 {
    ?primitive
  }
}

impl Pow for s8 {
  fn pow(self, other: s8) -> s8 {
    ?primitive
  }
}

impl BitAnd for s8 {
  fn bit_and(self, other: s8) -> s8 {
    ?primitive
  }
}

impl BitOr for s8 {
  fn bit_or(self, other: s8) -> s8 {
    ?primitive
  }
}

impl BitXor for s8 {
  fn bit_xor(self, other: s8) -> s8 {
    ?primitive
  }
}

impl Shl for s8 {
  fn shl(self, other: s8) -> s8 {
    ?primitive
  }
}

impl Shr for s8 {
  fn shr(self, other: s8) -> s8 {
    ?primitive
  }
}

impl Neg for s8 {
  fn neg(self) -> s8 {
    ?primitive
  }
}

impl Ord for s8 {
  fn lt(self, other: s8) -> Bool {
    ?primitive
  }
  fn le(self, other: s8) -> Bool {
    ?primitive
  }
  fn gt(self, other: s8) -> Bool {
    ?primitive
  }
  fn ge(self, other: s8) -> Bool {
    ?primitive
  }
}

impl s8 {
  /// `+` that keeps the low bits of a result out of range.
  pub fn wrapping_add(self, _other: s8) -> s8 {
    ?primitive
  }
  /// `-` that keeps the low bits of a result out of range.
  pub fn wrapping_sub(self, _other: s8) -> s8 {
    ?primitive
  }
  /// `*` that keeps the low bits of a result out of range.
  pub fn wrapping_mul(self, _other: s8) -> s8 {
    ?primitive
  }
  /// The smaller of two.
  pub fn min(self, _other: s8) -> s8 {
    ?primitive
  }
  /// The larger of two.
  pub fn max(self, _other: s8) -> s8 {
    ?primitive
  }
}

impl Add for u8 {
  fn add(self, other: u8) -> u8 {
    ?primitive
  }
}

impl Sub for u8 {
  fn sub(self, other: u8) -> u8 {
    ?primitive
  }
}

impl Mul for u8 {
  fn mul(self, other: u8) -> u8 {
    ?primitive
  }
}

impl Div for u8 {
  fn div(self, other: u8) -> u8 {
    ?primitive
  }
}

impl Rem for u8 {
  fn rem(self, other: u8) -> u8 {
    ?primitive
  }
}

impl Pow for u8 {
  fn pow(self, other: u8) -> u8 {
    ?primitive
  }
}

impl BitAnd for u8 {
  fn bit_and(self, other: u8) -> u8 {
    ?primitive
  }
}

impl BitOr for u8 {
  fn bit_or(self, other: u8) -> u8 {
    ?primitive
  }
}

impl BitXor for u8 {
  fn bit_xor(self, other: u8) -> u8 {
    ?primitive
  }
}

impl Shl for u8 {
  fn shl(self, other: u8) -> u8 {
    ?primitive
  }
}

impl Shr for u8 {
  fn shr(self, other: u8) -> u8 {
    ?primitive
  }
}

impl Ord for u8 {
  fn lt(self, other: u8) -> Bool {
    ?primitive
  }
  fn le(self, other: u8) -> Bool {
    ?primitive
  }
  fn gt(self, other: u8) -> Bool {
    ?primitive
  }
  fn ge(self, other: u8) -> Bool {
    ?primitive
  }
}

impl u8 {
  /// `+` that keeps the low bits of a result out of range.
  pub fn wrapping_add(self, _other: u8) -> u8 {
    ?primitive
  }
  /// `-` that keeps the low bits of a result out of range.
  pub fn wrapping_sub(self, _other: u8) -> u8 {
    ?primitive
  }
  /// `*` that keeps the low bits of a result out of range.
  pub fn wrapping_mul(self, _other: u8) -> u8 {
    ?primitive
  }
  /// The smaller of two.
  pub fn min(self, _other: u8) -> u8 {
    ?primitive
  }
  /// The larger of two.
  pub fn max(self, _other: u8) -> u8 {
    ?primitive
  }
}

impl Add for s16 {
  fn add(self, other: s16) -> s16 {
    ?primitive
  }
}

impl Sub for s16 {
  fn sub(self, other: s16) -> s16 {
    ?primitive
  }
}

impl Mul for s16 {
  fn mul(self, other: s16) -> s16 {
    ?primitive
  }
}

impl Div for s16 {
  fn div(self, other: s16) -> s16 {
    ?primitive
  }
}

impl Rem for s16 {
  fn rem(self, other: s16) -> s16 {
    ?primitive
  }
}

impl Pow for s16 {
  fn pow(self, other: s16) -> s16 {
    ?primitive
  }
}

impl BitAnd for s16 {
  fn bit_and(self, other: s16) -> s16 {
    ?primitive
  }
}

impl BitOr for s16 {
  fn bit_or(self, other: s16) -> s16 {
    ?primitive
  }
}

impl BitXor for s16 {
  fn bit_xor(self, other: s16) -> s16 {
    ?primitive
  }
}

impl Shl for s16 {
  fn shl(self, other: s16) -> s16 {
    ?primitive
  }
}

impl Shr for s16 {
  fn shr(self, other: s16) -> s16 {
    ?primitive
  }
}

impl Neg for s16 {
  fn neg(self) -> s16 {
    ?primitive
  }
}

impl Ord for s16 {
  fn lt(self, other: s16) -> Bool {
    ?primitive
  }
  fn le(self, other: s16) -> Bool {
    ?primitive
  }
  fn gt(self, other: s16) -> Bool {
    ?primitive
  }
  fn ge(self, other: s16) -> Bool {
    ?primitive
  }
}

impl s16 {
  /// `+` that keeps the low bits of a result out of range.
  pub fn wrapping_add(self, _other: s16) -> s16 {
    ?primitive
  }
  /// `-` that keeps the low bits of a result out of range.
  pub fn wrapping_sub(self, _other: s16) -> s16 {
    ?primitive
  }
  /// `*` that keeps the low bits of a result out of range.
  pub fn wrapping_mul(self, _other: s16) -> s16 {
    ?primitive
  }
  /// The smaller of two.
  pub fn min(self, _other: s16) -> s16 {
    ?primitive
  }
  /// The larger of two.
  pub fn max(self, _other: s16) -> s16 {
    ?primitive
  }
}

impl Add for u16 {
  fn add(self, other: u16) -> u16 {
    ?primitive
  }
}

impl Sub for u16 {
  fn sub(self, other: u16) -> u16 {
    ?primitive
  }
}

impl Mul for u16 {
  fn mul(self, other: u16) -> u16 {
    ?primitive
  }
}

impl Div for u16 {
  fn div(self, other: u16) -> u16 {
    ?primitive
  }
}

impl Rem for u16 {
  fn rem(self, other: u16) -> u16 {
    ?primitive
  }
}

impl Pow for u16 {
  fn pow(self, other: u16) -> u16 {
    ?primitive
  }
}

impl BitAnd for u16 {
  fn bit_and(self, other: u16) -> u16 {
    ?primitive
  }
}

impl BitOr for u16 {
  fn bit_or(self, other: u16) -> u16 {
    ?primitive
  }
}

impl BitXor for u16 {
  fn bit_xor(self, other: u16) -> u16 {
    ?primitive
  }
}

impl Shl for u16 {
  fn shl(self, other: u16) -> u16 {
    ?primitive
  }
}

impl Shr for u16 {
  fn shr(self, other: u16) -> u16 {
    ?primitive
  }
}

impl Ord for u16 {
  fn lt(self, other: u16) -> Bool {
    ?primitive
  }
  fn le(self, other: u16) -> Bool {
    ?primitive
  }
  fn gt(self, other: u16) -> Bool {
    ?primitive
  }
  fn ge(self, other: u16) -> Bool {
    ?primitive
  }
}

impl u16 {
  /// `+` that keeps the low bits of a result out of range.
  pub fn wrapping_add(self, _other: u16) -> u16 {
    ?primitive
  }
  /// `-` that keeps the low bits of a result out of range.
  pub fn wrapping_sub(self, _other: u16) -> u16 {
    ?primitive
  }
  /// `*` that keeps the low bits of a result out of range.
  pub fn wrapping_mul(self, _other: u16) -> u16 {
    ?primitive
  }
  /// The smaller of two.
  pub fn min(self, _other: u16) -> u16 {
    ?primitive
  }
  /// The larger of two.
  pub fn max(self, _other: u16) -> u16 {
    ?primitive
  }
}

impl Add for s32 {
  fn add(self, other: s32) -> s32 {
    ?primitive
  }
}

impl Sub for s32 {
  fn sub(self, other: s32) -> s32 {
    ?primitive
  }
}

impl Mul for s32 {
  fn mul(self, other: s32) -> s32 {
    ?primitive
  }
}

impl Div for s32 {
  fn div(self, other: s32) -> s32 {
    ?primitive
  }
}

impl Rem for s32 {
  fn rem(self, other: s32) -> s32 {
    ?primitive
  }
}

impl Pow for s32 {
  fn pow(self, other: s32) -> s32 {
    ?primitive
  }
}

impl BitAnd for s32 {
  fn bit_and(self, other: s32) -> s32 {
    ?primitive
  }
}

impl BitOr for s32 {
  fn bit_or(self, other: s32) -> s32 {
    ?primitive
  }
}

impl BitXor for s32 {
  fn bit_xor(self, other: s32) -> s32 {
    ?primitive
  }
}

impl Shl for s32 {
  fn shl(self, other: s32) -> s32 {
    ?primitive
  }
}

impl Shr for s32 {
  fn shr(self, other: s32) -> s32 {
    ?primitive
  }
}

impl Neg for s32 {
  fn neg(self) -> s32 {
    ?primitive
  }
}

impl Ord for s32 {
  fn lt(self, other: s32) -> Bool {
    ?primitive
  }
  fn le(self, other: s32) -> Bool {
    ?primitive
  }
  fn gt(self, other: s32) -> Bool {
    ?primitive
  }
  fn ge(self, other: s32) -> Bool {
    ?primitive
  }
}

impl s32 {
  /// `+` that keeps the low bits of a result out of range.
  pub fn wrapping_add(self, _other: s32) -> s32 {
    ?primitive
  }
  /// `-` that keeps the low bits of a result out of range.
  pub fn wrapping_sub(self, _other: s32) -> s32 {
    ?primitive
  }
  /// `*` that keeps the low bits of a result out of range.
  pub fn wrapping_mul(self, _other: s32) -> s32 {
    ?primitive
  }
  /// The smaller of two.
  pub fn min(self, _other: s32) -> s32 {
    ?primitive
  }
  /// The larger of two.
  pub fn max(self, _other: s32) -> s32 {
    ?primitive
  }
}

impl Add for u32 {
  fn add(self, other: u32) -> u32 {
    ?primitive
  }
}

impl Sub for u32 {
  fn sub(self, other: u32) -> u32 {
    ?primitive
  }
}

impl Mul for u32 {
  fn mul(self, other: u32) -> u32 {
    ?primitive
  }
}

impl Div for u32 {
  fn div(self, other: u32) -> u32 {
    ?primitive
  }
}

impl Rem for u32 {
  fn rem(self, other: u32) -> u32 {
    ?primitive
  }
}

impl Pow for u32 {
  fn pow(self, other: u32) -> u32 {
    ?primitive
  }
}

impl BitAnd for u32 {
  fn bit_and(self, other: u32) -> u32 {
    ?primitive
  }
}

impl BitOr for u32 {
  fn bit_or(self, other: u32) -> u32 {
    ?primitive
  }
}

impl BitXor for u32 {
  fn bit_xor(self, other: u32) -> u32 {
    ?primitive
  }
}

impl Shl for u32 {
  fn shl(self, other: u32) -> u32 {
    ?primitive
  }
}

impl Shr for u32 {
  fn shr(self, other: u32) -> u32 {
    ?primitive
  }
}

impl Ord for u32 {
  fn lt(self, other: u32) -> Bool {
    ?primitive
  }
  fn le(self, other: u32) -> Bool {
    ?primitive
  }
  fn gt(self, other: u32) -> Bool {
    ?primitive
  }
  fn ge(self, other: u32) -> Bool {
    ?primitive
  }
}

impl u32 {
  /// `+` that keeps the low bits of a result out of range.
  pub fn wrapping_add(self, _other: u32) -> u32 {
    ?primitive
  }
  /// `-` that keeps the low bits of a result out of range.
  pub fn wrapping_sub(self, _other: u32) -> u32 {
    ?primitive
  }
  /// `*` that keeps the low bits of a result out of range.
  pub fn wrapping_mul(self, _other: u32) -> u32 {
    ?primitive
  }
  /// The smaller of two.
  pub fn min(self, _other: u32) -> u32 {
    ?primitive
  }
  /// The larger of two.
  pub fn max(self, _other: u32) -> u32 {
    ?primitive
  }
}

impl Add for s64 {
  fn add(self, other: s64) -> s64 {
    ?primitive
  }
}

impl Sub for s64 {
  fn sub(self, other: s64) -> s64 {
    ?primitive
  }
}

impl Mul for s64 {
  fn mul(self, other: s64) -> s64 {
    ?primitive
  }
}

impl Div for s64 {
  fn div(self, other: s64) -> s64 {
    ?primitive
  }
}

impl Rem for s64 {
  fn rem(self, other: s64) -> s64 {
    ?primitive
  }
}

impl Pow for s64 {
  fn pow(self, other: s64) -> s64 {
    ?primitive
  }
}

impl BitAnd for s64 {
  fn bit_and(self, other: s64) -> s64 {
    ?primitive
  }
}

impl BitOr for s64 {
  fn bit_or(self, other: s64) -> s64 {
    ?primitive
  }
}

impl BitXor for s64 {
  fn bit_xor(self, other: s64) -> s64 {
    ?primitive
  }
}

impl Shl for s64 {
  fn shl(self, other: s64) -> s64 {
    ?primitive
  }
}

impl Shr for s64 {
  fn shr(self, other: s64) -> s64 {
    ?primitive
  }
}

impl Neg for s64 {
  fn neg(self) -> s64 {
    ?primitive
  }
}

impl Ord for s64 {
  fn lt(self, other: s64) -> Bool {
    ?primitive
  }
  fn le(self, other: s64) -> Bool {
    ?primitive
  }
  fn gt(self, other: s64) -> Bool {
    ?primitive
  }
  fn ge(self, other: s64) -> Bool {
    ?primitive
  }
}

impl s64 {
  /// `+` that keeps the low bits of a result out of range.
  pub fn wrapping_add(self, _other: s64) -> s64 {
    ?primitive
  }
  /// `-` that keeps the low bits of a result out of range.
  pub fn wrapping_sub(self, _other: s64) -> s64 {
    ?primitive
  }
  /// `*` that keeps the low bits of a result out of range.
  pub fn wrapping_mul(self, _other: s64) -> s64 {
    ?primitive
  }
  /// The smaller of two.
  pub fn min(self, _other: s64) -> s64 {
    ?primitive
  }
  /// The larger of two.
  pub fn max(self, _other: s64) -> s64 {
    ?primitive
  }
}

impl Add for u64 {
  fn add(self, other: u64) -> u64 {
    ?primitive
  }
}

impl Sub for u64 {
  fn sub(self, other: u64) -> u64 {
    ?primitive
  }
}

impl Mul for u64 {
  fn mul(self, other: u64) -> u64 {
    ?primitive
  }
}

impl Div for u64 {
  fn div(self, other: u64) -> u64 {
    ?primitive
  }
}

impl Rem for u64 {
  fn rem(self, other: u64) -> u64 {
    ?primitive
  }
}

impl Pow for u64 {
  fn pow(self, other: u64) -> u64 {
    ?primitive
  }
}

impl BitAnd for u64 {
  fn bit_and(self, other: u64) -> u64 {
    ?primitive
  }
}

impl BitOr for u64 {
  fn bit_or(self, other: u64) -> u64 {
    ?primitive
  }
}

impl BitXor for u64 {
  fn bit_xor(self, other: u64) -> u64 {
    ?primitive
  }
}

impl Shl for u64 {
  fn shl(self, other: u64) -> u64 {
    ?primitive
  }
}

impl Shr for u64 {
  fn shr(self, other: u64) -> u64 {
    ?primitive
  }
}

impl Ord for u64 {
  fn lt(self, other: u64) -> Bool {
    ?primitive
  }
  fn le(self, other: u64) -> Bool {
    ?primitive
  }
  fn gt(self, other: u64) -> Bool {
    ?primitive
  }
  fn ge(self, other: u64) -> Bool {
    ?primitive
  }
}

impl u64 {
  /// `+` that keeps the low bits of a result out of range.
  pub fn wrapping_add(self, _other: u64) -> u64 {
    ?primitive
  }
  /// `-` that keeps the low bits of a result out of range.
  pub fn wrapping_sub(self, _other: u64) -> u64 {
    ?primitive
  }
  /// `*` that keeps the low bits of a result out of range.
  pub fn wrapping_mul(self, _other: u64) -> u64 {
    ?primitive
  }
  /// The smaller of two.
  pub fn min(self, _other: u64) -> u64 {
    ?primitive
  }
  /// The larger of two.
  pub fn max(self, _other: u64) -> u64 {
    ?primitive
  }
}

impl Conversion[u8, Result[s8, OutOfRange]] for s8 {
  fn convert(_value: u8) -> Result[s8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s16, Result[s8, OutOfRange]] for s8 {
  fn convert(_value: s16) -> Result[s8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u16, Result[s8, OutOfRange]] for s8 {
  fn convert(_value: u16) -> Result[s8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s32, Result[s8, OutOfRange]] for s8 {
  fn convert(_value: s32) -> Result[s8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u32, Result[s8, OutOfRange]] for s8 {
  fn convert(_value: u32) -> Result[s8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s64, Result[s8, OutOfRange]] for s8 {
  fn convert(_value: s64) -> Result[s8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u64, Result[s8, OutOfRange]] for s8 {
  fn convert(_value: u64) -> Result[s8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[Int, Result[s8, OutOfRange]] for s8 {
  fn convert(_value: Int) -> Result[s8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s8, Int] for Int {
  fn convert(_value: s8) -> Int {
    ?primitive
  }
}

impl Conversion[s8, f64] for f64 {
  fn convert(_value: s8) -> f64 {
    ?primitive
  }
}

impl Conversion[s8, Real] for Real {
  fn convert(_value: s8) -> Real {
    ?primitive
  }
}

impl Conversion[s8, Result[u8, OutOfRange]] for u8 {
  fn convert(_value: s8) -> Result[u8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s16, Result[u8, OutOfRange]] for u8 {
  fn convert(_value: s16) -> Result[u8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u16, Result[u8, OutOfRange]] for u8 {
  fn convert(_value: u16) -> Result[u8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s32, Result[u8, OutOfRange]] for u8 {
  fn convert(_value: s32) -> Result[u8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u32, Result[u8, OutOfRange]] for u8 {
  fn convert(_value: u32) -> Result[u8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s64, Result[u8, OutOfRange]] for u8 {
  fn convert(_value: s64) -> Result[u8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u64, Result[u8, OutOfRange]] for u8 {
  fn convert(_value: u64) -> Result[u8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[Int, Result[u8, OutOfRange]] for u8 {
  fn convert(_value: Int) -> Result[u8, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u8, Int] for Int {
  fn convert(_value: u8) -> Int {
    ?primitive
  }
}

impl Conversion[u8, f64] for f64 {
  fn convert(_value: u8) -> f64 {
    ?primitive
  }
}

impl Conversion[u8, Real] for Real {
  fn convert(_value: u8) -> Real {
    ?primitive
  }
}

impl Conversion[s8, s16] for s16 {
  fn convert(_value: s8) -> s16 {
    ?primitive
  }
}

impl Conversion[u8, s16] for s16 {
  fn convert(_value: u8) -> s16 {
    ?primitive
  }
}

impl Conversion[u16, Result[s16, OutOfRange]] for s16 {
  fn convert(_value: u16) -> Result[s16, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s32, Result[s16, OutOfRange]] for s16 {
  fn convert(_value: s32) -> Result[s16, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u32, Result[s16, OutOfRange]] for s16 {
  fn convert(_value: u32) -> Result[s16, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s64, Result[s16, OutOfRange]] for s16 {
  fn convert(_value: s64) -> Result[s16, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u64, Result[s16, OutOfRange]] for s16 {
  fn convert(_value: u64) -> Result[s16, OutOfRange] {
    ?primitive
  }
}

impl Conversion[Int, Result[s16, OutOfRange]] for s16 {
  fn convert(_value: Int) -> Result[s16, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s16, Int] for Int {
  fn convert(_value: s16) -> Int {
    ?primitive
  }
}

impl Conversion[s16, f64] for f64 {
  fn convert(_value: s16) -> f64 {
    ?primitive
  }
}

impl Conversion[s16, Real] for Real {
  fn convert(_value: s16) -> Real {
    ?primitive
  }
}

impl Conversion[s8, Result[u16, OutOfRange]] for u16 {
  fn convert(_value: s8) -> Result[u16, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u8, u16] for u16 {
  fn convert(_value: u8) -> u16 {
    ?primitive
  }
}

impl Conversion[s16, Result[u16, OutOfRange]] for u16 {
  fn convert(_value: s16) -> Result[u16, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s32, Result[u16, OutOfRange]] for u16 {
  fn convert(_value: s32) -> Result[u16, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u32, Result[u16, OutOfRange]] for u16 {
  fn convert(_value: u32) -> Result[u16, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s64, Result[u16, OutOfRange]] for u16 {
  fn convert(_value: s64) -> Result[u16, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u64, Result[u16, OutOfRange]] for u16 {
  fn convert(_value: u64) -> Result[u16, OutOfRange] {
    ?primitive
  }
}

impl Conversion[Int, Result[u16, OutOfRange]] for u16 {
  fn convert(_value: Int) -> Result[u16, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u16, Int] for Int {
  fn convert(_value: u16) -> Int {
    ?primitive
  }
}

impl Conversion[u16, f64] for f64 {
  fn convert(_value: u16) -> f64 {
    ?primitive
  }
}

impl Conversion[u16, Real] for Real {
  fn convert(_value: u16) -> Real {
    ?primitive
  }
}

impl Conversion[s8, s32] for s32 {
  fn convert(_value: s8) -> s32 {
    ?primitive
  }
}

impl Conversion[u8, s32] for s32 {
  fn convert(_value: u8) -> s32 {
    ?primitive
  }
}

impl Conversion[s16, s32] for s32 {
  fn convert(_value: s16) -> s32 {
    ?primitive
  }
}

impl Conversion[u16, s32] for s32 {
  fn convert(_value: u16) -> s32 {
    ?primitive
  }
}

impl Conversion[u32, Result[s32, OutOfRange]] for s32 {
  fn convert(_value: u32) -> Result[s32, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s64, Result[s32, OutOfRange]] for s32 {
  fn convert(_value: s64) -> Result[s32, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u64, Result[s32, OutOfRange]] for s32 {
  fn convert(_value: u64) -> Result[s32, OutOfRange] {
    ?primitive
  }
}

impl Conversion[Int, Result[s32, OutOfRange]] for s32 {
  fn convert(_value: Int) -> Result[s32, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s32, Int] for Int {
  fn convert(_value: s32) -> Int {
    ?primitive
  }
}

impl Conversion[s32, f64] for f64 {
  fn convert(_value: s32) -> f64 {
    ?primitive
  }
}

impl Conversion[s32, Real] for Real {
  fn convert(_value: s32) -> Real {
    ?primitive
  }
}

impl Conversion[s8, Result[u32, OutOfRange]] for u32 {
  fn convert(_value: s8) -> Result[u32, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u8, u32] for u32 {
  fn convert(_value: u8) -> u32 {
    ?primitive
  }
}

impl Conversion[s16, Result[u32, OutOfRange]] for u32 {
  fn convert(_value: s16) -> Result[u32, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u16, u32] for u32 {
  fn convert(_value: u16) -> u32 {
    ?primitive
  }
}

impl Conversion[s32, Result[u32, OutOfRange]] for u32 {
  fn convert(_value: s32) -> Result[u32, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s64, Result[u32, OutOfRange]] for u32 {
  fn convert(_value: s64) -> Result[u32, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u64, Result[u32, OutOfRange]] for u32 {
  fn convert(_value: u64) -> Result[u32, OutOfRange] {
    ?primitive
  }
}

impl Conversion[Int, Result[u32, OutOfRange]] for u32 {
  fn convert(_value: Int) -> Result[u32, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u32, Int] for Int {
  fn convert(_value: u32) -> Int {
    ?primitive
  }
}

impl Conversion[u32, f64] for f64 {
  fn convert(_value: u32) -> f64 {
    ?primitive
  }
}

impl Conversion[u32, Real] for Real {
  fn convert(_value: u32) -> Real {
    ?primitive
  }
}

impl Conversion[s8, s64] for s64 {
  fn convert(_value: s8) -> s64 {
    ?primitive
  }
}

impl Conversion[u8, s64] for s64 {
  fn convert(_value: u8) -> s64 {
    ?primitive
  }
}

impl Conversion[s16, s64] for s64 {
  fn convert(_value: s16) -> s64 {
    ?primitive
  }
}

impl Conversion[u16, s64] for s64 {
  fn convert(_value: u16) -> s64 {
    ?primitive
  }
}

impl Conversion[s32, s64] for s64 {
  fn convert(_value: s32) -> s64 {
    ?primitive
  }
}

impl Conversion[u32, s64] for s64 {
  fn convert(_value: u32) -> s64 {
    ?primitive
  }
}

impl Conversion[u64, Result[s64, OutOfRange]] for s64 {
  fn convert(_value: u64) -> Result[s64, OutOfRange] {
    ?primitive
  }
}

impl Conversion[Int, Result[s64, OutOfRange]] for s64 {
  fn convert(_value: Int) -> Result[s64, OutOfRange] {
    ?primitive
  }
}

impl Conversion[s64, Int] for Int {
  fn convert(_value: s64) -> Int {
    ?primitive
  }
}

impl Conversion[s64, f64] for f64 {
  fn convert(_value: s64) -> f64 {
    ?primitive
  }
}

impl Conversion[s64, Real] for Real {
  fn convert(_value: s64) -> Real {
    ?primitive
  }
}

impl Conversion[s8, Result[u64, OutOfRange]] for u64 {
  fn convert(_value: s8) -> Result[u64, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u8, u64] for u64 {
  fn convert(_value: u8) -> u64 {
    ?primitive
  }
}

impl Conversion[s16, Result[u64, OutOfRange]] for u64 {
  fn convert(_value: s16) -> Result[u64, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u16, u64] for u64 {
  fn convert(_value: u16) -> u64 {
    ?primitive
  }
}

impl Conversion[s32, Result[u64, OutOfRange]] for u64 {
  fn convert(_value: s32) -> Result[u64, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u32, u64] for u64 {
  fn convert(_value: u32) -> u64 {
    ?primitive
  }
}

impl Conversion[s64, Result[u64, OutOfRange]] for u64 {
  fn convert(_value: s64) -> Result[u64, OutOfRange] {
    ?primitive
  }
}

impl Conversion[Int, Result[u64, OutOfRange]] for u64 {
  fn convert(_value: Int) -> Result[u64, OutOfRange] {
    ?primitive
  }
}

impl Conversion[u64, Int] for Int {
  fn convert(_value: u64) -> Int {
    ?primitive
  }
}

impl Conversion[u64, f64] for f64 {
  fn convert(_value: u64) -> f64 {
    ?primitive
  }
}

impl Conversion[u64, Real] for Real {
  fn convert(_value: u64) -> Real {
    ?primitive
  }
}

impl Conversion[Int, f64] for f64 {
  fn convert(_value: Int) -> f64 {
    ?primitive
  }
}

impl Conversion[Int, Real] for Real {
  fn convert(_value: Int) -> Real {
    ?primitive
  }
}

impl Conversion[Real, Result[Int, OutOfRange]] for Int {
  fn convert(_value: Real) -> Result[Int, OutOfRange] {
    ?primitive
  }
}

impl Conversion[f64, Result[Int, OutOfRange]] for Int {
  fn convert(_value: f64) -> Result[Int, OutOfRange] {
    ?primitive
  }
}

impl Conversion[f32, f64] for f64 {
  fn convert(_value: f32) -> f64 {
    ?primitive
  }
}

impl Conversion[f64, Result[f32, OutOfRange]] for f32 {
  fn convert(_value: f64) -> Result[f32, OutOfRange] {
    ?primitive
  }
}

impl Conversion[f64, Real] for Real {
  fn convert(_value: f64) -> Real {
    ?primitive
  }
}

impl Conversion[f32, Real] for Real {
  fn convert(_value: f32) -> Real {
    ?primitive
  }
}

impl Conversion[Real, f64] for f64 {
  fn convert(_value: Real) -> f64 {
    ?primitive
  }
}

impl Conversion[Real, Result[f32, OutOfRange]] for f32 {
  fn convert(_value: Real) -> Result[f32, OutOfRange] {
    ?primitive
  }
}

impl Eq for Int {
  fn eq(self, other: Int) -> Bool {
    ?primitive
  }
}

impl Eq for s8 {
  fn eq(self, other: s8) -> Bool {
    ?primitive
  }
}

impl Eq for u8 {
  fn eq(self, other: u8) -> Bool {
    ?primitive
  }
}

impl Eq for s16 {
  fn eq(self, other: s16) -> Bool {
    ?primitive
  }
}

impl Eq for u16 {
  fn eq(self, other: u16) -> Bool {
    ?primitive
  }
}

impl Eq for s32 {
  fn eq(self, other: s32) -> Bool {
    ?primitive
  }
}

impl Eq for u32 {
  fn eq(self, other: u32) -> Bool {
    ?primitive
  }
}

impl Eq for s64 {
  fn eq(self, other: s64) -> Bool {
    ?primitive
  }
}

impl Eq for u64 {
  fn eq(self, other: u64) -> Bool {
    ?primitive
  }
}
