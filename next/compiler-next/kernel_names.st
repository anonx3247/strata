//! Terms written with names, and the library that knows what each name is: the untrusted name table outside `kernel_core`. Every term made here is checked by the kernel when it is used.

use kernel_core.{
  Term,
  Sort,
  Variable,
  Pi,
  Lambda,
  Apply,
  Constant,
  Inductive,
  Constructor,
  Recursor,
  Equal,
  Reflexive,
  EqualRecursor,
  Integer,
  IntegerLiteral,
  IntegerAdd,
  IntegerMultiply,
  LessEqual,
  IntegerChoose,
  LiteralLessEqual,
  LiteralNotLessEqual,
  Axiom,
  IntegerAxiom,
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
  KernelError,
  UnboundVariable,
  UnknownConstant,
  UnknownInductive,
  UnknownConstructor,
  NegativeLevel,
  NotASort,
  NotAFunction,
  Mismatch,
  FalseLiteralFact,
  NotStrictlyPositive,
  FieldTooLarge,
  NotAType,
  OutOfFuel,
  Environment,
  InductiveGroup,
  InductiveDeclaration,
  ConstructorDeclaration,
  empty_environment,
  define,
  declare,
  admit,
  add_inductives,
  spine,
  constant_count,
  infer,
  instantiate,
  lambdas,
  default_fuel,
  group_of,
  constructor_count,
}

/// A term whose variables and constants are names.
pub type NamedTerm =
  | Name(String)
  | Number(Int)
  | Applied { pub function: NamedTerm, pub arguments: List[NamedTerm] }
  | ForAll { pub name: String, pub domain: NamedTerm, pub body: NamedTerm }
  | FunctionOf { pub name: String, pub domain: NamedTerm, pub body: NamedTerm }
  | Exactly(Term)
  /// A value of the inductive type `inductive` at `parameters` taken apart by its recursor: one arm per constructor, naming its fields and then its induction hypotheses. `motive` gives the result's type for a value.
  | MatchOn {
    pub inductive: String,
    pub parameters: List[NamedTerm],
    pub motive: NamedTerm,
    pub subject: NamedTerm,
    pub arms: List[NamedArm],
  }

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
pub fn call(function: String, arguments: List[NamedTerm]) -> NamedTerm {
  Applied { function: Name(function), arguments }
}

/// `body` for every value of each binder, the first outermost.
pub fn for_all(
  binders: List[(String, NamedTerm)],
  body: NamedTerm,
) -> NamedTerm {
  mut result := body
  for binder in binders.reversed() {
    result = ForAll { name: binder.0, domain: binder.1, body: result }
  }
  result
}

/// The function taking each binder, the first outermost, to `body`.
pub fn function_of(
  binders: List[(String, NamedTerm)],
  body: NamedTerm,
) -> NamedTerm {
  mut result := body
  for binder in binders.reversed() {
    result = FunctionOf { name: binder.0, domain: binder.1, body: result }
  }
  result
}

/// `condition` implies `conclusion`.
pub fn implies(condition, conclusion: NamedTerm) -> NamedTerm {
  ForAll { name: "_", domain: condition, body: conclusion }
}

/// `left == right` at the type `carrier` of `Sort(0)`.
pub fn equals(carrier, left, right: NamedTerm) -> NamedTerm {
  call(function: "Equal", arguments: [carrier, left, right])
}

/// The library holding the built-ins only.
pub fn empty_library() -> Library {
  mut table: Dict[String, Term] = Dict {}
  mut table.insert(key: "Type", value: Sort(0))
  mut table.insert(key: "Equal", value: Equal(0))
  mut table.insert(key: "Reflexive", value: Reflexive(0))
  mut table.insert(
    key: "Equal.recursor",
    value: EqualRecursor { level: 0, motive_level: 0 },
  )
  mut table.insert(key: "Integer", value: Integer)
  mut table.insert(key: "Integer.add", value: IntegerAdd)
  mut table.insert(key: "Integer.multiply", value: IntegerMultiply)
  mut table.insert(key: "Integer.less_equal", value: LessEqual)
  mut table.insert(key: "Integer.choose", value: IntegerChoose)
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
    mut table.insert(key: f"Integer.{axiom_name(axiom)}", value: Axiom(axiom))
  }
  Library {
    environment: empty_environment(),
    table,
    constant_names: [],
    inductive_names: [],
    constructor_names: [],
  }
}

/// The kernel term `named` stands for. `scope` names the variables in scope, the outermost first.
pub fn resolve(
  library: Library,
  scope_: List[String],
  named: NamedTerm,
) -> Result[Term, ProofError] {
  match named {
    Name(name) => {
      for distance in 0..scope_.len() {
        if scope_[scope_.len() - 1 - distance] == name {
          return Variable(distance)
        }
      }
      match library.table.get(name) {
        Some(term) => term,
        None => ProofError {
          step: "resolve",
          goal: name,
          reason: f"no `{name}` is in scope",
        },
      }
    },
    Number(value) => IntegerLiteral(value),
    Applied { function, arguments } => {
      mut result := resolve(library, scope_, named: function)!
      for argument in arguments {
        resolved := resolve(library, scope_, named: argument)!
        result = Apply { function: result, argument: resolved }
      }
      result
    },
    ForAll { name, domain, body } => {
      resolved_domain := resolve(library, scope_, named: domain)!
      resolved_body := resolve(library, scope_: scope_ + [name], named: body)!
      Pi { domain: resolved_domain, body: resolved_body }
    },
    FunctionOf { name, domain, body } => {
      resolved_domain := resolve(library, scope_, named: domain)!
      resolved_body := resolve(library, scope_: scope_ + [name], named: body)!
      Lambda { domain: resolved_domain, body: resolved_body }
    },
    Exactly(term) => term,
    MatchOn { inductive, parameters, motive, subject, arms } => {
      id := match library.table.get(inductive) {
        Some(Inductive(found)) => found,
        _ => {
          return ProofError {
            step: "resolve",
            goal: inductive,
            reason: f"`{inductive}` is no inductive type",
          }
        },
      }
      mut result := Recursor { inductive: id, level: 0 }
      mut remaining := infer(
        environment: library.environment,
        context: [],
        term: result,
        fuel: default_fuel,
      ) except error {
        return refused(library, step: "resolve", goal: inductive, error)
      }
      for given in parameters {
        resolved := resolve(library, scope_, named: given)!
        match remaining {
          Pi { body, .. } => {
            remaining = instantiate(body, value: resolved, depth: 0)
            result = Apply { function: result, argument: resolved }
          },
          _ => {
            return ProofError {
              step: "resolve",
              goal: inductive,
              reason: "more parameters than the type takes",
            }
          },
        }
      }
      group := group_of(environment: library.environment, id) except error {
        return refused(library, step: "resolve", goal: inductive, error)
      }
      truth: Term = library.table.get("True") or Sort(0)
      trivially: Term = library.table.get("trivial") or Sort(0)
      for member in 0..group.1 {
        match remaining {
          Pi { domain: motive_type, body } => {
            given := if group.0 + member == id {
              resolve(library, scope_, named: motive)!
            } else {
              match motive_type {
                Pi { domain: carrier, .. } => Lambda {
                  domain: carrier,
                  body: truth,
                },
                _ => truth,
              }
            }
            remaining = instantiate(body, value: given, depth: 0)
            result = Apply { function: result, argument: given }
          },
          _ => {
            return ProofError {
              step: "resolve",
              goal: inductive,
              reason: "the recursor takes no motive here",
            }
          },
        }
      }
      for member in 0..group.1 {
        count := constructor_count(
          environment: library.environment,
          id: group.0 + member,
        ) except error {
          return refused(library, step: "resolve", goal: inductive, error)
        }
        own := group.0 + member == id
        if own && count != arms.len() {
          return ProofError {
            step: "resolve",
            goal: inductive,
            reason: f"{count} constructors and {arms.len()} arms",
          }
        }
        for index in 0..count {
          match remaining {
            Pi { domain, body } => {
              mut binders: List[Term] = []
              mut names := scope_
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
                resolve(library, scope_: names, named: arms[index].body)!
              } else {
                trivially
              }
              built := lambdas(domains: binders, body: resolved)
              remaining = instantiate(body, value: built, depth: 0)
              result = Apply { function: result, argument: built }
            },
            _ => {
              return ProofError {
                step: "resolve",
                goal: inductive,
                reason: "the recursor takes no case here",
              }
            },
          }
        }
      }
      resolved_subject := resolve(library, scope_, named: subject)!
      Apply { function: result, argument: resolved_subject }
    },
  }
}

/// A kernel error as a sentence.
pub fn explain(library: Library, error: KernelError) -> String {
  match error {
    UnboundVariable { index } => f"the variable {index} is not bound",
    UnknownConstant { id } => f"no constant {id}",
    UnknownInductive { id } => f"no inductive type {id}",
    UnknownConstructor { inductive, index } => f"the inductive type {inductive} has no constructor {index}",
    NegativeLevel => "a universe level is negative",
    NotASort { found } => f"a type is expected, found a value of `{show(library, scope_: [], term: found)}`",
    NotAFunction { found } => f"a function is expected, found a value of `{show(library, scope_: [], term: found)}`",
    Mismatch { term, expected, found } => f"`{show(library, scope_: [], term)}` is a `{show(library, scope_: [], term: found)}`, where a `{show(library, scope_: [], term: expected)}` is expected",
    FalseLiteralFact { left, right } => f"the fact about {left} and {right} is false",
    NotStrictlyPositive { member, constructor, field } => f"field {field} of constructor {constructor} of type {member} uses the type being defined inside another type",
    FieldTooLarge { member, constructor, field } => f"field {field} of constructor {constructor} of type {member} is in a larger universe than its type",
    NotAType { statement } => f"`{show(library, scope_: [], term: statement)}` is not a type or a family of types",
    OutOfFuel => "the check ran out of steps",
  }
}

/// A proof error for a kernel error at `step`.
pub fn refused(
  library: Library,
  step, goal: String,
  error: KernelError,
) -> ProofError {
  ProofError { step, goal, reason: explain(library, error) }
}

fn name_at(names: List[String], index: Int, kind: String) -> String {
  if index >= 0 && index < names.len() {
    names[index]
  } else {
    f"{kind}{index}"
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
pub fn show(library: Library, scope_: List[String], term: Term) -> String {
  match term {
    Sort(level) => if level == 0 {
      "Type"
    } else {
      f"Type{level}"
    },
    Variable(index) => if index >= 0 && index < scope_.len() {
      scope_[scope_.len() - 1 - index]
    } else {
      f"#{index}"
    },
    Pi { domain, body } => {
      name := f"x{scope_.len()}"
      f"(for all {name}: {show(library, scope_, term: domain)}, {show(library, scope_: scope_ + [name], term: body)})"
    },
    Lambda { domain, body } => {
      name := f"x{scope_.len()}"
      f"(({name}: {show(library, scope_, term: domain)}) -> {show(library, scope_: scope_ + [name], term: body)})"
    },
    Apply { .. } => {
      (head, arguments) := spine(term)
      mut shown: List[String] = []
      for argument in arguments {
        mut shown.push(show(library, scope_, term: argument))
      }
      match head {
        Equal(_) => if shown.len() == 3 {
          f"({shown[1]} == {shown[2]})"
        } else {
          f"Equal({join(parts: shown, separator: ", ")})"
        },
        IntegerAdd => if shown.len() == 2 {
          f"({shown[0]} + {shown[1]})"
        } else {
          f"Integer.add({join(parts: shown, separator: ", ")})"
        },
        IntegerMultiply => if shown.len() == 2 {
          f"({shown[0]} * {shown[1]})"
        } else {
          f"Integer.multiply({join(parts: shown, separator: ", ")})"
        },
        LessEqual => if shown.len() == 2 {
          f"({shown[0]} <= {shown[1]})"
        } else {
          f"Integer.less_equal({join(parts: shown, separator: ", ")})"
        },
        _ => f"{show(library, scope_, term: head)}({join(parts: shown, separator: ", ")})",
      }
    },
    Constant(id) => name_at(
      names: library.constant_names,
      index: id,
      kind: "constant",
    ),
    Inductive(id) => name_at(
      names: library.inductive_names,
      index: id,
      kind: "inductive",
    ),
    Constructor { inductive, index } => if inductive >= 0
      && inductive < library.constructor_names.len() {
      name_at(
        names: library.constructor_names[inductive],
        index,
        kind: "constructor",
      )
    } else {
      f"constructor{inductive}.{index}"
    },
    Recursor { inductive, .. } => f"{name_at(names: library.inductive_names, index: inductive, kind: "inductive")}.recursor",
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
pub fn with_definition(
  library: Library,
  name: String,
  statement, value: NamedTerm,
) -> Result[Library, ProofError] {
  statement_ := resolve(library, scope_: [], named: statement)!
  value_ := resolve(library, scope_: [], named: value)!
  with_constant(library, name, statement: statement_, value: value_)
}

/// The library with a new constant `name` of the type `statement` and the value `value`, checked by `define`.
pub fn with_constant(
  library: Library,
  name: String,
  statement, value: Term,
) -> Result[Library, ProofError] {
  match define(environment: library.environment, statement, value) {
    Ok(defined) => {
      mut table := library.table
      mut table.insert(key: name, value: Constant(defined.1))
      Library {
        ...library,
        environment: defined.0,
        table,
        constant_names: library.constant_names + [name],
      }
    },
    Err(error) => refused(
      library,
      step: f"define {name}",
      goal: show(library, scope_: [], term: statement),
      error,
    ),
  }
}

/// The library with a new constant `name` of the type `statement`, taken on the word of the oracle `oracle`: every theorem that uses it names the oracle in its basis.
pub fn with_admitted(
  library: Library,
  oracle, name: String,
  statement: NamedTerm,
) -> Result[Library, ProofError] {
  statement_ := resolve(library, scope_: [], named: statement)!
  match admit(environment: library.environment, oracle, statement: statement_) {
    Ok(admitted) => {
      mut table := library.table
      mut table.insert(key: name, value: Constant(admitted.1))
      Library {
        ...library,
        environment: admitted.0,
        table,
        constant_names: library.constant_names + [name],
      }
    },
    Err(error) => refused(
      library,
      step: f"admit {name}",
      goal: show(library, scope_: [], term: statement_),
      error,
    ),
  }
}

/// The library with a new type, or family of types, `name`, about which nothing is known, checked by `declare`.
pub fn with_declaration(
  library: Library,
  name: String,
  statement: NamedTerm,
) -> Result[Library, ProofError] {
  statement_ := resolve(library, scope_: [], named: statement)!
  match declare(environment: library.environment, statement: statement_) {
    Ok(declared) => {
      mut table := library.table
      mut table.insert(key: name, value: Constant(declared.1))
      Library {
        ...library,
        environment: declared.0,
        table,
        constant_names: library.constant_names + [name],
      }
    },
    Err(error) => refused(
      library,
      step: f"declare {name}",
      goal: show(library, scope_: [], term: statement_),
      error,
    ),
  }
}

/// The library with a new inductive type `name` of `Sort(level)`, checked by `add_inductives`. Each parameter and each constructor's field is a name and a type; a field's type may use `name` itself, applied to the parameters. `NAME.recursor` names its recursor for motives of `Sort(0)`.
pub fn with_inductive(
  library: Library,
  name: String,
  parameters: List[(String, NamedTerm)],
  level: Natural,
  constructors: List[(String, List[(String, NamedTerm)])],
) -> Result[Library, ProofError] {
  id := library.inductive_names.len()
  mut table := library.table
  mut table.insert(key: name, value: Inductive(id))
  mut table.insert(
    key: f"{name}.recursor",
    value: Recursor { inductive: id, level: 0 },
  )
  mut constructor_names: List[String] = []
  for index in 0..constructors.len() {
    mut table.insert(
      key: constructors[index].0,
      value: Constructor { inductive: id, index },
    )
    mut constructor_names.push(constructors[index].0)
  }
  named := Library {
    ...library,
    table,
    inductive_names: library.inductive_names + [name],
    constructor_names: library.constructor_names + [constructor_names],
  }
  mut visible: List[String] = []
  mut parameters_: List[Term] = []
  for parameter in parameters {
    resolved := resolve(library: named, scope_: visible, named: parameter.1)!
    mut parameters_.push(resolved)
    mut visible.push(parameter.0)
  }
  mut constructors_: List[ConstructorDeclaration] = []
  for constructor in constructors {
    mut field_scope := visible
    mut fields: List[Term] = []
    for field in constructor.1 {
      resolved := resolve(library: named, scope_: field_scope, named: field.1)!
      mut fields.push(resolved)
      mut field_scope.push(field.0)
    }
    mut constructors_.push(ConstructorDeclaration { fields })
  }
  group := InductiveGroup {
    parameters: parameters_,
    level,
    types: [InductiveDeclaration { constructors: constructors_ }],
  }
  match add_inductives(environment: library.environment, group) {
    Ok(added) => Library { ...named, environment: added.0 },
    Err(error) => refused(
      library: named,
      step: f"add the inductive type {name}",
      goal: name,
      error,
    ),
  }
}

/// What is to be proven: `statement`, in the context of hypotheses and variables with the types `context` and the names `names`, the outermost first.
pub type Goal = {
  pub context: List[Term],
  pub names: List[String],
  pub statement: Term,
}

/// A proof error at `step` for `goal`.
pub fn failed(
  library: Library,
  step: String,
  goal: Goal,
  reason: String,
) -> ProofError {
  ProofError {
    step,
    goal: show(library, scope_: goal.names, term: goal.statement),
    reason,
  }
}

/// A proof error for a kernel error at `step` for `goal`.
pub fn refused_goal(
  library: Library,
  step: String,
  goal: Goal,
  error: KernelError,
) -> ProofError {
  failed(library, step, goal, reason: explain(library, error))
}

/// Every way the library grows is `kernel_core`'s: the environment it gives is the one `define` gives.
law with_constant_agrees(
  library, larger: Library,
  name: String,
  statement, value: Term,
)
  requires with_constant(library, name, statement, value) == Ok(larger)
  holds define(environment: library.environment, statement, value)
    == Ok((larger.environment, constant_count(library.environment)))

/// A definition written with names is added as the terms its names resolve to.
law with_definition_agrees(
  library, larger: Library,
  name: String,
  statement, value: NamedTerm,
  resolved_statement, resolved_value: Term,
)
  requires with_definition(library, name, statement, value) == Ok(larger)
    && resolve(library, scope_: [], named: statement) == Ok(resolved_statement)
    && resolve(library, scope_: [], named: value) == Ok(resolved_value)
  holds with_constant(
    library,
    name,
    statement: resolved_statement,
    value: resolved_value,
  )
    == Ok(larger)

/// A declaration is added by `declare`.
law with_declaration_agrees(
  library, larger: Library,
  name: String,
  statement: NamedTerm,
  resolved: Term,
)
  requires with_declaration(library, name, statement) == Ok(larger)
    && resolve(library, scope_: [], named: statement) == Ok(resolved)
  holds declare(environment: library.environment, statement: resolved)
    == Ok((larger.environment, constant_count(library.environment)))

/// Naming never changes the environment: a library that fails to grow leaves no trace, and one that grows holds every earlier name.
law names_are_kept(
  library, larger: Library,
  name: String,
  statement, value: Term,
  earlier: String,
)
  requires with_constant(library, name, statement, value) == Ok(larger)
    && earlier != name
  holds larger.table.get(earlier) == library.table.get(earlier)

/// The library with inductive types added together, with no parameters, of `Sort(0)`: each a name and its constructors, whose fields may use any of the names. Checked by `add_inductives`.
pub fn with_inductive_group(
  library: Library,
  members: List[(String, List[(String, List[(String, NamedTerm)])])],
) -> Result[Library, ProofError] {
  first := library.inductive_names.len()
  mut table := library.table
  mut inductive_names := library.inductive_names
  mut constructor_names := library.constructor_names
  for position in 0..members.len() {
    member := members[position]
    mut table.insert(key: member.0, value: Inductive(first + position))
    mut table.insert(
      key: f"{member.0}.recursor",
      value: Recursor { inductive: first + position, level: 0 },
    )
    mut own: List[String] = []
    for index in 0..member.1.len() {
      mut table.insert(
        key: member.1[index].0,
        value: Constructor { inductive: first + position, index },
      )
      mut own.push(member.1[index].0)
    }
    mut inductive_names.push(member.0)
    mut constructor_names.push(own)
  }
  named := Library { ...library, table, inductive_names, constructor_names }
  mut types: List[InductiveDeclaration] = []
  for member in members {
    mut constructors: List[ConstructorDeclaration] = []
    for constructor in member.1 {
      mut field_scope: List[String] = []
      mut fields: List[Term] = []
      for field in constructor.1 {
        resolved := resolve(
          library: named,
          scope_: field_scope,
          named: field.1,
        )!
        mut fields.push(resolved)
        mut field_scope.push(field.0)
      }
      mut constructors.push(ConstructorDeclaration { fields })
    }
    mut types.push(InductiveDeclaration { constructors })
  }
  match add_inductives(
    environment: library.environment,
    group: InductiveGroup { parameters: [], level: 0, types },
  ) {
    Ok(added) => Library { ...named, environment: added.0 },
    Err(error) => refused(
      library: named,
      step: "add the inductive types",
      goal: [member.0 for member in members].first() or "",
      error,
    ),
  }
}
