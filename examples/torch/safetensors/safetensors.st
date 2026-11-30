// safetensors: the format's files read into packed arrays, or mapped and
// viewed without a copy, and written from them. A file is the header's
// length (8 bytes, little-endian), the header (JSON: each tensor's dtype,
// shape and byte offsets), then the bytes.

use io.file_io

from std.json use JsonValue, Null, Boolean, Integer, Number, Text, Array, Object, parse, stringify

from std.utf8 use decode, encode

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

/// The tensors of the file at `path`, in the header's order, each read
/// into an array of its own.
pub fn load(path: String) -> Result[List[Tensor], String] {
  fd := file_io.open_to_read(path) or {
    return Err(f"can't open {path}")
  }
  result := tensors_in(fd)
  _ := file_io.closed(fd)
  result
}

/// The tensors of the file at `path`, in the header's order, each a view of
/// the file mapped: nothing copied, the pages read when first touched. The
/// mapping lasts as long as one of them.
pub fn load_mapped(path: String) -> Result[List[Tensor], String] {
  fd := file_io.open_to_read(path) or {
    return Err(f"can't open {path}")
  }
  mapped := map_file(fd)
  _ := file_io.closed(fd)
  file := mapped or {
    return Err(f"can't map {path}")
  }
  if len(file) < 8 {
    return Err("no header length")
  }
  length := view_as(file, 0, 8, 0.to_u64()) or {
    return Err("no header length")
  }
  n := length[0].to_int()
  if n > header_limit() || 8 + n > len(file) {
    return Err(f"a header of {n} bytes")
  }
  entries := header_entries(file[8..8 + n])!
  mut tensors := []
  for (name, value) in entries {
    if name != "__metadata__" {
      (dtype, shape, begin, end) := tensor_description(name, value)!
      at := 8 + n + begin
      if at + end - begin > len(file) {
        return Err(f"`{name}` ends past the file")
      }
      elements := viewed_elements(file, dtype, at, at + end - begin) or {
        return Err(f"`{name}`: its bytes aren't whole aligned elements of {dtype}")
      }
      mut tensors.push(Tensor { name, shape, elements })
    }
  }
  Ok(tensors)
}

fn tensors_in(fd: I32) -> Result[List[Tensor], String] {
  mut length := packed(1, 0.to_u64())
  if !file_io.read_at(fd, mut length, 0) {
    return Err("no header length")
  }
  n := length[0].to_int()
  if n > header_limit() {
    return Err(f"a header of {n} bytes")
  }
  mut header := packed(n, 0.to_u8())
  if !file_io.read_at(fd, mut header, 8) {
    return Err("the file ends in its header")
  }
  entries := header_entries(header)!
  mut tensors := []
  for (name, value) in entries {
    if name != "__metadata__" {
      mut tensors.push(tensor_in(fd, 8 + n, name, value)!)
    }
  }
  Ok(tensors)
}

/// The header's entries, by tensor name.
fn header_entries(header: Packed[U8]) -> Result[List[(String, JsonValue)], String] {
  text := decode(to_list(header).map(b -> b.to_int())) or {
    return Err("the header isn't UTF-8")
  }
  match parse(text)! {
    Object(fields) => Ok(fields),
    _ => Err("the header isn't an object"),
  }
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

/// The dtype, shape and byte offsets entry `name` describes, its offsets
/// checked against its shape.
fn tensor_description(name: String, value: JsonValue) -> Result[(String, List[Int], Int, Int), String] {
  fields := match value {
    Object(f) => f,
    _ => return Err(f"`{name}` isn't an object"),
  }
  dtype := match field(fields, "dtype") {
    Some(Text(t)) => t,
    _ => return Err(f"`{name}` has no dtype"),
  }
  shape := integers(field(fields, "shape") or Null) or {
    return Err(f"`{name}` has no shape")
  }
  (begin, end) := match integers(field(fields, "data_offsets") or Null) {
    Some([b, e]) => (b, e),
    _ => return Err(f"`{name}` has no data offsets"),
  }
  count := product(shape)
  if count < 0 || begin < 0 || begin >= offset_limit() || end - begin != count * width(dtype) {
    return Err(f"`{name}`: {end - begin} bytes for {count} elements of {dtype}")
  }
  Ok((dtype, shape, begin, end))
}

/// The tensor `name` describes, read from the file at `start` (the header's
/// end) plus its offset.
fn tensor_in(fd: I32, start: Int, name: String, value: JsonValue) -> Result[Tensor, String] {
  (dtype, shape, begin, end) := tensor_description(name, value)!
  count := (end - begin) / max(width(dtype), 1)
  at := start + begin
  if count < 0 || at < 0 || at >= offset_limit() {
    return Err(f"`{name}`: its offsets")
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
    "F64" => Some(Float64s(read_array(fd, count, at, 0.0)?)),
    "F32" => Some(Float32s(read_array(fd, count, at, 0.to_u32())?)),
    "F16" => Some(Float16s(read_array(fd, count, at, 0.to_u16())?)),
    "BF16" => Some(BFloat16s(read_array(fd, count, at, 0.to_u16())?)),
    "I64" => Some(Int64s(read_array(fd, count, at, 0.to_i64())?)),
    "I32" => Some(Int32s(read_array(fd, count, at, 0.to_i32())?)),
    "U8" => Some(UInt8s(read_array(fd, count, at, 0.to_u8())?)),
    _ => None,
  }
}

/// `count` elements of the type of `zero`, read from the file at `at`.
fn read_array[T: Machine](fd: I32, count: Int where it >= 0, at: Int where it >= 0 && it < 1000000000000000, zero: T) -> Option[Packed[T]] {
  mut p := packed(count, zero)
  if file_io.read_at(fd, mut p, at) {
    Some(p)
  } else {
    None
  }
}

/// The bytes `i` to `j` of `file` viewed as elements of `dtype`.
fn viewed_elements(file: Packed[U8], dtype: String, i: Int, j: Int) -> Option[Elements] {
  if i < 0 || i > j || j > len(file) {
    return None
  }
  match dtype {
    "F64" => Some(Float64s(view_as(file, i, j, 0.0)?)),
    "F32" => Some(Float32s(view_as(file, i, j, 0.to_u32())?)),
    "F16" => Some(Float16s(view_as(file, i, j, 0.to_u16())?)),
    "BF16" => Some(BFloat16s(view_as(file, i, j, 0.to_u16())?)),
    "I64" => Some(Int64s(view_as(file, i, j, 0.to_i64())?)),
    "I32" => Some(Int32s(view_as(file, i, j, 0.to_i32())?)),
    "U8" => Some(UInt8s(view_as(file, i, j, 0.to_u8())?)),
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
  header := to_packed(encode(header_of(tensors)).map(b -> b.wrap_u8()))
  fd := file_io.open_to_write(path) or {
    return Err(f"can't write {path}")
  }
  mut length := packed(1, 0.to_u64())
  length[0] = len(header).to_u64()
  mut written := file_io.write_all(fd, length) && file_io.write_all(fd, header)
  for t in tensors {
    written = written && match t.elements {
      Float64s(p) => file_io.write_all(fd, p),
      Float32s(p) => file_io.write_all(fd, p),
      Float16s(p) | BFloat16s(p) => file_io.write_all(fd, p),
      Int64s(p) => file_io.write_all(fd, p),
      Int32s(p) => file_io.write_all(fd, p),
      UInt8s(p) => file_io.write_all(fd, p),
    }
  }
  closed := file_io.closed(fd)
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
    magnitude := float(fraction) * (float_from_bits((1023 - 149) << 52) or 0.0)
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
