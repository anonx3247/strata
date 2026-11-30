// bindings: reads operators described as PyTorch's native_functions.yaml
// describes them (`- func: add.Tensor(Tensor self, Tensor other, *, Scalar
// alpha=1) -> Tensor`) and writes a C++ wrapper, whose entries catch every
// exception, and the Strata module declaring them as `extern c` functions
// that return a `Result`, with tensors as handles their last holder frees.

from std.cli use CommandLine

from std.io use Console

from std.fs use Disk, Files

from std.process use ExitCode

/// Writes the C++ wrapper and the Strata module for a description of operators.
derive CommandLine for
type Options = {
  /// The description: `- func:` lines, and `# bindings:` settings.
  description: String,
  /// The C++ file to write.
  cpp: String = "bindings.cpp",
  /// The Strata module to write, as text for `strata edit`.
  strata: String = "torch.st",
}

/// What an argument is, as C and Strata see it.
type Kind =
  | TensorKind
  | OptionalTensorKind
  | IntKind
  | FloatKind
  | BoolKind
  | ScalarKind
  | IntListKind
  | OptionalIntListKind
  | OptionalScalarTypeKind

/// An argument of a schema: its kind, its name, and its default as written.
type Argument = { kind: Kind, name: String, default: Option[String] }

/// An operator: `add.Tensor` has the name `add` and the overload `Tensor`.
/// `function`: whether ATen has it as a function (`at::add`), else only as
/// a method of its first tensor (`input.add_(...)`).
type Operator = {
  name: String,
  overload: String,
  arguments: List[Argument],
  schema: String,
  function: Bool,
}

/// The description's settings: the C++ namespace of the operators, and the
/// headers the wrapper includes.
type Settings = { namespace: String, includes: List[String] }

/// What a description gives: its settings, the operators that can be
/// bound, and those that can't, each with why.
type Description = {
  settings: Settings,
  operators: List[Operator],
  skipped: List[(String, String)],
}

fn main(opts: Options, mut console: Console, mut disk: Disk) -> ExitCode {
  text := disk.read(opts.description) except {
    mut console.eprint(f"can't read {opts.description}")
    return 2
  }
  d := described(text)
  match mut disk.write(opts.cpp, cpp_file(d)) {
    Ok(_) => (),
    Err(_) => {
      mut console.eprint(f"can't write {opts.cpp}")
      return 2
    },
  }
  match mut disk.write(opts.strata, strata_file(d)) {
    Ok(_) => (),
    Err(_) => {
      mut console.eprint(f"can't write {opts.strata}")
      return 2
    },
  }
  print(f"{len(d.operators)} operators bound, {len(d.skipped)} skipped")
  for (schema, why) in d.skipped {
    print(f"skipped {schema}: {why}")
  }
  0
}

// ---- reading the description ----

/// The settings and operators of a description's text.
fn described(text: String) -> Description {
  mut namespace := "at"
  mut includes := []
  mut entries := []
  for raw in lines(text) {
    line := trim(raw)
    if starts_with(line, "# bindings: namespace ") {
      namespace = trim(byte_slice(line, 22, byte_len(line)))
    } else if starts_with(line, "# bindings: include ") {
      mut includes.push(trim(byte_slice(line, 20, byte_len(line))))
    } else if starts_with(line, "- func:") {
      mut entries.push((trim(byte_slice(line, 7, byte_len(line))), "function"))
    } else if starts_with(line, "variants:") && len(entries) > 0 {
      (schema, _) := entries[len(entries) - 1]
      entries[len(entries) - 1] = (schema, trim(byte_slice(line, 9, byte_len(line))))
    }
  }
  mut operators := []
  mut skipped := []
  for (schema, variants) in entries {
    match operator_of(schema, contains(variants, "function")) {
      Ok(o) => mut operators.push(o),
      Err(why) => mut skipped.push((schema, why)),
    }
  }
  Description { settings: Settings { namespace, includes }, operators, skipped }
}

/// An operator from its schema, or why it can't be bound.
fn operator_of(schema: String, function: Bool) -> Result[Operator, String] {
  open := index_of(schema, "(") ?? -1
  arrow := index_of(schema, ") -> ") ?? -1
  if open < 0 || arrow < open {
    return Err("no `(arguments) -> result`")
  }
  full_name := byte_slice(schema, 0, open)
  returned := trim(byte_slice(schema, arrow + 5, byte_len(schema)))
  if contains(schema, "!)") {
    return Err("changes an argument in place (`Tensor(a!)`): a Strata value never changes under its holders")
  }
  if without_alias(returned) != "Tensor" {
    return Err(f"returns `{returned}`: only one `Tensor` is bound")
  }
  (name, overload) := match index_of(full_name, ".") {
    Some(dot) => (
      byte_slice(full_name, 0, dot),
      byte_slice(full_name, dot + 1, byte_len(full_name)),
    ),
    None => (full_name, ""),
  }
  mut arguments := []
  for part in top_level_parts(byte_slice(schema, open + 1, arrow)) {
    piece := trim(part)
    if piece != "*" && piece != "" {
      mut arguments.push(argument_of(piece)!)
    }
  }
  if !function && (arguments.find(a -> a.kind == TensorKind) is None) {
    return Err("a method of no tensor")
  }
  Ok(Operator { name, overload, arguments, schema, function })
}

/// The parts of `s` between commas outside brackets.
fn top_level_parts(s: String) -> List[String] {
  mut parts := []
  mut depth := 0
  mut start := 0
  mut i := 0
  while i < byte_len(s) {
    c := byte_slice(s, i, i + 1)
    if c == "[" || c == "(" {
      depth += 1
    } else if c == "]" || c == ")" {
      depth -= 1
    } else if c == "," && depth == 0 {
      mut parts.push(byte_slice(s, start, i))
      start = i + 1
    }
    i += 1
  }
  mut parts.push(byte_slice(s, start, byte_len(s)))
  parts
}

/// `Tensor(a)` as `Tensor`: the alias annotation left out.
fn without_alias(t: String) -> String {
  match index_of(t, "(") {
    Some(at) => {
      close := index_of(t, ")") ?? byte_len(t)
      byte_slice(t, 0, at) + byte_slice(t, close + 1, byte_len(t))
    },
    None => t,
  }
}

/// `int[1]` and `SymInt[]` as `int[]`, `SymInt` as `int`.
fn normal_type(t: String) -> String {
  plain := replace(without_alias(t), "SymInt", "int")
  match index_of(plain, "[") {
    Some(at) => {
      close := index_of(plain, "]") ?? byte_len(plain)
      byte_slice(plain, 0, at) + "[]" + byte_slice(plain, close + 1, byte_len(plain))
    },
    None => plain,
  }
}

/// An argument from `TYPE NAME` or `TYPE NAME=DEFAULT`.
fn argument_of(piece: String) -> Result[Argument, String] {
  space := index_of(piece, " ") ?? -1
  if space < 0 {
    return Err(f"argument `{piece}` has no name")
  }
  type_text := normal_type(byte_slice(piece, 0, space))
  rest := trim(byte_slice(piece, space + 1, byte_len(piece)))
  (written, default) := match index_of(rest, "=") {
    Some(eq) => (byte_slice(rest, 0, eq), Some(byte_slice(rest, eq + 1, byte_len(rest)))),
    None => (rest, None),
  }
  kind := match type_text {
    "Tensor" => TensorKind,
    "Tensor?" => OptionalTensorKind,
    "int" => IntKind,
    "float" => FloatKind,
    "bool" => BoolKind,
    "Scalar" => ScalarKind,
    "int[]" => IntListKind,
    "int[]?" => OptionalIntListKind,
    "ScalarType?" => OptionalScalarTypeKind,
    _ => return Err(f"argument `{piece}`: `{type_text}` isn't bound yet"),
  }
  Ok(Argument { kind, name: strata_name(written), default })
}

/// A name Strata can use: `self` as `input`.
fn strata_name(n: String) -> String {
  if n == "self" {
    "input"
  } else {
    n
  }
}

// ---- names ----

/// The C symbol: `st_add_tensor` for `add.Tensor`.
fn symbol(o: Operator) -> String {
  "st_" + function_name(o)
}

/// The Strata function: `add` for `add.Tensor`, and
/// `sum_dim_int_list` for `sum.dim_IntList`.
fn function_name(o: Operator) -> String {
  if o.overload == "" || o.overload == "Tensor" {
    o.name
  } else {
    o.name + "_" + snake(o.overload)
  }
}

/// `dim_IntList` as `dim_int_list`.
fn snake(s: String) -> String {
  mut out := ""
  mut i := 0
  while i < byte_len(s) {
    c := byte_slice(s, i, i + 1)
    lower := to_lower(c)
    if lower != c && i > 0 && byte_slice(s, i - 1, i) != "_" {
      out += "_"
    }
    out += lower
    i += 1
  }
  out
}

// ---- the C++ wrapper ----

/// The wrapper: each operator an `extern "C"` entry that catches every
/// exception (`guarded`, from the prelude header).
fn cpp_file(d: Description) -> String {
  mut out := "// Generated by tools/bindings: don't edit.\n"
  for h in d.settings.includes {
    out += f"#include \"{h}\"\n"
  }
  out += "\nextern \"C\" {\n"
  ns := d.settings.namespace
  for o in d.operators {
    params := o.arguments.map(a -> c_parameters(ns, a)).filter(p -> p != "")
    all := params + [ns + "::Tensor **value", "const char **message"]
    call := if o.function {
      ns + "::" + o.name + "(" + join(o.arguments.map(a -> cpp_argument(ns, a)), ", ") + ")"
    } else {
      method_call(ns, o)
    }
    out += f"\n// {o.schema}\n"
    out += f"int32_t {symbol(o)}({join(all, ", ")}) {{\n"
    out += f"  return guarded(message, [&] {{ *value = st_tensor_made({call}); }});\n"
    out += "}\n"
  }
  out += "\n}\n"
  out
}

/// `input->name(rest)`: the operator as a method of its first tensor.
fn method_call(ns: String, o: Operator) -> String {
  first := o.arguments.find(a -> a.kind == TensorKind) ?? Argument { kind: TensorKind, name: "input", default: None }
  rest := o.arguments.filter(a -> a.name != first.name)
  first.name + "->" + o.name + "(" + join(rest.map(a -> cpp_argument(ns, a)), ", ") + ")"
}

/// The C parameters an argument takes.
fn c_parameters(ns: String, a: Argument) -> String {
  n := a.name
  match a.kind {
    TensorKind | OptionalTensorKind => f"{ns}::Tensor *{n}",
    IntKind => f"int64_t {n}",
    FloatKind | ScalarKind => f"double {n}",
    BoolKind => f"bool {n}",
    IntListKind | OptionalIntListKind => f"const int64_t *{n}, int64_t {n}_count",
    OptionalScalarTypeKind => f"int32_t {n}",
  }
}

/// The C++ argument an argument's C parameters make.
fn cpp_argument(ns: String, a: Argument) -> String {
  n := a.name
  match a.kind {
    TensorKind => "*" + n,
    OptionalTensorKind => f"{n} ? std::optional<{ns}::Tensor>(*{n}) : std::optional<{ns}::Tensor>()",
    IntKind | FloatKind | BoolKind => n,
    ScalarKind => f"{ns}::Scalar({n})",
    IntListKind => f"{ns}::IntArrayRef({n}, size_t({n}_count))",
    OptionalIntListKind => f"{n}_count < 0 ? {ns}::OptionalIntArrayRef() : {ns}::OptionalIntArrayRef({ns}::IntArrayRef({n}, size_t({n}_count)))",
    OptionalScalarTypeKind => f"{n} < 0 ? std::optional<{ns}::ScalarType>() : std::optional<{ns}::ScalarType>(static_cast<{ns}::ScalarType>({n}))",
  }
}

// ---- the Strata module ----

/// The module: the handle type, the prelude's functions, and for each
/// operator its extern and a function taking the arguments without
/// defaults (`add`), plus one taking them all (`add_with`) when some have
/// defaults.
fn strata_file(d: Description) -> String {
  mut out := strata_prelude()
  for o in d.operators {
    externs := o.arguments.map(a -> extern_parameters(a)).filter(p -> p != "")
    out += f"\nextern c fn {symbol(o)}({join(externs, ", ")}) -> Result[Tensor, ForeignError]\n"
    required := o.arguments.filter(a -> a.default is None)
    defaulted := len(required) < len(o.arguments)
    out += wrapper(o, function_name(o), required, true)
    if defaulted {
      out += wrapper(o, function_name(o) + "_with", o.arguments, false)
    }
  }
  out
}

/// A function calling the operator's extern with `given` and the defaults
/// of the rest.
fn wrapper(o: Operator, name: String, given: List[Argument], doc: Bool) -> String {
  params := join(given.map(a -> a.name + ": " + strata_type(a)), ", ")
  passed := join(
    o.arguments.map(
      a -> if given.any(g -> g.name == a.name) {
        passed_value(a)
      } else {
        default_value(a)
      },
    ),
    ", ",
  )
  shown := if doc {
    f"\n/// `{o.schema}`\n"
  } else {
    f"\n/// `{function_name(o)}` with every argument.\n"
  }
  shown + f"pub fn {name}({params}) -> Result[Tensor, ForeignError] {{\n  {symbol(o)}({passed})\n}}\n"
}

/// The extern's parameters for an argument.
fn extern_parameters(a: Argument) -> String {
  n := a.name
  match a.kind {
    TensorKind => f"{n}: Tensor",
    OptionalTensorKind => f"{n}: Option[Tensor]",
    IntKind => f"{n}: I64",
    FloatKind | ScalarKind => f"{n}: Float",
    BoolKind => f"{n}: Bool",
    IntListKind | OptionalIntListKind => f"{n}: Packed[I64], {n}_count: I64",
    OptionalScalarTypeKind => f"{n}: I32",
  }
}

/// The argument's type in the wrapper.
fn strata_type(a: Argument) -> String {
  match a.kind {
    TensorKind => "Tensor",
    OptionalTensorKind => "Option[Tensor]",
    IntKind => "I64",
    FloatKind | ScalarKind => "Float",
    BoolKind => "Bool",
    IntListKind => "Dimensions",
    OptionalIntListKind => "Option[Dimensions]",
    OptionalScalarTypeKind => "Option[ScalarType]",
  }
}

/// The extern's arguments for a wrapper's parameter.
fn passed_value(a: Argument) -> String {
  n := a.name
  match a.kind {
    IntListKind => f"to_packed({n}), count({n})",
    OptionalIntListKind => f"to_packed({n} ?? []), optional_count({n})",
    OptionalScalarTypeKind => f"scalar_type_code({n})",
    _ => n,
  }
}

/// The extern's arguments for an argument's default.
fn default_value(a: Argument) -> String {
  written := a.default ?? ""
  match a.kind {
    OptionalTensorKind => "None",
    IntListKind => if written == "[]" {
      "to_packed([]), 0"
    } else {
      f"to_packed([{trim_brackets(written)}]), count([{trim_brackets(written)}])"
    },
    OptionalIntListKind => "to_packed([]), -1",
    OptionalScalarTypeKind => "-1",
    BoolKind => if written == "True" {
      "true"
    } else {
      "false"
    },
    FloatKind | ScalarKind => if contains(written, ".") {
      written
    } else {
      written + ".0"
    },
    _ => written,
  }
}

/// `[1, 2]` as `1, 2`.
fn trim_brackets(s: String) -> String {
  replace(replace(s, "[", ""), "]", "")
}

/// What every generated module starts with: the handle, the types the
/// wrappers take, and the prelude's entries (made, read, freed).
fn strata_prelude() -> String {
  "// Generated by tools/bindings: don't edit.

/// A tensor the C++ side owns, freed by its last holder.
extern c type Tensor

impl Release for Tensor {
  fn release(self) {
    st_tensor_free(self)
  }
}

/// A shape or a list of dimensions: at most 64, as libtorch allows.
pub type Dimensions = List[I64]
  where len(it) <= 64

/// An element type, by c10's `ScalarType` code.
pub type ScalarType =
  | Int64
  | Float32
  | Float64

/// The device a tensor's elements are on.
pub type Device =
  | Cpu
  | Mps

extern c fn st_tensor_free(t: Tensor)

extern c fn st_tensor_live() -> I64

extern c fn st_tensor_from_floats(
  data: Packed[Float],
  n: I64,
  shape: Packed[I64],
  rank: I64,
  device: I32,
) -> Result[Tensor, ForeignError]
  requires n.to_int() <= len(data) && rank.to_int() <= len(shape)

extern c fn st_tensor_read(t: Tensor, mut out: Packed[Float], n: I64) -> Result[(), ForeignError]
  requires n.to_int() <= len(out)

extern c fn st_tensor_numel(t: Tensor) -> I64
  ensures it >= 0
  ensures it >= 0

extern c fn st_tensor_to(t: Tensor, device: I32) -> Result[Tensor, ForeignError]

fn count(d: Dimensions) -> I64 {
  len(d).to_i64()
}

fn optional_count(d: Option[Dimensions]) -> I64 {
  match d {
    Some(x) => count(x),
    None => -1,
  }
}

fn scalar_type_code(t: Option[ScalarType]) -> I32 {
  match t {
    Some(Int64) => 4,
    Some(Float32) => 6,
    Some(Float64) => 7,
    None => -1,
  }
}

fn device_code(d: Device) -> I32 {
  match d {
    Cpu => 0,
    Mps => 1,
  }
}

/// A tensor of `shape` holding `data`, row-major, on `device`.
pub fn tensor(data: List[Float], shape: Dimensions, device: Device) -> Result[Tensor, ForeignError] {
  packed_data := to_packed(data)
  st_tensor_from_floats(packed_data, len(packed_data).to_i64(), to_packed(shape), count(shape), device_code(device))
}

/// The tensor's elements, row-major, as `Float`s, read on the CPU.
pub fn elements(t: Tensor) -> Result[List[Float], ForeignError] {
  n := st_tensor_numel(t)
  let zero: Float = 0.0
  mut out := packed(n.to_int(), zero)
  st_tensor_read(t, mut out, n)!
  Ok(to_list(out))
}

/// The tensor moved to `device`.
pub fn to(t: Tensor, device: Device) -> Result[Tensor, ForeignError] {
  st_tensor_to(t, device_code(device))
}

/// How many tensors the C++ side holds for Strata.
pub fn live_tensors() -> I64 {
  st_tensor_live()
}
"
}
