//! The mid-level IR: a program as functions of blocks of typed values, between the stored tree and LLVM.

/// What a value is: a 64-bit word (an integer, an atom's tag or an address), a truth bit, or nothing.
pub type ValueType =
  | Word
  | Bit
  | Nothing

/// The index of a value in its function: the parameters first, then the values its instructions define, each once.
pub type ValueIndex = Int where it >= 0

/// The index of a block in its function. BasicBlock 0 is where the function starts.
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

/// Whether a word is counted (SPEC.md 10.1). A `Plain` word is never the address of a counted block as far as its routine goes: an integer, a bit pattern, an atom's tag, an address the code manages by hand, a text of the program. A `Counted` word may be the address of a block; `release` names the routine that takes one holder from a value of its type, and frees the block and lets go of what it holds when none is left.
pub type Kind =
  | Plain
  | Counted { pub release: String }

pub type Operation =
  /// The word `value`.
  | WordConstant { pub value: Int }
  /// The address of the program's text at `text`: a block of a header word, the length in bytes, and the bytes.
  | TextAddress { pub text: Int }
  /// The address of the function `function`.
  | FunctionAddress { pub function: String }
  /// WordArithmetic on two words that keeps the low 64 bits.
  | WordArithmetic { pub operator: ArithmeticOperator, pub left: ValueIndex, pub right: ValueIndex }
  /// A comparison of two words, a bit.
  | Compare { pub comparison: Comparison, pub left: ValueIndex, pub right: ValueIndex }
  /// A bit as the word 1 or 0.
  | BitWord { pub bit: ValueIndex }
  /// The word at `address` plus `offset` words.
  | Load { pub address: ValueIndex, pub offset: Int }
  /// Writes the word `value` at `address` plus `offset` words, where no value was held: a word of a block just allocated, or a place whose value was taken out.
  | Store { pub address: ValueIndex, pub offset: Int, pub value: ValueIndex }
  /// Writes the word `value` at `address` plus `offset` words, and gives the word that was there, which the routine now holds. With an offset other than 0 the address is a block held once (the result of a `Unique`).
  | Replace { pub address: ValueIndex, pub offset: Int, pub value: ValueIndex }
  /// The address of the word at `offset` of a block held once (the result of a `Unique`): the place of a part, for a callee to change.
  | PartAddress { pub block: ValueIndex, pub offset: Int }
  /// The word in a slot.
  | ReadSlot { pub slot: SlotIndex }
  /// Writes a word to a slot that holds no value.
  | WriteSlot { pub slot: SlotIndex, pub value: ValueIndex }
  /// Writes a word to a slot, and gives the word that was there, which the routine now holds.
  | SwapSlot { pub slot: SlotIndex, pub value: ValueIndex }
  /// The address of a slot.
  | SlotAddress { pub slot: SlotIndex }
  /// The word `value` as a value of its own, seen as another type. It holds nothing.
  | Same { pub value: ValueIndex }
  /// The word `value` as a value that holds the count the word came with: what hand-managed code made or took out of raw memory.
  | Take { pub value: ValueIndex }
  /// A block with what `value` holds that is held once: `value` itself when one place holds it, else the copy the routine `copy` makes. It takes the holder `value` was given with.
  | Unique { pub value: ValueIndex, pub copy: String }
  /// A call of a function or an extern of the program by name.
  | CallNamed { pub function: String, pub arguments: List[ValueIndex] }
  /// A call of the function at `address`, which takes and gives words.
  | CallAddress { pub address: ValueIndex, pub arguments: List[ValueIndex] }
  /// One more holder of a value. The counting pass emits it.
  | Dup { pub value: ValueIndex }
  /// One holder fewer, by the routine `release` of the value's type. The counting pass emits it.
  | Drop { pub value: ValueIndex, pub release: String }
  /// One more holder, written by hand-managed code: a value stored in raw memory. Outside the balance `counts_balance` checks.
  | Retain { pub value: ValueIndex }
  /// One holder fewer, written by hand-managed code. Outside the balance `counts_balance` checks.
  | Release { pub value: ValueIndex, pub release: String }

/// An instruction: the value it defines, that value's type, and what it does.
pub type Instruction = { pub defines: ValueIndex, pub gives: ValueType, pub operation: Operation }

/// How a block ends.
pub type Terminator =
  | Jump { pub block: BlockIndex }
  | Branch { pub condition: ValueIndex, pub then: BlockIndex, pub otherwise: BlockIndex }
  | ReturnValue { pub value: ValueIndex }
  | ReturnNothing
  /// After a call that never returns.
  | Unreachable

pub type BasicBlock = { pub instructions: List[Instruction], pub end: Terminator }

pub type Routine = {
  pub name: String,
  pub parameters: List[ValueType],
  pub result: ValueType,
  /// How many values the function has: its parameters and what its instructions define.
  pub values: Int,
  pub slots: Int,
  pub blocks: List[BasicBlock],
  /// The kind of each value, by its index. A value past the list's end is `Plain`.
  pub value_kinds: List[Kind],
  /// The kind of each slot. A counted slot holds one count of the block its word is the address of.
  pub slot_kinds: List[Kind],
  /// The kind of the result: the caller holds a counted result.
  pub result_kind: Kind,
  /// Whether the routine's counts are written by hand (a release routine, a copy routine): the counting pass leaves it as it is, and its balance is not checked.
  pub by_hand: Bool,
}

/// A C function the program calls. What it gives is a plain word: code that knows the word holds a count says so with a `Take`.
pub type ForeignFunction = { pub name: String, pub parameters: List[ValueType], pub result: ValueType }

/// A whole program. `entry` names the function `main` runs: it takes nothing and gives a word, the exit code.
pub type Program = {
  pub functions: List[Routine],
  pub externs: List[ForeignFunction],
  pub texts: List[String],
  pub entry: String,
}

/// What a callee takes and gives.
pub type Signature = { pub parameters: List[ValueType], pub result: ValueType, pub result_kind: Kind }

pub fn is_counted(_kind: Kind) -> Bool {
  _kind is Counted
}

/// The kind of a routine's value.
pub fn value_kind(_routine: Routine, _value: ValueIndex) -> Kind {
  _routine.value_kinds.get(_value) or Plain
}

/// The kind of a routine's slot.
pub fn slot_kind(_routine: Routine, _slot: SlotIndex) -> Kind {
  _routine.slot_kinds.get(_slot) or Plain
}

/// The signature of the function or extern named `name`.
pub fn signature_of(_program: Program, name: String) -> Signature? {
  for function in _program.functions {
    if function.name == name {
      return Some(Signature { parameters: function.parameters, result: function.result, result_kind: function.result_kind })
    }
  }
  for declared in _program.externs {
    if declared.name == name {
      return Some(Signature { parameters: declared.parameters, result: declared.result, result_kind: Plain })
    }
  }
  None
}

/// Whether the value at `index` is a parameter or defined in the current block before the instruction using it (`defined` holds those and their types), and has the type `wanted`.
fn usable(_function: Routine, defined: Dict[Int, ValueType], index: ValueIndex, wanted: ValueType) -> Bool {
  if index < _function.parameters.len() {
    return (_function.parameters.get(index) or Nothing) == wanted
  }
  match defined.get(index) {
    Some(found) => found == wanted,
    None => false,
  }
}

fn all_usable(_function: Routine, defined: Dict[Int, ValueType], indices: List[ValueIndex], wanted: List[ValueType]) -> Bool {
  if indices.len() != wanted.len() {
    return false
  }
  mut position := 0
  for index in indices {
    match wanted.get(position) {
      Some(expected) => {
        if !usable(_function, defined, index, wanted: expected) {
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
fn instruction_fits(_program: Program, _signatures: Dict[String, Signature], _function: Routine, defined: Dict[Int, ValueType], instruction: Instruction) -> Bool {
  match instruction.operation {
    WordConstant { .. } => instruction.gives == Word,
    TextAddress { text } => instruction.gives == Word && 0 <= text && text < _program.texts.len(),
    FunctionAddress { function } => instruction.gives == Word && _signatures.contains(function),
    WordArithmetic { left, right, .. } => instruction.gives == Word && usable(_function, defined, index: left, wanted: Word) && usable(_function, defined, index: right, wanted: Word),
    Compare { left, right, .. } => instruction.gives == Bit && usable(_function, defined, index: left, wanted: Word) && usable(_function, defined, index: right, wanted: Word),
    BitWord { bit } => instruction.gives == Word && usable(_function, defined, index: bit, wanted: Bit),
    Load { address, .. } => instruction.gives == Word && usable(_function, defined, index: address, wanted: Word),
    Store { address, value, .. } => instruction.gives == Nothing && usable(_function, defined, index: address, wanted: Word) && usable(_function, defined, index: value, wanted: Word),
    Replace { address, value, .. } => instruction.gives == Word && usable(_function, defined, index: address, wanted: Word) && usable(_function, defined, index: value, wanted: Word),
    PartAddress { block, .. } => instruction.gives == Word && usable(_function, defined, index: block, wanted: Word),
    ReadSlot { slot } => instruction.gives == Word && slot < _function.slots,
    WriteSlot { slot, value } => instruction.gives == Nothing && slot < _function.slots && usable(_function, defined, index: value, wanted: Word),
    SwapSlot { slot, value } => instruction.gives == Word && slot < _function.slots && usable(_function, defined, index: value, wanted: Word),
    SlotAddress { slot } => instruction.gives == Word && slot < _function.slots,
    Same { value } => instruction.gives == Word && usable(_function, defined, index: value, wanted: Word),
    Take { value } => instruction.gives == Word && usable(_function, defined, index: value, wanted: Word),
    Unique { value, copy } => instruction.gives == Word && usable(_function, defined, index: value, wanted: Word) && takes_one_word(_signatures, copy),
    CallNamed { function, arguments } => match _signatures.get(function) {
      Some(signature) => instruction.gives == signature.result && all_usable(_function, defined, indices: arguments, wanted: signature.parameters) && (!is_counted(signature.result_kind) || is_counted(value_kind(_function, instruction.defines))),
      None => false,
    },
    CallAddress { address, arguments } => instruction.gives == Word && usable(_function, defined, index: address, wanted: Word) && all_usable(_function, defined, indices: arguments, wanted: words(arguments.len())),
    Dup { value } => instruction.gives == Nothing && usable(_function, defined, index: value, wanted: Word) && is_counted(value_kind(_function, value)),
    Drop { value, release } => instruction.gives == Nothing && usable(_function, defined, index: value, wanted: Word) && is_counted(value_kind(_function, value)) && takes_one_word(_signatures, release),
    Retain { value } => instruction.gives == Nothing && usable(_function, defined, index: value, wanted: Word),
    Release { value, release } => instruction.gives == Nothing && usable(_function, defined, index: value, wanted: Word) && takes_one_word(_signatures, release),
  }
}

/// Whether `name` is a routine or a foreign function of one word that gives a word: what a release routine and a copy routine are.
fn takes_one_word(_signatures: Dict[String, Signature], _name: String) -> Bool {
  match _signatures.get(_name) {
    Some(signature) => signature.result == Word && signature.parameters.len() == 1 && (signature.parameters.get(0) or Nothing) == Word,
    None => false,
  }
}

/// Whether a block's end names blocks of the function and values of the block with the types it takes.
fn end_fits(_function: Routine, defined: Dict[Int, ValueType], end: Terminator) -> Bool {
  blocks := _function.blocks.len()
  match end {
    Jump { block } => block < blocks,
    Branch { condition, then, otherwise } => then < blocks && otherwise < blocks && usable(_function, defined, index: condition, wanted: Bit),
    ReturnValue { value } => _function.result != Nothing && usable(_function, defined, index: value, wanted: _function.result),
    ReturnNothing => _function.result == Nothing,
    Unreachable => true,
  }
}

/// Whether every block of a function fits: each instruction defines a value of its own after the parameters, uses values of its block defined before it, and each end fits.
pub fn function_fits(_program: Program, _function: Routine) -> Bool {
  fits_among(_program, signatures_of(_program), _function)
}

/// The signature of each routine and foreign function of a program, by name.
pub fn signatures_of(_program: Program) -> Dict[String, Signature] {
  mut signatures: Dict[String, Signature] = Dict {}
  for function in _program.functions {
    if !signatures.contains(function.name) {
      mut signatures.insert(function.name, Signature { parameters: function.parameters, result: function.result, result_kind: function.result_kind })
    }
  }
  for declared in _program.externs {
    if !signatures.contains(declared.name) {
      mut signatures.insert(declared.name, Signature { parameters: declared.parameters, result: declared.result, result_kind: Plain })
    }
  }
  signatures
}

/// `function_fits`, with the program's signatures already by name.
fn fits_among(_program: Program, _signatures: Dict[String, Signature], _function: Routine) -> Bool {
  if _function.blocks.len() == 0 {
    return false
  }
  mut taken: Set[Int] = Set {}
  for block in _function.blocks {
    mut defined: Dict[Int, ValueType] = Dict {}
    for instruction in block.instructions {
      if !instruction_fits(_program, _signatures, _function, defined, instruction) {
        return false
      }
      own := instruction.defines
      if own < _function.parameters.len() || own >= _function.values || taken.contains(own) {
        return false
      }
      mut taken.insert(own)
      mut defined.insert(own, instruction.gives)
    }
    if !end_fits(_function, defined, end: block.end) {
      return false
    }
  }
  true
}

/// Whether a slot is among those that may hold a value at a point of a routine: the ones `held` gives `true`.
pub fn may_hold(_held: Dict[Int, Bool], _slot: SlotIndex) -> Bool {
  _held.get(_slot) or false
}

/// The blocks a block's end goes to.
pub fn successors(_end: Terminator) -> List[BlockIndex] {
  match _end {
    Jump { block } => [block],
    Branch { then, otherwise, .. } => [then, otherwise],
    _ => [],
  }
}

/// What one instruction does to the slots that may hold a value: a counted value written to a counted slot is held, a plain one leaves the slot holding nothing, and a slot whose address is taken may be given a value by whoever has the address.
fn held_step(_routine: Routine, mut _held: Dict[Int, Bool], _operation: Operation) {
  match _operation {
    WriteSlot { slot, value } => {
      if is_counted(slot_kind(_routine, slot)) && is_counted(value_kind(_routine, value)) {
        mut _held.insert(slot, true)
      }
    },
    SwapSlot { slot, value } => {
      if is_counted(slot_kind(_routine, slot)) {
        now := is_counted(value_kind(_routine, value))
        if may_hold(_held, slot) != now {
          mut _held.insert(slot, now)
        }
      }
    },
    SlotAddress { slot } => {
      if is_counted(slot_kind(_routine, slot)) && !may_hold(_held, slot) {
        mut _held.insert(slot, true)
      }
    },
    _ => {},
  }
}

/// The slots of a routine that may hold a value where each block starts: those a path to the block gave a counted value and did not take it out of again, and those whose address a path took.
fn held_at_starts(_routine: Routine) -> List[Dict[Int, Bool]] {
  mut starts: List[Dict[Int, Bool]] = []
  for _ in _routine.blocks {
    mut starts.push(Dict {})
  }
  mut changed := true
  while changed {
    changed = false
    mut index := 0
    for block in _routine.blocks {
      mut held := starts.get(index) or Dict {}
      for instruction in block.instructions {
        held_step(_routine, mut held, instruction.operation)
      }
      for target in successors(block.end) {
        mut known := starts.get(target) or Dict {}
        mut grew := false
        for slot in held.keys() {
          if may_hold(held, slot) && !may_hold(known, slot) {
            mut known.insert(slot, true)
            grew = true
          }
        }
        if grew {
          mut starts[target] = known
          changed = true
        }
      }
      index += 1
    }
  }
  starts
}

/// Adds `change` to the holders a block has of a counted value.
fn credit(_routine: Routine, mut _credits: Dict[Int, Int], _value: ValueIndex, _change: Int) {
  if is_counted(value_kind(_routine, _value)) {
    now := (_credits.get(_value) or 0) + _change
    mut _credits.insert(_value, now)
  }
}

/// Whether one block's counts balance, from the slots that may hold a value where it starts. `owning` names the routines whose result the caller holds. Each counted value has a number of holders the block owes: one for the result of a call of such a routine or of a function value, of a `Take`, of a `Unique`, and for the word a `Replace` or a `SwapSlot` took out; one more for each `Dup`; one fewer for each place the value is given to (a counted slot, a word of a block, a place, a `Unique`, the caller) and for each `Drop`. The block balances when every such number is 0 where it ends, no `Drop` comes before another instruction, a `WriteSlot` is only to a slot that holds nothing, a `Replace` or a `PartAddress` inside a block is on a `Unique` of this block, a counted value is returned only by a routine whose result is counted, and a return leaves every slot holding nothing. A block that ends unreachable stops the program: it owes nothing.
fn block_balances(_owning: Set[String], _routine: Routine, _block: BasicBlock, _start: Dict[Int, Bool]) -> Bool {
  mut held := _start
  mut credits: Dict[Int, Int] = Dict {}
  mut unique: Set[Int] = Set {}
  mut dropping := false
  for instruction in _block.instructions {
    own := instruction.defines
    if dropping && !(instruction.operation is Drop) {
      return false
    }
    match instruction.operation {
      Store { value, .. } => credit(_routine, mut credits, value, -1),
      Replace { address, offset, value } => {
        if offset != 0 && !unique.contains(address) {
          return false
        }
        credit(_routine, mut credits, value, -1)
        credit(_routine, mut credits, own, 1)
      },
      PartAddress { block, .. } => {
        if !unique.contains(block) {
          return false
        }
      },
      WriteSlot { slot, value } => {
        if is_counted(slot_kind(_routine, slot)) {
          if may_hold(held, slot) {
            return false
          }
          credit(_routine, mut credits, value, -1)
        }
      },
      SwapSlot { slot, value } => {
        if is_counted(slot_kind(_routine, slot)) {
          credit(_routine, mut credits, value, -1)
          credit(_routine, mut credits, own, 1)
        }
      },
      Take { .. } => credit(_routine, mut credits, own, 1),
      Unique { value, .. } => {
        credit(_routine, mut credits, value, -1)
        credit(_routine, mut credits, own, 1)
        mut unique.insert(own)
      },
      CallNamed { function, .. } => {
        if _owning.contains(function) {
          credit(_routine, mut credits, own, 1)
        }
      },
      CallAddress { .. } => credit(_routine, mut credits, own, 1),
      Dup { value } => credit(_routine, mut credits, value, 1),
      Drop { value, .. } => {
        dropping = true
        credit(_routine, mut credits, value, -1)
      },
      _ => {},
    }
    held_step(_routine, mut held, instruction.operation)
  }
  mut returns := false
  match _block.end {
    Unreachable => {
      return true
    },
    ReturnValue { value } => {
      if is_counted(_routine.result_kind) {
        credit(_routine, mut credits, value, -1)
      } else if is_counted(value_kind(_routine, value)) {
        return false
      }
      returns = true
    },
    ReturnNothing => {
      returns = true
    },
    _ => {},
  }
  if returns {
    for slot in held.keys() {
      if may_hold(held, slot) {
        return false
      }
    }
  }
  for owed in credits.values() {
    if owed != 0 {
      return false
    }
  }
  true
}

/// The names of a program's routines whose result is counted: the caller of one holds what it gives.
pub fn owning_routines(_program: Program) -> Set[String] {
  mut names: Set[String] = Set {}
  for function in _program.functions {
    if is_counted(function.result_kind) {
      mut names.insert(function.name)
    }
  }
  names
}

/// Whether a routine's counts balance along every path of its blocks (`block_balances`, with the slots that may hold a value where each block starts). A routine whose counts are written by hand is taken as it is.
pub fn counts_balance(_owning: Set[String], _routine: Routine) -> Bool {
  if _routine.by_hand {
    return true
  }
  starts := held_at_starts(_routine)
  mut index := 0
  for block in _routine.blocks {
    if !block_balances(_owning, _routine, block, starts.get(index) or Dict {}) {
      return false
    }
    index += 1
  }
  true
}

/// Whether a program is well formed: names are defined once, every function fits and its counts balance, and the entry takes nothing and gives a word.
pub fn well_formed(_program: Program) -> Bool {
  mut names: Set[String] = Set {}
  owning := owning_routines(_program)
  signatures := signatures_of(_program)
  for function in _program.functions {
    if names.contains(function.name) {
      return false
    }
    mut names.insert(function.name)
    if !fits_among(_program, signatures, function) || !counts_balance(owning, function) {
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
  owning := owning_routines(_program)
  signatures := signatures_of(_program)
  for function in _program.functions {
    if !fits_among(_program, signatures, function) {
      return Some(function.name)
    }
    if !counts_balance(owning, function) {
      return Some(function.name + " (its counts do not balance)")
    }
  }
  None
}

/// The names a routine calls or takes the address of.
pub fn called_names(_routine: Routine) -> List[String] {
  mut names: List[String] = []
  for block in _routine.blocks {
    for instruction in block.instructions {
      match instruction.operation {
        CallNamed { function, .. } => {
          mut names.push(function)
        },
        FunctionAddress { function } => {
          mut names.push(function)
        },
        Unique { copy, .. } => {
          mut names.push(copy)
        },
        Drop { release, .. } => {
          mut names.push(release)
        },
        Release { release, .. } => {
          mut names.push(release)
        },
        _ => {},
      }
    }
  }
  names
}

/// Every name a well-formed program calls is one of its routines or foreign functions: so the LLVM text of it names only what it defines or declares.
law calls_are_defined(_program: Program where well_formed(it), _routine: Routine, _name: String)
  requires _program.functions.contains(_routine) && called_names(_routine).contains(_name)
  holds signature_of(_program, name: _name) is Some

/// In a well-formed program every routine fits: each value is defined once, before its uses in its block, with the type each use takes, and each block ends in one terminator that names blocks of the routine.
law routines_fit(_program: Program where well_formed(it), _routine: Routine)
  requires _program.functions.contains(_routine)
  holds function_fits(_program, _routine)

/// In a well-formed program the counts of every routine balance: on every path to a return each value the routine came to hold (a call's result, a word taken out of a place) is given to one place or dropped once, each value given to a place it did not hold is first given one more holder, and no slot is left holding a value. So no block is freed while a slot or a block holds it, and none is left with a holder that is gone.
law routines_balance(_program: Program where well_formed(it), _routine: Routine)
  requires _program.functions.contains(_routine)
  holds counts_balance(owning_routines(_program), _routine)
