//! Members held in a word (SPEC.md 10.2): a sum's member that wraps a machine integer of at most 32 bits is one word, with no block: `Some` of a `u32`, `Ok` of a `u8`, a member of a sum of one's own. They are built, matched, compared, hashed and shown like any member.

use std.io.Console

type Token =
  | Code(u32)
  | Offset(s16)
  | Name(String)
  | Wide(u64)
  | End

fn describe(_token: Token) -> String {
  match _token {
    Code(code) => f"code {code}",
    Offset(offset) => f"offset {offset}",
    Name(name) => f"name {name}",
    Wide(wide) => f"wide {wide}",
    End => "end",
  }
}

fn first_even(_numbers: []u32) -> u32? {
  for number in _numbers {
    if number % 2 == 0 {
      return Some(number)
    }
  }
  None
}

fn doubled(_numbers: []u32) -> u32? {
  found := first_even(_numbers)?
  Some(found * 2)
}

fn byte_of(_value: Int) -> u8 ! OutOfRange {
  u8(_value)
}

fn small_of(_value: s32) -> s8 ! OutOfRange {
  s8(_value)
}

fn shown[T: Display](_converted: T ! OutOfRange) -> String {
  match _converted {
    Ok(value) => f"Ok({value})",
    Err(_) => "Err(OutOfRange)",
  }
}

fn main(cap console: Console) {
  words: []u32 = [7, 0, 4294967295, 12]
  console.print(f"{words.get(0)} {words.get(1)} {words.get(2)} {words.get(9)}")
  console.print(f"{words.get(2) or 5} {words.get(9) or 5} {first_even(words)} {doubled(words)} {doubled([1, 3])}")
  signed: []s32 = [-1, -2147483648, 2147483647, 0]
  console.print(f"{signed.get(0)} {signed.get(1)} {signed.get(2)} {signed.get(3)}")
  small: []s8 = [-128, 127, -1]
  bytes: []u8 = [0, 255]
  console.print(f"{small.get(0)} {small.get(1)} {small.get(2)} {bytes.get(0)} {bytes.get(1)}")
  short: []s16 = [-32768, 32767]
  wide: []u16 = [65535]
  console.print(f"{short.get(0)} {short.get(1)} {wide.get(0)}")
  console.print(f"{words.get(0) == Some(7)} {words.get(0) == words.get(1)} {words.get(9) == None} {signed.get(0) == Some(-1)}")
  match words.get(2) {
    Some(4294967295) => console.print("the largest"),
    Some(other) => console.print(f"another: {other}"),
    None => console.print("none"),
  }
  nested: u32?? = Some(Some(3))
  empty: u32?? = Some(None)
  console.print(f"{nested} {empty} {nested == Some(Some(3))} {nested == empty}")
  byte: u8 = 200
  console.print(f"{byte.checked_add(50)} {byte.checked_add(100)} {u8.checked(255)} {u8.checked(256)} {s8.checked(-128)}")
  console.print(f"{shown(byte_of(255))} {shown(byte_of(256))} {shown(small_of(-128))} {shown(small_of(-129))}")
  tokens: []Token = [Code(0), Code(4294967295), Offset(-3), Name("x"), Wide(18446744073709551615), End]
  for token in tokens {
    console.print(f"{describe(token)}: {token}")
  }
  console.print(f"{Code(1) == Code(1)} {Code(1) == Code(2)} {Code(1) == Offset(1)} {Offset(-3) == Offset(-3)}")
  mut seen: Dict[u32?, String] = Dict {}
  mut seen.insert(key: Some(1), value: "one")
  mut seen.insert(key: None, value: "none")
  mut seen.insert(key: Some(4294967295), value: "most")
  console.print(f"{seen.get(Some(1))} {seen.get(None)} {seen.get(Some(4294967295))} {seen.get(Some(2))}")
  mut kept: []u32? = []
  for index in 0..6 {
    mut kept.push(words.get(index))
  }
  console.print(f"{kept}")
}
