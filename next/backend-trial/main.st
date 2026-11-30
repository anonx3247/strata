//! A trial of the backend's lower half: a program built by hand in the mid-level IR, printed as LLVM IR to the file named by the first argument.

use mir.{
  Program, Function, Block, Instruction, Operation, Extern, well_formed, Word, Bit, Nothing,
  Constant, TextAddress, Arithmetic, Compare, ReadSlot, WriteSlot, Call, Load,
  WrappingAdd, LessOrEqualSigned, Jump, Branch, Return,
}
use llvm_text.llvm_text

fn word(_operation: Operation) -> Instruction {
  Instruction { gives: Word, operation: _operation }
}

fn nothing(_operation: Operation) -> Instruction {
  Instruction { gives: Nothing, operation: _operation }
}

/// Sums 1 to 10 in a loop over two slots, writes a text, and gives the sum as the exit code.
fn sample() -> Program {
  start := Function {
    name: "start",
    parameters: [],
    result: Word,
    slots: 2,
    blocks: [
      Block {
        instructions: [
          word(Constant { value: 0 }),
          nothing(WriteSlot { slot: 0, value: 0 }),
          word(Constant { value: 1 }),
          nothing(WriteSlot { slot: 1, value: 2 }),
        ],
        end: Jump { block: 1 },
      },
      Block {
        instructions: [
          word(ReadSlot { slot: 1 }),
          word(Constant { value: 10 }),
          Instruction { gives: Bit, operation: Compare { comparison: LessOrEqualSigned, left: 4, right: 5 } },
        ],
        end: Branch { condition: 6, then: 2, otherwise: 3 },
      },
      Block {
        instructions: [
          word(ReadSlot { slot: 0 }),
          word(ReadSlot { slot: 1 }),
          word(Arithmetic { operator: WrappingAdd, left: 7, right: 8 }),
          nothing(WriteSlot { slot: 0, value: 9 }),
          word(Constant { value: 1 }),
          word(Arithmetic { operator: WrappingAdd, left: 8, right: 11 }),
          nothing(WriteSlot { slot: 1, value: 12 }),
        ],
        end: Jump { block: 1 },
      },
      Block {
        instructions: [
          word(TextAddress { text: 0 }),
          word(Constant { value: 16 }),
          word(Arithmetic { operator: WrappingAdd, left: 14, right: 15 }),
          word(Load { address: 14, offset: 1 }),
          word(Constant { value: 1 }),
          word(Call { function: "strata_write", arguments: [18, 16, 17] }),
          word(ReadSlot { slot: 0 }),
        ],
        end: Return { value: 20 },
      },
    ],
  }
  Program {
    functions: [start],
    externs: [Extern { name: "strata_write", parameters: [Word, Word, Word], result: Word }],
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
