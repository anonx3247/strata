//! Stored packages read from literals: written by next/tools/make_tree_reader.py from compiler-next's tree.st. A bridge, until the front end runs in the new language.

use literal.{Literal, number_of, text_of, truth_of, items_of, pairs_of, name_of_literal, part_of}

use tree.{Alternatives, And, Arena, Argument, Arithmetic, Arm, Assert, Assign, Assume, AtComptime, Atom, Auto, Await, Bind, Binding, Bits, Block, Bound, Break, C, Calc, CalcStep, Call, Capability, Comptime, Compute, Conflict, Constant, Construct, Continue, Contract, ContractForm, Contravariant, Covariant, Debug, Decide, Decimal, Decreases, Definition, DefinitionForm, DoesNothing, Dynamic, Ensures, Evaluate, Expression, ExpressionForm, Extern, Fact, Field, FieldAccess, FieldPattern, FieldValue, For, ForeignLanguage, Frozen, Function, FunctionType, Generated, Ghost, Global, Hole, If, Iff, Impl, Implies, Import, ImportedName, Integer, Invariant, Is, It, Key, Lambda, Large, Law, LawProof, Lemma, ListLiteral, ListPattern, LiteralNumber, LiteralPattern, Local, Match, Mock, MockBehaviour, ModelDeclaration, ModelValue, Module, ModulePath, Mutable, Named, NamedPattern, Names, NodeKey, Nonlinear, Not, Old, Or, Parameter, ParameterMode, Pattern, PatternForm, Plain, Procedure, Python, Race, RaceArm, RecordLiteral, RecordPattern, RecordType, Refinement, Requires, Return, Rust, Scope, Select, SelectArm, SelfType, Simplify, Small, Spawn, Statement, Static, SumType, Target, Test, Text, Trait, Tuple, TupleElement, TuplePattern, TupleType, TypeApplication, TypeDefinition, TypeParameter, TypeScript, TypeTest, Unfold, Value, Variance, While, WholeModule, Wildcard, Witness}
use program.{Package, PackageModule}

pub fn read_module(_literal: Literal) -> Module {
  Module { doc: items_of(part_of(_literal, 0)).map(item_1 -> text_of(item_1)), imports: items_of(part_of(_literal, 1)).map(item_2 -> read_import(item_2)), definitions: items_of(part_of(_literal, 2)).map(item_3 -> read_definition(item_3)), names: dict(pairs_of(part_of(_literal, 3)).map(pair_4 -> (number_of(pair_4.0), text_of(pair_4.1)))), local_names: dict(pairs_of(part_of(_literal, 4)).map(pair_5 -> (read_node_key(pair_5.0), text_of(pair_5.1)))), docs: dict(pairs_of(part_of(_literal, 5)).map(pair_6 -> (read_node_key(pair_6.0), items_of(pair_6.1).map(item_7 -> text_of(item_7))))), comments: dict(pairs_of(part_of(_literal, 6)).map(pair_8 -> (read_node_key(pair_8.0), items_of(pair_8.1).map(item_9 -> text_of(item_9))))) }
}

pub fn read_import(_literal: Literal) -> Import {
  name := name_of_literal(_literal)
  if name == "WholeModule" {
    WholeModule { module: read_module_path(part_of(_literal, 0)), alias: read_option_string(part_of(_literal, 1)) }
  } else {
    Names { module: read_module_path(part_of(_literal, 0)), names: items_of(part_of(_literal, 1)).map(item_10 -> read_imported_name(item_10)) }
  }
}

pub fn read_module_path(_literal: Literal) -> ModulePath {
  ModulePath { package: text_of(part_of(_literal, 0)), path: items_of(part_of(_literal, 1)).map(item_11 -> text_of(item_11)) }
}

pub fn read_imported_name(_literal: Literal) -> ImportedName {
  ImportedName { key: read_key(part_of(_literal, 0)), alias: read_option_string(part_of(_literal, 1)) }
}

pub fn read_key(_literal: Literal) -> Key {
  Key { module: read_module_path(part_of(_literal, 0)), id: number_of(part_of(_literal, 1)) }
}

pub fn read_definition(_literal: Literal) -> Definition {
  Definition { id: number_of(part_of(_literal, 0)), public: truth_of(part_of(_literal, 1)), form: read_definition_form(part_of(_literal, 2)) }
}

pub fn read_definition_form(_literal: Literal) -> DefinitionForm {
  name := name_of_literal(_literal)
  if name == "Function" {
    Function { type_parameters: items_of(part_of(_literal, 0)).map(item_12 -> read_type_parameter(item_12)), parameters: items_of(part_of(_literal, 1)).map(item_13 -> read_parameter(item_13)), result: read_expression(part_of(_literal, 2)), contracts: items_of(part_of(_literal, 3)).map(item_14 -> read_contract(item_14)), body: read_option_expression(part_of(_literal, 4)) }
  } else if name == "Extern" {
    Extern { language: read_foreign_language(part_of(_literal, 0)), _blocking: truth_of(part_of(_literal, 1)), _pure: truth_of(part_of(_literal, 2)), parameters: items_of(part_of(_literal, 3)).map(item_15 -> read_parameter(item_15)), result: read_expression(part_of(_literal, 4)), contracts: items_of(part_of(_literal, 5)).map(item_16 -> read_contract(item_16)) }
  } else if name == "TypeDefinition" {
    TypeDefinition { is_distinct: truth_of(part_of(_literal, 0)), type_parameters: items_of(part_of(_literal, 1)).map(item_17 -> read_type_parameter(item_17)), value: read_expression(part_of(_literal, 2)) }
  } else if name == "Trait" {
    Trait { type_parameters: items_of(part_of(_literal, 0)).map(item_18 -> read_type_parameter(item_18)), supertraits: items_of(part_of(_literal, 1)).map(item_19 -> read_expression(item_19)), models: items_of(part_of(_literal, 2)).map(item_20 -> read_model_declaration(item_20)), contracts: items_of(part_of(_literal, 3)).map(item_21 -> read_contract(item_21)), laws: items_of(part_of(_literal, 4)).map(item_22 -> read_definition(item_22)), methods: items_of(part_of(_literal, 5)).map(item_23 -> read_definition(item_23)) }
  } else if name == "Impl" {
    Impl { type_parameters: items_of(part_of(_literal, 0)).map(item_24 -> read_type_parameter(item_24)), _trait: read_option_expression(part_of(_literal, 1)), target: read_expression(part_of(_literal, 2)), models: items_of(part_of(_literal, 3)).map(item_25 -> read_model_value(item_25)), laws: items_of(part_of(_literal, 4)).map(item_26 -> read_law_proof(item_26)), derived: read_option_key(part_of(_literal, 5)), methods: items_of(part_of(_literal, 6)).map(item_27 -> read_definition(item_27)) }
  } else if name == "Test" {
    Test { parameters: items_of(part_of(_literal, 0)).map(item_28 -> read_parameter(item_28)), body: read_expression(part_of(_literal, 1)) }
  } else if name == "Conflict" {
    Conflict { ours: read_definition(part_of(_literal, 0)), theirs: read_definition(part_of(_literal, 1)) }
  } else if name == "Constant" {
    Constant { _type: read_expression(part_of(_literal, 0)), value: read_expression(part_of(_literal, 1)) }
  } else {
    Law { type_parameters: items_of(part_of(_literal, 0)).map(item_29 -> read_type_parameter(item_29)), parameters: items_of(part_of(_literal, 1)).map(item_30 -> read_parameter(item_30)), _requires: read_option_expression(part_of(_literal, 2)), _holds: read_expression(part_of(_literal, 3)), proof: read_option_expression(part_of(_literal, 4)) }
  }
}

pub fn read_type_parameter(_literal: Literal) -> TypeParameter {
  TypeParameter { _type: read_expression(part_of(_literal, 0)), bounds: items_of(part_of(_literal, 1)).map(item_31 -> read_expression(item_31)), variance: read_variance(part_of(_literal, 2)), default: read_option_expression(part_of(_literal, 3)) }
}

pub fn read_expression(_literal: Literal) -> Expression {
  Expression { _type: read_option_expression(part_of(_literal, 0)), form: read_expression_form(part_of(_literal, 1)) }
}

pub fn read_expression_form(_literal: Literal) -> ExpressionForm {
  name := name_of_literal(_literal)
  if name == "Integer" {
    Integer { value: read_literal_number(part_of(_literal, 0)) }
  } else if name == "Decimal" {
    Decimal { digits: read_literal_number(part_of(_literal, 0)), exponent: number_of(part_of(_literal, 1)) }
  } else if name == "Text" {
    Text { value: text_of(part_of(_literal, 0)) }
  } else if name == "Local" {
    Local { binder: number_of(part_of(_literal, 0)) }
  } else if name == "Global" {
    Global { key: read_key(part_of(_literal, 0)) }
  } else if name == "SelfType" {
    SelfType
  } else if name == "Call" {
    Call { target: read_target(part_of(_literal, 0)), arguments: items_of(part_of(_literal, 1)).map(item_32 -> read_argument(item_32)) }
  } else if name == "Lambda" {
    Lambda { parameters: items_of(part_of(_literal, 0)).map(item_33 -> read_parameter(item_33)), body: read_expression(part_of(_literal, 1)) }
  } else if name == "Construct" {
    Construct { named: read_key(part_of(_literal, 0)), value: read_expression(part_of(_literal, 1)) }
  } else if name == "RecordLiteral" {
    RecordLiteral { base: read_option_expression(part_of(_literal, 0)), fields: items_of(part_of(_literal, 1)).map(item_34 -> read_field_value(item_34)) }
  } else if name == "Tuple" {
    Tuple { elements: items_of(part_of(_literal, 0)).map(item_35 -> read_expression(item_35)) }
  } else if name == "ListLiteral" {
    ListLiteral { elements: items_of(part_of(_literal, 0)).map(item_36 -> read_expression(item_36)) }
  } else if name == "FieldAccess" {
    FieldAccess { record: read_expression(part_of(_literal, 0)), field: read_key(part_of(_literal, 1)) }
  } else if name == "TupleElement" {
    TupleElement { tuple: read_expression(part_of(_literal, 0)), index: number_of(part_of(_literal, 1)) }
  } else if name == "Block" {
    Block { statements: items_of(part_of(_literal, 0)).map(item_37 -> read_statement(item_37)), result: read_expression(part_of(_literal, 1)) }
  } else if name == "If" {
    If { condition: read_expression(part_of(_literal, 0)), then: read_expression(part_of(_literal, 1)), otherwise: read_expression(part_of(_literal, 2)) }
  } else if name == "Match" {
    Match { subject: read_expression(part_of(_literal, 0)), name: read_option_pattern(part_of(_literal, 1)), arms: items_of(part_of(_literal, 2)).map(item_38 -> read_arm(item_38)) }
  } else if name == "Return" {
    Return { value: read_expression(part_of(_literal, 0)) }
  } else if name == "Break" {
    Break { loops: number_of(part_of(_literal, 0)) }
  } else if name == "Continue" {
    Continue
  } else if name == "And" {
    And { left: read_expression(part_of(_literal, 0)), right: read_expression(part_of(_literal, 1)) }
  } else if name == "Or" {
    Or { left: read_expression(part_of(_literal, 0)), right: read_expression(part_of(_literal, 1)) }
  } else if name == "Implies" {
    Implies { left: read_expression(part_of(_literal, 0)), right: read_expression(part_of(_literal, 1)) }
  } else if name == "Iff" {
    Iff { left: read_expression(part_of(_literal, 0)), right: read_expression(part_of(_literal, 1)) }
  } else if name == "Not" {
    Not { value: read_expression(part_of(_literal, 0)) }
  } else if name == "Is" {
    Is { subject: read_expression(part_of(_literal, 0)), pattern: read_pattern(part_of(_literal, 1)) }
  } else if name == "Scope" {
    Scope { body: read_expression(part_of(_literal, 0)) }
  } else if name == "Spawn" {
    Spawn { _supervised: truth_of(part_of(_literal, 0)), stack: read_option_expression(part_of(_literal, 1)), on: read_option_expression(part_of(_literal, 2)), task: read_expression(part_of(_literal, 3)) }
  } else if name == "Await" {
    Await { tasks: read_expression(part_of(_literal, 0)) }
  } else if name == "Select" {
    Select { arms: items_of(part_of(_literal, 0)).map(item_39 -> read_select_arm(item_39)) }
  } else if name == "Race" {
    Race { arms: items_of(part_of(_literal, 0)).map(item_40 -> read_race_arm(item_40)) }
  } else if name == "Arena" {
    Arena { body: read_expression(part_of(_literal, 0)) }
  } else if name == "Frozen" {
    Frozen { value: read_expression(part_of(_literal, 0)), body: read_expression(part_of(_literal, 1)) }
  } else if name == "It" {
    It
  } else if name == "Mock" {
    Mock { mocked: read_expression(part_of(_literal, 0)), behaviour: read_mock_behaviour(part_of(_literal, 1)) }
  } else if name == "Old" {
    Old { value: read_expression(part_of(_literal, 0)) }
  } else if name == "Comptime" {
    Comptime { value: read_expression(part_of(_literal, 0)) }
  } else if name == "RecordType" {
    RecordType { fields: items_of(part_of(_literal, 0)).map(item_41 -> read_field(item_41)), open: truth_of(part_of(_literal, 1)) }
  } else if name == "TupleType" {
    TupleType { elements: items_of(part_of(_literal, 0)).map(item_42 -> read_expression(item_42)) }
  } else if name == "Named" {
    Named { id: number_of(part_of(_literal, 0)), inner: read_expression(part_of(_literal, 1)) }
  } else if name == "Atom" {
    Atom { id: number_of(part_of(_literal, 0)) }
  } else if name == "SumType" {
    SumType { members: items_of(part_of(_literal, 0)).map(item_43 -> read_expression(item_43)) }
  } else if name == "FunctionType" {
    FunctionType { parameters: items_of(part_of(_literal, 0)).map(item_44 -> read_parameter(item_44)), result: read_expression(part_of(_literal, 1)) }
  } else if name == "Refinement" {
    Refinement { base: read_expression(part_of(_literal, 0)), predicate: read_expression(part_of(_literal, 1)) }
  } else if name == "TypeApplication" {
    TypeApplication { generic: read_expression(part_of(_literal, 0)), arguments: items_of(part_of(_literal, 1)).map(item_45 -> read_expression(item_45)) }
  } else {
    Hole { choices: items_of(part_of(_literal, 0)).map(item_46 -> read_expression(item_46)) }
  }
}

pub fn read_literal_number(_literal: Literal) -> LiteralNumber {
  name := name_of_literal(_literal)
  if name == "Small" {
    Small(number_of(part_of(_literal, 0)))
  } else {
    Large(items_of(part_of(_literal, 0)).map(item_47 -> number_of(item_47)))
  }
}

pub fn read_target(_literal: Literal) -> Target {
  name := name_of_literal(_literal)
  if name == "Static" {
    Static { definition: read_key(part_of(_literal, 0)), written_as: read_option_key(part_of(_literal, 1)) }
  } else if name == "Bound" {
    Bound { type_parameter: number_of(part_of(_literal, 0)), method: read_key(part_of(_literal, 1)) }
  } else if name == "Dynamic" {
    Dynamic { method: read_key(part_of(_literal, 0)) }
  } else {
    Value { function: read_expression(part_of(_literal, 0)) }
  }
}

pub fn read_argument(_literal: Literal) -> Argument {
  Argument { parameter: read_key(part_of(_literal, 0)), value: read_expression(part_of(_literal, 1)) }
}

pub fn read_parameter(_literal: Literal) -> Parameter {
  Parameter { id: read_option_id(part_of(_literal, 0)), _type: read_expression(part_of(_literal, 1)), mode: read_parameter_mode(part_of(_literal, 2)), default: read_option_expression(part_of(_literal, 3)) }
}

pub fn read_parameter_mode(_literal: Literal) -> ParameterMode {
  name := name_of_literal(_literal)
  if name == "Plain" {
    Plain
  } else if name == "Mutable" {
    Mutable
  } else if name == "Capability" {
    Capability
  } else {
    AtComptime
  }
}

pub fn read_field_value(_literal: Literal) -> FieldValue {
  FieldValue { field: read_key(part_of(_literal, 0)), value: read_expression(part_of(_literal, 1)) }
}

pub fn read_statement(_literal: Literal) -> Statement {
  name := name_of_literal(_literal)
  if name == "Bind" {
    Bind { pattern: read_pattern(part_of(_literal, 0)), value: read_expression(part_of(_literal, 1)) }
  } else if name == "Assign" {
    Assign { place: read_expression(part_of(_literal, 0)), value: read_expression(part_of(_literal, 1)) }
  } else if name == "While" {
    While { condition: read_expression(part_of(_literal, 0)), invariants: items_of(part_of(_literal, 1)).map(item_48 -> read_expression(item_48)), _decreases: items_of(part_of(_literal, 2)).map(item_49 -> read_expression(item_49)), body: read_expression(part_of(_literal, 3)) }
  } else if name == "For" {
    For { pattern: read_pattern(part_of(_literal, 0)), iterable: read_expression(part_of(_literal, 1)), invariants: items_of(part_of(_literal, 2)).map(item_50 -> read_expression(item_50)), _decreases: items_of(part_of(_literal, 3)).map(item_51 -> read_expression(item_51)), unrolled: truth_of(part_of(_literal, 4)), body: read_expression(part_of(_literal, 5)) }
  } else if name == "Assert" {
    Assert { condition: read_expression(part_of(_literal, 0)), proof: read_option_expression(part_of(_literal, 1)) }
  } else if name == "Debug" {
    Debug { value: read_expression(part_of(_literal, 0)) }
  } else if name == "Evaluate" {
    Evaluate { value: read_expression(part_of(_literal, 0)) }
  } else if name == "Simplify" {
    Simplify { laws: items_of(part_of(_literal, 0)).map(item_52 -> read_expression(item_52)), _once: truth_of(part_of(_literal, 1)) }
  } else if name == "Fact" {
    Fact { _law: read_expression(part_of(_literal, 0)) }
  } else if name == "Unfold" {
    Unfold { functions: items_of(part_of(_literal, 0)).map(item_53 -> read_key(item_53)) }
  } else if name == "Witness" {
    Witness { value: read_expression(part_of(_literal, 0)) }
  } else if name == "Assume" {
    Assume { condition: read_expression(part_of(_literal, 0)) }
  } else if name == "Lemma" {
    Lemma { condition: read_expression(part_of(_literal, 0)), proof: read_expression(part_of(_literal, 1)) }
  } else if name == "Calc" {
    Calc { first: read_expression(part_of(_literal, 0)), steps: items_of(part_of(_literal, 1)).map(item_54 -> read_calc_step(item_54)) }
  } else {
    Decide { procedure: read_procedure(part_of(_literal, 0)) }
  }
}

pub fn read_pattern(_literal: Literal) -> Pattern {
  Pattern { _type: read_option_expression(part_of(_literal, 0)), form: read_pattern_form(part_of(_literal, 1)) }
}

pub fn read_pattern_form(_literal: Literal) -> PatternForm {
  name := name_of_literal(_literal)
  if name == "Wildcard" {
    Wildcard
  } else if name == "Binding" {
    Binding { mutable: truth_of(part_of(_literal, 0)) }
  } else if name == "LiteralPattern" {
    LiteralPattern { value: read_expression(part_of(_literal, 0)) }
  } else if name == "NamedPattern" {
    NamedPattern { named: read_key(part_of(_literal, 0)), inner: read_pattern(part_of(_literal, 1)) }
  } else if name == "RecordPattern" {
    RecordPattern { fields: items_of(part_of(_literal, 0)).map(item_55 -> read_field_pattern(item_55)), rest: truth_of(part_of(_literal, 1)) }
  } else if name == "ListPattern" {
    ListPattern { elements: items_of(part_of(_literal, 0)).map(item_56 -> read_pattern(item_56)), rest: read_option_pattern(part_of(_literal, 1)) }
  } else if name == "TuplePattern" {
    TuplePattern { elements: items_of(part_of(_literal, 0)).map(item_57 -> read_pattern(item_57)) }
  } else if name == "TypeTest" {
    TypeTest { tested: read_expression(part_of(_literal, 0)), binding: read_option_pattern(part_of(_literal, 1)) }
  } else {
    Alternatives { patterns: items_of(part_of(_literal, 0)).map(item_58 -> read_pattern(item_58)) }
  }
}

pub fn read_field_pattern(_literal: Literal) -> FieldPattern {
  FieldPattern { field: read_key(part_of(_literal, 0)), pattern: read_pattern(part_of(_literal, 1)) }
}

pub fn read_calc_step(_literal: Literal) -> CalcStep {
  CalcStep { relation: read_key(part_of(_literal, 0)), value: read_expression(part_of(_literal, 1)), proof: read_option_expression(part_of(_literal, 2)) }
}

pub fn read_procedure(_literal: Literal) -> Procedure {
  name := name_of_literal(_literal)
  if name == "Arithmetic" {
    Arithmetic
  } else if name == "Nonlinear" {
    Nonlinear
  } else if name == "Bits" {
    Bits
  } else if name == "Compute" {
    Compute
  } else {
    Auto
  }
}

pub fn read_arm(_literal: Literal) -> Arm {
  Arm { pattern: read_pattern(part_of(_literal, 0)), condition: read_option_expression(part_of(_literal, 1)), body: read_expression(part_of(_literal, 2)) }
}

pub fn read_select_arm(_literal: Literal) -> SelectArm {
  SelectArm { operation: read_expression(part_of(_literal, 0)), binding: read_option_pattern(part_of(_literal, 1)), body: read_expression(part_of(_literal, 2)) }
}

pub fn read_race_arm(_literal: Literal) -> RaceArm {
  RaceArm { _supervised: truth_of(part_of(_literal, 0)), task: read_expression(part_of(_literal, 1)), binding: read_option_pattern(part_of(_literal, 2)), body: read_expression(part_of(_literal, 3)) }
}

pub fn read_mock_behaviour(_literal: Literal) -> MockBehaviour {
  name := name_of_literal(_literal)
  if name == "DoesNothing" {
    DoesNothing
  } else if name == "Ghost" {
    Ghost
  } else {
    Generated
  }
}

pub fn read_field(_literal: Literal) -> Field {
  Field { id: number_of(part_of(_literal, 0)), public: truth_of(part_of(_literal, 1)), _type: read_expression(part_of(_literal, 2)), default: read_option_expression(part_of(_literal, 3)) }
}

pub fn read_variance(_literal: Literal) -> Variance {
  name := name_of_literal(_literal)
  if name == "Covariant" {
    Covariant
  } else if name == "Contravariant" {
    Contravariant
  } else {
    Invariant
  }
}

pub fn read_contract(_literal: Literal) -> Contract {
  Contract { _assumed: truth_of(part_of(_literal, 0)), form: read_contract_form(part_of(_literal, 1)) }
}

pub fn read_contract_form(_literal: Literal) -> ContractForm {
  name := name_of_literal(_literal)
  if name == "Requires" {
    Requires { condition: read_expression(part_of(_literal, 0)) }
  } else if name == "Ensures" {
    Ensures { condition: read_expression(part_of(_literal, 0)) }
  } else {
    Decreases { measures: items_of(part_of(_literal, 0)).map(item_59 -> read_expression(item_59)) }
  }
}

pub fn read_foreign_language(_literal: Literal) -> ForeignLanguage {
  name := name_of_literal(_literal)
  if name == "C" {
    C
  } else if name == "Rust" {
    Rust
  } else if name == "Python" {
    Python
  } else {
    TypeScript
  }
}

pub fn read_model_declaration(_literal: Literal) -> ModelDeclaration {
  ModelDeclaration { id: number_of(part_of(_literal, 0)), _type: read_expression(part_of(_literal, 1)) }
}

pub fn read_model_value(_literal: Literal) -> ModelValue {
  ModelValue { model: read_key(part_of(_literal, 0)), value: read_expression(part_of(_literal, 1)) }
}

pub fn read_law_proof(_literal: Literal) -> LawProof {
  LawProof { _law: read_key(part_of(_literal, 0)), proof: read_option_expression(part_of(_literal, 1)) }
}

pub fn read_node_key(_literal: Literal) -> NodeKey {
  NodeKey { definition: number_of(part_of(_literal, 0)), node: number_of(part_of(_literal, 1)) }
}

pub fn read_package(_literal: Literal) -> Package {
  Package { name: text_of(part_of(_literal, 0)), modules: items_of(part_of(_literal, 1)).map(item_60 -> read_package_module(item_60)) }
}

pub fn read_package_module(_literal: Literal) -> PackageModule {
  PackageModule { path: read_module_path(part_of(_literal, 0)), module: read_module(part_of(_literal, 1)) }
}

fn read_option_string(_literal: Literal) -> Option[String] {
  if name_of_literal(_literal) == "Some" {
    Some(text_of(part_of(_literal, 0)))
  } else {
    None
  }
}

fn read_option_expression(_literal: Literal) -> Option[Expression] {
  if name_of_literal(_literal) == "Some" {
    Some(read_expression(part_of(_literal, 0)))
  } else {
    None
  }
}

fn read_option_key(_literal: Literal) -> Option[Key] {
  if name_of_literal(_literal) == "Some" {
    Some(read_key(part_of(_literal, 0)))
  } else {
    None
  }
}

fn read_option_pattern(_literal: Literal) -> Option[Pattern] {
  if name_of_literal(_literal) == "Some" {
    Some(read_pattern(part_of(_literal, 0)))
  } else {
    None
  }
}

fn read_option_id(_literal: Literal) -> Option[Int] {
  if name_of_literal(_literal) == "Some" {
    Some(number_of(part_of(_literal, 0)))
  } else {
    None
  }
}
