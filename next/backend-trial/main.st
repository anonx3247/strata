//! A trial of the backend's lower half: a program built by hand in the mid-level IR, printed as LLVM IR to the file named by the first argument.

use mir.{
  Program, ForeignFunction, well_formed, Word, Bit,
  TextAddress, WordArithmetic, Compare, ReadSlot, WriteSlot, CallNamed, Load,
  WrappingAdd, LessOrEqualSigned, Jump, Branch, ReturnValue,
}
use mir_builder.{Builder, new_builder, emit, word, effect, constant, new_block, new_slot, end_block, finish}
use llvm_text.llvm_text

/// Sums 1 to 10 in a loop over two slots, writes a text, and gives the sum as the exit code.
fn sample() -> Program {
  mut b := new_builder("start", 0)
  sum := new_slot(mut b)
  counter := new_slot(mut b)
  zero := constant(mut b, 0)
  effect(mut b, WriteSlot { slot: sum, value: zero })
  one := constant(mut b, 1)
  effect(mut b, WriteSlot { slot: counter, value: one })
  head := new_block(mut b)
  body := new_block(mut b)
  after := new_block(mut b)
  end_block(mut b, Jump { block: head }, head)
  count := word(mut b, ReadSlot { slot: counter })
  ten := constant(mut b, 10)
  more := emit(mut b, Bit, Compare { comparison: LessOrEqualSigned, left: count, right: ten })
  end_block(mut b, Branch { condition: more, then: body, otherwise: after }, body)
  so_far := word(mut b, ReadSlot { slot: sum })
  now := word(mut b, ReadSlot { slot: counter })
  added := word(mut b, WordArithmetic { operator: WrappingAdd, left: so_far, right: now })
  effect(mut b, WriteSlot { slot: sum, value: added })
  step := constant(mut b, 1)
  next := word(mut b, WordArithmetic { operator: WrappingAdd, left: now, right: step })
  effect(mut b, WriteSlot { slot: counter, value: next })
  end_block(mut b, Jump { block: head }, after)
  text := word(mut b, TextAddress { text: 0 })
  sixteen := constant(mut b, 16)
  bytes := word(mut b, WordArithmetic { operator: WrappingAdd, left: text, right: sixteen })
  length := word(mut b, Load { address: text, offset: 1 })
  output := constant(mut b, 1)
  _ := word(mut b, CallNamed { function: "strata_write", arguments: [output, bytes, length] })
  total := word(mut b, ReadSlot { slot: sum })
  dead := new_block(mut b)
  end_block(mut b, ReturnValue { value: total }, dead)
  Program {
    functions: [finish(b)],
    externs: [ForeignFunction { name: "strata_write", parameters: [Word, Word, Word], result: Word }],
    texts: ["summed \"1\" to 10\n"],
    entry: "start",
  }
}

fn main() -> Int {
  program := sample()
  if !well_formed(program) {
    print_line("the sample is not well formed")
    return 1
  }
  match arguments().first() {
    Some(path) => match write_file(path, llvm_text(program)) {
      Ok(_) => 0,
      Err(problem) => {
        print_line(problem)
        1
      },
    },
    None => {
      print_line(llvm_text(program))
      0
    },
  }
}
