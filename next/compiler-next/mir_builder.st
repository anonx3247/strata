//! Building one function of the mid-level IR: one block open at a time, values and slots numbered as they are made.

use mir.{
  Routine,
  BasicBlock,
  Instruction,
  Operation,
  Terminator,
  ValueType,
  Kind,
  Plain,
  Counted,
  Word,
  Bit,
  Nothing,
  Unreachable,
  WordConstant,
  Compare,
  NotEqual,
}

/// A function being built. `instructions` are those of the open block, `current`. `kinds` holds the kind of each counted value; the others are plain.
pub type Builder = {
  pub name: String,
  pub parameters: Int,
  pub values: Int,
  pub slots: Int,
  pub blocks: Int,
  pub current: Int,
  pub instructions: List[Instruction],
  pub done: Dict[Int, BasicBlock],
  pub kinds: Dict[Int, Kind],
  pub result_kind: Kind,
  pub by_hand: Bool,
}

/// A builder of a function of `parameters` word parameters, its block 0 open.
pub fn new_builder(name: String, parameters: Int) -> Builder {
  Builder {
    name,
    parameters,
    values: parameters,
    slots: 0,
    blocks: 1,
    current: 0,
    instructions: [],
    done: Dict {},
    kinds: Dict {},
    result_kind: Plain,
    by_hand: false,
  }
}

/// Says a value is counted, with its type's release routine. A value already given a kind keeps it.
pub fn set_kind(mut b: Builder, value: Int, kind: Kind) {
  if kind is Counted && !b.kinds.contains(value) {
    mut b.kinds.insert(key: value, value: kind)
  }
}

/// Adds an instruction to the open block; the value it defines.
pub fn emit(mut b: Builder, gives: ValueType, operation: Operation) -> Int {
  defines := b.values
  mut b.values = defines + 1
  mut b.instructions.push(Instruction { defines, gives, operation })
  defines
}

/// Adds an instruction that gives a word.
pub fn word(mut b: Builder, operation: Operation) -> Int {
  emit(mut b, gives: Word, operation)
}

/// Adds an instruction that gives nothing.
pub fn effect(mut b: Builder, operation: Operation) {
  _ := emit(mut b, gives: Nothing, operation)
}

/// The word `value`.
pub fn constant(mut b: Builder, value: Int) -> Int {
  emit(mut b, gives: Word, operation: WordConstant { value })
}

/// The bit that says a word is not 0.
pub fn truth(mut b: Builder, word: Int) -> Int {
  zero := constant(mut b, value: 0)
  emit(
    mut b,
    gives: Bit,
    operation: Compare { comparison: NotEqual, left: word, right: zero },
  )
}

/// A new block, not yet started; its index.
pub fn new_block(mut _b: Builder) -> Int {
  block := _b.blocks
  mut _b.blocks = block + 1
  block
}

/// A new slot; its index.
pub fn new_slot(mut _b: Builder) -> Int {
  slot := _b.slots
  mut _b.slots = slot + 1
  slot
}

/// Ends the open block with `end` and opens `next`, which was made by `new_block` and never opened.
pub fn end_block(mut b: Builder, end: Terminator, next: Int) {
  mut b.done.insert(
    key: b.current,
    value: BasicBlock { instructions: b.instructions, end },
  )
  mut b.instructions = []
  mut b.current = next
}

/// The function built: the open block ends as unreachable, as does a block never opened.
pub fn finish(_builder: Builder) -> Routine {
  mut blocks: List[BasicBlock] = []
  for index in 0.._builder.blocks {
    if index == _builder.current {
      mut blocks.push(
        BasicBlock { instructions: _builder.instructions, end: Unreachable },
      )
    } else {
      mut blocks.push(
        _builder.done.get(index) or BasicBlock {
          instructions: [],
          end: Unreachable,
        },
      )
    }
  }
  mut parameters: List[ValueType] = []
  for _ in 0.._builder.parameters {
    mut parameters.push(Word)
  }
  mut value_kinds: List[Kind] = []
  if _builder.kinds.len() > 0 {
    for value in 0.._builder.values {
      mut value_kinds.push(_builder.kinds.get(value) or Plain)
    }
  }
  Routine {
    name: _builder.name,
    parameters,
    result: Word,
    values: _builder.values,
    slots: _builder.slots,
    blocks,
    value_kinds,
    slot_kinds: [],
    result_kind: _builder.result_kind,
    by_hand: _builder.by_hand,
  }
}
