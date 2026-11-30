//! Counting (SPEC.md 10.1): the pass that gives a lowered routine its count operations. Lowering says what each value is (its kind) and which stores take a place's old value; this pass says who holds what, and adds `Dup`, `Drop` and the taking of a slot's old word.
//! A counted slot holds one count of its word. A value a routine came to hold (a call's result, a word taken out of a place) is given to the first place that takes it, or dropped where its block ends. Any other value is borrowed: a parameter, a word read from a slot or from a block; a place that takes it is first given a holder of its own. Arguments are borrowed by the callee. A slot is let go of at the end of the last block that can still reach a read of it. Every `Drop` of a block comes after its other instructions, so nothing of a block reads a value a `Drop` of the block freed.
//! Counting frees everything because no block reaches itself: a word of a block is written when the block is made, or later, in place, when the block is held once; the value written was made before that write and was not reached from the block's place, which the language's `mut` rule keeps apart from every other argument.

use mir.{
  Program, Routine, BasicBlock, Instruction, Operation, ValueType, Kind, Plain, Counted, Word, Bit, Nothing,
  WordConstant, TextAddress, FunctionAddress, WordArithmetic, BitWord, Load, Store, Replace, PartAddress,
  ReadSlot, WriteSlot, SwapSlot, SlotAddress, Same, Take, Unique, CallNamed, CallAddress, Dup, Drop, Retain, Release,
  Compare, NotEqual, Jump, Branch, ReturnValue, ReturnNothing, Unreachable,
  is_counted, successors, counts_balance, owning_routines,
}

/// The routine `counted` gives balances: on every path to a return each value the routine came to hold is given to one place or dropped once, a value given to a place it was only lent is first given a holder, a parameter (always lent) is never dropped without one, a `WriteSlot` is only to a slot holding nothing, and no slot is left holding a value.
law counted_balances(_program: Program, _routine: Routine)
  requires _program.functions.contains(_routine)
  holds counts_balance(owning_routines(counted_program(_program)), counted(result_kinds(_program), _routine))

/// No instruction of a block follows a `Drop` of the block but another `Drop`: no value is used after the drop that may be its last.
law drops_come_last(_program: Program, _routine: Routine)
  requires _program.functions.contains(_routine)
  holds drops_last(counted(result_kinds(_program), _routine))

/// The pass never drops a parameter: a callee only borrows what it is given.
law parameters_stay_borrowed(_program: Program, _routine: Routine)
  requires _program.functions.contains(_routine)
  holds drops_no_parameter(counted(result_kinds(_program), _routine))

/// The pass adds count operations and nothing else: without them, with each taking of a slot's word read as the plain read or write it was, and with each slot that only copied a word within a block read as that word, a counted routine is the routine it was made from. So counting changes no result (SPEC.md 10.8, `memory_invisible`, for this pass).
law counting_keeps_the_work(_program: Program, _routine: Routine)
  requires _program.functions.contains(_routine)
  holds same_work(without_copies(complete_kinds(result_kinds(_program), _routine), _routine), counted(result_kinds(_program), _routine))

/// A word inside a block is replaced, and its address given out, only for a block held once: the result of a `Unique` of the same basic block. The pass keeps each `Unique` where lowering put it.
law in_place_only_when_held_once(_program: Program, _routine: Routine)
  requires _program.functions.contains(_routine)
  holds changes_only_unique(counted(result_kinds(_program), _routine))

/// Whether no instruction of a block follows a `Drop` of it but another `Drop`.
pub fn drops_last(_routine: Routine) -> Bool {
  for block in _routine.blocks {
    mut dropping := false
    for instruction in block.instructions {
      if instruction.operation is Drop {
        dropping = true
      } else if dropping {
        return false
      }
    }
  }
  true
}

/// Whether no `Drop` of a routine is of one of its parameters.
pub fn drops_no_parameter(_routine: Routine) -> Bool {
  for block in _routine.blocks {
    for instruction in block.instructions {
      match instruction.operation {
        Drop { value, .. } => {
          if value < _routine.parameters.len() {
            return false
          }
        },
        _ => {},
      }
    }
  }
  true
}

/// Whether every `Replace` inside a block and every `PartAddress` is on the result of a `Unique` of its basic block.
pub fn changes_only_unique(_routine: Routine) -> Bool {
  for block in _routine.blocks {
    mut unique: Set[Int] = Set {}
    for instruction in block.instructions {
      match instruction.operation {
        Unique { .. } => {
          mut unique.insert(instruction.defines)
        },
        Replace { address, offset, .. } => {
          if offset != 0 && !unique.contains(address) {
            return false
          }
        },
        PartAddress { block: changed, .. } => {
          if !unique.contains(changed) {
            return false
          }
        },
        _ => {},
      }
    }
  }
  true
}

/// An instruction's work without counts: nothing for a count operation and for the constant a taking writes, and a taking of a slot's word as the read or the write it stands for.
fn work_of(_routine: Routine, _instruction: Instruction, _zeros: Set[Int]) -> Operation? {
  match _instruction.operation {
    Dup { .. } => None,
    Drop { .. } => None,
    WordConstant { .. } => if _zeros.contains(_instruction.defines) {
      None
    } else {
      Some(_instruction.operation)
    },
    SwapSlot { slot, value } => if _zeros.contains(value) {
      if _instruction.defines < _routine.values {
        Some(ReadSlot { slot })
      } else {
        None
      }
    } else {
      Some(WriteSlot { slot, value })
    },
    _ => Some(_instruction.operation),
  }
}

/// Whether `after` does the work of `before` and no more: the same blocks with the same ends, and in each the same instructions in order once the count operations are left out. `before` has no `SwapSlot` of its own with a constant the pass made.
pub fn same_work(_before: Routine, _after: Routine) -> Bool {
  if _before.blocks.len() != _after.blocks.len() {
    return false
  }
  mut index := 0
  for block in _before.blocks {
    match _after.blocks.get(index) {
      Some(other) => {
        mut zeros: Set[Int] = Set {}
        for instruction in other.instructions {
          if instruction.defines >= _before.values && instruction.operation is WordConstant {
            mut zeros.insert(instruction.defines)
          }
        }
        mut work: List[Operation] = []
        for instruction in other.instructions {
          match work_of(_before, instruction, zeros) {
            Some(operation) => {
              mut work.push(operation)
            },
            None => {},
          }
        }
        mut wanted: List[Operation] = []
        for instruction in block.instructions {
          match instruction.operation {
            Retain { .. } => {},
            Release { .. } => {},
            SwapSlot { slot, value } => {
              mut wanted.push(WriteSlot { slot, value })
            },
            _ => {
              mut wanted.push(instruction.operation)
            },
          }
        }
        mut kept: List[Operation] = []
        for operation in work {
          match operation {
            Retain { .. } => {},
            Release { .. } => {},
            _ => {
              mut kept.push(operation)
            },
          }
        }
        if kept != wanted || block.end != other.end {
          return false
        }
      },
      None => {
        return false
      },
    }
    index += 1
  }
  true
}

/// The kind of the result of each routine of a program whose result is counted, by the routine's name.
pub fn result_kinds(_program: Program) -> Dict[String, Kind] {
  mut kinds: Dict[String, Kind] = Dict {}
  for function in _program.functions {
    if is_counted(function.result_kind) {
      mut kinds.insert(function.name, function.result_kind)
    }
  }
  kinds
}

/// A program with every routine counted.
pub fn counted_program(_program: Program) -> Program {
  results := result_kinds(_program)
  mut functions: List[Routine] = []
  for function in _program.functions {
    mut functions.push(counted(results, function))
  }
  Program { functions, externs: _program.externs, texts: _program.texts, entry: _program.entry }
}

/// What the pass knows of a routine before it rewrites it: each counted value's and slot's kind, the values that are never a block's address, the slots only lent a parameter, and the slots whose address is taken.
type Facts = {
  results: Dict[String, Kind],
  values: Dict[Int, Kind],
  slots: Dict[Int, Kind],
  lent: Set[Int],
  pinned: Set[Int],
}

fn kind_at(_kinds: Dict[Int, Kind], _index: Int) -> Kind {
  _kinds.get(_index) or Plain
}

/// Whether an operation's value is never the address of a counted block: a constant, a text of the program, arithmetic, an address the routine made.
fn never_counted(_operation: Operation) -> Bool {
  match _operation {
    WordConstant { .. } => true,
    TextAddress { .. } => true,
    FunctionAddress { .. } => true,
    WordArithmetic { .. } => true,
    Compare { .. } => true,
    BitWord { .. } => true,
    SlotAddress { .. } => true,
    PartAddress { .. } => true,
    _ => false,
  }
}

/// The kinds of a routine's values and slots, completed: lowering gave the kind of each value it knew the type of; a call's result has the kind its callee gives; a slot has the kind of a value written to it or read from it, and so do the other values written to it and read from it.
fn complete_kinds(_results: Dict[String, Kind], _routine: Routine) -> Facts {
  mut values: Dict[Int, Kind] = Dict {}
  mut never: Set[Int] = Set {}
  for block in _routine.blocks {
    for instruction in block.instructions {
      if never_counted(instruction.operation) {
        mut never.insert(instruction.defines)
      }
    }
  }
  mut index := 0
  for kind in _routine.value_kinds {
    if kind is Counted && !never.contains(index) {
      mut values.insert(index, kind)
    }
    index += 1
  }
  for block in _routine.blocks {
    for instruction in block.instructions {
      match instruction.operation {
        CallNamed { function, .. } => {
          match _results.get(function) {
            Some(kind) => {
              if !values.contains(instruction.defines) {
                mut values.insert(instruction.defines, kind)
              }
            },
            None => {},
          }
        },
        _ => {},
      }
    }
  }
  mut slots: Dict[Int, Kind] = Dict {}
  mut changed := true
  while changed {
    changed = false
    for block in _routine.blocks {
      for instruction in block.instructions {
        own := instruction.defines
        match instruction.operation {
          ReadSlot { slot } => {
            if values.contains(own) && !slots.contains(slot) {
              kind := kind_at(values, own)
              mut slots.insert(slot, kind)
              changed = true
            }
            if slots.contains(slot) && !values.contains(own) {
              kind := kind_at(slots, slot)
              mut values.insert(own, kind)
              changed = true
            }
          },
          WriteSlot { slot, value } => {
            if values.contains(value) && !slots.contains(slot) {
              kind := kind_at(values, value)
              mut slots.insert(slot, kind)
              changed = true
            }
            if slots.contains(slot) && !values.contains(value) && !never.contains(value) {
              kind := kind_at(slots, slot)
              mut values.insert(value, kind)
              changed = true
            }
          },
          SwapSlot { slot, value } => {
            if values.contains(value) && !slots.contains(slot) {
              kind := kind_at(values, value)
              mut slots.insert(slot, kind)
              changed = true
            }
            if values.contains(own) && !slots.contains(slot) {
              kind := kind_at(values, own)
              mut slots.insert(slot, kind)
              changed = true
            }
            if slots.contains(slot) && !values.contains(value) && !never.contains(value) {
              kind := kind_at(slots, slot)
              mut values.insert(value, kind)
              changed = true
            }
            if slots.contains(slot) && !values.contains(own) {
              kind := kind_at(slots, slot)
              mut values.insert(own, kind)
              changed = true
            }
          },
          Replace { value, .. } => {
            if values.contains(value) && !values.contains(own) {
              kind := kind_at(values, value)
              mut values.insert(own, kind)
              changed = true
            }
            if values.contains(own) && !values.contains(value) && !never.contains(value) {
              kind := kind_at(values, own)
              mut values.insert(value, kind)
              changed = true
            }
          },
          Unique { value, .. } => {
            if values.contains(value) && !values.contains(own) {
              kind := kind_at(values, value)
              mut values.insert(own, kind)
              changed = true
            }
            if values.contains(own) && !values.contains(value) && !never.contains(value) {
              kind := kind_at(values, own)
              mut values.insert(value, kind)
              changed = true
            }
          },
          _ => {},
        }
      }
    }
  }
  mut pinned: Set[Int] = Set {}
  mut unlent: Set[Int] = Set {}
  mut first: Set[Int] = Set {}
  mut loaded: Set[Int] = Set {}
  mut at := 0
  for block in _routine.blocks {
    for instruction in block.instructions {
      match instruction.operation {
        SlotAddress { slot } => {
          mut pinned.insert(slot)
        },
        SwapSlot { slot, .. } => {
          mut unlent.insert(slot)
        },
        Load { address, .. } => {
          if at == 0 && address < _routine.parameters.len() && values.contains(address) {
            mut loaded.insert(instruction.defines)
          }
        },
        WriteSlot { slot, value } => {
          if slots.contains(slot) {
            if at == 0 && !first.contains(slot) && !unlent.contains(slot) && (value < _routine.parameters.len() || loaded.contains(value)) {
              mut first.insert(slot)
            } else {
              mut unlent.insert(slot)
            }
          }
        },
        _ => {},
      }
    }
    at += 1
  }
  mut lent: Set[Int] = Set {}
  for slot in first.to_list() {
    if !unlent.contains(slot) && !pinned.contains(slot) {
      mut lent.insert(slot)
    }
  }
  Facts { results: _results, values, slots, lent, pinned }
}

/// A routine without its copies of a block's own: a counted slot written once, with a word read from another slot that only this routine writes or with a parameter, and read only after that in the same block, is left out, and each read of it is the word itself. The word stays good to the block's end: the slot it was read from is let go of no earlier, and no callee can change a block that slot holds.
fn without_copies(_facts: Facts, _routine: Routine) -> Routine {
  mut written: Dict[Int, Int] = Dict {}
  mut source: Dict[Int, Int] = Dict {}
  mut refused: Set[Int] = Set {}
  mut at := 0
  for block in _routine.blocks {
    mut borrowed: Set[Int] = Set {}
    for instruction in block.instructions {
      match instruction.operation {
        ReadSlot { slot } => {
          if (written.get(slot) or -1) != at {
            mut refused.insert(slot)
          }
          if _facts.slots.contains(slot) && !_facts.pinned.contains(slot) {
            mut borrowed.insert(instruction.defines)
          }
        },
        WriteSlot { slot, value } => {
          if written.contains(slot) || !(value < _routine.parameters.len() || borrowed.contains(value)) {
            mut refused.insert(slot)
          }
          mut written.insert(slot, at)
          mut source.insert(slot, value)
        },
        SwapSlot { slot, .. } => {
          mut refused.insert(slot)
        },
        SlotAddress { slot } => {
          mut refused.insert(slot)
        },
        _ => {},
      }
    }
    at += 1
  }
  mut copies: Set[Int] = Set {}
  for slot in written.keys() {
    if !refused.contains(slot) && _facts.slots.contains(slot) && !_facts.lent.contains(slot) {
      mut copies.insert(slot)
    }
  }
  if copies.len() == 0 {
    return _routine
  }
  mut blocks: List[BasicBlock] = []
  for block in _routine.blocks {
    mut instructions: List[Instruction] = []
    for instruction in block.instructions {
      match instruction.operation {
        ReadSlot { slot } => {
          if copies.contains(slot) {
            mut instructions.push(Instruction { defines: instruction.defines, gives: Word, operation: Same { value: source.get(slot) or 0 } })
          } else {
            mut instructions.push(instruction)
          }
        },
        WriteSlot { slot, .. } => {
          if !copies.contains(slot) {
            mut instructions.push(instruction)
          }
        },
        _ => {
          mut instructions.push(instruction)
        },
      }
    }
    mut blocks.push(BasicBlock { instructions, end: block.end })
  }
  Routine {
    name: _routine.name,
    parameters: _routine.parameters,
    result: _routine.result,
    values: _routine.values,
    slots: _routine.slots,
    blocks,
    value_kinds: _routine.value_kinds,
    slot_kinds: _routine.slot_kinds,
    result_kind: _routine.result_kind,
    by_hand: _routine.by_hand,
  }
}

/// Whether the pass follows a slot's value from block to block: a counted slot that is not lent and whose address is not taken.
fn followed(_facts: Facts, _slot: Int) -> Bool {
  _facts.slots.contains(_slot) && !_facts.lent.contains(_slot) && !_facts.pinned.contains(_slot)
}

/// The followed slots a block reads before it writes them, and those it writes.
type BlockSlots = { reads: List[Int], writes: Set[Int] }

fn block_slots(_facts: Facts, _block: BasicBlock) -> BlockSlots {
  mut reads: List[Int] = []
  mut read: Set[Int] = Set {}
  mut writes: Set[Int] = Set {}
  for instruction in _block.instructions {
    match instruction.operation {
      ReadSlot { slot } => {
        if followed(_facts, slot) && !writes.contains(slot) && !read.contains(slot) {
          mut read.insert(slot)
          mut reads.push(slot)
        }
      },
      SwapSlot { slot, .. } => {
        if followed(_facts, slot) {
          if !writes.contains(slot) && !read.contains(slot) {
            mut read.insert(slot)
            mut reads.push(slot)
          }
          mut writes.insert(slot)
        }
      },
      WriteSlot { slot, .. } => {
        if followed(_facts, slot) {
          mut writes.insert(slot)
        }
      },
      _ => {},
    }
  }
  BlockSlots { reads, writes }
}

/// The followed slots that are read on some path from the start of each block before they are written: the slots live there.
fn live_at_starts(_facts: Facts, _routine: Routine) -> List[Set[Int]] {
  mut summaries: List[BlockSlots] = []
  mut live: List[Set[Int]] = []
  for block in _routine.blocks {
    summary := block_slots(_facts, block)
    mut summaries.push(summary)
    mut start: Set[Int] = Set {}
    for slot in summary.reads {
      mut start.insert(slot)
    }
    mut live.push(start)
  }
  count := _routine.blocks.len()
  mut changed := true
  while changed {
    changed = false
    mut back := count
    while back > 0 {
      back -= 1
      match _routine.blocks.get(back) {
        Some(block) => {
          mut start := live.get(back) or Set {}
          mut grew := false
          written := match summaries.get(back) {
            Some(summary) => summary.writes,
            None => Set {},
          }
          for target in successors(block.end) {
            for slot in (live.get(target) or Set {}).to_list() {
              if !written.contains(slot) && !start.contains(slot) {
                mut start.insert(slot)
                grew = true
              }
            }
          }
          if grew {
            mut live[back] = start
            changed = true
          }
        },
        None => {},
      }
    }
  }
  live
}

/// The followed slots live where a block ends: those live at the start of a block it goes to.
fn live_after(_live: List[Set[Int]], _block: BasicBlock) -> Set[Int] {
  mut after: Set[Int] = Set {}
  for target in successors(_block.end) {
    for slot in (_live.get(target) or Set {}).to_list() {
      mut after.insert(slot)
    }
  }
  after
}

fn holds_now(_held: Dict[Int, Bool], _slot: Int) -> Bool {
  _held.get(_slot) or false
}

fn set_held(mut _held: Dict[Int, Bool], _slot: Int, _now: Bool) {
  if holds_now(_held, _slot) != _now {
    mut _held.insert(_slot, _now)
  }
}

/// What a block's instructions do to the followed slots that may hold a value, as the pass will leave them: a counted value written is held; a slot not live after the block is let go of at its end.
fn held_through(_facts: Facts, _block: BasicBlock, _start: Dict[Int, Bool], _after: Set[Int]) -> Dict[Int, Bool] {
  mut held := _start
  for instruction in _block.instructions {
    match instruction.operation {
      WriteSlot { slot, value } => {
        if followed(_facts, slot) {
          set_held(mut held, slot, _facts.values.contains(value))
        }
      },
      SwapSlot { slot, value } => {
        if followed(_facts, slot) {
          set_held(mut held, slot, _facts.values.contains(value))
        }
      },
      _ => {},
    }
  }
  for slot in held.keys() {
    if holds_now(held, slot) && !_after.contains(slot) {
      mut held.insert(slot, false)
    }
  }
  held
}

/// The followed slots that may hold a value where each block starts.
fn held_at_starts(_facts: Facts, _routine: Routine, _live: List[Set[Int]]) -> List[Dict[Int, Bool]] {
  mut starts: List[Dict[Int, Bool]] = []
  for _ in _routine.blocks {
    mut starts.push(Dict {})
  }
  mut changed := true
  while changed {
    changed = false
    mut index := 0
    for block in _routine.blocks {
      held := held_through(_facts, block, starts.get(index) or Dict {}, live_after(_live, block))
      for target in successors(block.end) {
        mut known := starts.get(target) or Dict {}
        mut grew := false
        for slot in held.keys() {
          if holds_now(held, slot) && !holds_now(known, slot) {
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

/// A block being rewritten: its instructions so far, the next value's index, the kinds of the values the pass made, the values the block holds and has not given away, those it gave away, and the drops it owes at its end.
type Rewrite = {
  instructions: List[Instruction],
  values: Int,
  made: Dict[Int, Kind],
  holding: List[Int],
  held: Set[Int],
  given: Set[Int],
  drops: List[Operation],
}

fn add(mut _r: Rewrite, _gives: ValueType, _operation: Operation) -> Int {
  defines := _r.values
  mut _r.values = defines + 1
  mut _r.instructions.push(Instruction { defines, gives: _gives, operation: _operation })
  defines
}

/// Says the block holds a counted value it must give to a place or drop.
fn hold(_facts: Facts, mut _r: Rewrite, _value: Int) {
  if _facts.values.contains(_value) || _r.made.contains(_value) {
    mut _r.holding.push(_value)
    mut _r.held.insert(_value)
  }
}

/// A place takes a value: one the block holds and has not given away is given; any other counted value gets one more holder first.
fn give(_facts: Facts, mut _r: Rewrite, _value: Int) {
  if !_facts.values.contains(_value) && !_r.made.contains(_value) {
    return
  }
  if _r.held.contains(_value) && !_r.given.contains(_value) {
    mut _r.given.insert(_value)
  } else {
    _ := add(mut _r, Nothing, Dup { value: _value })
  }
}

fn release_of(_kind: Kind) -> String {
  match _kind {
    Counted { release } => release,
    Plain => "",
  }
}

/// Takes a slot's word out, leaving it holding nothing, and owes a drop of the word.
fn let_go(_facts: Facts, mut _r: Rewrite, _slot: Int) {
  zero := add(mut _r, Word, WordConstant { value: 0 })
  former := add(mut _r, Word, SwapSlot { slot: _slot, value: zero })
  kind := kind_at(_facts.slots, _slot)
  mut _r.made.insert(former, kind)
  mut _r.drops.push(Drop { value: former, release: release_of(kind) })
}

/// One block with its count operations. `start` holds the followed slots that may hold a value where it starts, `after` those live where it ends; the next free value index goes in and out through `values`.
fn counted_block(_facts: Facts, _routine: Routine, _block: BasicBlock, _start: Dict[Int, Bool], _after: Set[Int], mut _values: Int, mut _made: Dict[Int, Kind]) -> BasicBlock {
  mut last: Dict[Int, Int] = Dict {}
  mut reads: Dict[Int, Int] = Dict {}
  mut position := 0
  for instruction in _block.instructions {
    match instruction.operation {
      ReadSlot { slot } => {
        if followed(_facts, slot) {
          mut last.insert(slot, position)
          seen := (reads.get(slot) or 0) + 1
          mut reads.insert(slot, seen)
        }
      },
      WriteSlot { slot, .. } => {
        if followed(_facts, slot) {
          mut last.insert(slot, position)
        }
      },
      SwapSlot { slot, .. } => {
        if followed(_facts, slot) {
          mut last.insert(slot, position)
        }
      },
      _ => {},
    }
    position += 1
  }
  returns := _block.end is ReturnValue || _block.end is ReturnNothing
  mut held := _start
  mut r := Rewrite { instructions: [], values: _values, made: Dict {}, holding: [], held: Set {}, given: Set {}, drops: [] }
  position = 0
  for instruction in _block.instructions {
    own := instruction.defines
    match instruction.operation {
      ReadSlot { slot } => {
        if followed(_facts, slot) && holds_now(held, slot) && !_after.contains(slot) && (last.get(slot) or -1) == position && (reads.get(slot) or 0) == 1 {
          zero := add(mut r, Word, WordConstant { value: 0 })
          mut r.instructions.push(Instruction { defines: own, gives: Word, operation: SwapSlot { slot, value: zero } })
          mut held.insert(slot, false)
          hold(_facts, mut r, own)
        } else {
          mut r.instructions.push(instruction)
        }
      },
      WriteSlot { slot, value } => {
        if _facts.slots.contains(slot) && !_facts.lent.contains(slot) {
          give(_facts, mut r, value)
          if _facts.pinned.contains(slot) || holds_now(held, slot) {
            former := add(mut r, Word, SwapSlot { slot, value })
            kind := kind_at(_facts.slots, slot)
            mut r.made.insert(former, kind)
            mut r.drops.push(Drop { value: former, release: release_of(kind) })
          } else {
            mut r.instructions.push(instruction)
          }
          if followed(_facts, slot) {
            set_held(mut held, slot, _facts.values.contains(value))
          }
        } else {
          mut r.instructions.push(instruction)
        }
      },
      SwapSlot { slot, value } => {
        if _facts.slots.contains(slot) {
          give(_facts, mut r, value)
          mut r.instructions.push(instruction)
          hold(_facts, mut r, own)
          if followed(_facts, slot) {
            set_held(mut held, slot, _facts.values.contains(value))
          }
        } else {
          mut r.instructions.push(instruction)
        }
      },
      Store { value, .. } => {
        give(_facts, mut r, value)
        mut r.instructions.push(instruction)
      },
      Replace { value, .. } => {
        give(_facts, mut r, value)
        mut r.instructions.push(instruction)
        hold(_facts, mut r, own)
      },
      Unique { value, .. } => {
        give(_facts, mut r, value)
        mut r.instructions.push(instruction)
        hold(_facts, mut r, own)
      },
      Take { .. } => {
        mut r.instructions.push(instruction)
        hold(_facts, mut r, own)
      },
      CallNamed { function, .. } => {
        mut r.instructions.push(instruction)
        if _facts.results.contains(function) {
          hold(_facts, mut r, own)
        }
      },
      CallAddress { .. } => {
        mut r.instructions.push(instruction)
        hold(_facts, mut r, own)
      },
      Retain { value } => {
        if _facts.values.contains(value) {
          mut r.instructions.push(instruction)
        }
      },
      Release { value, .. } => {
        if _facts.values.contains(value) {
          mut r.instructions.push(Instruction { defines: own, gives: Nothing, operation: Release { value, release: release_of(kind_at(_facts.values, value)) } })
        }
      },
      _ => {
        mut r.instructions.push(instruction)
      },
    }
    position += 1
  }
  match _block.end {
    Unreachable => {},
    _ => {
      match _block.end {
        ReturnValue { value } => {
          if is_counted(_routine.result_kind) {
            give(_facts, mut r, value)
          }
        },
        _ => {},
      }
      for slot in held.keys() {
        if holds_now(held, slot) && !_after.contains(slot) {
          let_go(_facts, mut r, slot)
        }
      }
      if returns {
        for slot in _facts.pinned.to_list() {
          if _facts.slots.contains(slot) {
            let_go(_facts, mut r, slot)
          }
        }
      }
      for value in r.holding {
        if !r.given.contains(value) {
          kind := match r.made.get(value) {
            Some(found) => found,
            None => kind_at(_facts.values, value),
          }
          mut r.drops.push(Drop { value, release: release_of(kind) })
        }
      }
      for drop in r.drops {
        _ := add(mut r, Nothing, drop)
      }
    },
  }
  for value in r.made.keys() {
    mut _made.insert(value, kind_at(r.made, value))
  }
  _values = r.values
  BasicBlock { instructions: r.instructions, end: _block.end }
}

/// A routine with its count operations (the module's first lines say where each goes). `results` gives the kind of each routine's counted result: a caller holds one. A routine whose counts are written by hand is given its kinds and nothing else.
pub fn counted(_results: Dict[String, Kind], _routine: Routine) -> Routine {
  if _routine.by_hand {
    return _routine
  }
  facts := complete_kinds(_results, _routine)
  direct := without_copies(facts, _routine)
  live := live_at_starts(facts, direct)
  starts := held_at_starts(facts, direct, live)
  mut values := _routine.values
  mut made: Dict[Int, Kind] = Dict {}
  mut blocks: List[BasicBlock] = []
  mut index := 0
  for block in direct.blocks {
    mut blocks.push(counted_block(facts, _routine, block, starts.get(index) or Dict {}, live_after(live, block), mut values, mut made))
    index += 1
  }
  mut value_kinds: List[Kind] = []
  for value in 0..values {
    mut value_kinds.push(match made.get(value) {
      Some(kind) => kind,
      None => kind_at(facts.values, value),
    })
  }
  mut slot_kinds: List[Kind] = []
  for slot in 0.._routine.slots {
    if facts.lent.contains(slot) {
      mut slot_kinds.push(Plain)
    } else {
      mut slot_kinds.push(kind_at(facts.slots, slot))
    }
  }
  Routine {
    name: _routine.name,
    parameters: _routine.parameters,
    result: _routine.result,
    values,
    slots: _routine.slots,
    blocks,
    value_kinds,
    slot_kinds,
    result_kind: _routine.result_kind,
    by_hand: false,
  }
}

/// A routine of `blocks` with `parameters` word parameters, `values` values and `slots` slots, whose values `counted_values` are of a counted kind and whose result is counted when `gives`.
fn sample_routine(_name: String, _parameters: Int, _values: Int, _slots: Int, _blocks: List[BasicBlock], _counted_values: List[Int], _gives: Bool) -> Routine {
  kind := Counted { release: "release" }
  mut parameters: List[ValueType] = []
  for _ in 0.._parameters {
    mut parameters.push(Word)
  }
  mut value_kinds: List[Kind] = []
  for value in 0.._values {
    if _counted_values.contains(value) {
      mut value_kinds.push(kind)
    } else {
      mut value_kinds.push(Plain)
    }
  }
  Routine {
    name: _name,
    parameters,
    result: Word,
    values: _values,
    slots: _slots,
    blocks: _blocks,
    value_kinds,
    slot_kinds: [],
    result_kind: if _gives {
      kind
    } else {
      Plain
    },
    by_hand: false,
  }
}

fn sample_instruction(_defines: Int, _operation: Operation) -> Instruction {
  gives := match _operation {
    WriteSlot { .. } => Nothing,
    Store { .. } => Nothing,
    _ => Word,
  }
  Instruction { defines: _defines, gives, operation: _operation }
}

/// Sample routines the laws are run on: a result kept in a slot and returned; a parameter kept, stored in a block and returned; a slot written on one path of two and read after both; a loop that writes a slot again each time round.
fn sample_program() -> Program {
  make := sample_routine("make", 0, 1, 0, [
    BasicBlock { instructions: [sample_instruction(0, WordConstant { value: 0 })], end: ReturnValue { value: 0 } },
  ], [], true)
  kept := sample_routine("kept", 0, 2, 1, [
    BasicBlock { instructions: [
      sample_instruction(0, CallNamed { function: "make", arguments: [] }),
      sample_instruction(1, WriteSlot { slot: 0, value: 0 }),
    ], end: Jump { block: 1 } },
    BasicBlock { instructions: [], end: Unreachable },
  ], [], true)
  stored := sample_routine("stored", 2, 7, 1, [
    BasicBlock { instructions: [
      sample_instruction(2, WriteSlot { slot: 0, value: 0 }),
      sample_instruction(3, ReadSlot { slot: 0 }),
      sample_instruction(4, Store { address: 1, offset: 1, value: 3 }),
      sample_instruction(5, CallNamed { function: "make", arguments: [] }),
      sample_instruction(6, ReadSlot { slot: 0 }),
    ], end: ReturnValue { value: 6 } },
  ], [0], true)
  mut branch_blocks: List[BasicBlock] = []
  mut branch_blocks.push(BasicBlock { instructions: [
    sample_instruction(1, WordConstant { value: 0 }),
    Instruction { defines: 2, gives: Bit, operation: Compare { comparison: NotEqual, left: 0, right: 1 } },
  ], end: Branch { condition: 2, then: 1, otherwise: 2 } })
  mut branch_blocks.push(BasicBlock { instructions: [
    sample_instruction(3, CallNamed { function: "make", arguments: [] }),
    sample_instruction(4, WriteSlot { slot: 0, value: 3 }),
  ], end: Jump { block: 2 } })
  mut branch_blocks.push(BasicBlock { instructions: [
    sample_instruction(5, ReadSlot { slot: 0 }),
    sample_instruction(6, CallNamed { function: "kept", arguments: [] }),
    sample_instruction(7, WriteSlot { slot: 0, value: 6 }),
  ], end: Jump { block: 1 } })
  branches := sample_routine("branches", 1, 8, 1, branch_blocks, [5], false)
  Program { functions: [make, kept, stored, branches], externs: [], texts: [], entry: "make" }
}

/// the pass's laws hold of the sample routines: counts balance, drops come last, no parameter is dropped, nothing but counts is added
test the_laws_hold_of_the_samples {
  program := sample_program()
  results := result_kinds(program)
  whole := counted_program(program)
  owning := owning_routines(whole)
  for routine in program.functions {
    made := counted(results, routine)
    assert counts_balance(owning, made)
    assert drops_last(made)
    assert drops_no_parameter(made)
    assert changes_only_unique(made)
    assert same_work(without_copies(complete_kinds(results, routine), routine), made)
  }
}

/// a routine that holds a call's result and lets it go nowhere does not balance, and neither does one that drops its parameter
test the_balance_refuses_a_leak_and_a_drop_of_a_parameter {
  program := sample_program()
  owning := owning_routines(program)
  leak := sample_routine("leak", 0, 2, 0, [
    BasicBlock { instructions: [
      sample_instruction(0, CallNamed { function: "make", arguments: [] }),
      sample_instruction(1, WordConstant { value: 0 }),
    ], end: ReturnValue { value: 1 } },
  ], [0], false)
  assert !counts_balance(owning, leak)
  taken := sample_routine("taken", 1, 3, 0, [
    BasicBlock { instructions: [
      sample_instruction(1, WordConstant { value: 0 }),
      Instruction { defines: 2, gives: Nothing, operation: Drop { value: 0, release: "release" } },
    ], end: ReturnValue { value: 1 } },
  ], [0], false)
  assert !counts_balance(owning, taken)
  assert !drops_no_parameter(taken)
}
