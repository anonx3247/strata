//! The lab code each primitive of core prints as: the table `lab_backend` reads. Throwaway, as `lab_backend` is.

/// What a core function with a `?primitive` body prints as. In `template`,
/// `$0`, `$1`… stand for the arguments in parameter order. `world` says the
/// template reads the variable `world`, the outside world's capabilities.
pub type Primitive = { pub key: String, pub template: String, pub world: Bool }

/// A core type, member or atom that prints as one of the lab's own.
pub type NativeName = { pub key: String, pub lab: String }

/// How the program's `main` ends it: with nothing, with an exit code, or
/// with a `Result` whose `Err` is printed on standard error and exits with 1
/// (`code` says its `Ok` holds an exit code).
pub type Ending =
  | EndsPlain
  | EndsWithCode
  | EndsWithResult { pub code: Bool }

/// Every function primitive. A key is tried from the most exact to the least:
/// `core.text.slice` (module and name), then `slice`; for an impl's method
/// `Index.List.at` (trait, target, method), then `Add.add`, with the module
/// before each.
pub fn primitives() -> List[Primitive] {
  [
    pure_primitive("Add.add", "($0 + $1)"),
    pure_primitive("Sub.sub", "($0 - $1)"),
    pure_primitive("Mul.mul", "($0 * $1)"),
    pure_primitive("Div.div", "($0 / $1)"),
    pure_primitive("Rem.rem", "($0 % $1)"),
    pure_primitive("Neg.neg", "(-$0)"),
    pure_primitive("BitAnd.bit_and", "($0 & $1)"),
    pure_primitive("BitOr.bit_or", "($0 | $1)"),
    pure_primitive("BitXor.bit_xor", "($0 ^ $1)"),
    pure_primitive("Shl.shl", "($0 << $1)"),
    pure_primitive("Shr.shr", "($0 >> $1)"),
    pure_primitive("Eq.eq", "($0 == $1)"),
    pure_primitive("Eq.ne", "($0 != $1)"),
    pure_primitive("Ord.lt", "($0 < $1)"),
    pure_primitive("Ord.le", "($0 <= $1)"),
    pure_primitive("Ord.gt", "($0 > $1)"),
    pure_primitive("Ord.ge", "($0 >= $1)"),
    pure_primitive("Conversion.Result", "Ok($0)"),
    pure_primitive("Conversion.convert", "$0"),
    pure_primitive(
      "Index[Range].List.at",
      "(match $1 { ranged => slice($0, ranged.start, ranged.end) })",
    ),
    pure_primitive("Pow.pow", "($0 ** $1)"),
    pure_primitive("String.slice", "byte_slice($0, $1, $2)"),
    pure_primitive(
      "String.bytes",
      "map(range(0, byte_len($0)), ((offset: Int) -> byte_at($0, offset)))",
    ),
    pure_primitive("inserted", "with($0, $1, $2)"),
    pure_primitive("first", "get($0, 0)"),
    pure_primitive(
      "last",
      "(match $0 { listed => get(listed, (len(listed) - 1)) })",
    ),
    pure_primitive(
      "flat_map",
      "fold(map($0, $1), [], ((joined, part) -> (joined + part)))",
    ),
    pure_primitive("compare", "compare($0, $1)"),
    pure_primitive("from_code_point", "Some(chr($0))"),
    pure_primitive("wrapping_add", "($0 + $1)"),
    pure_primitive("wrapping_sub", "($0 - $1)"),
    pure_primitive("wrapping_mul", "($0 * $1)"),
    pure_primitive("Index.List.at", "$0[$1]"),
    pure_primitive("Index.List.set", "$0[$1] = $2"),
    pure_primitive(
      "Index.Dict.at",
      "(match get($0, $1) { Some(found) => found, None => panic(\"no such key\") })",
    ),
    pure_primitive("Index.Dict.set", "mut $0.insert($1, $2)"),
    pure_primitive("Display.text", "to_string($0)"),
    pure_primitive("Debug.debug", "debug($0)"),
    pure_primitive("text", "to_string($0)"),
    pure_primitive("debug", "debug($0)"),
    pure_primitive("concat", "join($0, \"\")"),
    pure_primitive("panic", "panic($0)"),
    pure_primitive(
      "Range.len",
      "(match $0 { ranged => max(0, (ranged.end - ranged.start)) })",
    ),
    pure_primitive(
      "Range.contains",
      "(match $0 { ranged => ((ranged.start <= $1) && ($1 < ranged.end)) })",
    ),
    pure_primitive(
      "Range.all",
      "(match $0 { ranged => all(range(ranged.start, ranged.end), $1) })",
    ),
    pure_primitive(
      "Range.any",
      "(match $0 { ranged => any(range(ranged.start, ranged.end), $1) })",
    ),
    pure_primitive("Console.SystemConsole.print", "print($1)"),
    pure_primitive(
      "Console.SystemConsole.print_error",
      "interim__print_error_line($0, $1)",
    ),
    pure_primitive(
      "Console.SystemConsole.read_line",
      "interim__read_line($0)",
    ),
    pure_primitive(
      "Files.Disk.read",
      "(match interim__read_file($0, $1) { Ok(given) => Ok(given), Err(problem) => Err(Std_io__IoError { code: 1, message: problem }) })",
    ),
    pure_primitive(
      "Files.Disk.write",
      "(match interim__write_file($0, $1, $2) { Ok(given) => Ok(given), Err(problem) => Err(Std_io__IoError { code: 1, message: problem }) })",
    ),
    pure_primitive(
      "Files.Disk.list",
      "(match interim__list_folder($0, $1) { Ok(given) => Ok(given), Err(problem) => Err(Std_io__IoError { code: 1, message: problem }) })",
    ),
    pure_primitive(
      "Files.Disk.is_folder",
      "interim__is_folder($0, $1)",
    ),
    pure_primitive(
      "Files.Disk.exists",
      "interim__file_exists($0, $1)",
    ),
    pure_primitive(
      "Process.SystemProcess.arguments",
      "interim__arguments($0)",
    ),
    pure_primitive(
      "Process.SystemProcess.variable",
      "interim__environment_variable($0, $1)",
    ),
    pure_primitive(
      "Process.SystemProcess.exit",
      "panic((\"exit \" + to_string($1)))",
    ),
    pure_primitive(
      "Process.SystemProcess.run",
      "(match interim__run_program($0, $1, $2, $3, \"\") { Ok(finished) => Ok(Std_process__Finished { code: finished.0, output: finished.1, errors: finished.2 }), Err(problem) => Err(Std_io__IoError { code: 1, message: problem }) })",
    ),
    pure_primitive("len", "len($0)"),
    pure_primitive("push", "mut $0.push($1)"),
    pure_primitive("pop", "(mut $0.pop())"),
    pure_primitive("get", "get($0, $1)"),
    pure_primitive("contains", "contains($0, $1)"),
    pure_primitive("insert", "mut $0.insert($1, $2)"),
    pure_primitive("Set.insert", "mut $0.insert($1)"),
    pure_primitive("remove", "mut $0.remove($1)"),
    pure_primitive("keys", "keys($0)"),
    pure_primitive("values", "values($0)"),
    pure_primitive("items", "items($0)"),
    pure_primitive("map", "map($0, $1)"),
    pure_primitive("filter", "filter($0, $1)"),
    pure_primitive("fold", "fold($0, $1, $2)"),
    pure_primitive("all", "all($0, $1)"),
    pure_primitive("any", "any($0, $1)"),
    pure_primitive("find", "find($0, $1)"),
    pure_primitive("sorted", "sorted($0)"),
    pure_primitive("reversed", "reversed($0)"),
    pure_primitive("take", "take($0, $1)"),
    pure_primitive("drop", "drop($0, $1)"),
    pure_primitive("slice", "slice($0, $1, $2)"),
    pure_primitive("enumerate", "enumerate($0)"),
    pure_primitive("zip", "zip($0, $1)"),
    pure_primitive("range", "range($0, $1)"),
    pure_primitive("range_inclusive", "range($0, ($1 + 1))"),
    pure_primitive("dict", "dict($0)"),
    pure_primitive("set", "set($0)"),
    pure_primitive("to_list", "to_list($0)"),
    pure_primitive("union", "union($0, $1)"),
    pure_primitive("intersection", "intersection($0, $1)"),
    pure_primitive("difference", "difference($0, $1)"),
    pure_primitive("min", "min($0, $1)"),
    pure_primitive("max", "max($0, $1)"),
    pure_primitive("abs", "abs($0)"),
    pure_primitive("byte_len", "byte_len($0)"),
    pure_primitive("byte_at", "byte_at($0, $1)"),
    pure_primitive("byte_slice", "byte_slice($0, $1, $2)"),
    pure_primitive("from_byte", "chr($0)"),
    pure_primitive("split", "split($0, $1)"),
    pure_primitive("join", "join($0, $1)"),
    pure_primitive("starts_with", "starts_with($0, $1)"),
    pure_primitive("ends_with", "ends_with($0, $1)"),
    pure_primitive("trimmed", "trim($0)"),
    pure_primitive("lowercase", "to_lower($0)"),
    pure_primitive("uppercase", "to_upper($0)"),
    pure_primitive("replace", "replace($0, $1, $2)"),
    pure_primitive("repeat", "repeat($0, $1)"),
    pure_primitive("parse_int", "parse_int($0)"),
    pure_primitive("print_line", "print($0)"),
    world_primitive("read_file", "interim__read_file(world, $0)"),
    world_primitive(
      "write_file",
      "interim__write_file(world, $0, $1)",
    ),
    world_primitive("arguments", "interim__arguments(world)"),
    world_primitive(
      "list_folder",
      "interim__list_folder(world, $0)",
    ),
    world_primitive("is_folder", "interim__is_folder(world, $0)"),
    world_primitive(
      "run_program",
      "interim__run_program(world, $0, $1, $2, \"\")",
    ),
    world_primitive(
      "run_program_in",
      "interim__run_program(world, $0, $1, $2, $3)",
    ),
    world_primitive(
      "print_error_line",
      "interim__print_error_line(world, $0)",
    ),
    world_primitive(
      "environment_variable",
      "interim__environment_variable(world, $0)",
    ),
    world_primitive(
      "core.interim.read_bytes",
      "interim__read_bytes(world, $0)",
    ),
    world_primitive(
      "core.interim.write_bytes",
      "interim__write_bytes(world, $0, $1)",
    ),
    world_primitive(
      "remove_file",
      "interim__remove_file(world, $0)",
    ),
    world_primitive(
      "make_folder",
      "interim__make_folder(world, $0)",
    ),
    world_primitive(
      "file_exists",
      "interim__file_exists(world, $0)",
    ),
    pure_primitive(
      "text_of_bytes",
      "(match interim__text_of_bytes($0) { Ok(text) => Ok(text), Err(at) => Err(Core_text__InvalidUtf8 { at: at }) })",
    ),
  ]
}

fn pure_primitive(_key: String, _template: String) -> Primitive {
  Primitive { key: _key, template: _template, world: false }
}

fn world_primitive(_key: String, _template: String) -> Primitive {
  Primitive { key: _key, template: _template, world: true }
}

/// Core's types, members and atoms that are the lab's own. The key is the
/// name in core. The machine integers and `Int` are not listed:
/// `is_integer_name` decides them.
pub fn native_names() -> List[NativeName] {
  [
    NativeName { key: "Bool", lab: "Bool" },
    NativeName { key: "True", lab: "true" },
    NativeName { key: "False", lab: "false" },
    NativeName { key: "String", lab: "String" },
    NativeName { key: "List", lab: "List" },
    NativeName { key: "Dict", lab: "Dict" },
    NativeName { key: "Set", lab: "Set" },
    NativeName { key: "Option", lab: "Option" },
    NativeName { key: "Some", lab: "Some" },
    NativeName { key: "None", lab: "None" },
    NativeName { key: "Result", lab: "Result" },
    NativeName { key: "Ok", lab: "Ok" },
    NativeName { key: "Err", lab: "Err" },
    NativeName { key: "f16", lab: "Float" },
    NativeName { key: "f32", lab: "Float" },
    NativeName { key: "f64", lab: "Float" },
    NativeName { key: "bf16", lab: "Float" },
    NativeName { key: "Real", lab: "Float" },
    NativeName { key: "Never", lab: "()" },
  ]
}

/// Whether `name` is one of core's integer types: `Int`, `s64`, `u8`… Each
/// prints as the lab's `Int`, and a conversion named after one prints as its
/// argument.
pub fn is_integer_name(_name: String) -> Bool {
  _name == "Int"
    || (starts_with(_name, "s") || starts_with(_name, "u"))
      && all_digits(_name, 1)
}

fn all_digits(_text: String, _from: Int) -> Bool {
  mut i := _from
  mut digits := i < byte_len(_text)
  while i < byte_len(_text) {
    if Int(byte_at(_text, i)) < 48 || Int(byte_at(_text, i)) > 57 {
      digits = false
    }
    i += 1
  }
  digits
}

/// The lines of the lab `main` that call `entry`, the program's `main`, and
/// give the exit code.
pub fn start_lines(_entry: String, _ending: Ending) -> String {
  match _ending {
    EndsPlain => "  " + _entry + ";\n  0\n",
    EndsWithCode => "  let code: Int = "
      + _entry
      + ";\n  if code < 0 || code > 255 { 1 } else { code }\n",
    EndsWithResult { code } => "  match "
      + _entry
      + " {\n    Ok(given) => "
      + if code {
        "if given < 0 || given > 255 { 1 } else { given }"
      } else {
        "0"
      }
      + ",\n    Err(problem) => {\n      interim__print_error_line(world, to_string(problem));\n      1\n    },\n  }\n",
  }
}

/// The lab definitions the `world` primitives call, and the lab `main` that
/// makes the `world` and runs `start`, lines that give the exit code.
pub fn lab_prelude(_start: String) -> String {
  join(
    [
      "from std.io use Console",
      "from std.fs use Disk, Files",
      "from std.process use Process, Environment, Launcher, Commands, ExitCode",
      "",
      "type Interim__World = { console: Console, disk: Disk, process: Process, launcher: Launcher }",
      "",
      "fn interim__read_file(world: Interim__World, path: String) -> Result[String, String] {",
      "  match world.disk.read(path) { Ok(text) => Ok(text), Err(problem) => Err(to_string(problem)) }",
      "}",
      "",
      "fn interim__write_file(world: Interim__World, path: String, text: String) -> Result[(), String] {",
      "  mut disk := world.disk;",
      "  match mut disk.write(path, text) { Ok(_) => Ok(()), Err(problem) => Err(to_string(problem)) }",
      "}",
      "",
      "fn interim__read_bytes(world: Interim__World, path: String) -> Result[List[Int], String] {",
      "  match world.disk.read_bytes(path) { Ok(bytes) => Ok(bytes), Err(problem) => Err(to_string(problem)) }",
      "}",
      "",
      "fn interim__write_bytes(world: Interim__World, path: String, bytes: List[Int]) -> Result[(), String] {",
      "  mut disk := world.disk;",
      "  match mut disk.write_bytes(path, bytes) { Ok(_) => Ok(()), Err(problem) => Err(to_string(problem)) }",
      "}",
      "",
      "fn interim__remove_file(world: Interim__World, path: String) -> Result[(), String] {",
      "  mut disk := world.disk;",
      "  match mut disk.remove(path) { Ok(_) => Ok(()), Err(problem) => Err(to_string(problem)) }",
      "}",
      "",
      "fn interim__make_folder(world: Interim__World, path: String) -> Result[(), String] {",
      "  mut disk := world.disk;",
      "  match mut disk.make_dir(path) { Ok(_) => Ok(()), Err(problem) => Err(to_string(problem)) }",
      "}",
      "",
      "fn interim__file_exists(world: Interim__World, path: String) -> Bool {",
      "  world.disk.exists(path)",
      "}",
      "",
      "fn interim__print_error_line(world: Interim__World, text: String) {",
      "  mut console := world.console;",
      "  mut console.eprint(text)",
      "}",
      "",
      "fn interim__read_line(world: Interim__World) -> Option[String] {",
      "  mut console := world.console;",
      "  mut console.read_line()",
      "}",
      "",
      "fn interim__environment_variable(world: Interim__World, name: String) -> Option[String] {",
      "  world.process.var(name)",
      "}",
      "",
      "fn interim__arguments(world: Interim__World) -> List[String] {",
      "  world.process.args()",
      "}",
      "",
      "fn interim__list_folder(world: Interim__World, path: String) -> Result[List[String], String] {",
      "  match world.disk.list(path) { Ok(names) => Ok(names), Err(problem) => Err(to_string(problem)) }",
      "}",
      "",
      "fn interim__is_folder(world: Interim__World, path: String) -> Bool {",
      "  world.disk.is_dir(path)",
      "}",
      "",
      "fn interim__run_program(world: Interim__World, program: String, arguments: List[String], input: String, folder: String) -> Result[(Int, String, String), String] {",
      "  mut launcher := world.launcher;",
      "  match mut launcher.run_with(program, arguments, folder, std.process.RunOptions { input: input }) {",
      "    Ok(finished) => Ok((finished.code, finished.out, finished.err)),",
      "    Err(problem) => Err(problem),",
      "  }",
      "}",
      "",
      "fn interim__text_of_bytes(bytes: List[Int]) -> Result[String, Int] {",
      "  mut text := \"\";",
      "  mut at := 0;",
      "  while at < len(bytes) {",
      "    let first: Int = bytes[at];",
      "    mut size := 1;",
      "    mut code := first;",
      "    if first >= 128 {",
      "      if first >= 194 && first < 224 {",
      "        size = 2;",
      "        code = first - 192",
      "      } else if first >= 224 && first < 240 {",
      "        size = 3;",
      "        code = first - 224",
      "      } else if first >= 240 && first < 245 {",
      "        size = 4;",
      "        code = first - 240",
      "      } else {",
      "        return Err(at)",
      "      };",
      "      if at + size > len(bytes) {",
      "        return Err(at)",
      "      };",
      "      mut step := 1;",
      "      while step < size {",
      "        let more: Int = bytes[at + step];",
      "        if more < 128 || more >= 192 {",
      "          return Err(at)",
      "        };",
      "        code = code * 64 + (more - 128);",
      "        step += 1",
      "      };",
      "      if (size == 3 && code < 2048) || (size == 4 && code < 65536) || code > 1114111 || (code >= 55296 && code <= 57343) {",
      "        return Err(at)",
      "      }",
      "    };",
      "    if first < 0 || code < 0 || code > 1114111 {",
      "      return Err(at)",
      "    };",
      "    text += chr(code);",
      "    at += size",
      "  };",
      "  Ok(text)",
      "}",
      "",
      "fn main(console: Console, disk: Disk, process: Process, launcher: Launcher) -> ExitCode {",
      "  let world: Interim__World = Interim__World { console: console, disk: disk, process: process, launcher: launcher };",
      _start + "}",
      "",
    ],
    "\n",
  )
}
