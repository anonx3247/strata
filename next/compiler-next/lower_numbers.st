//! The integers' primitives: what each of core's `?primitive` integer operations lowers to, a call of the C runtime that checks the type's range.

/// A machine integer type: its width in bits and whether it is signed (1) or not (0).
pub type IntegerKind = { pub width: Int, pub signed: Int }

/// The machine integer type core names `name`. `Int` is none: it has any size, and the runtime holds it its own way.
pub fn integer_kind(_name: String) -> Option[IntegerKind] {
  if _name == "s64" {
    IntegerKind { width: 64, signed: 1 }
  } else if _name == "u64" {
    IntegerKind { width: 64, signed: 0 }
  } else if _name == "s32" {
    IntegerKind { width: 32, signed: 1 }
  } else if _name == "u32" {
    IntegerKind { width: 32, signed: 0 }
  } else if _name == "s16" {
    IntegerKind { width: 16, signed: 1 }
  } else if _name == "u16" {
    IntegerKind { width: 16, signed: 0 }
  } else if _name == "s8" {
    IntegerKind { width: 8, signed: 1 }
  } else if _name == "u8" {
    IntegerKind { width: 8, signed: 0 }
  } else {
    None
  }
}

pub type IntegerCall =
  /// A call of the runtime's `symbol` with the operands, swapped or not, then `constants`.
  | RuntimeCall {
    pub symbol: String,
    pub swapped: Bool,
    pub constants: List[Int],
  }
  /// The operand itself: a conversion every value fits.
  | SameWord
  /// A conversion that gives `Ok` of the operand when it fits the type, and `Err(OutOfRange)` otherwise.
  | CheckedConversion { pub from_signed: Int, pub width: Int, pub signed: Int }
  /// A conversion from `Int` that gives `Ok` of the operand's word when it fits the type, and `Err(OutOfRange)` otherwise.
  | CheckedFromInt { pub width: Int, pub signed: Int }

fn sized(symbol: String, kind: IntegerKind) -> Option[IntegerCall] {
  RuntimeCall { symbol, swapped: false, constants: [kind.width, kind.signed] }
}

fn compared(
  symbol: String,
  swapped: Bool,
  kind: IntegerKind,
) -> Option[IntegerCall] {
  RuntimeCall { symbol, swapped, constants: [kind.signed] }
}

fn plain(_symbol: String) -> Option[IntegerCall] {
  RuntimeCall { symbol: _symbol, swapped: false, constants: [] }
}

/// What the primitive named `name` lowers to, when it is one of the integers': `Add.s64.add`, `.u8.wrapping_add`, `Conversion.u8.s8.Result.convert`.
pub fn integer_primitive(_name: String) -> Option[IntegerCall] {
  parts := _name.split(".")
  if parts.len() == 5 {
    if (parts.get(2) or "") == "Int" {
      source := integer_kind(parts.get(1) or "")?
      return RuntimeCall {
        symbol: "strata_int_from_word",
        swapped: false,
        constants: [source.signed],
      }
    }
    if (parts.get(1) or "") == "Int" {
      target := integer_kind(parts.get(2) or "")?
      return CheckedFromInt { width: target.width, signed: target.signed }
    }
    from := integer_kind(parts.get(1) or "")?
    to := integer_kind(parts.get(2) or "")?
    return if (parts.get(3) or "") == "Result" {
      CheckedConversion {
        from_signed: from.signed,
        width: to.width,
        signed: to.signed,
      }
    } else {
      SameWord
    }
  }
  if parts.len() != 3 {
    return None
  }
  method := parts.get(2) or ""
  if (parts.get(1) or "") == "Int" {
    return int_primitive(method)
  }
  kind := integer_kind(parts.get(1) or "")?
  if method == "add" {
    sized(symbol: "strata_integer_add", kind)
  } else if method == "sub" {
    sized(symbol: "strata_integer_sub", kind)
  } else if method == "mul" {
    sized(symbol: "strata_integer_mul", kind)
  } else if method == "div" {
    sized(symbol: "strata_integer_div", kind)
  } else if method == "rem" {
    sized(symbol: "strata_integer_rem", kind)
  } else if method == "pow" {
    sized(symbol: "strata_integer_pow", kind)
  } else if method == "neg" {
    sized(symbol: "strata_integer_neg", kind)
  } else if method == "shl" {
    sized(symbol: "strata_integer_shl", kind)
  } else if method == "shr" {
    sized(symbol: "strata_integer_shr", kind)
  } else if method == "abs" {
    sized(symbol: "strata_integer_abs", kind)
  } else if method == "wrapping_add" {
    sized(symbol: "strata_integer_wrapping_add", kind)
  } else if method == "wrapping_sub" {
    sized(symbol: "strata_integer_wrapping_sub", kind)
  } else if method == "wrapping_mul" {
    sized(symbol: "strata_integer_wrapping_mul", kind)
  } else if method == "bit_and" {
    plain("strata_integer_and")
  } else if method == "bit_or" {
    plain("strata_integer_or")
  } else if method == "bit_xor" {
    plain("strata_integer_xor")
  } else if method == "eq" {
    plain("strata_equal_words")
  } else if method == "lt" {
    compared(symbol: "strata_integer_less", swapped: false, kind)
  } else if method == "le" {
    compared(symbol: "strata_integer_less_or_equal", swapped: false, kind)
  } else if method == "gt" {
    compared(symbol: "strata_integer_less", swapped: true, kind)
  } else if method == "ge" {
    compared(symbol: "strata_integer_less_or_equal", swapped: true, kind)
  } else if method == "min" {
    compared(symbol: "strata_integer_min", swapped: false, kind)
  } else if method == "max" {
    compared(symbol: "strata_integer_max", swapped: false, kind)
  } else {
    None
  }
}

fn swapped(_symbol: String) -> Option[IntegerCall] {
  RuntimeCall { symbol: _symbol, swapped: true, constants: [] }
}

/// What a method of `Int` lowers to.
fn int_primitive(_method: String) -> Option[IntegerCall] {
  if _method == "add" {
    plain("strata_int_add")
  } else if _method == "sub" {
    plain("strata_int_sub")
  } else if _method == "mul" {
    plain("strata_int_mul")
  } else if _method == "div" {
    plain("strata_int_div")
  } else if _method == "rem" {
    plain("strata_int_rem")
  } else if _method == "pow" {
    plain("strata_int_pow")
  } else if _method == "neg" {
    plain("strata_int_neg")
  } else if _method == "abs" {
    plain("strata_int_abs")
  } else if _method == "shl" {
    plain("strata_int_shl")
  } else if _method == "shr" {
    plain("strata_int_shr")
  } else if _method == "bit_and" {
    plain("strata_int_and")
  } else if _method == "bit_or" {
    plain("strata_int_or")
  } else if _method == "bit_xor" {
    plain("strata_int_xor")
  } else if _method == "eq" {
    plain("strata_int_equal")
  } else if _method == "lt" {
    plain("strata_int_less")
  } else if _method == "le" {
    plain("strata_int_less_or_equal")
  } else if _method == "gt" {
    swapped("strata_int_less")
  } else if _method == "ge" {
    swapped("strata_int_less_or_equal")
  } else if _method == "min" {
    plain("strata_int_min")
  } else if _method == "max" {
    plain("strata_int_max")
  } else {
    None
  }
}

/// The decimal text of a natural number given as bytes, least significant first.
pub fn decimal_of_bytes(_bytes: List[Int]) -> String {
  mut value := 0
  for byte in _bytes.reversed() {
    value = value * 256 + byte
  }
  f"{value}"
}
