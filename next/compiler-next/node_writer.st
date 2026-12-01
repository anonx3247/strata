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
pub fn write_nodes(mut writer: Writer, root: Node) {
  put(mut writer, value: node_count(root))
  write_tree(mut writer, node: root)
}

/// Writes a `uint`; a value no `uint` holds is a problem.
pub fn put(mut writer: Writer, value: Int) {
  if value < 0 || value >= 18446744073709551616 {
    fail(mut writer, message: "a number does not fit 64 bits")
    mut writer.out.push(0)
  } else {
    write_unsigned(out: mut writer.out, value)
  }
}

/// Records the first thing that can't be written.
pub fn fail(mut writer: Writer, message: String) {
  if writer.problem is None {
    mut writer.problem = Some(message)
  }
}

/// Writes a node after its children, in postorder, each body left out.
pub fn write_tree(mut writer: Writer, node: Node) {
  for child in interface_children(node) {
    write_tree(mut writer, node: child)
  }
  write_own(mut writer, node)
}

/// Writes one node: its tag, its flags and its own fields (section 4.4).
fn write_own(mut writer: Writer, node: Node) {
  match node {
    DefinitionNode(definition) => write_definition(mut writer, definition),
    ExpressionNode(expression) => write_expression(mut writer, expression),
    PatternNode(pattern) => write_pattern(mut writer, pattern),
    StatementNode(statement) => write_statement(mut writer, statement),
    ParameterNode(parameter) => {
      put(mut writer, value: node_tag(node))
      put_flags(mut writer, flags: [parameter.default is Some(_)])
      match parameter.id {
        Some(id) => {
          put_bool(mut writer, value: true)
          put_id(mut writer, id)
        },
        None => put_bool(mut writer, value: false),
      }
      put(mut writer, value: mode_position(parameter.mode))
    },
    TypeParameterNode(parameter) => {
      put(mut writer, value: node_tag(node))
      put_flags(mut writer, flags: [parameter.default is Some(_)])
      put(mut writer, value: parameter.bounds.len())
      put(mut writer, value: variance_position(parameter.variance))
    },
    FieldNode(field) => {
      put(mut writer, value: node_tag(node))
      put_flags(mut writer, flags: [field.public, field.default is Some(_)])
      put_id(mut writer, id: field.id)
    },
    ArmNode(arm) => {
      put(mut writer, value: node_tag(node))
      put_flags(mut writer, flags: [arm.condition is Some(_)])
    },
    ContractNode(contract) => match contract.form {
      Requires { .. } => {
        put(mut writer, value: node_tag(node))
        put_flags(mut writer, flags: [contract.assumed_])
      },
      Ensures { .. } => {
        put(mut writer, value: node_tag(node))
        put_flags(mut writer, flags: [contract.assumed_])
      },
      Decreases { measures } => {
        put(mut writer, value: node_tag(node))
        put_flags(mut writer, flags: [contract.assumed_])
        put(mut writer, value: measures.len())
      },
    },
    SelectArmNode(arm) => {
      put(mut writer, value: node_tag(node))
      put_flags(mut writer, flags: [arm.binding is Some(_)])
    },
    RaceArmNode(arm) => {
      put(mut writer, value: node_tag(node))
      put_flags(mut writer, flags: [arm.supervised_, arm.binding is Some(_)])
    },
  }
}

/// Writes a definition's own fields.
fn write_definition(mut writer: Writer, definition: Definition) {
  put(mut writer, value: definition_tag(definition))
  match definition.form {
    Function { type_parameters, parameters, contracts, body, .. } => {
      put_flags(mut writer, flags: [definition.public, body is Some(_)])
      put_id(mut writer, id: definition.id)
      put(mut writer, value: type_parameters.len())
      put(mut writer, value: parameters.len())
      put(mut writer, value: contracts.len())
    },
    Extern { language, blocking_, pure_: is_pure, parameters, contracts, .. } => {
      put_flags(mut writer, flags: [definition.public, blocking_, is_pure])
      put_id(mut writer, id: definition.id)
      put(mut writer, value: language_position(language))
      put(mut writer, value: parameters.len())
      put(mut writer, value: contracts.len())
    },
    TypeDefinition { distinct_: is_distinct, type_parameters, .. } => {
      put_flags(mut writer, flags: [definition.public, is_distinct])
      put_id(mut writer, id: definition.id)
      put(mut writer, value: type_parameters.len())
    },
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
      put_flags(mut writer, flags: [definition.public])
      put_id(mut writer, id: definition.id)
      put(mut writer, value: type_parameters.len())
      put(mut writer, value: supertraits.len())
      put(mut writer, value: models.len())
      for model in models {
        put_id(mut writer, id: model.id)
      }
      put(mut writer, value: contracts.len())
      put(mut writer, value: laws.len())
      put(mut writer, value: methods.len())
    },
    Impl { type_parameters, trait_: implemented, models, laws, derived, methods, .. } => {
      put_flags(mut writer, flags: [definition.public, implemented is Some(_)])
      put_id(mut writer, id: definition.id)
      put(mut writer, value: type_parameters.len())
      put(mut writer, value: models.len())
      for model in models {
        put_key(mut writer, key: model.model)
      }
      put(mut writer, value: laws.len())
      for stated in laws {
        put_key(mut writer, key: stated.law_)
        put_bool(mut writer, value: stated.proof is Some(_))
      }
      put_optional_key(mut writer, key: derived)
      put(mut writer, value: methods.len())
    },
    Test { parameters, .. } => {
      put_flags(mut writer, flags: [definition.public, true])
      put_id(mut writer, id: definition.id)
      put(mut writer, value: parameters.len())
    },
    Conflict { .. } => {
      put_flags(mut writer, flags: [definition.public])
      put_id(mut writer, id: definition.id)
    },
    Constant { .. } => {
      put_flags(mut writer, flags: [definition.public])
      put_id(mut writer, id: definition.id)
    },
    Law { type_parameters, parameters, requires_: required, proof, .. } => {
      put_flags(
        mut writer,
        flags: [definition.public, required is Some(_), proof is Some(_)],
      )
      put_id(mut writer, id: definition.id)
      put(mut writer, value: type_parameters.len())
      put(mut writer, value: parameters.len())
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
fn put_flags(mut writer: Writer, flags: List[Bool]) {
  mut value := 0
  mut weight := 1
  for flag in flags {
    if flag {
      value += weight
    }
    weight *= 2
  }
  put(mut writer, value)
}

/// Writes an id the node declares: its index in the id table, or `0` and
/// the id in a hashed form.
fn put_id(mut writer: Writer, id: Id) {
  if writer.hashed {
    mut writer.out.push(0)
    write_id(out: mut writer.out, id)
  } else {
    match writer.ids.get(id) {
      Some(index) => put(mut writer, value: index),
      None => {
        fail(mut writer, message: "an id is missing from the id table")
        put(mut writer, value: 0)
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
pub fn put_key(mut writer: Writer, key: Key) {
  if writer.hashed {
    if key.module == writer.own {
      mut writer.out.push(0)
    } else {
      mut writer.out.push(1)
      put_module_path(mut writer, path: key.module)
    }
    write_id(out: mut writer.out, id: key.id)
  } else if key.module == writer.own {
    match writer.ids.get(key.id) {
      Some(index) => put(mut writer, value: index),
      None => {
        fail(
          mut writer,
          message: "a key of this module names an id nothing in it declares",
        )
        put(mut writer, value: 0)
      },
    }
  } else {
    match writer.references.get(key) {
      Some(index) => put(mut writer, value: index),
      None => {
        fail(
          mut writer,
          message: "a key of another module is missing from the id table",
        )
        put(mut writer, value: 0)
      },
    }
  }
}

/// Writes a module path in full.
pub fn put_module_path(mut writer: Writer, path: ModulePath) {
  write_text(out: mut writer.out, text: path.package)
  write_unsigned(out: mut writer.out, value: path.path.len())
  for part in path.path {
    write_text(out: mut writer.out, text: part)
  }
}

/// Writes a `bool`.
pub fn put_bool(mut writer: Writer, value: Bool) {
  write_bool(out: mut writer.out, value)
}

/// Writes a key that may be absent, as an `option`.
fn put_optional_key(mut writer: Writer, key: Option[Key]) {
  match key {
    Some(present) => {
      put_bool(mut writer, value: true)
      put_key(mut writer, key: present)
    },
    None => put_bool(mut writer, value: false),
  }
}

/// Writes an expression's own fields.
fn write_expression(mut writer: Writer, expression: Expression) {
  typed := expression.type_
  tag := expression_tag(expression.form)
  match expression.form {
    Integer { value } => {
      put_head(mut writer, tag, typed)
      put_number(mut writer, number: value)
    },
    Decimal { digits, exponent } => {
      put_head(mut writer, tag, typed)
      if ends_in_zero(digits) || digits == Small(0) && exponent != 0 {
        fail(mut writer, message: "a decimal's digits end in a zero")
      }
      put_number(mut writer, number: digits)
      if exponent < -2147483648 || exponent > 2147483647 {
        fail(mut writer, message: "a decimal's exponent does not fit 32 bits")
        put(mut writer, value: 0)
      } else {
        write_signed(out: mut writer.out, value: exponent)
      }
    },
    Text { value } => {
      put_head(mut writer, tag, typed)
      put_text(mut writer, text: value)
    },
    Local { binder } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: binder)
    },
    Global { key } => {
      put_head(mut writer, tag, typed)
      put_key(mut writer, key)
    },
    SelfType => put_head(mut writer, tag, typed),
    Call { target, arguments } => {
      put_head(mut writer, tag, typed)
      match target {
        Static { definition, written_as } => {
          put(mut writer, value: 0)
          put_key(mut writer, key: definition)
          put_optional_key(mut writer, key: written_as)
        },
        Bound { type_parameter, method } => {
          put(mut writer, value: 1)
          put(mut writer, value: type_parameter)
          put_key(mut writer, key: method)
        },
        Dynamic { method } => {
          put(mut writer, value: 2)
          put_key(mut writer, key: method)
        },
        Value { .. } => put(mut writer, value: 3),
      }
      put(mut writer, value: arguments.len())
      for argument in arguments {
        put_key(mut writer, key: argument.parameter)
      }
    },
    Lambda { parameters, .. } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: parameters.len())
    },
    Construct { named, .. } => {
      put_head(mut writer, tag, typed)
      put_key(mut writer, key: named)
    },
    RecordLiteral { base, fields } => {
      put_flagged_head(mut writer, tag, flags: [base is Some(_)], typed)
      put(mut writer, value: fields.len())
      for field in fields {
        put_key(mut writer, key: field.field)
      }
    },
    Tuple { elements } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: elements.len())
    },
    ListLiteral { elements } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: elements.len())
    },
    FieldAccess { field, .. } => {
      put_head(mut writer, tag, typed)
      put_key(mut writer, key: field)
    },
    TupleElement { index, .. } => {
      put_head(mut writer, tag, typed)
      if index < 0 || index >= 4294967296 {
        fail(mut writer, message: "a tuple index does not fit 32 bits")
      }
      put(mut writer, value: index)
    },
    Block { statements, .. } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: statements.len())
    },
    If { .. } => put_head(mut writer, tag, typed),
    Match { name, arms, .. } => {
      put_flagged_head(mut writer, tag, flags: [name is Some(_)], typed)
      put(mut writer, value: arms.len())
    },
    Return { .. } => put_head(mut writer, tag, typed),
    Break { loops } => {
      put_head(mut writer, tag, typed)
      if loops < 1 || loops >= 4294967296 {
        fail(
          mut writer,
          message: "a break leaves no loop, or more than 32 bits count",
        )
      }
      put(mut writer, value: loops)
    },
    Continue => put_head(mut writer, tag, typed),
    And { .. } => put_head(mut writer, tag, typed),
    Or { .. } => put_head(mut writer, tag, typed),
    Implies { .. } => put_head(mut writer, tag, typed),
    Not { .. } => put_head(mut writer, tag, typed),
    Is { .. } => put_head(mut writer, tag, typed),
    Old { .. } => put_head(mut writer, tag, typed),
    Comptime { .. } => put_head(mut writer, tag, typed),
    RecordType { fields, open } => {
      put_flagged_head(mut writer, tag, flags: [open], typed)
      put(mut writer, value: fields.len())
    },
    TupleType { elements } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: elements.len())
    },
    Named { id, .. } => {
      put_head(mut writer, tag, typed)
      put_id(mut writer, id)
    },
    Atom { id } => {
      put_head(mut writer, tag, typed)
      put_id(mut writer, id)
    },
    SumType { members } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: members.len())
    },
    FunctionType { parameters, .. } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: parameters.len())
    },
    Refinement { .. } => put_head(mut writer, tag, typed),
    TypeApplication { arguments, .. } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: arguments.len())
    },
    Hole { choices } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: choices.len())
    },
    Scope { .. } => put_head(mut writer, tag, typed),
    Spawn { supervised_, stack, on, .. } => put_flagged_head(
      mut writer,
      tag,
      flags: [supervised_, stack is Some(_), on is Some(_)],
      typed,
    ),
    Await { .. } => put_head(mut writer, tag, typed),
    Select { arms } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: arms.len())
    },
    Race { arms } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: arms.len())
    },
    Mock { behaviour, .. } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: behaviour_position(behaviour))
    },
    Iff { .. } => put_head(mut writer, tag, typed),
    Arena { .. } => put_head(mut writer, tag, typed),
    Frozen { .. } => put_head(mut writer, tag, typed),
    It => put_head(mut writer, tag, typed),
    Move { .. } => put_head(mut writer, tag, typed),
    SelfValue => put_head(mut writer, tag, typed),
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
fn put_head(mut writer: Writer, tag: Int, typed: Option[Expression]) {
  put(mut writer, value: tag)
  put_typed(mut writer, typed)
}

/// Writes the type of an expression or a pattern: `0` for none, else 1 plus
/// its index in the type list; in a hashed form, `1` and the type's nodes.
fn put_typed(mut writer: Writer, typed: Option[Expression]) {
  match typed {
    None => put(mut writer, value: 0),
    Some(stored) => if writer.hashed {
      put(mut writer, value: 1)
      write_type_entry(mut writer, stored)
    } else {
      match writer.types.get(stored) {
        Some(index) => put(mut writer, value: 1 + index),
        None => match writer.local_types.get(stored) {
          Some(position) => {
            value := 1 + writer.shared_types + position
            put(mut writer, value)
          },
          None => {
            fail(mut writer, message: "a type is missing from the type list")
            put(mut writer, value: 0)
          },
        },
      }
    },
  }
}

/// Writes a type entry: the count of its nodes, then the nodes in postorder.
pub fn write_type_entry(mut writer: Writer, stored: Expression) {
  put(mut writer, value: node_count(ExpressionNode(stored)))
  write_tree(mut writer, node: ExpressionNode(stored))
}

/// Writes a literal number.
fn put_number(mut writer: Writer, number: LiteralNumber) {
  match number {
    Small(value) => {
      put(mut writer, value: 0)
      put(mut writer, value)
    },
    Large(content) => {
      put(mut writer, value: 1)
      if !is_large(content) {
        fail(
          mut writer,
          message: "a large number is below 2^64 or ends with a zero byte",
        )
      }
      if writer.hashed {
        write_bytes(out: mut writer.out, content)
      } else {
        match writer.numbers.get(content) {
          Some(index) => put(mut writer, value: index),
          None => {
            index := writer.constants.len()
            mut writer.numbers.insert(key: content, value: index)
            mut writer.constants.push(NumberConstant(content))
            put(mut writer, value: index)
          },
        }
      }
    },
  }
}

/// Whether bytes are a `Large` number in its one form: 2^64 or more, no
/// zero byte at the most significant end.
pub fn is_large(_number: List[Int]) -> Bool {
  _number.len() > 8 && _number[_number.len() - 1] != 0
}

/// Whether a literal number is a multiple of ten above zero.
pub fn ends_in_zero(_number: LiteralNumber) -> Bool {
  match _number {
    Small(value) => value != 0 && value % 10 == 0,
    Large(content) => {
      mut remainder := 0
      mut index := content.len()
      while index > 0 {
        index -= 1
        remainder = (remainder * 256 + content[index]) % 10
      }
      remainder == 0
    },
  }
}

/// Writes a text: its constant's index, or the text itself in a hashed form.
pub fn put_text(mut writer: Writer, text: String) {
  if writer.hashed {
    write_text(out: mut writer.out, text)
  } else {
    index := text_index(mut writer, text)
    put(mut writer, value: index)
  }
}

/// The index of a text in the pool, added at its first use.
pub fn text_index(mut writer: Writer, text: String) -> Int {
  writer.texts.get(text) or {
    index := writer.constants.len()
    mut writer.texts.insert(key: text, value: index)
    mut writer.constants.push(TextConstant(text))
    index
  }
}

/// Writes the tag, the flags and the type of an expression or pattern.
fn put_flagged_head(
  mut writer: Writer,
  tag: Int,
  flags: List[Bool],
  typed: Option[Expression],
) {
  put(mut writer, value: tag)
  put_flags(mut writer, flags)
  put_typed(mut writer, typed)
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
fn write_pattern(mut writer: Writer, pattern: Pattern) {
  typed := pattern.type_
  tag := pattern_tag(pattern.form)
  match pattern.form {
    Wildcard => put_head(mut writer, tag, typed),
    Binding { mutable } => put_flagged_head(
      mut writer,
      tag,
      flags: [mutable],
      typed,
    ),
    LiteralPattern { .. } => put_head(mut writer, tag, typed),
    NamedPattern { named, .. } => {
      put_head(mut writer, tag, typed)
      put_key(mut writer, key: named)
    },
    RecordPattern { fields, rest } => {
      put_flagged_head(mut writer, tag, flags: [rest], typed)
      put(mut writer, value: fields.len())
      for field in fields {
        put_key(mut writer, key: field.field)
      }
    },
    TuplePattern { elements } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: elements.len())
    },
    TypeTest { binding, .. } => put_flagged_head(
      mut writer,
      tag,
      flags: [binding is Some(_)],
      typed,
    ),
    Alternatives { patterns } => {
      put_head(mut writer, tag, typed)
      put(mut writer, value: patterns.len())
    },
    ListPattern { elements, rest } => {
      put_flagged_head(mut writer, tag, flags: [rest is Some(_)], typed)
      put(mut writer, value: elements.len())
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
fn write_statement(mut writer: Writer, statement: Statement) {
  tag := statement_tag(statement)
  match statement {
    Bind { .. } => put(mut writer, value: tag),
    Assign { .. } => put(mut writer, value: tag),
    While { invariants, decreases_: decreasing, .. } => {
      put(mut writer, value: tag)
      put(mut writer, value: invariants.len())
      put(mut writer, value: decreasing.len())
    },
    For { invariants, decreases_: decreasing, unrolled, .. } => {
      put(mut writer, value: tag)
      put_flags(mut writer, flags: [unrolled])
      put(mut writer, value: invariants.len())
      put(mut writer, value: decreasing.len())
    },
    Assert { proof, .. } => {
      put(mut writer, value: tag)
      put_flags(mut writer, flags: [proof is Some(_)])
    },
    Evaluate { .. } => put(mut writer, value: tag),
    Debug { .. } => put(mut writer, value: tag),
    Simplify { laws, once_ } => {
      put(mut writer, value: tag)
      put_flags(mut writer, flags: [once_])
      put(mut writer, value: laws.len())
    },
    Fact { .. } => put(mut writer, value: tag),
    Unfold { functions } => {
      put(mut writer, value: tag)
      put(mut writer, value: functions.len())
      for function in functions {
        put_key(mut writer, key: function)
      }
    },
    Witness { .. } => put(mut writer, value: tag),
    Assume { condition } => {
      put(mut writer, value: tag)
      put_flags(mut writer, flags: [condition is Some(_)])
    },
    Lemma { .. } => put(mut writer, value: tag),
    Calc { steps, .. } => {
      put(mut writer, value: tag)
      put(mut writer, value: steps.len())
      for step in steps {
        put_key(mut writer, key: step.relation)
        put_bool(mut writer, value: step.proof is Some(_))
      }
    },
    Decide { procedure } => {
      put(mut writer, value: tag)
      put(mut writer, value: procedure_position(procedure))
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
