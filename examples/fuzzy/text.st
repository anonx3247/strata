/// The fewest single-character edits that turn `a` into `b`.
pub fn distance(a: String, b: String) -> Natural {
  edit_distance(a, b).to_int()
}

// text: C reused through `extern c`, from c/text.c (the package's own) and
// libm. `[native]` in strata.toml names them. Only compiled code calls them.

extern c fn edit_distance(a: String, b: String) -> I32
  ensures it >= 0

/// The CRC-32 of a word, as zlib computes it.
pub fn checksum(s: String) -> U32 {
  crc32_of(s)
}

extern c fn crc32_of(s: String) -> U32

/// The cube root of a number.
pub fn cube_root(x: Float) -> Float {
  cbrt(x)
}

/// libm's cube root.
extern c fn cbrt(x: Float) -> Float
