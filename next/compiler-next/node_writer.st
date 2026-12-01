//! Writes the nodes of a stored tree (SPEC.md sections 4.4 and 4.6), as
//! stored or in the hashed form of section 4.7.

use tree.{
  Definition,
  Function,
  Extern,
  TypeDefinition,
  Trait,
  Impl,
  Test,
  Conflict,
  Constant,
  Law,
  Expression,
  ExpressionForm,
  Integer,
  Decimal,
  Text,
  Local,
  Global,
  SelfType,
  Call,
  Lambda,
  Construct,
  RecordLiteral,
  Tuple,
  ListLiteral,
  FieldAccess,
  TupleElement,
  Block,
  If,
  Match,
  Return,
  Break,
  Continue,
  And,
  Or,
  Implies,
  Iff,
  Not,
  Is,
  Scope,
  Spawn,
  Await,
  Select,
  Race,
  Arena,
  Frozen,
  It,
  Move,
  SelfValue,
  Mock,
  Old,
  Comptime,
  RecordType,
  TupleType,
  Named,
  Atom,
  SumType,
  FunctionType,
  Refinement,
  TypeApplication,
  Hole,
  Statement,
  Bind,
  Assign,
  While,
  For,
  Assert,
  Debug,
  Evaluate,
  Simplify,
  Fact,
  Unfold,
  Witness,
  Assume,
  Lemma,
  Calc,
  Decide,
  Pattern,
  PatternForm,
  Wildcard,
  Binding,
  LiteralPattern,
  NamedPattern,
  RecordPattern,
  ListPattern,
  TuplePattern,
  TypeTest,
  Alternatives,
  Requires,
  Ensures,
  Decreases,
  Static,
  Bound,
  Dynamic,
  Value,
  Key,
  Id,
  ModulePath,
  LiteralNumber,
  Small,
  Large,
  ParameterMode,
  Plain,
  Mutable,
  Capability,
  AtComptime,
  Variance,
  Covariant,
  Contravariant,
  Invariant,
  ForeignLanguage,
  C,
  Rust,
  Python,
  TypeScript,
  MockBehaviour,
  DoesNothing,
  Ghost,
  Generated,
  Procedure,
  Arithmetic,
  Nonlinear,
  Bits,
  Compute,
  Auto,
}

use bytes.{
  write_unsigned,
  write_signed,
  write_bool,
  write_id,
  write_text,
  write_bytes,
}

use walk.{
  Node,
  DefinitionNode,
  ExpressionNode,
  PatternNode,
  StatementNode,
  ParameterNode,
  TypeParameterNode,
  FieldNode,
  ArmNode,
  SelectArmNode,
  RaceArmNode,
  ContractNode,
}

use nodes.{interface_children, node_count}

/// What writing nodes needs: the bytes so far and the file's tables.
/// With `hashed`, every index into a table is written out in full instead
/// (section 4.7), and the tables are not read.
pub type Writer = {
  pub out: List[Int],
  pub hashed: Bool,
  pub own: ModulePath,
  pub ids: Dict[Int, Int],
  pub references: Dict[Key, Int],
  pub types: Dict[Expression, Int],
  pub shared_types: Int,
  pub local_types: Dict[Expression, Int],
  pub constants: List[PoolConstant],
  pub texts: Dict[String, Int],
  pub numbers: Dict[List[Int], Int],
  pub problem: Option[String],
}

/// A constant of the pool: a text, or the bytes of a large number.
pub type PoolConstant =
  | TextConstant(String)
  | NumberConstant(List[Int])

/// A writer of hashed forms for a module at `own`.
pub fn hashed_writer(_own: ModulePath) -> Writer {
  Writer {
    out: [],
    hashed: true,
    own: _own,
    ids: Dict {},
    references: Dict {},
    types: Dict {},
    shared_types: 0,
    local_types: Dict {},
    constants: [],
    texts: Dict {},
    numbers: Dict {},
    problem: None,
  }
}

/// Writes a list of nodes: their count, then the nodes below `root` in
/// postorder.
pub fn write_nodes(mut _writer: Writer, _root: Node) {
  put(mut _writer, node_count(_root))
  write_tree(mut _writer, _root)
}

/// Writes a `uint`; a value no `uint` holds is a problem.
pub fn put(mut _writer: Writer, _value: Int) {
  if _value < 0 || _value >= 18446744073709551616 {
    fail(mut _writer, "a number does not fit 64 bits")
    mut _writer.out.push(0)
  } else {
    write_unsigned(mut _writer.out, _value)
  }
}

/// Records the first thing that can't be written.
pub fn fail(mut _writer: Writer, _message: String) {
  if _writer.problem is None {
    mut _writer.problem = Some(_message)
  }
}

/// Writes a node after its children, in postorder, each body left out.
pub fn write_tree(mut _writer: Writer, _node: Node) {
  for child in interface_children(_node) {
    write_tree(mut _writer, child)
  }
  write_own(mut _writer, _node)
}

/// Writes one node: its tag, its flags and its own fields (section 4.4).
fn write_own(mut _writer: Writer, _node: Node) {
  match _node {
    DefinitionNode(definition) => write_definition(mut _writer, definition),
    ExpressionNode(expression) => write_expression(mut _writer, expression),
    PatternNode(pattern) => write_pattern(mut _writer, pattern),
    StatementNode(statement) => write_statement(mut _writer, statement),
    ParameterNode(parameter) => {
      put(mut _writer, node_tag(_node))
      put_flags(mut _writer, [parameter.default is Some(_)])
      match parameter.id {
        Some(id) => {
          put_bool(mut _writer, true)
          put_id(mut _writer, id)
        },
        None => put_bool(mut _writer, false),
      }
      put(mut _writer, mode_position(parameter.mode))
    },
    TypeParameterNode(parameter) => {
      put(mut _writer, node_tag(_node))
      put_flags(mut _writer, [parameter.default is Some(_)])
      put(mut _writer, len(parameter.bounds))
      put(mut _writer, variance_position(parameter.variance))
    },
    FieldNode(field) => {
      put(mut _writer, node_tag(_node))
      put_flags(mut _writer, [field.public, field.default is Some(_)])
      put_id(mut _writer, field.id)
    },
    ArmNode(arm) => {
      put(mut _writer, node_tag(_node))
      put_flags(mut _writer, [arm.condition is Some(_)])
    },
    ContractNode(contract) => match contract.form {
      Requires { .. } => {
        put(mut _writer, node_tag(_node))
        put_flags(mut _writer, [contract._assumed])
      },
      Ensures { .. } => {
        put(mut _writer, node_tag(_node))
        put_flags(mut _writer, [contract._assumed])
      },
      Decreases { measures } => {
        put(mut _writer, node_tag(_node))
        put_flags(mut _writer, [contract._assumed])
        put(mut _writer, len(measures))
      },
    },
    SelectArmNode(arm) => {
      put(mut _writer, node_tag(_node))
      put_flags(mut _writer, [arm.binding is Some(_)])
    },
    RaceArmNode(arm) => {
      put(mut _writer, node_tag(_node))
      put_flags(mut _writer, [arm._supervised, arm.binding is Some(_)])
    },
  }
}

/// Writes a definition's own fields.
fn write_definition(mut _writer: Writer, _definition: Definition) {
  put(mut _writer, definition_tag(_definition))
  match _definition.form {
    Function { type_parameters, parameters, contracts, body, .. } => {
      put_flags(mut _writer, [_definition.public, body is Some(_)])
      put_id(mut _writer, _definition.id)
      put(mut _writer, len(type_parameters))
      put(mut _writer, len(parameters))
      put(mut _writer, len(contracts))
    },
    Extern { language, _blocking: blocking_, _pure: is_pure, parameters, contracts, .. } => {
      put_flags(mut _writer, [_definition.public, blocking_, is_pure])
      put_id(mut _writer, _definition.id)
      put(mut _writer, language_position(language))
      put(mut _writer, len(parameters))
      put(mut _writer, len(contracts))
    },
    TypeDefinition { is_distinct, type_parameters, .. } => {
      put_flags(mut _writer, [_definition.public, is_distinct])
      put_id(mut _writer, _definition.id)
      put(mut _writer, len(type_parameters))
    },
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
      put_flags(mut _writer, [_definition.public])
      put_id(mut _writer, _definition.id)
      put(mut _writer, len(type_parameters))
      put(mut _writer, len(supertraits))
      put(mut _writer, len(models))
      for model in models {
        put_id(mut _writer, model.id)
      }
      put(mut _writer, len(contracts))
      put(mut _writer, len(laws))
      put(mut _writer, len(methods))
    },
    Impl { type_parameters, _trait: implemented, models, laws, derived, methods, .. } => {
      put_flags(
        mut _writer,
        [_definition.public, implemented is Some(_)],
      )
      put_id(mut _writer, _definition.id)
      put(mut _writer, len(type_parameters))
      put(mut _writer, len(models))
      for model in models {
        put_key(mut _writer, model.model)
      }
      put(mut _writer, len(laws))
      for stated in laws {
        put_key(mut _writer, stated._law)
        put_bool(mut _writer, stated.proof is Some(_))
      }
      put_optional_key(mut _writer, derived)
      put(mut _writer, len(methods))
    },
    Test { parameters, .. } => {
      put_flags(mut _writer, [_definition.public, true])
      put_id(mut _writer, _definition.id)
      put(mut _writer, len(parameters))
    },
    Conflict { .. } => {
      put_flags(mut _writer, [_definition.public])
      put_id(mut _writer, _definition.id)
    },
    Constant { .. } => {
      put_flags(mut _writer, [_definition.public])
      put_id(mut _writer, _definition.id)
    },
    Law { type_parameters, parameters, _requires: required, proof, .. } => {
      put_flags(
        mut _writer,
        [_definition.public, required is Some(_), proof is Some(_)],
      )
      put_id(mut _writer, _definition.id)
      put(mut _writer, len(type_parameters))
      put(mut _writer, len(parameters))
    },
  }
}

/// A definition's tag: its variant in the `Definition` sum (section 4.6).
pub fn definition_tag(_definition: Definition) -> Int {
  match _definition.form {
    Function { .. } => 0,
    Extern { .. } => 1,
    TypeDefinition { .. } => 2,
    Trait { .. } => 3,
    Impl { .. } => 4,
    Test { .. } => 5,
    Conflict { .. } => 6,
    Law { .. } => 7,
    Constant { .. } => 8,
  }
}

/// Writes a node's flags: one bit each, the first in the lowest bit.
fn put_flags(mut _writer: Writer, _flags: List[Bool]) {
  mut value := 0
  mut weight := 1
  for flag in _flags {
    if flag {
      value += weight
    }
    weight *= 2
  }
  put(mut _writer, value)
}

/// Writes an id the node declares: its index in the id table, or `0` and
/// the id in a hashed form.
fn put_id(mut _writer: Writer, _id: Id) {
  if _writer.hashed {
    mut _writer.out.push(0)
    write_id(mut _writer.out, _id)
  } else {
    match _writer.ids.get(_id) {
      Some(index) => put(mut _writer, index),
      None => {
        fail(mut _writer, "an id is missing from the id table")
        put(mut _writer, 0)
      },
    }
  }
}

/// The position of a foreign language among its type's members.
pub fn language_position(_language: ForeignLanguage) -> Int {
  match _language {
    C => 0,
    Rust => 1,
    Python => 2,
    TypeScript => 3,
  }
}

/// Writes a key: its index in the id table, or in a hashed form `0` and the
/// id for a key of this module, `1`, the module path and the id for another.
pub fn put_key(mut _writer: Writer, _key: Key) {
  if _writer.hashed {
    if _key.module == _writer.own {
      mut _writer.out.push(0)
    } else {
      mut _writer.out.push(1)
      put_module_path(mut _writer, _key.module)
    }
    write_id(mut _writer.out, _key.id)
  } else if _key.module == _writer.own {
    match _writer.ids.get(_key.id) {
      Some(index) => put(mut _writer, index),
      None => {
        fail(
          mut _writer,
          "a key of this module names an id nothing in it declares",
        )
        put(mut _writer, 0)
      },
    }
  } else {
    match _writer.references.get(_key) {
      Some(index) => put(mut _writer, index),
      None => {
        fail(
          mut _writer,
          "a key of another module is missing from the id table",
        )
        put(mut _writer, 0)
      },
    }
  }
}

/// Writes a module path in full.
pub fn put_module_path(mut _writer: Writer, _path: ModulePath) {
  write_text(mut _writer.out, _path.package)
  write_unsigned(mut _writer.out, len(_path.path))
  for part in _path.path {
    write_text(mut _writer.out, part)
  }
}

/// Writes a `bool`.
pub fn put_bool(mut _writer: Writer, _value: Bool) {
  write_bool(mut _writer.out, _value)
}

/// Writes a key that may be absent, as an `option`.
fn put_optional_key(mut _writer: Writer, _key: Option[Key]) {
  match _key {
    Some(present) => {
      put_bool(mut _writer, true)
      put_key(mut _writer, present)
    },
    None => put_bool(mut _writer, false),
  }
}

/// Writes an expression's own fields.
fn write_expression(mut _writer: Writer, _expression: Expression) {
  typed := _expression._type
  tag := expression_tag(_expression.form)
  match _expression.form {
    Integer { value } => {
      put_head(mut _writer, tag, typed)
      put_number(mut _writer, value)
    },
    Decimal { digits, exponent } => {
      put_head(mut _writer, tag, typed)
      if ends_in_zero(digits) || digits == Small(0) && exponent != 0 {
        fail(mut _writer, "a decimal's digits end in a zero")
      }
      put_number(mut _writer, digits)
      if exponent < -2147483648 || exponent > 2147483647 {
        fail(
          mut _writer,
          "a decimal's exponent does not fit 32 bits",
        )
        put(mut _writer, 0)
      } else {
        write_signed(mut _writer.out, exponent)
      }
    },
    Text { value } => {
      put_head(mut _writer, tag, typed)
      put_text(mut _writer, value)
    },
    Local { binder } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, binder)
    },
    Global { key } => {
      put_head(mut _writer, tag, typed)
      put_key(mut _writer, key)
    },
    SelfType => put_head(mut _writer, tag, typed),
    Call { target, arguments } => {
      put_head(mut _writer, tag, typed)
      match target {
        Static { definition, written_as } => {
          put(mut _writer, 0)
          put_key(mut _writer, definition)
          put_optional_key(mut _writer, written_as)
        },
        Bound { type_parameter, method } => {
          put(mut _writer, 1)
          put(mut _writer, type_parameter)
          put_key(mut _writer, method)
        },
        Dynamic { method } => {
          put(mut _writer, 2)
          put_key(mut _writer, method)
        },
        Value { .. } => put(mut _writer, 3),
      }
      put(mut _writer, len(arguments))
      for argument in arguments {
        put_key(mut _writer, argument.parameter)
      }
    },
    Lambda { parameters, .. } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, len(parameters))
    },
    Construct { named, .. } => {
      put_head(mut _writer, tag, typed)
      put_key(mut _writer, named)
    },
    RecordLiteral { base, fields } => {
      put_flagged_head(mut _writer, tag, [base is Some(_)], typed)
      put(mut _writer, len(fields))
      for field in fields {
        put_key(mut _writer, field.field)
      }
    },
    Tuple { elements } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, len(elements))
    },
    ListLiteral { elements } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, len(elements))
    },
    FieldAccess { field, .. } => {
      put_head(mut _writer, tag, typed)
      put_key(mut _writer, field)
    },
    TupleElement { index, .. } => {
      put_head(mut _writer, tag, typed)
      if index < 0 || index >= 4294967296 {
        fail(mut _writer, "a tuple index does not fit 32 bits")
      }
      put(mut _writer, index)
    },
    Block { statements, .. } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, len(statements))
    },
    If { .. } => put_head(mut _writer, tag, typed),
    Match { name, arms, .. } => {
      put_flagged_head(mut _writer, tag, [name is Some(_)], typed)
      put(mut _writer, len(arms))
    },
    Return { .. } => put_head(mut _writer, tag, typed),
    Break { loops } => {
      put_head(mut _writer, tag, typed)
      if loops < 1 || loops >= 4294967296 {
        fail(
          mut _writer,
          "a break leaves no loop, or more than 32 bits count",
        )
      }
      put(mut _writer, loops)
    },
    Continue => put_head(mut _writer, tag, typed),
    And { .. } => put_head(mut _writer, tag, typed),
    Or { .. } => put_head(mut _writer, tag, typed),
    Implies { .. } => put_head(mut _writer, tag, typed),
    Not { .. } => put_head(mut _writer, tag, typed),
    Is { .. } => put_head(mut _writer, tag, typed),
    Old { .. } => put_head(mut _writer, tag, typed),
    Comptime { .. } => put_head(mut _writer, tag, typed),
    RecordType { fields, open } => {
      put_flagged_head(mut _writer, tag, [open], typed)
      put(mut _writer, len(fields))
    },
    TupleType { elements } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, len(elements))
    },
    Named { id, .. } => {
      put_head(mut _writer, tag, typed)
      put_id(mut _writer, id)
    },
    Atom { id } => {
      put_head(mut _writer, tag, typed)
      put_id(mut _writer, id)
    },
    SumType { members } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, len(members))
    },
    FunctionType { parameters, .. } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, len(parameters))
    },
    Refinement { .. } => put_head(mut _writer, tag, typed),
    TypeApplication { arguments, .. } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, len(arguments))
    },
    Hole { choices } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, len(choices))
    },
    Scope { .. } => put_head(mut _writer, tag, typed),
    Spawn { _supervised: supervised_, stack, on, .. } => put_flagged_head(
      mut _writer,
      tag,
      [supervised_, stack is Some(_), on is Some(_)],
      typed,
    ),
    Await { .. } => put_head(mut _writer, tag, typed),
    Select { arms } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, len(arms))
    },
    Race { arms } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, len(arms))
    },
    Mock { behaviour, .. } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, behaviour_position(behaviour))
    },
    Iff { .. } => put_head(mut _writer, tag, typed),
    Arena { .. } => put_head(mut _writer, tag, typed),
    Frozen { .. } => put_head(mut _writer, tag, typed),
    It => put_head(mut _writer, tag, typed),
    Move { .. } => put_head(mut _writer, tag, typed),
    SelfValue => put_head(mut _writer, tag, typed),
  }
}

/// An expression's tag (section 4.6).
pub fn expression_tag(_form: ExpressionForm) -> Int {
  match _form {
    Integer { .. } => 16,
    Decimal { .. } => 17,
    Text { .. } => 18,
    Local { .. } => 19,
    Global { .. } => 20,
    SelfType => 21,
    Call { .. } => 22,
    Lambda { .. } => 23,
    Construct { .. } => 24,
    RecordLiteral { .. } => 25,
    Tuple { .. } => 26,
    ListLiteral { .. } => 27,
    FieldAccess { .. } => 28,
    TupleElement { .. } => 29,
    Block { .. } => 30,
    If { .. } => 31,
    Match { .. } => 32,
    Return { .. } => 33,
    Break { .. } => 34,
    Continue => 35,
    And { .. } => 36,
    Or { .. } => 37,
    Implies { .. } => 38,
    Not { .. } => 39,
    Is { .. } => 40,
    Old { .. } => 41,
    Comptime { .. } => 42,
    RecordType { .. } => 43,
    TupleType { .. } => 44,
    Named { .. } => 45,
    Atom { .. } => 46,
    SumType { .. } => 47,
    FunctionType { .. } => 48,
    Refinement { .. } => 49,
    TypeApplication { .. } => 50,
    Hole { .. } => 51,
    Scope { .. } => 52,
    Spawn { .. } => 53,
    Await { .. } => 54,
    Select { .. } => 55,
    Race { .. } => 56,
    Mock { .. } => 57,
    Iff { .. } => 58,
    Arena { .. } => 59,
    Frozen { .. } => 60,
    It => 61,
    SelfValue => 62,
    Move { .. } => 63,
  }
}

/// Writes the tag and the type of an expression or pattern with no flags.
fn put_head(mut _writer: Writer, _tag: Int, _typed: Option[Expression]) {
  put(mut _writer, _tag)
  put_typed(mut _writer, _typed)
}

/// Writes the type of an expression or a pattern: `0` for none, else 1 plus
/// its index in the type list; in a hashed form, `1` and the type's nodes.
fn put_typed(mut _writer: Writer, _typed: Option[Expression]) {
  match _typed {
    None => put(mut _writer, 0),
    Some(stored) => if _writer.hashed {
      put(mut _writer, 1)
      write_type_entry(mut _writer, stored)
    } else {
      match _writer.types.get(stored) {
        Some(index) => put(mut _writer, 1 + index),
        None => match _writer.local_types.get(stored) {
          Some(position) => {
            value := 1 + _writer.shared_types + position
            put(mut _writer, value)
          },
          None => {
            fail(mut _writer, "a type is missing from the type list")
            put(mut _writer, 0)
          },
        },
      }
    },
  }
}

/// Writes a type entry: the count of its nodes, then the nodes in postorder.
pub fn write_type_entry(mut _writer: Writer, _stored: Expression) {
  put(mut _writer, node_count(ExpressionNode(_stored)))
  write_tree(mut _writer, ExpressionNode(_stored))
}

/// Writes a literal number.
fn put_number(mut _writer: Writer, _number: LiteralNumber) {
  match _number {
    Small(value) => {
      put(mut _writer, 0)
      put(mut _writer, value)
    },
    Large(content) => {
      put(mut _writer, 1)
      if !is_large(content) {
        fail(
          mut _writer,
          "a large number is below 2^64 or ends with a zero byte",
        )
      }
      if _writer.hashed {
        write_bytes(mut _writer.out, content)
      } else {
        match _writer.numbers.get(content) {
          Some(index) => put(mut _writer, index),
          None => {
            index := len(_writer.constants)
            mut _writer.numbers.insert(content, index)
            mut _writer.constants.push(NumberConstant(content))
            put(mut _writer, index)
          },
        }
      }
    },
  }
}

/// Whether bytes are a `Large` number in its one form: 2^64 or more, no
/// zero byte at the most significant end.
pub fn is_large(_number: List[Int]) -> Bool {
  len(_number) > 8 && _number[len(_number) - 1] != 0
}

/// Whether a literal number is a multiple of ten above zero.
pub fn ends_in_zero(_number: LiteralNumber) -> Bool {
  match _number {
    Small(value) => value != 0 && value % 10 == 0,
    Large(content) => {
      mut remainder := 0
      mut index := len(content)
      while index > 0 {
        index -= 1
        remainder = (remainder * 256 + content[index]) % 10
      }
      remainder == 0
    },
  }
}

/// Writes a text: its constant's index, or the text itself in a hashed form.
pub fn put_text(mut _writer: Writer, _text: String) {
  if _writer.hashed {
    write_text(mut _writer.out, _text)
  } else {
    index := text_index(mut _writer, _text)
    put(mut _writer, index)
  }
}

/// The index of a text in the pool, added at its first use.
pub fn text_index(mut _writer: Writer, _text: String) -> Int {
  _writer.texts.get(_text) or {
    index := len(_writer.constants)
    mut _writer.texts.insert(_text, index)
    mut _writer.constants.push(TextConstant(_text))
    index
  }
}

/// Writes the tag, the flags and the type of an expression or pattern.
fn put_flagged_head(
  mut _writer: Writer,
  _tag: Int,
  _flags: List[Bool],
  _typed: Option[Expression],
) {
  put(mut _writer, _tag)
  put_flags(mut _writer, _flags)
  put_typed(mut _writer, _typed)
}

/// The position of a mock's behaviour among its type's members.
pub fn behaviour_position(_behaviour: MockBehaviour) -> Int {
  match _behaviour {
    DoesNothing => 0,
    Ghost => 1,
    Generated => 2,
  }
}

/// Writes a pattern's own fields.
fn write_pattern(mut _writer: Writer, _pattern: Pattern) {
  typed := _pattern._type
  tag := pattern_tag(_pattern.form)
  match _pattern.form {
    Wildcard => put_head(mut _writer, tag, typed),
    Binding { mutable } => put_flagged_head(mut _writer, tag, [mutable], typed),
    LiteralPattern { .. } => put_head(mut _writer, tag, typed),
    NamedPattern { named, .. } => {
      put_head(mut _writer, tag, typed)
      put_key(mut _writer, named)
    },
    RecordPattern { fields, rest } => {
      put_flagged_head(mut _writer, tag, [rest], typed)
      put(mut _writer, len(fields))
      for field in fields {
        put_key(mut _writer, field.field)
      }
    },
    TuplePattern { elements } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, len(elements))
    },
    TypeTest { binding, .. } => put_flagged_head(mut _writer, tag, [binding is Some(_)], typed),
    Alternatives { patterns } => {
      put_head(mut _writer, tag, typed)
      put(mut _writer, len(patterns))
    },
    ListPattern { elements, rest } => {
      put_flagged_head(mut _writer, tag, [rest is Some(_)], typed)
      put(mut _writer, len(elements))
    },
  }
}

/// A pattern's tag (section 4.6).
pub fn pattern_tag(_form: PatternForm) -> Int {
  match _form {
    Wildcard => 80,
    Binding { .. } => 81,
    LiteralPattern { .. } => 82,
    NamedPattern { .. } => 83,
    RecordPattern { .. } => 84,
    TuplePattern { .. } => 85,
    TypeTest { .. } => 86,
    Alternatives { .. } => 87,
    ListPattern { .. } => 88,
  }
}

/// Writes a statement's own fields.
fn write_statement(mut _writer: Writer, _statement: Statement) {
  tag := statement_tag(_statement)
  match _statement {
    Bind { .. } => put(mut _writer, tag),
    Assign { .. } => put(mut _writer, tag),
    While { invariants, _decreases: decreasing, .. } => {
      put(mut _writer, tag)
      put(mut _writer, len(invariants))
      put(mut _writer, len(decreasing))
    },
    For { invariants, _decreases: decreasing, unrolled, .. } => {
      put(mut _writer, tag)
      put_flags(mut _writer, [unrolled])
      put(mut _writer, len(invariants))
      put(mut _writer, len(decreasing))
    },
    Assert { proof, .. } => {
      put(mut _writer, tag)
      put_flags(mut _writer, [proof is Some(_)])
    },
    Evaluate { .. } => put(mut _writer, tag),
    Debug { .. } => put(mut _writer, tag),
    Simplify { laws, _once: once_ } => {
      put(mut _writer, tag)
      put_flags(mut _writer, [once_])
      put(mut _writer, len(laws))
    },
    Fact { .. } => put(mut _writer, tag),
    Unfold { functions } => {
      put(mut _writer, tag)
      put(mut _writer, len(functions))
      for function in functions {
        put_key(mut _writer, function)
      }
    },
    Witness { .. } => put(mut _writer, tag),
    Assume { condition } => {
      put(mut _writer, tag)
      put_flags(mut _writer, [condition is Some(_)])
    },
    Lemma { .. } => put(mut _writer, tag),
    Calc { steps, .. } => {
      put(mut _writer, tag)
      put(mut _writer, len(steps))
      for step in steps {
        put_key(mut _writer, step.relation)
        put_bool(mut _writer, step.proof is Some(_))
      }
    },
    Decide { procedure } => {
      put(mut _writer, tag)
      put(mut _writer, procedure_position(procedure))
    },
  }
}

/// A statement's tag (sections 4.6 and 8.9).
pub fn statement_tag(_statement: Statement) -> Int {
  match _statement {
    Bind { .. } => 64,
    Assign { .. } => 65,
    While { .. } => 66,
    For { .. } => 67,
    Assert { .. } => 68,
    Evaluate { .. } => 69,
    Debug { .. } => 70,
    Simplify { .. } => 71,
    Fact { .. } => 72,
    Unfold { .. } => 73,
    Witness { .. } => 74,
    Assume { .. } => 75,
    Lemma { .. } => 76,
    Calc { .. } => 77,
    Decide { .. } => 78,
  }
}

/// The position of a decision procedure among its type's members.
pub fn procedure_position(_procedure: Procedure) -> Int {
  match _procedure {
    Arithmetic => 0,
    Nonlinear => 1,
    Bits => 2,
    Compute => 3,
    Auto => 4,
  }
}

/// A node's tag (section 4.6).
pub fn node_tag(_node: Node) -> Int {
  match _node {
    DefinitionNode(definition) => definition_tag(definition),
    ExpressionNode(expression) => expression_tag(expression.form),
    PatternNode(pattern) => pattern_tag(pattern.form),
    StatementNode(statement) => statement_tag(statement),
    ParameterNode(_) => 96,
    TypeParameterNode(_) => 97,
    FieldNode(_) => 98,
    ArmNode(_) => 99,
    ContractNode(contract) => match contract.form {
      Requires { .. } => 100,
      Ensures { .. } => 101,
      Decreases { .. } => 102,
    },
    SelectArmNode(_) => 103,
    RaceArmNode(_) => 104,
  }
}

/// The position of a parameter mode among its type's members.
pub fn mode_position(_mode: ParameterMode) -> Int {
  match _mode {
    Plain => 0,
    Mutable => 1,
    Capability => 2,
    AtComptime => 3,
  }
}

/// The position of a variance among its type's members.
pub fn variance_position(_variance: Variance) -> Int {
  match _variance {
    Covariant => 0,
    Contravariant => 1,
    Invariant => 2,
  }
}
