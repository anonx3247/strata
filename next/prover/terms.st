//! SMT terms: hash-consed in a store, each made once and printed once as SMT-LIB 2 (REBUILD.md, issue 6).

/// The sort of a term.
pub type Sort =
  | IntegerSort
  | BooleanSort
  | BitVectorSort { pub width: Int where it > 0 }
  | SequenceSort { pub element: Sort }
  | DatatypeSort { pub name: String }
  | UninterpretedSort { pub name: String }

/// What an unknown stands for: a node of a definition and the part it plays there (`parameter`, `result`, `old`), never a count of what was made before it.
pub type Standing = { pub definition: String, pub node: Int, pub role: String }

/// What a term applies to its arguments.
pub type Operator =
  | Not
  | And
  | Or
  | Implies
  | Iff
  | Equal
  | Distinct
  | IfThenElse
  | Add
  | Subtract
  | Multiply
  | Divide
  | Modulo
  | Negate
  | Less
  | LessEqual
  | Greater
  | GreaterEqual
  | BitAdd
  | BitSubtract
  | BitMultiply
  | BitAnd
  | BitOr
  | BitXor
  | BitNot
  | BitShiftLeft
  | BitShiftRight
  | BitUnsignedLess
  | BitUnsignedLessEqual
  | BitSignedLess
  | BitSignedLessEqual
  | SequenceUnit
  | SequenceConcat
  | SequenceLength
  | SequenceAt
  | Construct { pub datatype: String, pub constructor: String }
  | FieldOf { pub datatype: String, pub constructor: String, pub field: String }
  | IsConstructor { pub datatype: String, pub constructor: String }
  | Call { pub function: String }

/// The place of a term in its store.
pub type TermId = Int where it >= 0

/// A term without its sort: a leaf, or an operator applied to terms made before it.
pub type TermForm =
  | Unknown { pub standing: Standing }
  | IntegerLiteral { pub value: Int }
  | BooleanLiteral { pub value: Bool }
  | BitVectorLiteral { pub value: Int, pub width: Int }
  | EmptySequence { pub element: Sort }
  | Apply { pub operator: Operator, pub arguments: List[TermId] }

/// A term of a store: its form, its sort, and a hash of its whole structure, which the order terms were made in never enters.
pub type Term = { pub form: TermForm, pub sort: Sort, pub hash: Int }

/// A field of a datatype's constructor.
pub type FieldDeclaration = { pub name: String, pub sort: Sort }

/// A constructor of a datatype.
pub type ConstructorDeclaration = { pub name: String, pub fields: List[FieldDeclaration] }

/// A datatype of the logic, named by the key of the type it is made from.
pub type DatatypeDeclaration = { pub name: String, pub constructors: List[ConstructorDeclaration] }

/// A function of the logic with no body, named by its definition's key.
pub type FunctionDeclaration = { pub name: String, pub parameters: List[Sort], pub result: Sort }

/// A store of terms: each distinct term once, at its id; the datatypes and functions the terms may name.
pub type Terms = {
  pub nodes: List[Term],
  pub ids: Dict[String, Int],
  pub datatypes: List[DatatypeDeclaration],
  pub functions: List[FunctionDeclaration],
}

/// Why a term could not be made.
pub type TermError =
  | WrongArgumentCount { pub operator: String, pub given: Int }
  | WrongSort { pub operator: String, pub position: Int, pub found: Sort }
  | NoSuchTerm { pub id: Int }
  | NotDeclared { pub name: String }
  | DeclaredTwice { pub name: String }
  | NotASymbol { pub name: String }

/// A term asserted under a name, which an unsat core gives back.
pub type Assertion = { pub name: String, pub term: TermId }

/// A store with no term.
pub fn empty_terms() -> Terms
  ensures it.nodes.len() == 0 {
  Terms { nodes: [], ids: Dict {}, datatypes: [], functions: [] }
}

/// Whether `id` is a term of the store.
pub fn has_term(_terms: Terms, _id: Int) -> Bool {
  0 <= _id && _id < _terms.nodes.len()
}

/// Whether a text can stand between the bars of a quoted SMT-LIB symbol.
pub fn is_symbol_text(_text: String) -> Bool {
  if _text.byte_len() == 0 {
    return false
  }
  for byte in _text.bytes() {
    if byte == 124 || byte == 92 || byte < 32 || byte > 126 {
      return false
    }
  }
  true
}

/// The quoted symbol of a name.
pub fn symbol(_name: String) -> String
  requires is_symbol_text(_name) {
  "|" + _name + "|"
}

/// The name an unknown has in a script: its definition, its node and its role.
pub fn standing_name(_standing: Standing) -> String {
  f"{_standing.definition}#{_standing.node}.{_standing.role}"
}

/// A sort as SMT-LIB text.
pub fn sort_text(_sort: Sort) -> String {
  match _sort {
    IntegerSort => "Int",
    BooleanSort => "Bool",
    BitVectorSort { width } => f"(_ BitVec {width})",
    SequenceSort { element } => f"(Seq {sort_text(element)})",
    DatatypeSort { name } => "|" + name + "|",
    UninterpretedSort { name } => "|" + name + "|",
  }
}

/// The SMT-LIB head of an operator: what stands after the opening parenthesis.
pub fn operator_text(_operator: Operator) -> String {
  match _operator {
    Not => "not",
    And => "and",
    Or => "or",
    Implies => "=>",
    Iff => "=",
    Equal => "=",
    Distinct => "distinct",
    IfThenElse => "ite",
    Add => "+",
    Subtract => "-",
    Multiply => "*",
    Divide => "div",
    Modulo => "mod",
    Negate => "-",
    Less => "<",
    LessEqual => "<=",
    Greater => ">",
    GreaterEqual => ">=",
    BitAdd => "bvadd",
    BitSubtract => "bvsub",
    BitMultiply => "bvmul",
    BitAnd => "bvand",
    BitOr => "bvor",
    BitXor => "bvxor",
    BitNot => "bvnot",
    BitShiftLeft => "bvshl",
    BitShiftRight => "bvlshr",
    BitUnsignedLess => "bvult",
    BitUnsignedLessEqual => "bvule",
    BitSignedLess => "bvslt",
    BitSignedLessEqual => "bvsle",
    SequenceUnit => "seq.unit",
    SequenceConcat => "seq.++",
    SequenceLength => "seq.len",
    SequenceAt => "seq.nth",
    Construct { datatype, constructor } => f"|{datatype}.{constructor}|",
    FieldOf { datatype, constructor, field } => f"|{datatype}.{constructor}.{field}|",
    IsConstructor { datatype, constructor } => f"(_ is |{datatype}.{constructor}|)",
    Call { function } => "|" + function + "|",
  }
}

/// A text that tells an operator from every other: its member's name, with the names it carries.
pub fn operator_key(_operator: Operator) -> String {
  match _operator {
    Not => "Not",
    And => "And",
    Or => "Or",
    Implies => "Implies",
    Iff => "Iff",
    Equal => "Equal",
    Distinct => "Distinct",
    IfThenElse => "IfThenElse",
    Add => "Add",
    Subtract => "Subtract",
    Multiply => "Multiply",
    Divide => "Divide",
    Modulo => "Modulo",
    Negate => "Negate",
    Less => "Less",
    LessEqual => "LessEqual",
    Greater => "Greater",
    GreaterEqual => "GreaterEqual",
    BitAdd => "BitAdd",
    BitSubtract => "BitSubtract",
    BitMultiply => "BitMultiply",
    BitAnd => "BitAnd",
    BitOr => "BitOr",
    BitXor => "BitXor",
    BitNot => "BitNot",
    BitShiftLeft => "BitShiftLeft",
    BitShiftRight => "BitShiftRight",
    BitUnsignedLess => "BitUnsignedLess",
    BitUnsignedLessEqual => "BitUnsignedLessEqual",
    BitSignedLess => "BitSignedLess",
    BitSignedLessEqual => "BitSignedLessEqual",
    SequenceUnit => "SequenceUnit",
    SequenceConcat => "SequenceConcat",
    SequenceLength => "SequenceLength",
    SequenceAt => "SequenceAt",
    Construct { datatype, constructor } => f"Construct|{datatype}|{constructor}",
    FieldOf { datatype, constructor, field } => f"FieldOf|{datatype}|{constructor}|{field}",
    IsConstructor { datatype, constructor } => f"IsConstructor|{datatype}|{constructor}",
    Call { function } => f"Call|{function}",
  }
}

/// A form's head: what it is, without the terms it applies to.
fn form_head(_form: TermForm) -> String {
  match _form {
    Unknown { standing } => "unknown|" + standing_name(standing),
    IntegerLiteral { value } => f"integer|{value}",
    BooleanLiteral { value } => if value { "boolean|1" } else { "boolean|0" },
    BitVectorLiteral { value, width } => f"bits|{width}|{value}",
    EmptySequence { element } => "empty|" + sort_text(element),
    Apply { operator, .. } => "apply|" + operator_key(operator),
  }
}

/// The key a form is stored under: its head and the ids of the terms it applies to.
pub fn form_key(_form: TermForm) -> String {
  match _form {
    Apply { arguments, .. } => {
      mut key := form_head(_form) + "("
      for argument in arguments {
        key = key + f"{argument},"
      }
      key + ")"
    },
    _ => form_head(_form),
  }
}

/// The modulus of hashes: 2^61 - 1.
fn hash_modulus() -> Int {
  2305843009213693951
}

/// Two hashes as one, in order.
pub fn combine(_left: Int, _right: Int) -> Int
  ensures 0 <= it && it < hash_modulus() {
  ((_left % hash_modulus()) * 1099511628211 + (_right % hash_modulus()) + 14695981039346656037) % hash_modulus()
}

/// The hash of a text's bytes.
pub fn hash_text(_text: String) -> Int
  ensures 0 <= it && it < hash_modulus() {
  mut hash := 7
  for byte in _text.bytes() {
    hash = combine(hash, Int(byte) + 1)
  }
  hash
}

/// The structural hash of a form: of its head and the hashes of the terms it applies to.
fn form_hash(_terms: Terms, _form: TermForm) -> Int {
  mut hash := hash_text(form_head(_form))
  match _form {
    Apply { arguments, .. } => {
      for argument in arguments {
        if has_term(_terms, argument) {
          hash = combine(hash, _terms.nodes[argument].hash)
        }
      }
    },
    _ => (),
  }
  hash
}

/// The declared datatype of a name.
pub fn datatype_named(_terms: Terms, _name: String) -> Option[DatatypeDeclaration] {
  _terms.datatypes.find(declaration -> declaration.name == _name)
}

/// The declared function of a name.
pub fn function_named(_terms: Terms, _name: String) -> Option[FunctionDeclaration] {
  _terms.functions.find(declaration -> declaration.name == _name)
}

/// A datatype's constructor of a name.
fn constructor_named(_terms: Terms, _datatype: String, _constructor: String) -> Result[ConstructorDeclaration, TermError] {
  declaration := datatype_named(_terms, _datatype) or {
    return Err(NotDeclared { name: _datatype })
  }
  found := declaration.constructors.find(constructor -> constructor.name == _constructor) or {
    return Err(NotDeclared { name: f"{_datatype}.{_constructor}" })
  }
  Ok(found)
}

/// Whether every name a sort holds can be a symbol.
fn sort_is_printable(_sort: Sort) -> Bool {
  match _sort {
    IntegerSort => true,
    BooleanSort => true,
    BitVectorSort { width } => width > 0,
    SequenceSort { element } => sort_is_printable(element),
    DatatypeSort { name } => is_symbol_text(name),
    UninterpretedSort { name } => is_symbol_text(name),
  }
}

/// Adds a datatype to those the terms may name. Its sorts may name datatypes declared later.
pub fn declare_datatype(mut _terms: Terms, _declaration: DatatypeDeclaration) -> Result[(), TermError]
  ensures _terms.nodes == old _terms.nodes {
  if !is_symbol_text(_declaration.name) {
    return Err(NotASymbol { name: _declaration.name })
  }
  if datatype_named(_terms, _declaration.name) is Some(_) {
    return Err(DeclaredTwice { name: _declaration.name })
  }
  if _declaration.constructors.len() == 0 {
    return Err(WrongArgumentCount { operator: _declaration.name, given: 0 })
  }
  mut seen: List[String] = []
  for constructor in _declaration.constructors {
    if !is_symbol_text(constructor.name) {
      return Err(NotASymbol { name: constructor.name })
    }
    if seen.contains(constructor.name) {
      return Err(DeclaredTwice { name: f"{_declaration.name}.{constructor.name}" })
    }
    mut seen.push(constructor.name)
    mut fields: List[String] = []
    for field in constructor.fields {
      if !is_symbol_text(field.name) || !sort_is_printable(field.sort) {
        return Err(NotASymbol { name: field.name })
      }
      if fields.contains(field.name) {
        return Err(DeclaredTwice { name: f"{_declaration.name}.{constructor.name}.{field.name}" })
      }
      mut fields.push(field.name)
    }
  }
  mut _terms.datatypes.push(_declaration)
  Ok(())
}

/// Adds a function with no body to those the terms may call.
pub fn declare_function(mut _terms: Terms, _declaration: FunctionDeclaration) -> Result[(), TermError]
  ensures _terms.nodes == old _terms.nodes {
  if !is_symbol_text(_declaration.name) {
    return Err(NotASymbol { name: _declaration.name })
  }
  if function_named(_terms, _declaration.name) is Some(_) {
    return Err(DeclaredTwice { name: _declaration.name })
  }
  for parameter in _declaration.parameters {
    if !sort_is_printable(parameter) {
      return Err(NotASymbol { name: _declaration.name })
    }
  }
  if !sort_is_printable(_declaration.result) {
    return Err(NotASymbol { name: _declaration.name })
  }
  mut _terms.functions.push(_declaration)
  Ok(())
}

/// The term of a form and sort: the one already stored when there is one, else a new one at the end.
fn intern(mut _terms: Terms, _form: TermForm, _sort: Sort) -> TermId
  ensures it < _terms.nodes.len()
  ensures _terms.nodes[it].form == _form
  ensures _terms.nodes.len() >= old _terms.nodes.len() {
  key := form_key(_form)
  match _terms.ids.get(key) {
    Some(found) => found,
    None => {
      id := _terms.nodes.len()
      hash := form_hash(_terms, _form)
      mut _terms.nodes.push(Term { form: _form, sort: _sort, hash })
      mut _terms.ids.insert(key, id)
      id
    },
  }
}

/// The unknown that stands for a node's part. One standing has one sort.
pub fn unknown(mut _terms: Terms, _standing: Standing, _sort: Sort) -> Result[TermId, TermError]
  ensures _terms.nodes.len() >= old _terms.nodes.len() {
  if !is_symbol_text(standing_name(_standing)) || !sort_is_printable(_sort) {
    return Err(NotASymbol { name: standing_name(_standing) })
  }
  form := Unknown { standing: _standing }
  match _terms.ids.get(form_key(form)) {
    Some(found) => if _terms.nodes[found].sort == _sort {
      Ok(found)
    } else {
      Err(WrongSort { operator: standing_name(_standing), position: 0, found: _sort })
    },
    None => Ok(intern(mut _terms, form, _sort)),
  }
}

/// The integer `value`.
pub fn integer(mut _terms: Terms, _value: Int) -> TermId
  ensures it < _terms.nodes.len()
  ensures _terms.nodes.len() >= old _terms.nodes.len() {
  intern(mut _terms, IntegerLiteral { value: _value }, IntegerSort)
}

/// `true` or `false`.
pub fn boolean(mut _terms: Terms, _value: Bool) -> TermId
  ensures it < _terms.nodes.len()
  ensures _terms.nodes.len() >= old _terms.nodes.len() {
  intern(mut _terms, BooleanLiteral { value: _value }, BooleanSort)
}

/// Two to the power `exponent`.
pub fn power_of_two(_exponent: Int) -> Int
  requires _exponent >= 0
  ensures it > 0 {
  mut power := 1
  for step in 0.._exponent {
    power = power * 2
  }
  power
}

/// The bit vector of `width` bits whose unsigned value is `value`.
pub fn bit_vector(mut _terms: Terms, _value: Int, width: Int) -> Result[TermId, TermError]
  ensures _terms.nodes.len() >= old _terms.nodes.len() {
  if width <= 0 || _value < 0 || _value >= power_of_two(width) {
    return Err(WrongArgumentCount { operator: "bits", given: width })
  }
  Ok(intern(mut _terms, BitVectorLiteral { value: _value, width }, BitVectorSort { width }))
}

/// The sequence with no element.
pub fn empty_sequence(mut _terms: Terms, _element: Sort) -> Result[TermId, TermError]
  ensures _terms.nodes.len() >= old _terms.nodes.len() {
  if !sort_is_printable(_element) {
    return Err(NotASymbol { name: sort_text(_element) })
  }
  Ok(intern(mut _terms, EmptySequence { element: _element }, SequenceSort { element: _element }))
}

/// Checks that between `least` and `most` sorts are given (any number when `most` is negative) and that each is `expected`.
fn each_is(_operator: Operator, _sorts: List[Sort], _expected: Sort, least: Int, most: Int) -> Result[(), TermError] {
  count := _sorts.len()
  if count < least || (most >= 0 && count > most) {
    return Err(WrongArgumentCount { operator: operator_key(_operator), given: count })
  }
  mut position := 0
  for sort in _sorts {
    if sort != _expected {
      return Err(WrongSort { operator: operator_key(_operator), position, found: sort })
    }
    position += 1
  }
  Ok(())
}

/// The first sort given, when at least `least` are.
fn first_sort(_operator: Operator, _sorts: List[Sort], least: Int) -> Result[Sort, TermError] {
  if _sorts.len() < least {
    return Err(WrongArgumentCount { operator: operator_key(_operator), given: _sorts.len() })
  }
  first := _sorts.first() or {
    return Err(WrongArgumentCount { operator: operator_key(_operator), given: 0 })
  }
  Ok(first)
}

/// The sort of an operator applied to terms of these sorts, or why it can't be applied to them.
pub fn result_sort(_terms: Terms, _operator: Operator, _sorts: List[Sort]) -> Result[Sort, TermError] {
  match _operator {
    Not => {
      each_is(_operator, _sorts, BooleanSort, least: 1, most: 1)!
      Ok(BooleanSort)
    },
    And | Or => {
      each_is(_operator, _sorts, BooleanSort, least: 2, most: -1)!
      Ok(BooleanSort)
    },
    Implies | Iff => {
      each_is(_operator, _sorts, BooleanSort, least: 2, most: 2)!
      Ok(BooleanSort)
    },
    Equal => {
      first := first_sort(_operator, _sorts, least: 2)!
      each_is(_operator, _sorts, first, least: 2, most: 2)!
      Ok(BooleanSort)
    },
    Distinct => {
      first := first_sort(_operator, _sorts, least: 2)!
      each_is(_operator, _sorts, first, least: 2, most: -1)!
      Ok(BooleanSort)
    },
    IfThenElse => {
      if _sorts.len() != 3 {
        return Err(WrongArgumentCount { operator: operator_key(_operator), given: _sorts.len() })
      }
      if _sorts[0] != BooleanSort {
        return Err(WrongSort { operator: operator_key(_operator), position: 0, found: _sorts[0] })
      }
      if _sorts[2] != _sorts[1] {
        return Err(WrongSort { operator: operator_key(_operator), position: 2, found: _sorts[2] })
      }
      Ok(_sorts[1])
    },
    Add | Multiply => {
      each_is(_operator, _sorts, IntegerSort, least: 2, most: -1)!
      Ok(IntegerSort)
    },
    Subtract | Divide | Modulo => {
      each_is(_operator, _sorts, IntegerSort, least: 2, most: 2)!
      Ok(IntegerSort)
    },
    Negate => {
      each_is(_operator, _sorts, IntegerSort, least: 1, most: 1)!
      Ok(IntegerSort)
    },
    Less | LessEqual | Greater | GreaterEqual => {
      each_is(_operator, _sorts, IntegerSort, least: 2, most: 2)!
      Ok(BooleanSort)
    },
    BitAdd | BitSubtract | BitMultiply | BitAnd | BitOr | BitXor | BitShiftLeft | BitShiftRight => {
      first := first_sort(_operator, _sorts, least: 2)!
      if !(first is BitVectorSort { .. }) {
        return Err(WrongSort { operator: operator_key(_operator), position: 0, found: first })
      }
      each_is(_operator, _sorts, first, least: 2, most: 2)!
      Ok(first)
    },
    BitNot => {
      first := first_sort(_operator, _sorts, least: 1)!
      if !(first is BitVectorSort { .. }) {
        return Err(WrongSort { operator: operator_key(_operator), position: 0, found: first })
      }
      each_is(_operator, _sorts, first, least: 1, most: 1)!
      Ok(first)
    },
    BitUnsignedLess | BitUnsignedLessEqual | BitSignedLess | BitSignedLessEqual => {
      first := first_sort(_operator, _sorts, least: 2)!
      if !(first is BitVectorSort { .. }) {
        return Err(WrongSort { operator: operator_key(_operator), position: 0, found: first })
      }
      each_is(_operator, _sorts, first, least: 2, most: 2)!
      Ok(BooleanSort)
    },
    SequenceUnit => {
      first := first_sort(_operator, _sorts, least: 1)!
      each_is(_operator, _sorts, first, least: 1, most: 1)!
      Ok(SequenceSort { element: first })
    },
    SequenceConcat => {
      first := first_sort(_operator, _sorts, least: 2)!
      if !(first is SequenceSort { .. }) {
        return Err(WrongSort { operator: operator_key(_operator), position: 0, found: first })
      }
      each_is(_operator, _sorts, first, least: 2, most: -1)!
      Ok(first)
    },
    SequenceLength => {
      first := first_sort(_operator, _sorts, least: 1)!
      if !(first is SequenceSort { .. }) {
        return Err(WrongSort { operator: operator_key(_operator), position: 0, found: first })
      }
      each_is(_operator, _sorts, first, least: 1, most: 1)!
      Ok(IntegerSort)
    },
    SequenceAt => {
      if _sorts.len() != 2 {
        return Err(WrongArgumentCount { operator: operator_key(_operator), given: _sorts.len() })
      }
      if _sorts[1] != IntegerSort {
        return Err(WrongSort { operator: operator_key(_operator), position: 1, found: _sorts[1] })
      }
      match _sorts[0] {
        SequenceSort { element } => Ok(element),
        _ => Err(WrongSort { operator: operator_key(_operator), position: 0, found: _sorts[0] }),
      }
    },
    Construct { datatype, constructor } => {
      declared := constructor_named(_terms, datatype, constructor)!
      if _sorts.len() != declared.fields.len() {
        return Err(WrongArgumentCount { operator: operator_key(_operator), given: _sorts.len() })
      }
      for position in 0.._sorts.len() {
        if _sorts[position] != declared.fields[position].sort {
          return Err(WrongSort { operator: operator_key(_operator), position, found: _sorts[position] })
        }
      }
      Ok(DatatypeSort { name: datatype })
    },
    FieldOf { datatype, constructor, field } => {
      declared := constructor_named(_terms, datatype, constructor)!
      each_is(_operator, _sorts, DatatypeSort { name: datatype }, least: 1, most: 1)!
      found := declared.fields.find(candidate -> candidate.name == field) or {
        return Err(NotDeclared { name: f"{datatype}.{constructor}.{field}" })
      }
      Ok(found.sort)
    },
    IsConstructor { datatype, constructor } => {
      _ := constructor_named(_terms, datatype, constructor)!
      each_is(_operator, _sorts, DatatypeSort { name: datatype }, least: 1, most: 1)!
      Ok(BooleanSort)
    },
    Call { function } => {
      declared := function_named(_terms, function) or {
        return Err(NotDeclared { name: function })
      }
      if _sorts.len() != declared.parameters.len() {
        return Err(WrongArgumentCount { operator: operator_key(_operator), given: _sorts.len() })
      }
      for position in 0.._sorts.len() {
        if _sorts[position] != declared.parameters[position] {
          return Err(WrongSort { operator: operator_key(_operator), position, found: _sorts[position] })
        }
      }
      Ok(declared.result)
    },
  }
}

/// An operator applied to terms of the store, once its sorts are checked.
pub fn apply(mut _terms: Terms, _operator: Operator, _arguments: List[TermId]) -> Result[TermId, TermError]
  ensures _terms.nodes.len() >= old _terms.nodes.len() {
  mut sorts: List[Sort] = []
  for argument in _arguments {
    if !has_term(_terms, argument) {
      return Err(NoSuchTerm { id: argument })
    }
    mut sorts.push(_terms.nodes[argument].sort)
  }
  sort := result_sort(_terms, _operator, sorts)!
  Ok(intern(mut _terms, Apply { operator: _operator, arguments: _arguments }, sort))
}

/// The terms a term applies its operator to.
pub fn arguments_of(_terms: Terms, _id: TermId) -> List[TermId]
  requires has_term(_terms, _id) {
  match _terms.nodes[_id].form {
    Apply { arguments, .. } => arguments,
    _ => [],
  }
}

/// Whether each term applies only terms before it, sits under its form's key, and no two terms have one form.
pub fn well_formed(_terms: Terms) -> Bool {
  for id in 0.._terms.nodes.len() {
    for argument in arguments_of(_terms, id) {
      if argument < 0 || argument >= id {
        return false
      }
    }
    stored := _terms.ids.get(form_key(_terms.nodes[id].form)) or {
      return false
    }
    if stored != id {
      return false
    }
  }
  _terms.ids.len() == _terms.nodes.len()
}

/// For each term of the store, whether a root reaches it.
pub fn reached(_terms: Terms, _roots: List[TermId]) -> List[Bool]
  ensures it.len() == _terms.nodes.len() {
  mut marks: List[Bool] = []
  for id in 0.._terms.nodes.len() {
    mut marks.push(false)
  }
  for root in _roots {
    if has_term(_terms, root) {
      mut marks[root] = true
    }
  }
  mut id := _terms.nodes.len() - 1
  while id >= 0
    invariant id >= -1
    decreases id + 1 {
    if marks[id] {
      for argument in arguments_of(_terms, id) {
        if 0 <= argument && argument < id {
          mut marks[argument] = true
        }
      }
    }
    id -= 1
  }
  marks
}

/// For each term a root reaches, how many times a reached term or a root uses it.
fn uses(_terms: Terms, _roots: List[TermId], _marks: List[Bool]) -> List[Int]
  requires _marks.len() == _terms.nodes.len()
  ensures it.len() == _terms.nodes.len() {
  mut counts: List[Int] = []
  for id in 0.._terms.nodes.len() {
    mut counts.push(0)
  }
  for root in _roots {
    if has_term(_terms, root) {
      mut counts[root] = counts[root] + 1
    }
  }
  for id in 0.._terms.nodes.len() {
    if _marks[id] {
      for argument in arguments_of(_terms, id) {
        if 0 <= argument && argument < id {
          mut counts[argument] = counts[argument] + 1
        }
      }
    }
  }
  counts
}

/// A bit vector's value as binary digits, `width` of them.
fn binary_digits(_value: Int, width: Int) -> String {
  mut digits := ""
  mut rest := _value
  for position in 0..width {
    digits = (if rest % 2 == 1 { "1" } else { "0" }) + digits
    rest = rest / 2
  }
  digits
}

/// A term as SMT-LIB text, with each term that has a name in `names` written as that name.
fn term_text(_terms: Terms, _id: TermId, _names: List[String], top: Bool) -> String
  requires has_term(_terms, _id) && _names.len() == _terms.nodes.len()
  decreases _id {
  if !top && _names[_id] != "" {
    return _names[_id]
  }
  match _terms.nodes[_id].form {
    Unknown { standing } => "|" + standing_name(standing) + "|",
    IntegerLiteral { value } => if value < 0 { f"(- {0 - value})" } else { f"{value}" },
    BooleanLiteral { value } => if value { "true" } else { "false" },
    BitVectorLiteral { value, width } => "#b" + binary_digits(value, width),
    EmptySequence { element } => f"(as seq.empty (Seq {sort_text(element)}))",
    Apply { operator, arguments } => {
      mut text := "(" + operator_text(operator)
      for argument in arguments {
        if 0 <= argument && argument < _id {
          text = text + " " + term_text(_terms, argument, _names, top: false)
        }
      }
      text + ")"
    },
  }
}

/// A term as SMT-LIB text, written out in full.
pub fn print_term(_terms: Terms, _id: TermId) -> String
  requires has_term(_terms, _id) {
  mut names: List[String] = []
  for id in 0.._terms.nodes.len() {
    mut names.push("")
  }
  term_text(_terms, _id, names, top: true)
}

/// Adds to `names` each datatype and uninterpreted sort a sort holds.
fn sort_names(_sort: Sort, mut _datatypes: List[String], mut _uninterpreted: List[String]) {
  match _sort {
    SequenceSort { element } => sort_names(element, mut _datatypes, mut _uninterpreted),
    DatatypeSort { name } => if !_datatypes.contains(name) {
      mut _datatypes.push(name)
    },
    UninterpretedSort { name } => if !_uninterpreted.contains(name) {
      mut _uninterpreted.push(name)
    },
    _ => (),
  }
}

/// The declaration of the datatypes named, with every datatype their fields reach, as one group.
fn datatypes_text(_terms: Terms, mut _datatypes: List[String], mut _uninterpreted: List[String]) -> String {
  mut at := 0
  while at < _datatypes.len()
    decreases _terms.datatypes.len() - at {
    match datatype_named(_terms, _datatypes[at]) {
      Some(declaration) => {
        for constructor in declaration.constructors {
          for field in constructor.fields {
            sort_names(field.sort, mut _datatypes, mut _uninterpreted)
          }
        }
      },
      None => (),
    }
    at += 1
  }
  mut heads := ""
  mut bodies := ""
  for declaration in _terms.datatypes {
    if _datatypes.contains(declaration.name) {
      heads = heads + f"(|{declaration.name}| 0)"
      mut body := "("
      for constructor in declaration.constructors {
        body = body + f"(|{declaration.name}.{constructor.name}|"
        for field in constructor.fields {
          body = body + f" (|{declaration.name}.{constructor.name}.{field.name}| {sort_text(field.sort)})"
        }
        body = body + ")"
      }
      bodies = bodies + body + ")"
    }
  }
  if heads == "" {
    ""
  } else {
    f"(declare-datatypes ({heads}) ({bodies}))\n"
  }
}

/// The declarations and named assertions of a query, as SMT-LIB text: only what the assertions reach, each shared term defined once.
pub fn script(_terms: Terms, _assertions: List[Assertion]) -> String
  requires well_formed(_terms) {
  roots := _assertions.map(assertion -> assertion.term)
  marks := reached(_terms, roots)
  counts := uses(_terms, roots, marks)
  mut datatypes: List[String] = []
  mut uninterpreted: List[String] = []
  mut functions: List[String] = []
  for id in 0.._terms.nodes.len() {
    if marks[id] {
      sort_names(_terms.nodes[id].sort, mut datatypes, mut uninterpreted)
      match _terms.nodes[id].form {
        Apply { operator, .. } => match operator {
          Call { function } => if !functions.contains(function) {
            mut functions.push(function)
          },
          _ => (),
        },
        _ => (),
      }
    }
  }
  mut function_lines := ""
  for declaration in _terms.functions {
    if functions.contains(declaration.name) {
      mut parameters := ""
      for parameter in declaration.parameters {
        sort_names(parameter, mut datatypes, mut uninterpreted)
        parameters = parameters + (if parameters == "" { "" } else { " " }) + sort_text(parameter)
      }
      sort_names(declaration.result, mut datatypes, mut uninterpreted)
      function_lines = function_lines + f"(declare-fun |{declaration.name}| ({parameters}) {sort_text(declaration.result)})\n"
    }
  }
  datatype_lines := datatypes_text(_terms, mut datatypes, mut uninterpreted)
  mut text := ""
  for name in uninterpreted {
    text = text + f"(declare-sort |{name}| 0)\n"
  }
  text = text + datatype_lines + function_lines
  mut names: List[String] = []
  mut shared := 0
  for id in 0.._terms.nodes.len() {
    mut name := ""
    if marks[id] {
      match _terms.nodes[id].form {
        Unknown { standing } => {
          text = text + f"(declare-const |{standing_name(standing)}| {sort_text(_terms.nodes[id].sort)})\n"
        },
        Apply { .. } => if counts[id] > 1 {
          name = f"shared_{shared}"
          shared += 1
        },
        _ => (),
      }
    }
    mut names.push(name)
  }
  for id in 0.._terms.nodes.len() {
    if names[id] != "" {
      text = text + f"(define-fun {names[id]} () {sort_text(_terms.nodes[id].sort)} {term_text(_terms, id, names, top: true)})\n"
    }
  }
  for assertion in _assertions {
    if has_term(_terms, assertion.term) {
      text = text + f"(assert (! {term_text(_terms, assertion.term, names, top: false)} :named |{assertion.name}|))\n"
    }
  }
  text
}

/// Equal terms get equal ids: a store holds no form twice.
law equal_terms_equal_ids(terms: Terms where well_formed(it), first: TermId, second: TermId)
  requires has_term(terms, first) && has_term(terms, second)
    && terms.nodes[first].form == terms.nodes[second].form
  holds first == second

/// Making a term that is already stored gives its id and adds nothing.
law applying_again_gives_the_same_term(terms: Terms where well_formed(it), operator: Operator, arguments: List[TermId])
  holds {
    mut store := terms
    first := apply(mut store, operator, arguments)
    count := store.nodes.len()
    second := apply(mut store, operator, arguments)
    first == second && store.nodes.len() == count
  }

/// Making terms never moves the terms already stored.
law made_terms_stay(terms: Terms where well_formed(it), operator: Operator, arguments: List[TermId], id: TermId)
  requires has_term(terms, id)
  holds {
    mut store := terms
    _ := apply(mut store, operator, arguments)
    store.nodes[id] == terms.nodes[id]
  }

/// Making terms keeps a store well formed.
law apply_keeps_well_formed(terms: Terms where well_formed(it), operator: Operator, arguments: List[TermId])
  holds {
    mut store := terms
    _ := apply(mut store, operator, arguments)
    well_formed(store)
  }

/// Printing is injective on ids: two terms of a store with one text are one term.
law printing_is_injective(terms: Terms where well_formed(it), first: TermId, second: TermId)
  requires has_term(terms, first) && has_term(terms, second)
    && print_term(terms, first) == print_term(terms, second)
  holds first == second

/// A term's hash is of its structure alone: the same term made in two stores, in any order, has one hash.
law hash_is_structural(left: Terms where well_formed(it), right: Terms where well_formed(it), first: TermId, second: TermId)
  requires has_term(left, first) && has_term(right, second)
    && print_term(left, first) == print_term(right, second)
  holds left.nodes[first].hash == right.nodes[second].hash
