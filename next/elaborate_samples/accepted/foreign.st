//! `extern c` declarations and the functions that wrap them.

distinct type Statement = u64

extern c pure fn abs(_n: s32) -> s32
  ensures it >= 0

extern c blocking fn sqlite3_step(statement: Statement) -> s32

extern c fn edit_distance(a: String, b: String) -> s32

pub fn distance(left: String, right: String) -> Int {
  Int(edit_distance(a: left, b: right))
}

pub fn magnitude(value: s32) -> s32 {
  abs(value)
}
