//! `usize` (SPEC.md 7.3): the word-sized unsigned integer for sizes, lengths and indexes, distinct from `u64`, with conversions between them.

use std.io.Console

fn total(xs: []s64, count: usize) -> s64 {
  mut sum: s64 = 0
  mut index: usize = 0
  while index < count {
    sum = sum + xs[index]
    index = index + 1
  }
  sum
}

fn main(cap console: Console) {
  xs: []s64 = [3, 1, 4, 1, 5]
  count: usize = 5
  console.print(f"{total(xs, count)} {xs[count - 1]}")
  wide: u64 = u64(count)
  back: usize = usize(wide * 2)
  console.print(f"{wide} {back} {usize.maximum()} {wrap_usize((-1: Int))}")
  console.print(f"{u8(count)} {u8(back * 100)} {count.wrapping_sub(6)} {count.checked_sub(6)}")
}
