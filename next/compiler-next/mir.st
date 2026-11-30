//! The mid-level IR: a program as functions of blocks of typed values, between the stored tree and LLVM.

/// What a value is: a 64-bit word (an integer, an atom's tag or an address), a truth bit, or nothing.
pub type ValueType =
  | Word
  | Bit
  | Nothing

/// The index of a value in its function: the parameters first, then one for each instruction in the order of the blocks.
pub type ValueIndex = Int where it >= 0

/// The index of a block in its function. Block 0 is where the function starts.
pub type BlockIndex = Int where it >= 0

/// The index of one of a function's slots: a word a function's blocks read and write, and whose address can be passed.
pub type SlotIndex = Int where it >= 0

pub type ArithmeticOperator =
  | WrappingAdd
  | WrappingSubtract
  | WrappingMultiply
  | AndBits
  | OrBits
  | XorBits
  | ShiftLeft
  | ShiftRightSigned
  | ShiftRightUnsigned

pub type Comparison =
  | Equal
  | NotEqual
  | LessSigned
  | LessOrEqualSigned
  | LessUnsigned
  | LessOrEqualUnsigned

pub type Operation =
  /// The word `value`.
  | Constant { pub value: Int }
  /// The address of the program's text at `text`: a block of a header word, the length in bytes, and the bytes.
  | TextAddress { pub text: Int }
  /// The address of the function `function`.
  | FunctionAddress { pub function: String }
  /// Arithmetic on two words that keeps the low 64 bits.
  | Arithmetic { pub operator: ArithmeticOperator, pub left: ValueIndex, pub right: ValueIndex }
  /// A comparison of two words, a bit.
  | Compare { pub comparison: Comparison, pub left: ValueIndex, pub right: ValueIndex }
  /// A bit as the word 1 or 0.
  | BitWord { pub bit: ValueIndex }
  /// The word at `address` plus `offset` words.
  | Load { pub address: ValueIndex, pub offset: Int }
  /// Writes the word `value` at `address` plus `offset` words.
  | Store { pub address: ValueIndex, pub offset: Int, pub value: ValueIndex }
  /// The word in a slot.
  | ReadSlot { pub slot: SlotIndex }
  /// Writes a word to a slot.
  | WriteSlot { pub slot: SlotIndex, pub value: ValueIndex }
  /// The address of a slot.
  | SlotAddress { pub slot: SlotIndex }
  /// A call of a function or an extern of the program by name.
  | Call { pub function: String, pub arguments: List[ValueIndex] }
  /// A call of the function at `address`, which takes and gives words.
  | CallAddress { pub address: ValueIndex, pub arguments: List[ValueIndex] }
  /// One more holder of the value at an address. L0 emits none.
  | Dup { pub value: ValueIndex }
  /// One holder fewer. L0 emits none.
  | Drop { pub value: ValueIndex }

/// An instruction: what it does and the type of the value it defines.
pub type Instruction = { pub gives: ValueType, pub operation: Operation }

/// How a block ends.
pub type Terminator =
  | Jump { pub block: BlockIndex }
  | Branch { pub condition: ValueIndex, pub then: BlockIndex, pub otherwise: BlockIndex }
  | Return { pub value: ValueIndex }
  | ReturnNothing
  /// After a call that never returns.
  | Unreachable

pub type Block = { pub instructions: List[Instruction], pub end: Terminator }

pub type Function = {
  pub name: String,
  pub parameters: List[ValueType],
  pub result: ValueType,
  pub slots: Int,
  pub blocks: List[Block],
}

/// A C function the program calls.
pub type Extern = { pub name: String, pub parameters: List[ValueType], pub result: ValueType }

/// A whole program. `entry` names the function `main` runs: it takes nothing and gives a word, the exit code.
pub type Program = {
  pub functions: List[Function],
  pub externs: List[Extern],
  pub texts: List[String],
  pub entry: String,
}

/// What a callee takes and gives.
pub type Signature = { pub parameters: List[ValueType], pub result: ValueType }

/// The signature of the function or extern named `name`.
pub fn signature_of(_program: Program, name: String) -> Signature? {
  for function in _program.functions {
    if function.name == name {
      return Some(Signature { parameters: function.parameters, result: function.result })
    }
  }
  for declared in _program.externs {
    if declared.name == name {
      return Some(Signature { parameters: declared.parameters, result: declared.result })
    }
  }
  None
}

/// The type of each value of a function, by its index.
pub fn value_types(_function: Function) -> List[ValueType] {
  mut types: List[ValueType] = []
  for parameter in _function.parameters {
    mut types.push(parameter)
  }
  for block in _function.blocks {
    for instruction in block.instructions {
      mut types.push(instruction.gives)
    }
  }
  types
}

/// Whether the value at `index` is a parameter or defined in the current block before `own`, and has the type `wanted`. `first` is the index of the block's first instruction's value.
fn usable(types: List[ValueType], parameters: Int, first: Int, own: Int, index: ValueIndex, wanted: ValueType) -> Bool {
  if index >= own {
    return false
  }
  if index >= parameters && index < first {
    return false
  }
  match types.get(index) {
    Some(found) => found == wanted,
    None => false,
  }
}

fn all_usable(types: List[ValueType], parameters: Int, first: Int, own: Int, indices: List[ValueIndex], wanted: List[ValueType]) -> Bool {
  if indices.len() != wanted.len() {
    return false
  }
  mut position := 0
  for index in indices {
    match wanted.get(position) {
      Some(expected) => {
        if !usable(types, parameters, first, own, index, wanted: expected) {
          return false
        }
      },
      None => {
        return false
      },
    }
    position += 1
  }
  true
}

fn words(_count: Int) -> List[ValueType] {
  mut types: List[ValueType] = []
  for _ in 0.._count {
    mut types.push(Word)
  }
  types
}

/// Whether an instruction's operands are defined before it, in its block or as parameters, with the types its operation takes, and whether it gives the type its operation gives.
fn instruction_fits(_program: Program, _function: Function, types: List[ValueType], first: Int, own: Int, instruction: Instruction) -> Bool {
  parameters := _function.parameters.len()
  match instruction.operation {
    Constant { .. } => instruction.gives == Word,
    TextAddress { text } => instruction.gives == Word && 0 <= text && text < _program.texts.len(),
    FunctionAddress { function } => instruction.gives == Word && signature_of(_program, name: function) is Some,
    Arithmetic { left, right, .. } => instruction.gives == Word && usable(types, parameters, first, own, index: left, wanted: Word) && usable(types, parameters, first, own, index: right, wanted: Word),
    Compare { left, right, .. } => instruction.gives == Bit && usable(types, parameters, first, own, index: left, wanted: Word) && usable(types, parameters, first, own, index: right, wanted: Word),
    BitWord { bit } => instruction.gives == Word && usable(types, parameters, first, own, index: bit, wanted: Bit),
    Load { address, .. } => instruction.gives == Word && usable(types, parameters, first, own, index: address, wanted: Word),
    Store { address, value, .. } => instruction.gives == Nothing && usable(types, parameters, first, own, index: address, wanted: Word) && usable(types, parameters, first, own, index: value, wanted: Word),
    ReadSlot { slot } => instruction.gives == Word && slot < _function.slots,
    WriteSlot { slot, value } => instruction.gives == Nothing && slot < _function.slots && usable(types, parameters, first, own, index: value, wanted: Word),
    SlotAddress { slot } => instruction.gives == Word && slot < _function.slots,
    Call { function, arguments } => match signature_of(_program, name: function) {
      Some(signature) => instruction.gives == signature.result && all_usable(types, parameters, first, own, indices: arguments, wanted: signature.parameters),
      None => false,
    },
    CallAddress { address, arguments } => instruction.gives == Word && usable(types, parameters, first, own, index: address, wanted: Word) && all_usable(types, parameters, first, own, indices: arguments, wanted: words(arguments.len())),
    Dup { value } => instruction.gives == Nothing && usable(types, parameters, first, own, index: value, wanted: Word),
    Drop { value } => instruction.gives == Nothing && usable(types, parameters, first, own, index: value, wanted: Word),
  }
}

/// Whether a block's end names blocks of the function and values of the block with the types it takes.
fn end_fits(_function: Function, types: List[ValueType], first: Int, own: Int, end: Terminator) -> Bool {
  parameters := _function.parameters.len()
  blocks := _function.blocks.len()
  match end {
    Jump { block } => block < blocks,
    Branch { condition, then, otherwise } => then < blocks && otherwise < blocks && usable(types, parameters, first, own, index: condition, wanted: Bit),
    Return { value } => _function.result != Nothing && usable(types, parameters, first, own, index: value, wanted: _function.result),
    ReturnNothing => _function.result == Nothing,
    Unreachable => true,
  }
}

/// Whether every block of a function fits: each instruction and each end.
pub fn function_fits(_program: Program, _function: Function) -> Bool {
  types := value_types(_function)
  mut own := _function.parameters.len()
  if _function.blocks.len() == 0 {
    return false
  }
  for block in _function.blocks {
    first := own
    for instruction in block.instructions {
      if !instruction_fits(_program, _function, types, first, own, instruction) {
        return false
      }
      own += 1
    }
    if !end_fits(_function, types, first, own, end: block.end) {
      return false
    }
  }
  true
}

/// Whether a program is well formed: names are defined once, every function fits, and the entry takes nothing and gives a word.
pub fn well_formed(_program: Program) -> Bool {
  mut names: Set[String] = Set {}
  for function in _program.functions {
    if names.contains(function.name) {
      return false
    }
    mut names.insert(function.name)
    if !function_fits(_program, function) {
      return false
    }
  }
  for declared in _program.externs {
    if names.contains(declared.name) {
      return false
    }
    mut names.insert(declared.name)
  }
  match signature_of(_program, name: _program.entry) {
    Some(signature) => signature.parameters.len() == 0 && signature.result == Word,
    None => false,
  }
}

/// The name of the first function of a program that doesn't fit, for a message.
pub fn first_misfit(_program: Program) -> String? {
  for function in _program.functions {
    if !function_fits(_program, function) {
      return Some(function.name)
    }
  }
  None
}
