//! Terms written with names, and the library that knows what each name is: the untrusted name table outside `kernel_core`. Every term made here is checked by the kernel when it is used.
use kernel_core.{Term, Sort, Variable, Pi, Lambda, Apply, Constant, Inductive, Constructor, Recursor, Equal, Reflexive, EqualRecursor, Integer, IntegerLiteral, IntegerAdd, IntegerMultiply, LessEqual, IntegerChoose, LiteralLessEqual, LiteralNotLessEqual, Axiom, IntegerAxiom, AddAssociative, AddCommutative, AddZero, MultiplyAssociative, MultiplyCommutative, MultiplyOne, MultiplyZero, Distributive, AddNegation, LessEqualReflexive, LessEqualTransitive, LessEqualAntisymmetric, LessEqualTotal, LessEqualAdd, LessEqualMultiply, LessEqualCancel, ChooseAtMost, ChooseAbove, KernelError, UnboundVariable, UnknownConstant, UnknownInductive, UnknownConstructor, NegativeLevel, NotASort, NotAFunction, Mismatch, FalseLiteralFact, NotStrictlyPositive, FieldTooLarge, NotAType, OutOfFuel, Environment, InductiveGroup, InductiveDeclaration, ConstructorDeclaration, empty_environment, define, declare, admit, add_inductives, spine, constant_count, infer, instantiate, lambdas, default_fuel, group_of, constructor_count}

/// A term whose variables and constants are names.
pub type NamedTerm =
  | Name(String)
  | Number(Int)
  | Applied { pub function: NamedTerm, pub arguments: List[NamedTerm] }
  | ForAll { pub name: String, pub domain: NamedTerm, pub body: NamedTerm }
  | FunctionOf { pub name: String, pub domain: NamedTerm, pub body: NamedTerm }
  | Exactly(Term)
  /// A value of the inductive type `inductive` at `parameters` taken apart by its recursor: one arm per constructor, naming its fields and then its induction hypotheses. `motive` gives the result's type for a value.
  | MatchOn { pub inductive: String, pub parameters: List[NamedTerm], pub motive: NamedTerm, pub subject: NamedTerm, pub arms: List[NamedArm] }

/// One arm of a `MatchOn`.
pub type NamedArm = { pub names: List[String], pub body: NamedTerm }

/// The environment, with a name for each of its constants, types and constructors.
pub type Library = {
  pub environment: Environment,
  pub table: Dict[String, Term],
  pub constant_names: List[String],
  pub inductive_names: List[String],
  pub constructor_names: List[List[String]],
}

/// Why a proof or a definition was refused: the step that failed, the goal it was given, and the reason.
pub type ProofError = { pub step: String, pub goal: String, pub reason: String }

/// The call of the name `function` with `arguments`.
pub fn call(_function: String, _arguments: List[NamedTerm]) -> NamedTerm {
  Applied { function: Name(_function), arguments: _arguments }
}

/// `body` for every value of each binder, the first outermost.
pub fn for_all(_binders: List[(String, NamedTerm)], _body: NamedTerm) -> NamedTerm {
  mut result := _body
  for binder in _binders.reversed() {
    result = ForAll { name: binder.0, domain: binder.1, body: result }
  }
  result
}

/// The function taking each binder, the first outermost, to `body`.
pub fn function_of(_binders: List[(String, NamedTerm)], _body: NamedTerm) -> NamedTerm {
  mut result := _body
  for binder in _binders.reversed() {
    result = FunctionOf { name: binder.0, domain: binder.1, body: result }
  }
  result
}

/// `condition` implies `conclusion`.
pub fn implies(_condition: NamedTerm, _conclusion: NamedTerm) -> NamedTerm {
  ForAll { name: "_", domain: _condition, body: _conclusion }
}

/// `left == right` at the type `carrier` of `Sort(0)`.
pub fn equals(_carrier: NamedTerm, _left: NamedTerm, _right: NamedTerm) -> NamedTerm {
  call("Equal", [_carrier, _left, _right])
}

/// The library holding the built-ins only.
pub fn empty_library() -> Library {
  mut table: Dict[String, Term] = Dict {}
  mut table.insert("Type", Sort(0))
  mut table.insert("Equal", Equal(0))
  mut table.insert("Reflexive", Reflexive(0))
  mut table.insert("Equal.recursor", EqualRecursor { level: 0, motive_level: 0 })
  mut table.insert("Integer", Integer)
  mut table.insert("Integer.add", IntegerAdd)
  mut table.insert("Integer.multiply", IntegerMultiply)
  mut table.insert("Integer.less_equal", LessEqual)
  mut table.insert("Integer.choose", IntegerChoose)
  for axiom in [
    AddAssociative,
    AddCommutative,
    AddZero,
    MultiplyAssociative,
    MultiplyCommutative,
    MultiplyOne,
    MultiplyZero,
    Distributive,
    AddNegation,
    LessEqualReflexive,
    LessEqualTransitive,
    LessEqualAntisymmetric,
    LessEqualTotal,
    LessEqualAdd,
    LessEqualMultiply,
    LessEqualCancel,
    ChooseAtMost,
    ChooseAbove,
  ] {
    mut table.insert(f"Integer.{axiom_name(axiom)}", Axiom(axiom))
  }
  Library { environment: empty_environment(), table, constant_names: [], inductive_names: [], constructor_names: [] }
}

/// The kernel term `named` stands for. `scope` names the variables in scope, the outermost first.
pub fn resolve(_library: Library, _scope: List[String], _named: NamedTerm) -> Result[Term, ProofError] {
  match _named {
    Name(name) => {
      for distance in 0.._scope.len() {
        if _scope[_scope.len() - 1 - distance] == name {
          return Ok(Variable(distance))
        }
      }
      match _library.table.get(name) {
        Some(term) => Ok(term),
        None => Err(ProofError { step: "resolve", goal: name, reason: f"no `{name}` is in scope" }),
      }
    },
    Number(value) => Ok(IntegerLiteral(value)),
    Applied { function, arguments } => {
      mut result := resolve(_library, _scope, function)!
      for argument in arguments {
        resolved := resolve(_library, _scope, argument)!
        result = Apply { function: result, argument: resolved }
      }
      Ok(result)
    },
    ForAll { name, domain, body } => {
      resolved_domain := resolve(_library, _scope, domain)!
      resolved_body := resolve(_library, _scope + [name], body)!
      Ok(Pi { domain: resolved_domain, body: resolved_body })
    },
    FunctionOf { name, domain, body } => {
      resolved_domain := resolve(_library, _scope, domain)!
      resolved_body := resolve(_library, _scope + [name], body)!
      Ok(Lambda { domain: resolved_domain, body: resolved_body })
    },
    Exactly(term) => Ok(term),
    MatchOn { inductive, parameters, motive, subject, arms } => {
      id := match _library.table.get(inductive) {
        Some(Inductive(found)) => found,
        _ => {
          return Err(ProofError { step: "resolve", goal: inductive, reason: f"`{inductive}` is no inductive type" })
        },
      }
      mut result := Recursor { inductive: id, level: 0 }
      mut remaining := infer(_library.environment, [], result, default_fuel) except error {
        return Err(refused(_library, "resolve", inductive, error))
      }
      for given in parameters {
        resolved := resolve(_library, _scope, given)!
        match remaining {
          Pi { body, .. } => {
            remaining = instantiate(body, resolved, 0)
            result = Apply { function: result, argument: resolved }
          },
          _ => {
            return Err(ProofError { step: "resolve", goal: inductive, reason: "more parameters than the type takes" })
          },
        }
      }
      group := group_of(_library.environment, id) except error {
        return Err(refused(_library, "resolve", inductive, error))
      }
      truth := _library.table.get("True") or Sort(0)
      trivially := _library.table.get("trivial") or Sort(0)
      for member in 0..group.1 {
        match remaining {
          Pi { domain: motive_type, body } => {
            given := if group.0 + member == id {
              resolve(_library, _scope, motive)!
            } else {
              match motive_type {
                Pi { domain: carrier, .. } => Lambda { domain: carrier, body: truth },
                _ => truth,
              }
            }
            remaining = instantiate(body, given, 0)
            result = Apply { function: result, argument: given }
          },
          _ => {
            return Err(ProofError { step: "resolve", goal: inductive, reason: "the recursor takes no motive here" })
          },
        }
      }
      for member in 0..group.1 {
        count := constructor_count(_library.environment, group.0 + member) except error {
          return Err(refused(_library, "resolve", inductive, error))
        }
        own := group.0 + member == id
        if own && count != arms.len() {
          return Err(ProofError { step: "resolve", goal: inductive, reason: f"{count} constructors and {arms.len()} arms" })
        }
        for index in 0..count {
          match remaining {
            Pi { domain, body } => {
              mut binders: List[Term] = []
              mut names := _scope
              mut inner := domain
              mut going := true
              while going {
                match inner {
                  Pi { domain: binder, body: rest } => {
                    if own && binders.len() < arms[index].names.len() {
                      mut names.push(arms[index].names[binders.len()])
                    } else {
                      mut names.push("_")
                    }
                    mut binders.push(binder)
                    inner = rest
                  },
                  _ => {
                    going = false
                  },
                }
              }
              resolved := if own {
                resolve(_library, names, arms[index].body)!
              } else {
                trivially
              }
              built := lambdas(binders, resolved)
              remaining = instantiate(body, built, 0)
              result = Apply { function: result, argument: built }
            },
            _ => {
              return Err(ProofError { step: "resolve", goal: inductive, reason: "the recursor takes no case here" })
            },
          }
        }
      }
      resolved_subject := resolve(_library, _scope, subject)!
      Ok(Apply { function: result, argument: resolved_subject })
    },
  }
}

/// A kernel error as a sentence.
pub fn explain(_library: Library, _error: KernelError) -> String {
  match _error {
    UnboundVariable { index } => f"the variable {index} is not bound",
    UnknownConstant { id } => f"no constant {id}",
    UnknownInductive { id } => f"no inductive type {id}",
    UnknownConstructor { inductive, index } => f"the inductive type {inductive} has no constructor {index}",
    NegativeLevel => "a universe level is negative",
    NotASort { found } => f"a type is expected, found a value of `{show(_library, [], found)}`",
    NotAFunction { found } => f"a function is expected, found a value of `{show(_library, [], found)}`",
    Mismatch { term, expected, found } => f"`{show(_library, [], term)}` is a `{show(_library, [], found)}`, where a `{show(_library, [], expected)}` is expected",
    FalseLiteralFact { left, right } => f"the fact about {left} and {right} is false",
    NotStrictlyPositive { member, constructor, field } => f"field {field} of constructor {constructor} of type {member} uses the type being defined inside another type",
    FieldTooLarge { member, constructor, field } => f"field {field} of constructor {constructor} of type {member} is in a larger universe than its type",
    NotAType { statement } => f"`{show(_library, [], statement)}` is not a type or a family of types",
    OutOfFuel => "the check ran out of steps",
  }
}

/// A proof error for a kernel error at `step`.
pub fn refused(_library: Library, _step: String, _goal: String, _error: KernelError) -> ProofError {
  ProofError { step: _step, goal: _goal, reason: explain(_library, _error) }
}

fn name_at(_names: List[String], _index: Int, _kind: String) -> String {
  if _index >= 0 && _index < _names.len() {
    _names[_index]
  } else {
    f"{_kind}{_index}"
  }
}

fn axiom_name(_axiom: IntegerAxiom) -> String {
  match _axiom {
    AddAssociative => "add_associative",
    AddCommutative => "add_commutative",
    AddZero => "add_zero",
    MultiplyAssociative => "multiply_associative",
    MultiplyCommutative => "multiply_commutative",
    MultiplyOne => "multiply_one",
    MultiplyZero => "multiply_zero",
    Distributive => "distributive",
    AddNegation => "add_negation",
    LessEqualReflexive => "less_equal_reflexive",
    LessEqualTransitive => "less_equal_transitive",
    LessEqualAntisymmetric => "less_equal_antisymmetric",
    LessEqualTotal => "less_equal_total",
    LessEqualAdd => "less_equal_add",
    LessEqualMultiply => "less_equal_multiply",
    LessEqualCancel => "less_equal_cancel",
    ChooseAtMost => "choose_at_most",
    ChooseAbove => "choose_above",
  }
}

/// `term` as text, for messages. `scope` names the variables in scope, the outermost first.
pub fn show(_library: Library, _scope: List[String], _term: Term) -> String {
  match _term {
    Sort(level) => if level == 0 {
      "Type"
    } else {
      f"Type{level}"
    },
    Variable(index) => if index >= 0 && index < _scope.len() {
      _scope[_scope.len() - 1 - index]
    } else {
      f"#{index}"
    },
    Pi { domain, body } => {
      name := f"x{_scope.len()}"
      f"(for all {name}: {show(_library, _scope, domain)}, {show(_library, _scope + [name], body)})"
    },
    Lambda { domain, body } => {
      name := f"x{_scope.len()}"
      f"(({name}: {show(_library, _scope, domain)}) -> {show(_library, _scope + [name], body)})"
    },
    Apply { .. } => {
      (head, arguments) := spine(_term)
      mut shown: List[String] = []
      for argument in arguments {
        mut shown.push(show(_library, _scope, argument))
      }
      match head {
        Equal(_) => if shown.len() == 3 {
          f"({shown[1]} == {shown[2]})"
        } else {
          f"Equal({join(shown, ", ")})"
        },
        IntegerAdd => if shown.len() == 2 {
          f"({shown[0]} + {shown[1]})"
        } else {
          f"Integer.add({join(shown, ", ")})"
        },
        IntegerMultiply => if shown.len() == 2 {
          f"({shown[0]} * {shown[1]})"
        } else {
          f"Integer.multiply({join(shown, ", ")})"
        },
        LessEqual => if shown.len() == 2 {
          f"({shown[0]} <= {shown[1]})"
        } else {
          f"Integer.less_equal({join(shown, ", ")})"
        },
        _ => f"{show(_library, _scope, head)}({join(shown, ", ")})",
      }
    },
    Constant(id) => name_at(_library.constant_names, id, "constant"),
    Inductive(id) => name_at(_library.inductive_names, id, "inductive"),
    Constructor { inductive, index } => if inductive >= 0 && inductive < _library.constructor_names.len() {
      name_at(_library.constructor_names[inductive], index, "constructor")
    } else {
      f"constructor{inductive}.{index}"
    },
    Recursor { inductive, .. } => f"{name_at(_library.inductive_names, inductive, "inductive")}.recursor",
    Equal(_) => "Equal",
    Reflexive(_) => "Reflexive",
    EqualRecursor { .. } => "Equal.recursor",
    Integer => "Integer",
    IntegerLiteral(value) => f"{value}",
    IntegerAdd => "Integer.add",
    IntegerMultiply => "Integer.multiply",
    LessEqual => "Integer.less_equal",
    IntegerChoose => "Integer.choose",
    LiteralLessEqual { left, right } => f"literal_less_equal({left}, {right})",
    LiteralNotLessEqual { left, right, .. } => f"literal_not_less_equal({left}, {right})",
    Axiom(axiom) => axiom_name(axiom),
  }
}

/// The library with a new constant `name`: its type `statement` and its value, both closed, checked by `define`.
pub fn with_definition(_library: Library, _name: String, _statement: NamedTerm, _value: NamedTerm) -> Result[Library, ProofError] {
  statement := resolve(_library, [], _statement)!
  value := resolve(_library, [], _value)!
  with_constant(_library, _name, statement, value)
}

/// The library with a new constant `name` of the type `statement` and the value `value`, checked by `define`.
pub fn with_constant(_library: Library, _name: String, _statement: Term, _value: Term) -> Result[Library, ProofError] {
  match define(_library.environment, _statement, _value) {
    Ok(defined) => {
      mut table := _library.table
      mut table.insert(_name, Constant(defined.1))
      Ok(Library { ..._library, environment: defined.0, table, constant_names: _library.constant_names + [_name] })
    },
    Err(error) => Err(refused(_library, f"define {_name}", show(_library, [], _statement), error)),
  }
}

/// The library with a new constant `name` of the type `statement`, taken on the word of the oracle `oracle`: every theorem that uses it names the oracle in its basis.
pub fn with_admitted(_library: Library, _oracle: String, _name: String, _statement: NamedTerm) -> Result[Library, ProofError] {
  statement := resolve(_library, [], _statement)!
  match admit(_library.environment, _oracle, statement) {
    Ok(admitted) => {
      mut table := _library.table
      mut table.insert(_name, Constant(admitted.1))
      Ok(Library { ..._library, environment: admitted.0, table, constant_names: _library.constant_names + [_name] })
    },
    Err(error) => Err(refused(_library, f"admit {_name}", show(_library, [], statement), error)),
  }
}

/// The library with a new type, or family of types, `name`, about which nothing is known, checked by `declare`.
pub fn with_declaration(_library: Library, _name: String, _statement: NamedTerm) -> Result[Library, ProofError] {
  statement := resolve(_library, [], _statement)!
  match declare(_library.environment, statement) {
    Ok(declared) => {
      mut table := _library.table
      mut table.insert(_name, Constant(declared.1))
      Ok(Library { ..._library, environment: declared.0, table, constant_names: _library.constant_names + [_name] })
    },
    Err(error) => Err(refused(_library, f"declare {_name}", show(_library, [], statement), error)),
  }
}

/// The library with a new inductive type `name` of `Sort(level)`, checked by `add_inductives`. Each parameter and each constructor's field is a name and a type; a field's type may use `name` itself, applied to the parameters. `NAME.recursor` names its recursor for motives of `Sort(0)`.
pub fn with_inductive(
  _library: Library,
  _name: String,
  _parameters: List[(String, NamedTerm)],
  _level: Natural,
  _constructors: List[(String, List[(String, NamedTerm)])],
) -> Result[Library, ProofError] {
  id := _library.inductive_names.len()
  mut table := _library.table
  mut table.insert(_name, Inductive(id))
  mut table.insert(f"{_name}.recursor", Recursor { inductive: id, level: 0 })
  mut constructor_names: List[String] = []
  for index in 0.._constructors.len() {
    mut table.insert(_constructors[index].0, Constructor { inductive: id, index })
    mut constructor_names.push(_constructors[index].0)
  }
  named := Library {
    ..._library,
    table,
    inductive_names: _library.inductive_names + [_name],
    constructor_names: _library.constructor_names + [constructor_names],
  }
  mut visible: List[String] = []
  mut parameters: List[Term] = []
  for parameter in _parameters {
    resolved := resolve(named, visible, parameter.1)!
    mut parameters.push(resolved)
    mut visible.push(parameter.0)
  }
  mut constructors: List[ConstructorDeclaration] = []
  for constructor in _constructors {
    mut field_scope := visible
    mut fields: List[Term] = []
    for field in constructor.1 {
      resolved := resolve(named, field_scope, field.1)!
      mut fields.push(resolved)
      mut field_scope.push(field.0)
    }
    mut constructors.push(ConstructorDeclaration { fields })
  }
  group := InductiveGroup { parameters, level: _level, types: [InductiveDeclaration { constructors }] }
  match add_inductives(_library.environment, group) {
    Ok(added) => Ok(Library { ...named, environment: added.0 }),
    Err(error) => Err(refused(named, f"add the inductive type {_name}", _name, error)),
  }
}

/// What is to be proven: `statement`, in the context of hypotheses and variables with the types `context` and the names `names`, the outermost first.
pub type Goal = { pub context: List[Term], pub names: List[String], pub statement: Term }

/// A proof error at `step` for `goal`.
pub fn failed(_library: Library, _step: String, _goal: Goal, _reason: String) -> ProofError {
  ProofError { step: _step, goal: show(_library, _goal.names, _goal.statement), reason: _reason }
}

/// A proof error for a kernel error at `step` for `goal`.
pub fn refused_goal(_library: Library, _step: String, _goal: Goal, _error: KernelError) -> ProofError {
  failed(_library, _step, _goal, explain(_library, _error))
}

/// Every way the library grows is `kernel_core`'s: the environment it gives is the one `define` gives.
law with_constant_agrees(library, larger: Library, name: String, statement, value: Term)
  requires with_constant(library, name, statement, value) == Ok(larger)
  holds define(library.environment, statement, value) == Ok((larger.environment, constant_count(library.environment)))

/// A definition written with names is added as the terms its names resolve to.
law with_definition_agrees(library, larger: Library, name: String, statement, value: NamedTerm, resolved_statement, resolved_value: Term)
  requires with_definition(library, name, statement, value) == Ok(larger)
    && resolve(library, [], statement) == Ok(resolved_statement)
    && resolve(library, [], value) == Ok(resolved_value)
  holds with_constant(library, name, resolved_statement, resolved_value) == Ok(larger)

/// A declaration is added by `declare`.
law with_declaration_agrees(library, larger: Library, name: String, statement: NamedTerm, resolved: Term)
  requires with_declaration(library, name, statement) == Ok(larger) && resolve(library, [], statement) == Ok(resolved)
  holds declare(library.environment, resolved) == Ok((larger.environment, constant_count(library.environment)))

/// Naming never changes the environment: a library that fails to grow leaves no trace, and one that grows holds every earlier name.
law names_are_kept(library, larger: Library, name: String, statement, value: Term, earlier: String)
  requires with_constant(library, name, statement, value) == Ok(larger) && earlier != name
  holds larger.table.get(earlier) == library.table.get(earlier)

/// The library with inductive types added together, with no parameters, of `Sort(0)`: each a name and its constructors, whose fields may use any of the names. Checked by `add_inductives`.
pub fn with_inductive_group(_library: Library, _members: List[(String, List[(String, List[(String, NamedTerm)])])]) -> Result[Library, ProofError] {
  first := _library.inductive_names.len()
  mut table := _library.table
  mut inductive_names := _library.inductive_names
  mut constructor_names := _library.constructor_names
  for position in 0.._members.len() {
    member := _members[position]
    mut table.insert(member.0, Inductive(first + position))
    mut table.insert(f"{member.0}.recursor", Recursor { inductive: first + position, level: 0 })
    mut own: List[String] = []
    for index in 0..member.1.len() {
      mut table.insert(member.1[index].0, Constructor { inductive: first + position, index })
      mut own.push(member.1[index].0)
    }
    mut inductive_names.push(member.0)
    mut constructor_names.push(own)
  }
  named := Library { ..._library, table, inductive_names, constructor_names }
  mut types: List[InductiveDeclaration] = []
  for member in _members {
    mut constructors: List[ConstructorDeclaration] = []
    for constructor in member.1 {
      mut field_scope: List[String] = []
      mut fields: List[Term] = []
      for field in constructor.1 {
        resolved := resolve(named, field_scope, field.1)!
        mut fields.push(resolved)
        mut field_scope.push(field.0)
      }
      mut constructors.push(ConstructorDeclaration { fields })
    }
    mut types.push(InductiveDeclaration { constructors })
  }
  match add_inductives(_library.environment, InductiveGroup { parameters: [], level: 0, types }) {
    Ok(added) => Ok(Library { ...named, environment: added.0 }),
    Err(error) => Err(refused(named, "add the inductive types", _members.map(member -> member.0).first() or "", error)),
  }
}
