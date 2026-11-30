//! The machine integers, their arithmetic and the conversions between them (SPEC.md 12.4).
//! Interim: each operation is a `?primitive`, which the backend gives.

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

/// What a conversion gives for a value its target type doesn't hold.
pub type ConversionError =
  | OutOfRange

/// `s64(x)`, `u8(x)`: the conversion to `Self` from `Source`. `Output` is `Self` when every `Source` fits, and `Result[Self, OutOfRange]` otherwise.
pub trait Conversion[Source, Output] {
  fn convert(_value: Source) -> Output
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
