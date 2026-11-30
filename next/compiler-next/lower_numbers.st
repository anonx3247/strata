//! The integers' primitives: what each of core's `?primitive` integer operations lowers to, a call of the C runtime that checks the type's range.

/// An integer type: its width in width and whether it is signed (1) or not (0). `Int` is held in 64 width until it has any size.
pub type IntegerKind = { pub width: Int, pub signed: Int }

/// The integer type core names `name`.
pub fn integer_kind(_name: String) -> IntegerKind? {
  if _name == "Int" || _name == "s64" {
    Some(IntegerKind { width: 64, signed: 1 })
  } else if _name == "u64" {
    Some(IntegerKind { width: 64, signed: 0 })
  } else if _name == "s32" {
    Some(IntegerKind { width: 32, signed: 1 })
  } else if _name == "u32" {
    Some(IntegerKind { width: 32, signed: 0 })
  } else if _name == "s16" {
    Some(IntegerKind { width: 16, signed: 1 })
  } else if _name == "u16" {
    Some(IntegerKind { width: 16, signed: 0 })
  } else if _name == "s8" {
    Some(IntegerKind { width: 8, signed: 1 })
  } else if _name == "u8" {
    Some(IntegerKind { width: 8, signed: 0 })
  } else {
    None
  }
}

pub type IntegerCall =
  /// A call of the runtime's `symbol` with the operands, swapped or not, then `constants`.
  | RuntimeCall { pub symbol: String, pub swapped: Bool, pub constants: List[Int] }
  /// The operand itself: a conversion every value fits.
  | SameWord
  /// A conversion that gives `Ok` of the operand when it fits the type, and `Err(OutOfRange)` otherwise.
  | CheckedConversion { pub from_signed: Int, pub width: Int, pub signed: Int }

fn sized(_symbol: String, _kind: IntegerKind) -> IntegerCall? {
  Some(RuntimeCall { symbol: _symbol, swapped: false, constants: [_kind.width, _kind.signed] })
}

fn compared(_symbol: String, _swapped: Bool, _kind: IntegerKind) -> IntegerCall? {
  Some(RuntimeCall { symbol: _symbol, swapped: _swapped, constants: [_kind.signed] })
}

fn plain(_symbol: String) -> IntegerCall? {
  Some(RuntimeCall { symbol: _symbol, swapped: false, constants: [] })
}

/// What the primitive named `name` lowers to, when it is one of the integers': `Add.s64.add`, `.u8.wrapping_add`, `Conversion.u8.s8.Result.convert`.
pub fn integer_primitive(_name: String) -> IntegerCall? {
  parts := _name.split(".")
  if parts.len() == 5 {
    from := integer_kind(parts.get(1) or "")?
    to := integer_kind(parts.get(2) or "")?
    return if (parts.get(3) or "") == "Result" {
      Some(CheckedConversion { from_signed: from.signed, width: to.width, signed: to.signed })
    } else {
      Some(SameWord)
    }
  }
  if parts.len() != 3 {
    return None
  }
  kind := integer_kind(parts.get(1) or "")?
  method := parts.get(2) or ""
  if method == "add" {
    sized("strata_integer_add", kind)
  } else if method == "sub" {
    sized("strata_integer_sub", kind)
  } else if method == "mul" {
    sized("strata_integer_mul", kind)
  } else if method == "div" {
    sized("strata_integer_div", kind)
  } else if method == "rem" {
    sized("strata_integer_rem", kind)
  } else if method == "pow" {
    sized("strata_integer_pow", kind)
  } else if method == "neg" {
    sized("strata_integer_neg", kind)
  } else if method == "shl" {
    sized("strata_integer_shl", kind)
  } else if method == "shr" {
    sized("strata_integer_shr", kind)
  } else if method == "abs" {
    sized("strata_integer_abs", kind)
  } else if method == "wrapping_add" {
    sized("strata_integer_wrapping_add", kind)
  } else if method == "wrapping_sub" {
    sized("strata_integer_wrapping_sub", kind)
  } else if method == "wrapping_mul" {
    sized("strata_integer_wrapping_mul", kind)
  } else if method == "bit_and" {
    plain("strata_integer_and")
  } else if method == "bit_or" {
    plain("strata_integer_or")
  } else if method == "bit_xor" {
    plain("strata_integer_xor")
  } else if method == "eq" {
    plain("strata_equal_words")
  } else if method == "lt" {
    compared("strata_integer_less", false, kind)
  } else if method == "le" {
    compared("strata_integer_less_or_equal", false, kind)
  } else if method == "gt" {
    compared("strata_integer_less", true, kind)
  } else if method == "ge" {
    compared("strata_integer_less_or_equal", true, kind)
  } else if method == "min" {
    compared("strata_integer_min", false, kind)
  } else if method == "max" {
    compared("strata_integer_max", false, kind)
  } else {
    None
  }
}
