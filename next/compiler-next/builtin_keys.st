//! The keys of core's definitions that the compiler itself needs. This is the one module that knows them by name: it looks each up once, and every other module uses the record.

use tree.{Key, ModulePath}
use written.{
  Operator,
  OperatorAdd,
  OperatorSubtract,
  OperatorMultiply,
  OperatorDivide,
  OperatorRemainder,
  OperatorPower,
  OperatorNegate,
  OperatorEqual,
  OperatorLess,
  OperatorLessOrEqual,
  OperatorGreater,
  OperatorGreaterOrEqual,
  OperatorBitAnd,
  OperatorBitOr,
  OperatorBitXor,
  OperatorShiftLeft,
  OperatorShiftRight,
  OperatorRange,
  OperatorRangeInclusive,
  OperatorRangeTo,
  OperatorRangeFrom,
}
use world.{World, no_key}

pub type CoreKeys = {
  pub type_of_types: Key,
  pub never: Key,
  pub bool: Key,
  pub true_atom: Key,
  pub false_atom: Key,
  pub option: Key,
  pub some: Key,
  pub none: Key,
  pub result: Key,
  pub ok: Key,
  pub err: Key,
  pub string: Key,
  pub list: Key,
  pub dict: Key,
  pub set: Key,
  pub range_type: Key,
  pub integers: List[IntegerType],
  pub int: Key, // `Int`: an integer of any size
  pub real: Key, // `Real`: an exact rational
  pub floats: List[Key],
  pub range_inclusive_type: Key,
  pub debug_text: OperatorMethod,
  pub capability: Key, // the trait every capability trait is under
  pub iterable: Key, // `Iterable` and `Iterator`: what `for` goes through
  pub iterator: Key,
  pub hash: OperatorMethod,
  pub task: Key, // tasks and channels (SPEC.md 12.8)
  pub panic_type: Key,
  pub placement: Key,
  pub sender: Key,
  pub receiver: Key,
  pub reply: Key,
  pub deadline: Key,
  pub no_receiver: Key,
  pub resource_close: OperatorMethod, // `Resource.close`: what a value with a duty is closed by
  pub owned: Key, // `Owned`: a value moved, never copied
  pub add: OperatorMethod,
  pub subtract: OperatorMethod,
  pub multiply: OperatorMethod,
  pub divide: OperatorMethod,
  pub remainder: OperatorMethod,
  pub power: OperatorMethod,
  pub negate: OperatorMethod,
  pub equal: OperatorMethod,
  pub less: OperatorMethod,
  pub less_or_equal: OperatorMethod,
  pub greater: OperatorMethod,
  pub greater_or_equal: OperatorMethod,
  pub bit_and: OperatorMethod,
  pub bit_or: OperatorMethod,
  pub bit_xor: OperatorMethod,
  pub shift_left: OperatorMethod,
  pub shift_right: OperatorMethod,
  pub index_at: OperatorMethod,
  pub index_set: OperatorMethod,
  pub display_text: OperatorMethod,
  pub convert: OperatorMethod,
  pub range: Key,
  pub range_inclusive: Key,
  pub range_to: Key,
  pub range_from: Key,
  pub concat: Key,
  pub dict_function: Key,
  pub set_function: Key,
  pub panic: Key,
  pub out_of_range: Key,
  pub missing: List[String],
}

/// A machine integer type: `bits` wide, signed or not.
pub type IntegerType = { pub key: Key, pub signed: Bool, pub width: Int }

/// A trait of core and the method an operator is a call of.
pub type OperatorMethod = { pub trait_: Key, pub method: Key }

/// The keys of core, read from a world that holds core's modules. `missing`
/// lists what core lacks.
pub fn find_builtin_keys(_world: World) -> CoreKeys {
  mut missing: List[String] = []
  mut integers: List[IntegerType] = []
  for width in [8, 16, 32, 64] {
    mut integers.push(
      IntegerType {
        key: lookup(
          world: _world,
          module: "numbers",
          name: f"s{width}",
          mut missing,
        ),
        signed: true,
        width,
      },
    )
    mut integers.push(
      IntegerType {
        key: lookup(
          world: _world,
          module: "numbers",
          name: f"u{width}",
          mut missing,
        ),
        signed: false,
        width,
      },
    )
  }
  int := lookup(world: _world, module: "numbers", name: "Int", mut missing)
  real := lookup(world: _world, module: "numbers", name: "Real", mut missing)
  floats := [
    lookup(world: _world, module: "numbers", name: "f32", mut missing),
    lookup(world: _world, module: "numbers", name: "f64", mut missing),
  ]
  range_inclusive_type := lookup(
    world: _world,
    module: "collections",
    name: "RangeInclusive",
    mut missing,
  )
  debug_text := find_method(
    world: _world,
    module: "text",
    name: "Debug",
    method: "debug",
    mut missing,
  )
  capability := lookup(
    world: _world,
    module: "resource",
    name: "Capability",
    mut missing,
  )
  iterable := lookup(
    world: _world,
    module: "iter",
    name: "Iterable",
    mut missing,
  )
  iterator := lookup(
    world: _world,
    module: "iter",
    name: "Iterator",
    mut missing,
  )
  hash := find_method(
    world: _world,
    module: "numbers",
    name: "Hash",
    method: "hash",
    mut missing,
  )
  task := lookup(world: _world, module: "task", name: "Task", mut missing)
  panic_type := lookup(
    world: _world,
    module: "task",
    name: "Panic",
    mut missing,
  )
  placement := lookup(
    world: _world,
    module: "task",
    name: "Placement",
    mut missing,
  )
  sender := lookup(
    world: _world,
    module: "channel",
    name: "Sender",
    mut missing,
  )
  receiver := lookup(
    world: _world,
    module: "channel",
    name: "Receiver",
    mut missing,
  )
  reply := lookup(world: _world, module: "channel", name: "Reply", mut missing)
  deadline := lookup(
    world: _world,
    module: "channel",
    name: "Deadline",
    mut missing,
  )
  no_receiver := lookup(
    world: _world,
    module: "channel",
    name: "NoReceiver",
    mut missing,
  )
  resource_close := find_method(
    world: _world,
    module: "resource",
    name: "Resource",
    method: "close",
    mut missing,
  )
  owned := lookup(world: _world, module: "memory", name: "Owned", mut missing)
  type_of_types := lookup(
    world: _world,
    module: "types",
    name: "Type",
    mut missing,
  )
  never := lookup(world: _world, module: "types", name: "Never", mut missing)
  bool := lookup(world: _world, module: "types", name: "Bool", mut missing)
  true_atom := lookup(world: _world, module: "types", name: "True", mut missing)
  false_atom := lookup(
    world: _world,
    module: "types",
    name: "False",
    mut missing,
  )
  option := lookup(world: _world, module: "types", name: "Option", mut missing)
  some := lookup(world: _world, module: "types", name: "Some", mut missing)
  none := lookup(world: _world, module: "types", name: "None", mut missing)
  result := lookup(world: _world, module: "types", name: "Result", mut missing)
  ok := lookup(world: _world, module: "types", name: "Ok", mut missing)
  err := lookup(world: _world, module: "types", name: "Err", mut missing)
  string := lookup(world: _world, module: "text", name: "String", mut missing)
  list := lookup(
    world: _world,
    module: "collections",
    name: "List",
    mut missing,
  )
  dict := lookup(
    world: _world,
    module: "collections",
    name: "Dict",
    mut missing,
  )
  set := lookup(world: _world, module: "collections", name: "Set", mut missing)
  range_type := lookup(
    world: _world,
    module: "collections",
    name: "Range",
    mut missing,
  )
  add := find_method(
    world: _world,
    module: "ops",
    name: "Add",
    method: "add",
    mut missing,
  )
  subtract := find_method(
    world: _world,
    module: "ops",
    name: "Sub",
    method: "sub",
    mut missing,
  )
  multiply := find_method(
    world: _world,
    module: "ops",
    name: "Mul",
    method: "mul",
    mut missing,
  )
  divide := find_method(
    world: _world,
    module: "ops",
    name: "Div",
    method: "div",
    mut missing,
  )
  remainder := find_method(
    world: _world,
    module: "ops",
    name: "Rem",
    method: "rem",
    mut missing,
  )
  power := find_method(
    world: _world,
    module: "ops",
    name: "Pow",
    method: "pow",
    mut missing,
  )
  negate := find_method(
    world: _world,
    module: "ops",
    name: "Neg",
    method: "neg",
    mut missing,
  )
  equal := find_method(
    world: _world,
    module: "ops",
    name: "Eq",
    method: "eq",
    mut missing,
  )
  less := find_method(
    world: _world,
    module: "ops",
    name: "Ord",
    method: "lt",
    mut missing,
  )
  less_or_equal := find_method(
    world: _world,
    module: "ops",
    name: "Ord",
    method: "le",
    mut missing,
  )
  greater := find_method(
    world: _world,
    module: "ops",
    name: "Ord",
    method: "gt",
    mut missing,
  )
  greater_or_equal := find_method(
    world: _world,
    module: "ops",
    name: "Ord",
    method: "ge",
    mut missing,
  )
  bit_and := find_method(
    world: _world,
    module: "ops",
    name: "BitAnd",
    method: "bit_and",
    mut missing,
  )
  bit_or := find_method(
    world: _world,
    module: "ops",
    name: "BitOr",
    method: "bit_or",
    mut missing,
  )
  bit_xor := find_method(
    world: _world,
    module: "ops",
    name: "BitXor",
    method: "bit_xor",
    mut missing,
  )
  shift_left := find_method(
    world: _world,
    module: "ops",
    name: "Shl",
    method: "shl",
    mut missing,
  )
  shift_right := find_method(
    world: _world,
    module: "ops",
    name: "Shr",
    method: "shr",
    mut missing,
  )
  index_at := find_method(
    world: _world,
    module: "ops",
    name: "Index",
    method: "at",
    mut missing,
  )
  index_set := find_method(
    world: _world,
    module: "ops",
    name: "Index",
    method: "set",
    mut missing,
  )
  display_text := find_method(
    world: _world,
    module: "text",
    name: "Display",
    method: "text",
    mut missing,
  )
  convert := find_method(
    world: _world,
    module: "numbers",
    name: "Conversion",
    method: "convert",
    mut missing,
  )
  range := lookup(
    world: _world,
    module: "collections",
    name: "range",
    mut missing,
  )
  range_inclusive := lookup(
    world: _world,
    module: "collections",
    name: "range_inclusive",
    mut missing,
  )
  range_to := lookup(
    world: _world,
    module: "collections",
    name: "range_to",
    mut missing,
  )
  range_from := lookup(
    world: _world,
    module: "collections",
    name: "range_from",
    mut missing,
  )
  concat := lookup(world: _world, module: "text", name: "concat", mut missing)
  dict_function := lookup(
    world: _world,
    module: "collections",
    name: "dict",
    mut missing,
  )
  set_function := lookup(
    world: _world,
    module: "collections",
    name: "set",
    mut missing,
  )
  panic := lookup(world: _world, module: "errors", name: "panic", mut missing)
  out_of_range := lookup(
    world: _world,
    module: "numbers",
    name: "OutOfRange",
    mut missing,
  )
  CoreKeys {
    type_of_types,
    never,
    bool,
    true_atom,
    false_atom,
    option,
    some,
    none,
    result,
    ok,
    err,
    string,
    list,
    dict,
    set,
    range_type,
    integers,
    int,
    real,
    floats,
    range_inclusive_type,
    debug_text,
    capability,
    iterable,
    iterator,
    hash,
    task,
    panic_type,
    placement,
    sender,
    receiver,
    reply,
    deadline,
    no_receiver,
    resource_close,
    owned,
    add,
    subtract,
    multiply,
    divide,
    remainder,
    power,
    negate,
    equal,
    less,
    less_or_equal,
    greater,
    greater_or_equal,
    bit_and,
    bit_or,
    bit_xor,
    shift_left,
    shift_right,
    index_at,
    index_set,
    display_text,
    convert,
    range,
    range_inclusive,
    range_to,
    range_from,
    concat,
    dict_function,
    set_function,
    panic,
    out_of_range,
    missing,
  }
}

fn lookup(
  world: World,
  module, name: String,
  mut missing: List[String],
) -> Key {
  match world.module_names.get(core_module(module)) {
    Some(names) => match names.get(name) {
      Some(entry) => entry.key,
      None => {
        mut missing.push(f"core.{module}.{name}")
        no_key()
      },
    },
    None => {
      mut missing.push(f"core.{module}.{name}")
      no_key()
    },
  }
}

fn core_module(_name: String) -> ModulePath {
  ModulePath { package: "core", path: [_name] }
}

fn find_method(
  world: World,
  module, name, method: String,
  mut missing: List[String],
) -> OperatorMethod {
  implemented := lookup(world, module, name, mut missing)
  match world.traits.get(implemented) {
    Some(info) => {
      for candidate in info.methods {
        if candidate.name == method {
          return OperatorMethod { trait_: implemented, method: candidate.key }
        }
      }
      mut missing.push(f"core.{module}.{name}.{method}")
      OperatorMethod { trait_: implemented, method: no_key() }
    },
    None => {
      mut missing.push(f"core.{module}.{name}.{method}")
      OperatorMethod { trait_: implemented, method: no_key() }
    },
  }
}

/// The trait method an operator is a call of: None for the range operators,
/// which are functions.
pub fn operator_method(
  core: CoreKeys,
  operator: Operator,
) -> Option[OperatorMethod] {
  match operator {
    OperatorAdd => core.add,
    OperatorSubtract => core.subtract,
    OperatorMultiply => core.multiply,
    OperatorDivide => core.divide,
    OperatorRemainder => core.remainder,
    OperatorPower => core.power,
    OperatorNegate => core.negate,
    OperatorEqual => core.equal,
    OperatorLess => core.less,
    OperatorLessOrEqual => core.less_or_equal,
    OperatorGreater => core.greater,
    OperatorGreaterOrEqual => core.greater_or_equal,
    OperatorBitAnd => core.bit_and,
    OperatorBitOr => core.bit_or,
    OperatorBitXor => core.bit_xor,
    OperatorShiftLeft => core.shift_left,
    OperatorShiftRight => core.shift_right,
    OperatorRange => None,
    OperatorRangeInclusive => None,
    OperatorRangeTo => None,
    OperatorRangeFrom => None,
  }
}

/// The function of core a range operator is a call of: None for the other
/// operators.
pub fn range_function(core: CoreKeys, operator: Operator) -> Option[Key] {
  match operator {
    OperatorRange => core.range,
    OperatorRangeInclusive => core.range_inclusive,
    OperatorRangeTo => core.range_to,
    OperatorRangeFrom => core.range_from,
    OperatorAdd => None,
    OperatorSubtract => None,
    OperatorMultiply => None,
    OperatorDivide => None,
    OperatorRemainder => None,
    OperatorPower => None,
    OperatorNegate => None,
    OperatorEqual => None,
    OperatorLess => None,
    OperatorLessOrEqual => None,
    OperatorGreater => None,
    OperatorGreaterOrEqual => None,
    OperatorBitAnd => None,
    OperatorBitOr => None,
    OperatorBitXor => None,
    OperatorShiftLeft => None,
    OperatorShiftRight => None,
  }
}

/// Whether a key is one of core's number types: a machine integer, `Int`, a
/// float or `Real`.
pub fn is_number(core: CoreKeys, key: Key) -> Bool {
  integer_type(core, key) is Some(_)
    || key == core.int
    || key == core.real
    || core.floats.contains(key)
}

/// The machine integer type with this key, if it is one.
pub fn integer_type(core: CoreKeys, key: Key) -> Option[IntegerType] {
  for candidate in core.integers {
    if candidate.key == key {
      return candidate
    }
  }
  None
}
