//! Building one function of the mid-level IR: one block open at a time, values and slots numbered as they are made.

use mir.{Routine, BasicBlock, Instruction, Operation, Terminator, ValueType, Kind, Plain, Counted, Word, Bit, Nothing, Unreachable, WordConstant, Compare, NotEqual}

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
pub fn new_builder(_name: String, _parameters: Int) -> Builder {
  Builder { name: _name, parameters: _parameters, values: _parameters, slots: 0, blocks: 1, current: 0, instructions: [], done: Dict {}, kinds: Dict {}, result_kind: Plain, by_hand: false }
}

/// Says a value is counted, with its type's release routine. A value already given a kind keeps it.
pub fn set_kind(mut _b: Builder, _value: Int, _kind: Kind) {
  if _kind is Counted && !_b.kinds.contains(_value) {
    mut _b.kinds.insert(_value, _kind)
  }
}

/// Adds an instruction to the open block; the value it defines.
pub fn emit(mut _b: Builder, _gives: ValueType, _operation: Operation) -> Int {
  defines := _b.values
  mut _b.values = defines + 1
  mut _b.instructions.push(Instruction { defines, gives: _gives, operation: _operation })
  defines
}

/// Adds an instruction that gives a word.
pub fn word(mut _b: Builder, _operation: Operation) -> Int {
  emit(mut _b, Word, _operation)
}

/// Adds an instruction that gives nothing.
pub fn effect(mut _b: Builder, _operation: Operation) {
  _ := emit(mut _b, Nothing, _operation)
}

/// The word `value`.
pub fn constant(mut _b: Builder, _value: Int) -> Int {
  emit(mut _b, Word, WordConstant { value: _value })
}

/// The bit that says a word is not 0.
pub fn truth(mut _b: Builder, _word: Int) -> Int {
  zero := constant(mut _b, 0)
  emit(mut _b, Bit, Compare { comparison: NotEqual, left: _word, right: zero })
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
pub fn end_block(mut _b: Builder, _end: Terminator, _next: Int) {
  mut _b.done.insert(_b.current, BasicBlock { instructions: _b.instructions, end: _end })
  mut _b.instructions = []
  mut _b.current = _next
}

/// The function built: the open block ends as unreachable, as does a block never opened.
pub fn finish(_builder: Builder) -> Routine {
  mut blocks: List[BasicBlock] = []
  for index in 0.._builder.blocks {
    if index == _builder.current {
      mut blocks.push(BasicBlock { instructions: _builder.instructions, end: Unreachable })
    } else {
      mut blocks.push(_builder.done.get(index) or BasicBlock { instructions: [], end: Unreachable })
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
