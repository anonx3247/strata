// safetensors: the format's files read into packed arrays and written from
// them. A file is the header's length (8 bytes, little-endian), the header
// (JSON: each tensor's dtype, shape and byte offsets), then the bytes.

use io.bytes_io
use io.float_io
use io.word_io
use io.half_io
use io.long_io
use io.int_io
use io.length_io
use io.text_io

from std.json use JsonValue, Null, Boolean, Integer, Number, Text, Array, Object, parse, stringify

from std.utf8 use decode

/// A tensor's elements, packed as the file holds them, row-major. 32-bit
/// and 16-bit floats are held as their bits: the lab has no `f32`, `f16`
/// or `bf16`.
pub type Elements =
  | Float64s(Packed[Float])
  | Float32s(Packed[U32])
  | Float16s(Packed[U16])
  | BFloat16s(Packed[U16])
  | Int64s(Packed[I64])
  | Int32s(Packed[I32])
  | UInt8s(Packed[U8])

pub type Tensor = { name: String, shape: List[Int], elements: Elements }

/// The largest header read: 100 MB, as Python's reader allows.
fn header_limit() -> Int {
  100000000
}

/// Where offsets stay below: 2^50, a petabyte.
fn offset_limit() -> Int {
  1000000000000000
}

/// The tensors of the file at `path`, in the header's order.
pub fn load(path: String) -> Result[List[Tensor], String] {
  fd := text_io.open_to_read(path) or {
    return Err(f"can't open {path}")
  }
  result := tensors_in(fd)
  _ := text_io.closed(fd)
  result
}

fn tensors_in(fd: I32) -> Result[List[Tensor], String] {
  let length_zero: U64 = 0
  mut length := packed(1, length_zero)
  if !length_io.read_at(fd, mut length, 0) {
    return Err("no header length")
  }
  n := length[0].to_int()
  if n > header_limit() {
    return Err(f"a header of {n} bytes")
  }
  let byte_zero: U8 = 0
  mut header := packed(n, byte_zero)
  if !bytes_io.read_at(fd, mut header, 8) {
    return Err("the file ends in its header")
  }
  text := decode(to_list(header).map(b -> b.to_int())) or {
    return Err("the header isn't UTF-8")
  }
  entries := match parse(text)! {
    Object(fields) => fields,
    _ => return Err("the header isn't an object"),
  }
  mut tensors := []
  for (name, value) in entries {
    if name != "__metadata__" {
      mut tensors.push(tensor_in(fd, 8 + n, name, value)!)
    }
  }
  Ok(tensors)
}

fn field(fields: List[(String, JsonValue)], key: String) -> Option[JsonValue] {
  for (k, v) in fields {
    if k == key {
      return Some(v)
    }
  }
  None
}

fn integers(j: JsonValue) -> Option[List[Int]] {
  match j {
    Array(items) => {
      mut out := []
      for item in items {
        match item {
          Integer(i) => mut out.push(i),
          _ => return None,
        }
      }
      Some(out)
    },
    _ => None,
  }
}

fn product(xs: List[Int]) -> Int {
  mut p := 1
  for x in xs {
    p *= x
  }
  p
}

/// The tensor `name` describes, read from the file at `start` (the header's
/// end) plus its offset.
fn tensor_in(fd: I32, start: Int, name: String, value: JsonValue) -> Result[Tensor, String] {
  fields := match value {
    Object(f) => f,
    _ => return Err(f"`{name}` isn't an object"),
  }
  dtype := match field(fields, "dtype") {
    Some(Text(t)) => t,
    _ => return Err(f"`{name}` has no dtype"),
  }
  shape := integers(field(fields, "shape") ?? Null) or {
    return Err(f"`{name}` has no shape")
  }
  (begin, end) := match integers(field(fields, "data_offsets") ?? Null) {
    Some([b, e]) => (b, e),
    _ => return Err(f"`{name}` has no data offsets"),
  }
  count := product(shape)
  at := start + begin
  if count < 0 || begin < 0 || at >= offset_limit() || end - begin != count * width(dtype) {
    return Err(f"`{name}`: {end - begin} bytes for {count} elements of {dtype}")
  }
  elements := read_elements(fd, dtype, count, at) or {
    return Err(f"`{name}`: can't read {count} elements of {dtype}")
  }
  Ok(Tensor { name, shape, elements })
}

/// The bytes an element of `dtype` takes: 0 for a dtype not read.
fn width(dtype: String) -> Int {
  match dtype {
    "F64" | "I64" => 8,
    "F32" | "I32" => 4,
    "F16" | "BF16" => 2,
    "U8" => 1,
    _ => 0,
  }
}

fn read_elements(fd: I32, dtype: String, count: Int where it >= 0, at: Int where it >= 0 && it < 1000000000000000) -> Option[Elements] {
  match dtype {
    "F64" => {
      let zero: Float = 0.0
      mut p := packed(count, zero)
      if float_io.read_at(fd, mut p, at) { Some(Float64s(p)) } else { None }
    },
    "F32" => {
      let zero: U32 = 0
      mut p := packed(count, zero)
      if word_io.read_at(fd, mut p, at) { Some(Float32s(p)) } else { None }
    },
    "F16" | "BF16" => {
      let zero: U16 = 0
      mut p := packed(count, zero)
      if half_io.read_at(fd, mut p, at) {
        if dtype == "F16" { Some(Float16s(p)) } else { Some(BFloat16s(p)) }
      } else {
        None
      }
    },
    "I64" => {
      let zero: I64 = 0
      mut p := packed(count, zero)
      if long_io.read_at(fd, mut p, at) { Some(Int64s(p)) } else { None }
    },
    "I32" => {
      let zero: I32 = 0
      mut p := packed(count, zero)
      if int_io.read_at(fd, mut p, at) { Some(Int32s(p)) } else { None }
    },
    "U8" => {
      let zero: U8 = 0
      mut p := packed(count, zero)
      if bytes_io.read_at(fd, mut p, at) { Some(UInt8s(p)) } else { None }
    },
    _ => None,
  }
}

/// The dtype and byte count of a tensor's elements.
fn dtype_of(e: Elements) -> (String, Int) {
  match e {
    Float64s(p) => ("F64", 8 * len(p)),
    Float32s(p) => ("F32", 4 * len(p)),
    Float16s(p) => ("F16", 2 * len(p)),
    BFloat16s(p) => ("BF16", 2 * len(p)),
    Int64s(p) => ("I64", 8 * len(p)),
    Int32s(p) => ("I32", 4 * len(p)),
    UInt8s(p) => ("U8", len(p)),
  }
}

/// The header for `tensors`, their bytes one after the other in order,
/// padded with spaces to a multiple of 8 bytes.
fn header_of(tensors: List[Tensor]) -> String {
  mut entries := []
  mut offset := 0
  for t in tensors {
    (dtype, bytes) := dtype_of(t.elements)
    mut entries.push((t.name, Object([
      ("dtype", Text(dtype)),
      ("shape", Array(t.shape.map(d -> Integer(d)))),
      ("data_offsets", Array([Integer(offset), Integer(offset + bytes)])),
    ])))
    offset += bytes
  }
  mut text := stringify(Object(entries))
  while byte_len(text) % 8 != 0 {
    text += " "
  }
  text
}

/// Writes `tensors` to a file at `path`, replacing it.
pub fn save(path: String, tensors: List[Tensor]) -> Result[(), String] {
  header := header_of(tensors)
  fd := text_io.open_to_write(path) or {
    return Err(f"can't write {path}")
  }
  let length_zero: U64 = 0
  mut length := packed(1, length_zero)
  length[0] = byte_len(header).to_u64()
  mut written := length_io.write_all(fd, length) && text_io.write_text(fd, header)
  for t in tensors {
    written = written && match t.elements {
      Float64s(p) => float_io.write_all(fd, p),
      Float32s(p) => word_io.write_all(fd, p),
      Float16s(p) | BFloat16s(p) => half_io.write_all(fd, p),
      Int64s(p) => long_io.write_all(fd, p),
      Int32s(p) => int_io.write_all(fd, p),
      UInt8s(p) => bytes_io.write_all(fd, p),
    }
  }
  closed := text_io.closed(fd)
  if written && closed {
    Ok(())
  } else {
    Err(f"couldn't write all of {path}")
  }
}

/// A 32-bit float's value from its bits: None for a NaN or an infinity.
pub fn float32_value(bits: U32) -> Option[Float] {
  b := bits.to_int()
  sign := b >> 31
  exponent := (b >> 23) & 255
  fraction := b & 8388607
  if exponent == 255 {
    None
  } else if exponent == 0 {
    magnitude := float(fraction) * (float_from_bits((1023 - 149) << 52) ?? 0.0)
    Some(if sign == 1 { -magnitude } else { magnitude })
  } else {
    float_from_bits((sign << 63) | ((exponent - 127 + 1023) << 52) | (fraction << 29))
  }
}

/// The 32-bit float nearest `x`, as its bits, rounded to even; None when
/// it is too large for one, or too small for a normal one (and not 0).
pub fn float32_bits(x: Float) -> Option[U32] {
  b := float_bits(x)
  sign := b >> 63
  exponent := ((b >> 52) & 2047) - 1023 + 127
  fraction := b & 4503599627370495
  if exponent >= 255 {
    None
  } else if exponent <= 0 {
    if x == 0.0 {
      Some((sign << 31).to_u32())
    } else {
      None
    }
  } else {
    rounded := round_shift(fraction | (exponent << 52), 29)
    if rounded >> 23 >= 255 {
      None
    } else {
      Some(((sign << 31) | rounded).to_u32())
    }
  }
}

/// `n >> k`, rounded to the nearest, ties to even.
fn round_shift(n: Int where it >= 0, k: Int where it > 0 && it < 63) -> Int {
  kept := n >> k
  rest := n - (kept << k)
  half := 1 << (k - 1)
  if rest > half || rest == half && kept % 2 == 1 {
    kept + 1
  } else {
    kept
  }
}
