//! LLVM IR as text from the mid-level IR: one LLVM function per function, every value an `i64`, an `i1` or nothing.

use mir.{
  Program,
  Routine,
  Instruction,
  Terminator,
  ValueType,
  ForeignFunction,
  Signature,
  signatures_of,
  slot_kind,
  is_counted,
  ArithmeticOperator,
  Comparison,
  Word,
  Bit,
  Nothing,
  WrappingAdd,
  WrappingSubtract,
  WrappingMultiply,
  AndBits,
  OrBits,
  XorBits,
  ShiftLeft,
  ShiftRightSigned,
  ShiftRightUnsigned,
  Equal,
  NotEqual,
  LessSigned,
  LessOrEqualSigned,
  LessUnsigned,
  LessOrEqualUnsigned,
  WordConstant,
  TextAddress,
  FunctionAddress,
  WordArithmetic,
  Compare,
  BitWord,
  Load,
  Store,
  Replace,
  PartAddress,
  ReadSlot,
  WriteSlot,
  SwapSlot,
  SlotAddress,
  Same,
  Take,
  Unique,
  CallNamed,
  CallAddress,
  Dup,
  Drop,
  Retain,
  Release,
  Jump,
  Branch,
  ReturnValue,
  ReturnNothing,
  Unreachable,
}

fn type_text(_type: ValueType) -> String {
  match _type {
    Word => "i64",
    Bit => "i1",
    Nothing => "void",
  }
}

/// A function's or an extern's name as LLVM writes it. The names lowering makes hold no `"` and no `\`.
fn global_name(_name: String) -> String {
  "@\"" + _name + "\""
}

fn value_name(_index: Int) -> String {
  f"%v{_index}"
}

fn hex_digit(_value: Int) -> String {
  "0123456789ABCDEF".slice(from: _value, to: _value + 1)
}

/// A text as the bytes of an LLVM `c"…"` constant: every byte as `\XX`.
fn escaped_bytes(_text: String) -> String {
  mut parts: List[String] = []
  escape := String.from_code_point(92) or ""
  for byte in _text.bytes() {
    value := Int(byte)
    mut parts.push(escape + hex_digit(value / 16) + hex_digit(value % 16))
  }
  concat(parts)
}

/// The constant of the text at `index`: the count of a block that is never freed (-1), then the block: a header word, the length in bytes, and the bytes.
fn text_constant(index: Int, text_: String) -> String {
  length := text_.byte_len()
  f"@text.{index} = private unnamed_addr constant \{ i64, i64, i64, [{length} x i8] \} \{ i64 -1, i64 0, i64 {length}, [{length} x i8] c\"{escaped_bytes(text_)}\" \}, align 8"
}

fn operator_text(_operator: ArithmeticOperator) -> String {
  match _operator {
    WrappingAdd => "add",
    WrappingSubtract => "sub",
    WrappingMultiply => "mul",
    AndBits => "and",
    OrBits => "or",
    XorBits => "xor",
    ShiftLeft => "shl",
    ShiftRightSigned => "ashr",
    ShiftRightUnsigned => "lshr",
  }
}

fn comparison_text(_comparison: Comparison) -> String {
  match _comparison {
    Equal => "eq",
    NotEqual => "ne",
    LessSigned => "slt",
    LessOrEqualSigned => "sle",
    LessUnsigned => "ult",
    LessOrEqualUnsigned => "ule",
  }
}

/// The arguments of a call as LLVM writes them, each with the type the callee takes.
fn arguments_text(arguments: List[Int], types: List[ValueType]) -> String {
  mut parts: List[String] = []
  mut position := 0
  for argument in arguments {
    taken := types.get(position) or Word
    mut parts.push(type_text(taken) + " " + value_name(argument))
    position += 1
  }
  join(parts, separator: ", ")
}

/// The LLVM lines of one instruction.
fn instruction_lines(
  signatures: Dict[String, Signature],
  instruction: Instruction,
  mut lines: List[String],
) {
  name := value_name(instruction.defines)
  match instruction.operation {
    WordConstant { value } => {
      mut lines.push(f"  {name} = add i64 0, {value}")
    },
    TextAddress { text } => {
      mut lines.push(
        f"  {name} = ptrtoint ptr getelementptr (i8, ptr @text.{text}, i64 8) to i64",
      )
    },
    FunctionAddress { function } => {
      mut lines.push(f"  {name} = ptrtoint ptr {global_name(function)} to i64")
    },
    WordArithmetic { operator, left, right } => {
      mut lines.push(
        f"  {name} = {operator_text(operator)} i64 {value_name(left)}, {value_name(right)}",
      )
    },
    Compare { comparison, left, right } => {
      mut lines.push(
        f"  {name} = icmp {comparison_text(comparison)} i64 {value_name(left)}, {value_name(right)}",
      )
    },
    BitWord { bit } => {
      mut lines.push(f"  {name} = zext i1 {value_name(bit)} to i64")
    },
    Load { address, offset } => {
      mut lines.push(f"  {name}.a = inttoptr i64 {value_name(address)} to ptr")
      mut lines.push(
        f"  {name}.p = getelementptr i64, ptr {name}.a, i64 {offset}",
      )
      mut lines.push(f"  {name} = load i64, ptr {name}.p")
    },
    Store { address, offset, value } => {
      mut lines.push(f"  {name}.a = inttoptr i64 {value_name(address)} to ptr")
      mut lines.push(
        f"  {name}.p = getelementptr i64, ptr {name}.a, i64 {offset}",
      )
      mut lines.push(f"  store i64 {value_name(value)}, ptr {name}.p")
    },
    Replace { address, offset, value } => {
      mut lines.push(f"  {name}.a = inttoptr i64 {value_name(address)} to ptr")
      mut lines.push(
        f"  {name}.p = getelementptr i64, ptr {name}.a, i64 {offset}",
      )
      mut lines.push(f"  {name} = load i64, ptr {name}.p")
      mut lines.push(f"  store i64 {value_name(value)}, ptr {name}.p")
    },
    PartAddress { block, offset } => {
      mut lines.push(f"  {name} = add i64 {value_name(block)}, {offset * 8}")
    },
    ReadSlot { slot } => {
      mut lines.push(f"  {name} = load i64, ptr %s{slot}")
    },
    SwapSlot { slot, value } => {
      mut lines.push(f"  {name} = load i64, ptr %s{slot}")
      mut lines.push(f"  store i64 {value_name(value)}, ptr %s{slot}")
    },
    Same { value } => {
      mut lines.push(f"  {name} = add i64 {value_name(value)}, 0")
    },
    Take { value } => {
      mut lines.push(f"  {name} = add i64 {value_name(value)}, 0")
    },
    Unique { value, copy } => {
      mut lines.push(
        f"  {name} = call i64 {global_name(copy)}(i64 {value_name(value)})",
      )
    },
    WriteSlot { slot, value } => {
      mut lines.push(f"  store i64 {value_name(value)}, ptr %s{slot}")
    },
    SlotAddress { slot } => {
      mut lines.push(f"  {name} = ptrtoint ptr %s{slot} to i64")
    },
    CallNamed { function, arguments } => {
      taken := match signatures.get(function) {
        Some(signature) => signature.parameters,
        None => [],
      }
      call := f"call {type_text(instruction.gives)} {global_name(function)}({arguments_text(arguments, types: taken)})"
      if instruction.gives == Nothing {
        mut lines.push("  " + call)
      } else {
        mut lines.push(f"  {name} = {call}")
      }
    },
    CallAddress { address, arguments } => {
      mut lines.push(f"  {name}.f = inttoptr i64 {value_name(address)} to ptr")
      mut lines.push(
        f"  {name} = call i64 {name}.f({arguments_text(arguments, types: [])})",
      )
    },
    Dup { value } => {
      mut lines.push(f"  call void @strata.dup(i64 {value_name(value)})")
    },
    Retain { value } => {
      mut lines.push(f"  call void @strata.dup(i64 {value_name(value)})")
    },
    Drop { value, release } => {
      mut lines.push(
        f"  call void @strata.drop(i64 {value_name(value)}, ptr {global_name(release)})",
      )
    },
    Release { value, release } => {
      mut lines.push(
        f"  call void @strata.drop(i64 {value_name(value)}, ptr {global_name(release)})",
      )
    },
  }
}

fn end_line(end: Terminator, result: ValueType) -> String {
  match end {
    Jump { block } => f"  br label %b{block}",
    Branch { condition, then, otherwise } => f"  br i1 {value_name(condition)}, label %b{then}, label %b{otherwise}",
    ReturnValue { value } => f"  ret {type_text(result)} {value_name(value)}",
    ReturnNothing => "  ret void",
    Unreachable => "  unreachable",
  }
}

/// The LLVM lines of a function: its slots, then each block. A function that calls another keeps a frame record, so that a panic and the deadlock report can name the calls that led to a place.
fn function_lines(
  signatures: Dict[String, Signature],
  function: Routine,
  mut lines: List[String],
) {
  mut parameters: List[String] = []
  mut own := 0
  for parameter in function.parameters {
    mut parameters.push(type_text(parameter) + " " + value_name(own))
    own += 1
  }
  mut lines.push(
    f"define {type_text(function.result)} {global_name(function.name)}({join(parts: parameters, separator: ", ")}) \"frame-pointer\"=\"non-leaf\" \{",
  )
  mut lines.push("entry:")
  for slot in 0..function.slots {
    mut lines.push(f"  %s{slot} = alloca i64, align 8")
    if is_counted(slot_kind(routine: function, slot)) {
      mut lines.push(f"  store i64 0, ptr %s{slot}")
    }
  }
  mut lines.push("  br label %b0")
  mut index := 0
  for block in function.blocks {
    mut lines.push(f"b{index}:")
    for instruction in block.instructions {
      instruction_lines(signatures, instruction, mut lines)
    }
    mut lines.push(end_line(end: block.end, result: function.result))
    index += 1
  }
  mut lines.push("}")
  mut lines.push("")
}

/// The count operations, in the program's own module so that a call of one is cheap (in line they would make the module half as large again for clang): a word that is no block's address (odd, or below the first block's) is left alone; a count above 0 gets one more holder, and a count above 1 one fewer, there and then; anything else (the last holder, a block never freed, a freed block) is the runtime's or the type's release routine's.
fn count_lines() -> List[String] {
  [
    "define internal void @strata.dup(i64 %v) noinline {",
    "  %odd = and i64 %v, 1",
    "  %even = icmp eq i64 %odd, 0",
    "  %high = icmp uge i64 %v, 1048576",
    "  %block = and i1 %even, %high",
    "  br i1 %block, label %counted, label %done",
    "counted:",
    "  %a = inttoptr i64 %v to ptr",
    "  %p = getelementptr i64, ptr %a, i64 -1",
    "  %count = load i64, ptr %p",
    "  %live = icmp sgt i64 %count, 0",
    "  br i1 %live, label %more, label %other",
    "more:",
    "  %next = add i64 %count, 1",
    "  store i64 %next, ptr %p",
    "  br label %done",
    "other:",
    "  call void @strata_dup(i64 %v)",
    "  br label %done",
    "done:",
    "  ret void",
    "}",
    "define internal void @strata.drop(i64 %v, ptr %release) noinline {",
    "  %odd = and i64 %v, 1",
    "  %even = icmp eq i64 %odd, 0",
    "  %high = icmp uge i64 %v, 1048576",
    "  %block = and i1 %even, %high",
    "  br i1 %block, label %counted, label %done",
    "counted:",
    "  %a = inttoptr i64 %v to ptr",
    "  %p = getelementptr i64, ptr %a, i64 -1",
    "  %count = load i64, ptr %p",
    "  %held = icmp sgt i64 %count, 1",
    "  br i1 %held, label %fewer, label %other",
    "fewer:",
    "  %next = sub i64 %count, 1",
    "  store i64 %next, ptr %p",
    "  br label %done",
    "other:",
    "  %ignored = call i64 %release(i64 %v)",
    "  br label %done",
    "done:",
    "  ret void",
    "}",
  ]
}

/// The check at a function's entry and a loop's back edge (SPEC.md 9.7): the runtime's word `strata_attention` is not 0 when a task is asked to yield or to stop, and the runtime then sees to it.
fn poll_lines() -> List[String] {
  [
    "@strata_attention = external global i64",
    "declare void @strata_attend()",
    "define internal i64 @strata.poll() {",
    "  %asked = load i64, ptr @strata_attention",
    "  %none = icmp eq i64 %asked, 0",
    "  br i1 %none, label %done, label %attend",
    "attend:",
    "  call void @strata_attend()",
    "  br label %done",
    "done:",
    "  ret i64 0",
    "}",
  ]
}

fn extern_line(_extern: ForeignFunction) -> String {
  mut parameters: List[String] = []
  for parameter in _extern.parameters {
    mut parameters.push(type_text(parameter))
  }
  f"declare {type_text(_extern.result)} {global_name(_extern.name)}({join(parts: parameters, separator: ", ")})"
}

/// The LLVM module of a well-formed program, with a C `main` that starts the runtime and runs the program's entry.
pub fn llvm_text(_program: Program) -> String {
  mut lines: List[String] = []
  mut index := 0
  for text in _program.texts {
    mut lines.push(text_constant(index, text_: text))
    index += 1
  }
  mut lines.push("")
  mut lines.push("declare void @strata_start(i32, ptr)")
  mut lines.push("declare void @strata_dup(i64)")
  for line in count_lines() {
    mut lines.push(line)
  }
  for line in poll_lines() {
    mut lines.push(line)
  }
  for declared in _program.externs {
    if declared.name != "strata.poll" {
      mut lines.push(extern_line(declared))
    }
  }
  mut lines.push("")
  signatures := signatures_of(_program)
  for function in _program.functions {
    function_lines(signatures, function, mut lines)
  }
  mut lines.push("define i32 @main(i32 %argc, ptr %argv) {")
  mut lines.push("  call void @strata_start(i32 %argc, ptr %argv)")
  mut lines.push(f"  %code = call i64 {global_name(_program.entry)}()")
  mut lines.push("  %status = trunc i64 %code to i32")
  mut lines.push("  ret i32 %status")
  mut lines.push("}")
  mut lines.push("")
  join(parts: lines, separator: "\n")
}
