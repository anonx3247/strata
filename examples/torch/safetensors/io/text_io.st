// text_io: a file opened, made and closed, and a string's bytes written.

extern c fn open(path: String, flags: I32) -> I32

extern c fn creat(path: String, mode: U16) -> I32

extern c fn close(fd: I32) -> I32

extern c fn write(fd: I32, text: String, count: U64) -> I64
  requires count.to_int() <= byte_len(text)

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

/// Writes all of `text`'s bytes: false when the file takes fewer.
pub fn write_text(fd: I32, text: String) -> Bool {
  count := byte_len(text)
  if count >= 1000000000000000 {
    return false
  }
  write(fd, text, count.to_u64()).to_int() == count
}
