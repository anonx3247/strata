// file_io: a file opened, made and closed, and its bytes read into and
// written from a packed array of any element type.

extern c fn open(path: String, flags: I32) -> I32

extern c fn creat(path: String, mode: U16) -> I32

extern c fn close(fd: I32) -> I32

extern c fn pread[T: Machine](fd: I32, mut buffer: Packed[T], count: U64, offset: I64) -> I64
  requires count.to_int() <= byte_len(buffer)

extern c fn write[T: Machine](fd: I32, buffer: Packed[T], count: U64) -> I64
  requires count.to_int() <= byte_len(buffer)

/// The file at `path` opened to read: None when it can't be.
pub fn open_to_read(path: String) -> Option[I32] {
  fd := open(path, 0)
  if fd < 0 {
    None
  } else {
    Some(fd)
  }
}

/// The file at `path` made empty to write (mode 644): None when it can't be.
pub fn open_to_write(path: String) -> Option[I32] {
  fd := creat(path, 420)
  if fd < 0 {
    None
  } else {
    Some(fd)
  }
}

pub fn closed(fd: I32) -> Bool {
  close(fd) == 0
}

/// Fills `buffer` from the file's bytes at `offset`: false when the file
/// ends first.
pub fn read_at[T: Machine](fd: I32, mut buffer: Packed[T], offset: Int where it >= 0 && it < 1000000000000000) -> Bool {
  count := byte_len(buffer)
  if count >= 1000000000000000 {
    return false
  }
  got := pread(fd, mut buffer, count.to_u64(), offset.to_i64()).to_int()
  got == count
}

/// Writes all of `buffer`'s bytes: false when the file takes fewer.
pub fn write_all[T: Machine](fd: I32, buffer: Packed[T]) -> Bool {
  count := byte_len(buffer)
  if count >= 1000000000000000 {
    return false
  }
  write(fd, buffer, count.to_u64()).to_int() == count
}
