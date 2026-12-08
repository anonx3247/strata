//! Numbers (SPEC.md 7.3, 12.4): `Int` at any size with Euclidean division and bit operations in two's complement, and the named arithmetic of the machine integers: wrapping, saturating, checked, rotations, `wrap_u8` and the like.

use std.io.Console

fn low[T: MachineInteger](_value: Int) -> T {
  T.wrapped(_value)
}

fn range_of[T: MachineInteger + Display](_like: T) -> String {
  f"{T.minimum()}..={T.maximum()} in {T.width()} bits"
}

fn main(cap console: Console) {
  big: Int = 2 ** 100
  console.print(f"{big} {big * big}")
  console.print(f"{-big / 7} {-big % 7} {-7 / 2} {-7 % 2} {7 / -2} {7 % -2}")
  console.print(f"{big >> 98} {big & (big - 1)} {(big - 1) & 2 ** 70} {(1: Int) << 70}")
  console.print(f"{-big >> 99} {(-big - 1) >> 99} {-big | 5} {big ^ -1} {-big & 255}")
  byte: u8 = 200
  small: s8 = 100
  console.print(f"{range_of(byte)}; {range_of(small)}")
  console.print(f"{byte.saturating_add(100)} {byte.saturating_sub(201)} {small.saturating_add(small)} {small.saturating_mul(-2)}")
  console.print(f"{byte.checked_add(100)} {byte.checked_add(50)} {byte.checked_div(0)} {small.checked_rem(7)}")
  console.print(f"{byte.wrapping_add(100)} {wrap_u8(300)} {wrap_u8((-1: s64))} {wrap_s8(byte)} {wrap_u16(big + 65537)}")
  lowest: s8 = low(200)
  console.print(f"{lowest}")
  most: u64 = 18446744073709551615
  least: s64 = -9223372036854775807 - 1
  console.print(f"{most.saturating_add(1)} {most.checked_mul(2)} {wrap_u64((-1: Int))} {wrap_s64(most)}")
  console.print(f"{least.checked_sub(1)} {least.saturating_sub(1)} {least.checked_div(-1)}")
  word: u32 = 0x80000001
  negative: s8 = -127
  console.print(f"{word.rotate_left(1)} {word.rotate_right(1)} {negative.rotate_left(1)} {most.rotate_left(13)} {byte.rotate_left(4)} {byte.rotate_right(12)}")
  console.print(f"{min("pear", "apple")} {max("pear", "apple")} {min(3, -big)} {max(byte, 7)}")
}
