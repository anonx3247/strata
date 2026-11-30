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
  // `Int`: an integer of any size
  pub int: Key,
  // `Real`: an exact rational
  pub real: Key,
  pub floats: List[Key],
  pub range_inclusive_type: Key,
  pub debug_text: OperatorMethod,
  // the trait every capability trait is under
  pub capability: Key,
  // `Iterable` and `Iterator`: what `for` goes through
  pub iterable: Key,
  pub iterator: Key,
  pub hash: OperatorMethod,
  // tasks and channels (SPEC.md 12.8)
  pub task: Key,
  pub panic_type: Key,
  pub placement: Key,
  pub sender: Key,
  pub receiver: Key,
  pub reply: Key,
  pub deadline: Key,
  pub no_receiver: Key,
  // `Resource.close`: what a value with a duty is closed by
  pub resource_close: OperatorMethod,
  // `Owned`: a value moved, never copied
  pub owned: Key,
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
pub type OperatorMethod = { pub _trait: Key, pub method: Key }

/// The keys of core, read from a world that holds core's modules. `missing`
/// lists what core lacks.
pub fn find_builtin_keys(_world: World) -> CoreKeys {
  mut missing: List[String] = []
  mut integers: List[IntegerType] = []
  for width in [8, 16, 32, 64] {
    mut integers.push(
      IntegerType {
        key: lookup(_world, "numbers", f"s{width}", mut missing),
        signed: true,
        width,
      },
    )
    mut integers.push(
      IntegerType {
        key: lookup(_world, "numbers", f"u{width}", mut missing),
        signed: false,
        width,
      },
    )
  }
  int := lookup(_world, "numbers", "Int", mut missing)
  real := lookup(_world, "numbers", "Real", mut missing)
  floats := [
    lookup(_world, "numbers", "f32", mut missing),
    lookup(_world, "numbers", "f64", mut missing),
  ]
  range_inclusive_type := lookup(_world, "collections", "RangeInclusive", mut missing)
  debug_text := find_method(_world, "text", "Debug", "debug", mut missing)
  capability := lookup(_world, "resource", "Capability", mut missing)
  iterable := lookup(_world, "iter", "Iterable", mut missing)
  iterator := lookup(_world, "iter", "Iterator", mut missing)
  hash := find_method(_world, "numbers", "Hash", "hash", mut missing)
  task := lookup(_world, "task", "Task", mut missing)
  panic_type := lookup(_world, "task", "Panic", mut missing)
  placement := lookup(_world, "task", "Placement", mut missing)
  sender := lookup(_world, "channel", "Sender", mut missing)
  receiver := lookup(_world, "channel", "Receiver", mut missing)
  reply := lookup(_world, "channel", "Reply", mut missing)
  deadline := lookup(_world, "channel", "Deadline", mut missing)
  no_receiver := lookup(_world, "channel", "NoReceiver", mut missing)
  resource_close := find_method(_world, "resource", "Resource", "close", mut missing)
  owned := lookup(_world, "memory", "Owned", mut missing)
  type_of_types := lookup(_world, "types", "Type", mut missing)
  never := lookup(_world, "types", "Never", mut missing)
  bool := lookup(_world, "types", "Bool", mut missing)
  true_atom := lookup(_world, "types", "True", mut missing)
  false_atom := lookup(_world, "types", "False", mut missing)
  option := lookup(_world, "types", "Option", mut missing)
  some := lookup(_world, "types", "Some", mut missing)
  none := lookup(_world, "types", "None", mut missing)
  result := lookup(_world, "types", "Result", mut missing)
  ok := lookup(_world, "types", "Ok", mut missing)
  err := lookup(_world, "types", "Err", mut missing)
  string := lookup(_world, "text", "String", mut missing)
  list := lookup(_world, "collections", "List", mut missing)
  dict := lookup(_world, "collections", "Dict", mut missing)
  set := lookup(_world, "collections", "Set", mut missing)
  range_type := lookup(_world, "collections", "Range", mut missing)
  add := find_method(_world, "ops", "Add", "add", mut missing)
  subtract := find_method(_world, "ops", "Sub", "sub", mut missing)
  multiply := find_method(_world, "ops", "Mul", "mul", mut missing)
  divide := find_method(_world, "ops", "Div", "div", mut missing)
  remainder := find_method(_world, "ops", "Rem", "rem", mut missing)
  power := find_method(_world, "ops", "Pow", "pow", mut missing)
  negate := find_method(_world, "ops", "Neg", "neg", mut missing)
  equal := find_method(_world, "ops", "Eq", "eq", mut missing)
  less := find_method(_world, "ops", "Ord", "lt", mut missing)
  less_or_equal := find_method(_world, "ops", "Ord", "le", mut missing)
  greater := find_method(_world, "ops", "Ord", "gt", mut missing)
  greater_or_equal := find_method(_world, "ops", "Ord", "ge", mut missing)
  bit_and := find_method(_world, "ops", "BitAnd", "bit_and", mut missing)
  bit_or := find_method(_world, "ops", "BitOr", "bit_or", mut missing)
  bit_xor := find_method(_world, "ops", "BitXor", "bit_xor", mut missing)
  shift_left := find_method(_world, "ops", "Shl", "shl", mut missing)
  shift_right := find_method(_world, "ops", "Shr", "shr", mut missing)
  index_at := find_method(_world, "ops", "Index", "at", mut missing)
  index_set := find_method(_world, "ops", "Index", "set", mut missing)
  display_text := find_method(_world, "text", "Display", "text", mut missing)
  convert := find_method(
    _world,
    "numbers",
    "Conversion",
    "convert",
    mut missing,
  )
  range := lookup(_world, "collections", "range", mut missing)
  range_inclusive := lookup(_world, "collections", "range_inclusive", mut missing)
  range_to := lookup(_world, "collections", "range_to", mut missing)
  range_from := lookup(_world, "collections", "range_from", mut missing)
  concat := lookup(_world, "text", "concat", mut missing)
  dict_function := lookup(_world, "collections", "dict", mut missing)
  set_function := lookup(_world, "collections", "set", mut missing)
  panic := lookup(_world, "errors", "panic", mut missing)
  out_of_range := lookup(_world, "numbers", "OutOfRange", mut missing)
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
  _world: World,
  _module: String,
  _name: String,
  mut _missing: List[String],
) -> Key {
  match _world.module_names.get(core_module(_module)) {
    Some(names) => match names.get(_name) {
      Some(entry) => entry.key,
      None => {
        mut _missing.push(f"core.{_module}.{_name}")
        no_key()
      },
    },
    None => {
      mut _missing.push(f"core.{_module}.{_name}")
      no_key()
    },
  }
}

fn core_module(_name: String) -> ModulePath {
  ModulePath { package: "core", path: [_name] }
}

fn find_method(
  _world: World,
  _module: String,
  _name: String,
  _method: String,
  mut _missing: List[String],
) -> OperatorMethod {
  implemented := lookup(_world, _module, _name, mut _missing)
  match _world.traits.get(implemented) {
    Some(info) => {
      for candidate in info.methods {
        if candidate.name == _method {
          return OperatorMethod { _trait: implemented, method: candidate.key }
        }
      }
      mut _missing.push(f"core.{_module}.{_name}.{_method}")
      OperatorMethod { _trait: implemented, method: no_key() }
    },
    None => {
      mut _missing.push(f"core.{_module}.{_name}.{_method}")
      OperatorMethod { _trait: implemented, method: no_key() }
    },
  }
}

/// The trait method an operator is a call of: None for the range operators,
/// which are functions.
pub fn operator_method(
  _core: CoreKeys,
  _operator: Operator,
) -> Option[OperatorMethod] {
  match _operator {
    OperatorAdd => _core.add,
    OperatorSubtract => _core.subtract,
    OperatorMultiply => _core.multiply,
    OperatorDivide => _core.divide,
    OperatorRemainder => _core.remainder,
    OperatorPower => _core.power,
    OperatorNegate => _core.negate,
    OperatorEqual => _core.equal,
    OperatorLess => _core.less,
    OperatorLessOrEqual => _core.less_or_equal,
    OperatorGreater => _core.greater,
    OperatorGreaterOrEqual => _core.greater_or_equal,
    OperatorBitAnd => _core.bit_and,
    OperatorBitOr => _core.bit_or,
    OperatorBitXor => _core.bit_xor,
    OperatorShiftLeft => _core.shift_left,
    OperatorShiftRight => _core.shift_right,
    OperatorRange => None,
    OperatorRangeInclusive => None,
    OperatorRangeTo => None,
    OperatorRangeFrom => None,
  }
}

/// The function of core a range operator is a call of: None for the other
/// operators.
pub fn range_function(_core: CoreKeys, _operator: Operator) -> Option[Key] {
  match _operator {
    OperatorRange => _core.range,
    OperatorRangeInclusive => _core.range_inclusive,
    OperatorRangeTo => _core.range_to,
    OperatorRangeFrom => _core.range_from,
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
pub fn is_number(_core: CoreKeys, _key: Key) -> Bool {
  integer_type(_core, _key) is Some(_)
    || _key == _core.int
    || _key == _core.real
    || contains(_core.floats, _key)
}

/// The machine integer type with this key, if it is one.
pub fn integer_type(_core: CoreKeys, _key: Key) -> Option[IntegerType] {
  for candidate in _core.integers {
    if candidate.key == _key {
      return candidate
    }
  }
  None
}
