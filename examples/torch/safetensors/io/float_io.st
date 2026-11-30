// float_io: a file's bytes read into and written from a `Packed[Float]`.

extern c fn pread(fd: I32, mut buffer: Packed[Float], count: U64, offset: I64) -> I64
  requires count.to_int() <= len(buffer) * 8

extern c fn write(fd: I32, buffer: Packed[Float], count: U64) -> I64
  requires count.to_int() <= len(buffer) * 8

/// Fills `buffer` from the file's bytes at `offset`: false when the file ends first.
pub fn read_at(fd: I32, mut buffer: Packed[Float], offset: Int where it >= 0 && it < 1000000000000000) -> Bool {
  count := len(buffer) * 8
  if count >= 1000000000000000 {
    return false
  }
  pread(fd, mut buffer, count.to_u64(), offset.to_i64()).to_int() == count
}

/// Writes all of `buffer`'s bytes: false when the file takes fewer.
pub fn write_all(fd: I32, buffer: Packed[Float]) -> Bool {
  count := len(buffer) * 8
  if count >= 1000000000000000 {
    return false
  }
  write(fd, buffer, count.to_u64()).to_int() == count
}
