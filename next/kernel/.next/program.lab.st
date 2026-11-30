from std.fs use Disk, Files
from std.process use Process, Environment, Launcher, Commands, ExitCode

type Interim__World = { disk: Disk, process: Process, launcher: Launcher }

fn interim__read_file(world: Interim__World, path: String) -> Result[String, String] {
  match world.disk.read(path) { Ok(text) => Ok(text), Err(problem) => Err(to_string(problem)) }
}

fn interim__write_file(world: Interim__World, path: String, text: String) -> Result[(), String] {
  mut disk := world.disk;
  match mut disk.write(path, text) { Ok(_) => Ok(()), Err(problem) => Err(to_string(problem)) }
}

fn interim__arguments(world: Interim__World) -> List[String] {
  world.process.args()
}

fn interim__list_folder(world: Interim__World, path: String) -> Result[List[String], String] {
  match world.disk.list(path) { Ok(names) => Ok(names), Err(problem) => Err(to_string(problem)) }
}

fn interim__is_folder(world: Interim__World, path: String) -> Bool {
  world.disk.is_dir(path)
}

fn interim__run_program(world: Interim__World, program: String, arguments: List[String], input: String) -> Result[(Int, String, String), String] {
  mut launcher := world.launcher;
  match mut launcher.run_with(program, arguments, "", std.process.RunOptions { input: input }) {
    Ok(finished) => Ok((finished.code, finished.out, finished.err)),
    Err(problem) => Err(problem),
  }
}

fn main(disk: Disk, process: Process, launcher: Launcher) -> ExitCode {
  let world: Interim__World = Interim__World { disk: disk, process: process, launcher: launcher };
  let code: Int = main__main();
  if code < 0 || code > 255 { 1 } else { code }
}

type Core_collections__NonEmpty[T_1] = List[T_1] where (len(it) > 0)

type Core_collections__Range[T_1] = { start: T_1, end: T_1 }

type Core_collections__RangeInclusive[T_1] = { start: T_1, last: T_1 }

type Core_collections__RangeTo[T_1] = { end: T_1 }

type Core_collections__RangeFrom[T_1] = { start: T_1 }

fn core_collections__range[T_1](_start_3: T_1, _end_5: T_1) -> Core_collections__Range[T_1] {
Core_collections__Range { start: _start_3, end: _end_5 }
}

fn core_collections__range_inclusive[T_1](_start_3: T_1, _last_5: T_1) -> Core_collections__RangeInclusive[T_1] {
Core_collections__RangeInclusive { start: _start_3, last: _last_5 }
}

fn core_collections__range_to[T_1](_end_3: T_1) -> Core_collections__RangeTo[T_1] {
Core_collections__RangeTo { end: _end_3 }
}

fn core_collections__range_from[T_1](_start_3: T_1) -> Core_collections__RangeFrom[T_1] {
Core_collections__RangeFrom { start: _start_3 }
}

type Core_numbers__Natural = Int where (it >= 0)

type Core_numbers__Positive = Int where (it > 0)

type Core_numbers__Negative = Int where (it < 0)

type Core_numbers__NonZero = Int where (!(it == 0))

type Core_numbers__ConversionError =
  | Core_numbers__OutOfRange

type Core_text__InvalidUtf8 = { at: Core_numbers__Natural }

type Core_text__NonEmptyString = String where (byte_len(it) > 0)

type Kernel_core__Term =
  | Kernel_core__Sort(Core_numbers__Natural)
  | Kernel_core__Variable(Core_numbers__Natural)
  | Kernel_core__Pi { domain: Kernel_core__Term, body: Kernel_core__Term }
  | Kernel_core__Lambda { domain: Kernel_core__Term, body: Kernel_core__Term }
  | Kernel_core__Apply { function: Kernel_core__Term, argument: Kernel_core__Term }
  | Kernel_core__Constant(Core_numbers__Natural)
  | Kernel_core__Inductive(Core_numbers__Natural)
  | Kernel_core__Constructor { inductive: Core_numbers__Natural, index: Core_numbers__Natural }
  | Kernel_core__Recursor { inductive: Core_numbers__Natural, level: Core_numbers__Natural }
  | Kernel_core__Equal(Core_numbers__Natural)
  | Kernel_core__Reflexive(Core_numbers__Natural)
  | Kernel_core__EqualRecursor { level: Core_numbers__Natural, motive_level: Core_numbers__Natural }
  | Kernel_core__Integer
  | Kernel_core__IntegerLiteral(Int)
  | Kernel_core__IntegerAdd
  | Kernel_core__IntegerMultiply
  | Kernel_core__LessEqual
  | Kernel_core__LiteralLessEqual { left: Int, right: Int }
  | Kernel_core__LiteralNotLessEqual { left: Int, right: Int, level: Core_numbers__Natural }
  | Kernel_core__Axiom(Kernel_core__IntegerAxiom)

type Kernel_core__IntegerAxiom =
  | Kernel_core__AddAssociative
  | Kernel_core__AddCommutative
  | Kernel_core__AddZero
  | Kernel_core__MultiplyAssociative
  | Kernel_core__MultiplyCommutative
  | Kernel_core__MultiplyOne
  | Kernel_core__MultiplyZero
  | Kernel_core__Distributive
  | Kernel_core__AddNegation
  | Kernel_core__LessEqualReflexive
  | Kernel_core__LessEqualTransitive
  | Kernel_core__LessEqualAntisymmetric
  | Kernel_core__LessEqualTotal
  | Kernel_core__LessEqualAdd
  | Kernel_core__LessEqualMultiply
  | Kernel_core__LessEqualCancel

type Kernel_core__KernelError =
  | Kernel_core__UnboundVariable { index: Int }
  | Kernel_core__UnknownConstant { id: Int }
  | Kernel_core__UnknownInductive { id: Int }
  | Kernel_core__UnknownConstructor { inductive: Int, index: Int }
  | Kernel_core__NegativeLevel
  | Kernel_core__NotASort { found: Kernel_core__Term }
  | Kernel_core__NotAFunction { found: Kernel_core__Term }
  | Kernel_core__Mismatch { term: Kernel_core__Term, expected: Kernel_core__Term, found: Kernel_core__Term }
  | Kernel_core__FalseLiteralFact { left: Int, right: Int }
  | Kernel_core__NotStrictlyPositive { member: Int, constructor: Int, field: Int }
  | Kernel_core__FieldTooLarge { member: Int, constructor: Int, field: Int }
  | Kernel_core__NotAType { statement: Kernel_core__Term }
  | Kernel_core__OutOfFuel

type Kernel_core__ConstructorDeclaration = { fields: List[Kernel_core__Term] }

type Kernel_core__InductiveDeclaration = { constructors: List[Kernel_core__ConstructorDeclaration] }

type Kernel_core__InductiveGroup = { parameters: List[Kernel_core__Term], level: Core_numbers__Natural, types: List[Kernel_core__InductiveDeclaration] }

type Kernel_core__ConstantEntry = { statement: Kernel_core__Term, value: Option[Kernel_core__Term] }

type Kernel_core__ConstructorEntry = { statement: Kernel_core__Term, fields: List[Kernel_core__Term], recursive: List[Int] }

type Kernel_core__InductiveEntry = { statement: Kernel_core__Term, parameters: List[Kernel_core__Term], first: Int, group_size: Int, constructors: List[Kernel_core__ConstructorEntry] }

type Kernel_core__Environment = { constants: List[Kernel_core__ConstantEntry], inductives: List[Kernel_core__InductiveEntry] }

type Kernel_core__Theorem = { statement: Kernel_core__Term, proof: Kernel_core__Term }

fn kernel_core__default_fuel() -> Int {
1000000
}

fn kernel_core__empty_environment() -> Kernel_core__Environment {
Kernel_core__Environment { constants: [], inductives: [] }
}

fn kernel_core__constant_count(_environment_1: Kernel_core__Environment) -> Core_numbers__Natural {
len(_environment_1.constants)
}

fn kernel_core__inductive_count(_environment_1: Kernel_core__Environment) -> Core_numbers__Natural {
len(_environment_1.inductives)
}

fn kernel_core__constant_statement(_environment_1: Kernel_core__Environment, _id_3: Int) -> Result[Kernel_core__Term, Kernel_core__KernelError] {
if ((_id_3 < 0) || (_id_3 >= len(_environment_1.constants))) {
return Err(Kernel_core__UnknownConstant { id: _id_3 })
};
Ok(_environment_1.constants[_id_3].statement)
}

fn kernel_core__constant_value(_environment_1: Kernel_core__Environment, _id_3: Int) -> Result[Option[Kernel_core__Term], Kernel_core__KernelError] {
if ((_id_3 < 0) || (_id_3 >= len(_environment_1.constants))) {
return Err(Kernel_core__UnknownConstant { id: _id_3 })
};
Ok(_environment_1.constants[_id_3].value)
}

fn kernel_core__parameter_count(_environment_1: Kernel_core__Environment, _id_3: Int) -> Result[Core_numbers__Natural, Kernel_core__KernelError] {
let entry_9: Kernel_core__InductiveEntry = (match kernel_core__inductive_entry(_environment_1, _id_3) {
Ok(local_13) => {
local_13
},
Err(local_17) => {
return Err(local_17)
},
});
Ok(len(entry_9.parameters))
}

fn kernel_core__constructor_count(_environment_1: Kernel_core__Environment, _id_3: Int) -> Result[Core_numbers__Natural, Kernel_core__KernelError] {
let entry_9: Kernel_core__InductiveEntry = (match kernel_core__inductive_entry(_environment_1, _id_3) {
Ok(local_13) => {
local_13
},
Err(local_17) => {
return Err(local_17)
},
});
Ok(len(entry_9.constructors))
}

fn kernel_core__field_count(_environment_1: Kernel_core__Environment, _id_3: Int, _index_5: Int) -> Result[Core_numbers__Natural, Kernel_core__KernelError] {
let entry_11: Kernel_core__ConstructorEntry = (match kernel_core__constructor_entry(_environment_1, _id_3, _index_5) {
Ok(local_16) => {
local_16
},
Err(local_20) => {
return Err(local_20)
},
});
Ok(len(entry_11.fields))
}

fn kernel_core__statement_of(_theorem_1: Kernel_core__Theorem) -> Kernel_core__Term {
_theorem_1.statement
}

fn kernel_core__proof_of(_theorem_1: Kernel_core__Theorem) -> Kernel_core__Term {
_theorem_1.proof
}

fn kernel_core__inductive_entry(_environment_1: Kernel_core__Environment, _id_3: Int) -> Result[Kernel_core__InductiveEntry, Kernel_core__KernelError] {
if ((_id_3 < 0) || (_id_3 >= len(_environment_1.inductives))) {
return Err(Kernel_core__UnknownInductive { id: _id_3 })
};
Ok(_environment_1.inductives[_id_3])
}

fn kernel_core__constructor_entry(_environment_1: Kernel_core__Environment, _id_3: Int, _index_5: Int) -> Result[Kernel_core__ConstructorEntry, Kernel_core__KernelError] {
let entry_11: Kernel_core__InductiveEntry = (match kernel_core__inductive_entry(_environment_1, _id_3) {
Ok(local_15) => {
local_15
},
Err(local_19) => {
return Err(local_19)
},
});
if ((_index_5 < 0) || (_index_5 >= len(entry_11.constructors))) {
return Err(Kernel_core__UnknownConstructor { inductive: _id_3, index: _index_5 })
};
Ok(entry_11.constructors[_index_5])
}

fn kernel_core__apply(_function_1: Kernel_core__Term, _arguments_5: List[Kernel_core__Term]) -> Kernel_core__Term {
mut result_8: Kernel_core__Term = _function_1;
for argument_11 in _arguments_5 {
result_8 = Kernel_core__Apply { function: result_8, argument: argument_11 };
};
result_8
}

fn kernel_core__spine(_term_1: Kernel_core__Term) -> (Kernel_core__Term, List[Kernel_core__Term])
  ensures (kernel_core__apply(it.0, it.1) == _term_1)
{
mut current_16: Kernel_core__Term = _term_1;
mut reversed_19: List[Kernel_core__Term] = [];
mut going_22: Bool = true;
while going_22 {
match current_16 {
Kernel_core__Apply { function: function_27, argument: argument_28 } => {
mut reversed_19.push(argument_28);
current_16 = function_27;
},
_ => {
going_22 = false;
},
}
};
(current_16, reversed(reversed_19))
}

fn kernel_core__pis(_domains_3: List[Kernel_core__Term], _body_5: Kernel_core__Term) -> Kernel_core__Term {
mut result_8: Kernel_core__Term = _body_5;
for domain_11 in reversed(_domains_3) {
result_8 = Kernel_core__Pi { domain: domain_11, body: result_8 };
};
result_8
}

fn kernel_core__lambdas(_domains_3: List[Kernel_core__Term], _body_5: Kernel_core__Term) -> Kernel_core__Term {
mut result_8: Kernel_core__Term = _body_5;
for domain_11 in reversed(_domains_3) {
result_8 = Kernel_core__Lambda { domain: domain_11, body: result_8 };
};
result_8
}

fn kernel_core__applied_to_variables(_head_1: Kernel_core__Term, _count_3: Int, _offset_5: Int) -> Kernel_core__Term {
mut result_8: Kernel_core__Term = _head_1;
for position_11 in (match core_collections__range(0, _count_3) { ranged => range(ranged.start, ranged.end) }) {
result_8 = Kernel_core__Apply { function: result_8, argument: Kernel_core__Variable((((_offset_5 + _count_3) - 1) - position_11)) };
};
result_8
}

fn kernel_core__lift(_term_1: Kernel_core__Term, _amount_3: Int, _cutoff_5: Core_numbers__Natural) -> Kernel_core__Term
  ensures ((_amount_3 == 0) ==> (it == _term_1))
{
match _term_1 {
Kernel_core__Variable(index_17) => {
if (index_17 >= _cutoff_5) {
Kernel_core__Variable((index_17 + _amount_3))
} else {
_term_1
}
},
Kernel_core__Pi { domain: domain_31, body: body_32 } => {
Kernel_core__Pi { domain: kernel_core__lift(domain_31, _amount_3, _cutoff_5), body: kernel_core__lift(body_32, _amount_3, (_cutoff_5 + 1)) }
},
Kernel_core__Lambda { domain: domain_48, body: body_49 } => {
Kernel_core__Lambda { domain: kernel_core__lift(domain_48, _amount_3, _cutoff_5), body: kernel_core__lift(body_49, _amount_3, (_cutoff_5 + 1)) }
},
Kernel_core__Apply { function: function_65, argument: argument_66 } => {
Kernel_core__Apply { function: kernel_core__lift(function_65, _amount_3, _cutoff_5), argument: kernel_core__lift(argument_66, _amount_3, _cutoff_5) }
},
_ => {
_term_1
},
}
}

fn kernel_core__instantiate(_body_1: Kernel_core__Term, _value_3: Kernel_core__Term, _depth_5: Core_numbers__Natural) -> Kernel_core__Term {
match _body_1 {
Kernel_core__Variable(index_9) => {
if (index_9 == _depth_5) {
kernel_core__lift(_value_3, _depth_5, 0)
} else {
if (index_9 > _depth_5) {
Kernel_core__Variable((index_9 - 1))
} else {
_body_1
}
}
},
Kernel_core__Pi { domain: domain_32, body: body_33 } => {
Kernel_core__Pi { domain: kernel_core__instantiate(domain_32, _value_3, _depth_5), body: kernel_core__instantiate(body_33, _value_3, (_depth_5 + 1)) }
},
Kernel_core__Lambda { domain: domain_49, body: body_50 } => {
Kernel_core__Lambda { domain: kernel_core__instantiate(domain_49, _value_3, _depth_5), body: kernel_core__instantiate(body_50, _value_3, (_depth_5 + 1)) }
},
Kernel_core__Apply { function: function_66, argument: argument_67 } => {
Kernel_core__Apply { function: kernel_core__instantiate(function_66, _value_3, _depth_5), argument: kernel_core__instantiate(argument_67, _value_3, _depth_5) }
},
_ => {
_body_1
},
}
}

fn kernel_core__equal(_level_1: Core_numbers__Natural, _carrier_3: Kernel_core__Term, _left_5: Kernel_core__Term, _right_7: Kernel_core__Term) -> Kernel_core__Term {
kernel_core__apply(Kernel_core__Equal(_level_1), [_carrier_3, _left_5, _right_7])
}

fn kernel_core__arrow(_domain_1: Kernel_core__Term, _codomain_3: Kernel_core__Term) -> Kernel_core__Term {
Kernel_core__Pi { domain: _domain_1, body: kernel_core__lift(_codomain_3, 1, 0) }
}

fn kernel_core__add(_left_1: Kernel_core__Term, _right_3: Kernel_core__Term) -> Kernel_core__Term {
kernel_core__apply(Kernel_core__IntegerAdd, [_left_1, _right_3])
}

fn kernel_core__multiply(_left_1: Kernel_core__Term, _right_3: Kernel_core__Term) -> Kernel_core__Term {
kernel_core__apply(Kernel_core__IntegerMultiply, [_left_1, _right_3])
}

fn kernel_core__less_equal(_left_1: Kernel_core__Term, _right_3: Kernel_core__Term) -> Kernel_core__Term {
kernel_core__apply(Kernel_core__LessEqual, [_left_1, _right_3])
}

fn kernel_core__integer_equal(_left_1: Kernel_core__Term, _right_3: Kernel_core__Term) -> Kernel_core__Term {
kernel_core__equal(0, Kernel_core__Integer, _left_1, _right_3)
}

fn kernel_core__axiom_statement(_axiom_1: Kernel_core__IntegerAxiom) -> Kernel_core__Term {
let a1_4: Kernel_core__Variable = Kernel_core__Variable(0);
let a2_8: Kernel_core__Variable = Kernel_core__Variable(1);
let b2_12: Kernel_core__Variable = Kernel_core__Variable(0);
let a3_16: Kernel_core__Variable = Kernel_core__Variable(2);
let b3_20: Kernel_core__Variable = Kernel_core__Variable(1);
let c3_24: Kernel_core__Variable = Kernel_core__Variable(0);
let one_28: List[Kernel_core__Term] = [Kernel_core__Integer];
let two_32: List[Kernel_core__Term] = [Kernel_core__Integer, Kernel_core__Integer];
let three_37: List[Kernel_core__Term] = [Kernel_core__Integer, Kernel_core__Integer, Kernel_core__Integer];
match _axiom_1 {
Kernel_core__AddAssociative => {
kernel_core__pis(three_37, kernel_core__integer_equal(kernel_core__add(kernel_core__add(a3_16, b3_20), c3_24), kernel_core__add(a3_16, kernel_core__add(b3_20, c3_24))))
},
Kernel_core__AddCommutative => {
kernel_core__pis(two_32, kernel_core__integer_equal(kernel_core__add(a2_8, b2_12), kernel_core__add(b2_12, a2_8)))
},
Kernel_core__AddZero => {
kernel_core__pis(one_28, kernel_core__integer_equal(kernel_core__add(a1_4, Kernel_core__IntegerLiteral(0)), a1_4))
},
Kernel_core__MultiplyAssociative => {
kernel_core__pis(three_37, kernel_core__integer_equal(kernel_core__multiply(kernel_core__multiply(a3_16, b3_20), c3_24), kernel_core__multiply(a3_16, kernel_core__multiply(b3_20, c3_24))))
},
Kernel_core__MultiplyCommutative => {
kernel_core__pis(two_32, kernel_core__integer_equal(kernel_core__multiply(a2_8, b2_12), kernel_core__multiply(b2_12, a2_8)))
},
Kernel_core__MultiplyOne => {
kernel_core__pis(one_28, kernel_core__integer_equal(kernel_core__multiply(a1_4, Kernel_core__IntegerLiteral(1)), a1_4))
},
Kernel_core__MultiplyZero => {
kernel_core__pis(one_28, kernel_core__integer_equal(kernel_core__multiply(a1_4, Kernel_core__IntegerLiteral(0)), Kernel_core__IntegerLiteral(0)))
},
Kernel_core__Distributive => {
kernel_core__pis(three_37, kernel_core__integer_equal(kernel_core__multiply(a3_16, kernel_core__add(b3_20, c3_24)), kernel_core__add(kernel_core__multiply(a3_16, b3_20), kernel_core__multiply(a3_16, c3_24))))
},
Kernel_core__AddNegation => {
kernel_core__pis(one_28, kernel_core__integer_equal(kernel_core__add(a1_4, kernel_core__multiply(Kernel_core__IntegerLiteral((-1)), a1_4)), Kernel_core__IntegerLiteral(0)))
},
Kernel_core__LessEqualReflexive => {
kernel_core__pis(one_28, kernel_core__less_equal(a1_4, a1_4))
},
Kernel_core__LessEqualTransitive => {
kernel_core__pis(three_37, kernel_core__arrow(kernel_core__less_equal(a3_16, b3_20), kernel_core__arrow(kernel_core__less_equal(b3_20, c3_24), kernel_core__less_equal(a3_16, c3_24))))
},
Kernel_core__LessEqualAntisymmetric => {
kernel_core__pis(two_32, kernel_core__arrow(kernel_core__less_equal(a2_8, b2_12), kernel_core__arrow(kernel_core__less_equal(b2_12, a2_8), kernel_core__integer_equal(a2_8, b2_12))))
},
Kernel_core__LessEqualTotal => {
kernel_core__pis([Kernel_core__Integer, Kernel_core__Integer, Kernel_core__Sort(0)], kernel_core__arrow(kernel_core__arrow(kernel_core__less_equal(a3_16, b3_20), c3_24), kernel_core__arrow(kernel_core__arrow(kernel_core__less_equal(kernel_core__add(b3_20, Kernel_core__IntegerLiteral(1)), a3_16), c3_24), c3_24)))
},
Kernel_core__LessEqualAdd => {
kernel_core__pis(three_37, kernel_core__arrow(kernel_core__less_equal(a3_16, b3_20), kernel_core__less_equal(kernel_core__add(a3_16, c3_24), kernel_core__add(b3_20, c3_24))))
},
Kernel_core__LessEqualMultiply => {
kernel_core__pis(three_37, kernel_core__arrow(kernel_core__less_equal(Kernel_core__IntegerLiteral(0), c3_24), kernel_core__arrow(kernel_core__less_equal(a3_16, b3_20), kernel_core__less_equal(kernel_core__multiply(c3_24, a3_16), kernel_core__multiply(c3_24, b3_20)))))
},
Kernel_core__LessEqualCancel => {
kernel_core__pis(three_37, kernel_core__arrow(kernel_core__less_equal(Kernel_core__IntegerLiteral(1), c3_24), kernel_core__arrow(kernel_core__less_equal(kernel_core__multiply(c3_24, a3_16), kernel_core__multiply(c3_24, b3_20)), kernel_core__less_equal(a3_16, b3_20))))
},
}
}

fn kernel_core__recursor_statement(_environment_1: Kernel_core__Environment, _inductive_3: Int, _motive_level_5: Int) -> Result[Kernel_core__Term, Kernel_core__KernelError] {
let entry_11: Kernel_core__InductiveEntry = (match kernel_core__inductive_entry(_environment_1, _inductive_3) {
Ok(local_15) => {
local_15
},
Err(local_19) => {
return Err(local_19)
},
});
let parameters_27: Int = len(entry_11.parameters);
let size_32: Int = entry_11.group_size;
let first_36: Int = entry_11.first;
mut binders_40: List[Kernel_core__Term] = entry_11.parameters;
for member_44 in (match core_collections__range(0, size_32) { ranged => range(ranged.start, ranged.end) }) {
mut binders_40.push(Kernel_core__Pi { domain: kernel_core__applied_to_variables(Kernel_core__Inductive((first_36 + member_44)), parameters_27, member_44), body: Kernel_core__Sort(_motive_level_5) })
};
mut cases_63: Int = 0;
for member_66 in (match core_collections__range(0, size_32) { ranged => range(ranged.start, ranged.end) }) {
let member_entry_70: Kernel_core__InductiveEntry = (match kernel_core__inductive_entry(_environment_1, (first_36 + member_66)) {
Ok(local_76) => {
local_76
},
Err(local_80) => {
return Err(local_80)
},
});
for index_88 in (match core_collections__range(0, len(member_entry_70.constructors)) { ranged => range(ranged.start, ranged.end) }) {
let constructor_94: Kernel_core__ConstructorEntry = member_entry_70.constructors[index_88];
let fields_100: Int = len(constructor_94.fields);
mut case_binders_105: List[Kernel_core__Term] = [];
for field_108 in (match core_collections__range(0, fields_100) { ranged => range(ranged.start, ranged.end) }) {
mut case_binders_105.push(kernel_core__lift(constructor_94.fields[field_108], (size_32 + cases_63), field_108))
};
mut hypotheses_125: Int = 0;
for field_128 in (match core_collections__range(0, fields_100) { ranged => range(ranged.start, ranged.end) }) {
let target_132: Int = constructor_94.recursive[field_128];
if (target_132 >= 0) {
mut case_binders_105.push(Kernel_core__Apply { function: Kernel_core__Variable((((hypotheses_125 + fields_100) + cases_63) + ((size_32 - 1) - target_132))), argument: Kernel_core__Variable((hypotheses_125 + ((fields_100 - 1) - field_128))) });
hypotheses_125 = (hypotheses_125 + 1);
}
};
let built_177: Kernel_core__Term = kernel_core__applied_to_variables(kernel_core__applied_to_variables(Kernel_core__Constructor { inductive: (first_36 + member_66), index: index_88 }, parameters_27, (((hypotheses_125 + fields_100) + cases_63) + size_32)), fields_100, hypotheses_125);
mut binders_40.push(kernel_core__pis(case_binders_105, Kernel_core__Apply { function: Kernel_core__Variable((((hypotheses_125 + fields_100) + cases_63) + ((size_32 - 1) - member_66))), argument: built_177 }));
cases_63 = (cases_63 + 1);
};
};
mut binders_40.push(kernel_core__applied_to_variables(Kernel_core__Inductive(_inductive_3), parameters_27, (cases_63 + size_32)));
Ok(kernel_core__pis(binders_40, Kernel_core__Apply { function: Kernel_core__Variable(((1 + cases_63) + ((size_32 - 1) - (_inductive_3 - first_36)))), argument: Kernel_core__Variable(0) }))
}

fn kernel_core__case_position(_environment_1: Kernel_core__Environment, _first_3: Int, _member_5: Int, _index_7: Int) -> Result[Int, Kernel_core__KernelError] {
mut position_13: Int = _index_7;
for earlier_16 in (match core_collections__range(0, _member_5) { ranged => range(ranged.start, ranged.end) }) {
let entry_20: Kernel_core__InductiveEntry = (match kernel_core__inductive_entry(_environment_1, (_first_3 + earlier_16)) {
Ok(local_26) => {
local_26
},
Err(local_30) => {
return Err(local_30)
},
});
position_13 = (position_13 + len(entry_20.constructors));
};
Ok(position_13)
}

fn kernel_core__case_count(_environment_1: Kernel_core__Environment, _first_3: Int, _size_5: Int) -> Result[Int, Kernel_core__KernelError] {
kernel_core__case_position(_environment_1, _first_3, _size_5, 0)
}

fn kernel_core__head_step(_environment_1: Kernel_core__Environment, _head_3: Kernel_core__Term, _arguments_7: List[Kernel_core__Term], _fuel_9: Int) -> Result[Option[Kernel_core__Term], Kernel_core__KernelError] {
let count_17: Int = len(_arguments_7);
match _head_3 {
Kernel_core__Lambda { body: body_22, .. } => {
if (count_17 == 0) {
return Ok(None)
};
Ok(Some(kernel_core__apply(kernel_core__instantiate(body_22, _arguments_7[0], 0), drop(_arguments_7, 1))))
},
Kernel_core__Constant(id_49) => {
let value_51: Option[Kernel_core__Term] = (match kernel_core__constant_value(_environment_1, id_49) {
Ok(local_55) => {
local_55
},
Err(local_59) => {
return Err(local_59)
},
});
match value_51 {
Some(unfolded_68) => {
Ok(Some(kernel_core__apply(unfolded_68, _arguments_7)))
},
None => {
Ok(None)
},
}
},
Kernel_core__Recursor { inductive: inductive_84, level: level_85 } => {
let entry_88: Kernel_core__InductiveEntry = (match kernel_core__inductive_entry(_environment_1, inductive_84) {
Ok(local_92) => {
local_92
},
Err(local_96) => {
return Err(local_96)
},
});
let parameters_104: Int = len(entry_88.parameters);
let cases_109: Int = (match kernel_core__case_count(_environment_1, entry_88.first, entry_88.group_size) {
Ok(local_116) => {
local_116
},
Err(local_120) => {
return Err(local_120)
},
});
let before_128: Int = ((parameters_104 + entry_88.group_size) + cases_109);
if (count_17 <= before_128) {
return Ok(None)
};
let major_146: Kernel_core__Term = (match kernel_core__weak_head(_environment_1, _arguments_7[before_128], _fuel_9) {
Ok(local_153) => {
local_153
},
Err(local_157) => {
return Err(local_157)
},
});
(major_head_165, major_arguments_166) := kernel_core__spine(major_146);
match major_head_165 {
Kernel_core__Constructor { inductive: built_172, index: index_173 } => {
let member_176: Int = (built_172 - entry_88.first);
if ((member_176 < 0) || (member_176 >= entry_88.group_size)) {
return Ok(None)
};
let constructor_197: Kernel_core__ConstructorEntry = (match kernel_core__constructor_entry(_environment_1, built_172, index_173) {
Ok(local_202) => {
local_202
},
Err(local_206) => {
return Err(local_206)
},
});
let fields_214: Int = len(constructor_197.fields);
if (!(len(major_arguments_166) == (parameters_104 + fields_214))) {
return Ok(None)
};
let position_233: Int = (match kernel_core__case_position(_environment_1, entry_88.first, member_176, index_173) {
Ok(local_240) => {
local_240
},
Err(local_244) => {
return Err(local_244)
},
});
mut result_252: Kernel_core__Term = _arguments_7[((parameters_104 + entry_88.group_size) + position_233)];
for field_262 in (match core_collections__range(0, fields_214) { ranged => range(ranged.start, ranged.end) }) {
result_252 = Kernel_core__Apply { function: result_252, argument: major_arguments_166[(parameters_104 + field_262)] };
};
let shared_279: List[Kernel_core__Term] = take(_arguments_7, before_128);
for field_284 in (match core_collections__range(0, fields_214) { ranged => range(ranged.start, ranged.end) }) {
let target_288: Int = constructor_197.recursive[field_284];
if (target_288 >= 0) {
let recursor_297: Kernel_core__Recursor = Kernel_core__Recursor { inductive: (entry_88.first + target_288), level: level_85 };
result_252 = Kernel_core__Apply { function: result_252, argument: Kernel_core__Apply { function: kernel_core__apply(recursor_297, shared_279), argument: major_arguments_166[(parameters_104 + field_284)] } };
}
};
Ok(Some(kernel_core__apply(result_252, drop(_arguments_7, (before_128 + 1)))))
},
_ => {
Ok(None)
},
}
},
Kernel_core__EqualRecursor { .. } => {
if (count_17 < 6) {
return Ok(None)
};
let proof_357: Kernel_core__Term = (match kernel_core__weak_head(_environment_1, _arguments_7[5], _fuel_9) {
Ok(local_364) => {
local_364
},
Err(local_368) => {
return Err(local_368)
},
});
(proof_head_376, _) := kernel_core__spine(proof_357);
match proof_head_376 {
Kernel_core__Reflexive(_) => {
Ok(Some(kernel_core__apply(_arguments_7[3], drop(_arguments_7, 6))))
},
_ => {
Ok(None)
},
}
},
Kernel_core__IntegerAdd => {
kernel_core__integer_step(_environment_1, _arguments_7, _fuel_9, true)
},
Kernel_core__IntegerMultiply => {
kernel_core__integer_step(_environment_1, _arguments_7, _fuel_9, false)
},
_ => {
Ok(None)
},
}
}

fn kernel_core__integer_step(_environment_1: Kernel_core__Environment, _arguments_5: List[Kernel_core__Term], _fuel_7: Int, _is_add_9: Bool) -> Result[Option[Kernel_core__Term], Kernel_core__KernelError] {
if (!(len(_arguments_5) == 2)) {
return Ok(None)
};
let left_29: Kernel_core__Term = (match kernel_core__weak_head(_environment_1, _arguments_5[0], _fuel_7) {
Ok(local_36) => {
local_36
},
Err(local_40) => {
return Err(local_40)
},
});
let right_48: Kernel_core__Term = (match kernel_core__weak_head(_environment_1, _arguments_5[1], _fuel_7) {
Ok(local_55) => {
local_55
},
Err(local_59) => {
return Err(local_59)
},
});
match left_29 {
Kernel_core__IntegerLiteral(a_68) => {
match right_48 {
Kernel_core__IntegerLiteral(b_71) => {
if _is_add_9 {
Ok(Some(Kernel_core__IntegerLiteral((a_68 + b_71))))
} else {
Ok(Some(Kernel_core__IntegerLiteral((a_68 * b_71))))
}
},
_ => {
Ok(None)
},
}
},
_ => {
Ok(None)
},
}
}

fn kernel_core__weak_head(_environment_1: Kernel_core__Environment, _term_3: Kernel_core__Term, _fuel_5: Int) -> Result[Kernel_core__Term, Kernel_core__KernelError] {
mut current_11: Kernel_core__Term = _term_3;
mut steps_14: Int = 0;
while (steps_14 < _fuel_5) {
steps_14 = (steps_14 + 1);
(head_25, arguments_26) := kernel_core__spine(current_11);
let next_31: Option[Kernel_core__Term] = (match kernel_core__head_step(_environment_1, head_25, arguments_26, (_fuel_5 - steps_14)) {
Ok(local_39) => {
local_39
},
Err(local_43) => {
return Err(local_43)
},
});
match next_31 {
Some(reduced_52) => {
current_11 = reduced_52;
},
None => {
return Ok(current_11)
},
}
};
Err(Kernel_core__OutOfFuel)
}

fn kernel_core__convertible(_environment_1: Kernel_core__Environment, _left_3: Kernel_core__Term, _right_5: Kernel_core__Term, _fuel_7: Int) -> Result[Bool, Kernel_core__KernelError] {
if (_left_3 == _right_5) {
return Ok(true)
};
if (_fuel_7 <= 0) {
return Err(Kernel_core__OutOfFuel)
};
let fuel_33: Int = (_fuel_7 - 1);
let left_38: Kernel_core__Term = (match kernel_core__weak_head(_environment_1, _left_3, fuel_33) {
Ok(local_43) => {
local_43
},
Err(local_47) => {
return Err(local_47)
},
});
let right_55: Kernel_core__Term = (match kernel_core__weak_head(_environment_1, _right_5, fuel_33) {
Ok(local_60) => {
local_60
},
Err(local_64) => {
return Err(local_64)
},
});
if (left_38 == right_55) {
return Ok(true)
};
match left_38 {
Kernel_core__Pi { domain: domain_83, body: body_84 } => {
match right_55 {
Kernel_core__Pi { domain: other_domain_88, body: other_body_89 } => {
let same_92: Bool = (match kernel_core__convertible(_environment_1, domain_83, other_domain_88, fuel_33) {
Ok(local_98) => {
local_98
},
Err(local_102) => {
return Err(local_102)
},
});
if (!same_92) {
return Ok(false)
};
kernel_core__convertible(_environment_1, body_84, other_body_89, fuel_33)
},
_ => {
Ok(false)
},
}
},
Kernel_core__Lambda { domain: domain_132, body: body_133 } => {
match right_55 {
Kernel_core__Lambda { domain: other_domain_137, body: other_body_138 } => {
let same_141: Bool = (match kernel_core__convertible(_environment_1, domain_132, other_domain_137, fuel_33) {
Ok(local_147) => {
local_147
},
Err(local_151) => {
return Err(local_151)
},
});
if (!same_141) {
return Ok(false)
};
kernel_core__convertible(_environment_1, body_133, other_body_138, fuel_33)
},
_ => {
kernel_core__convertible(_environment_1, body_133, Kernel_core__Apply { function: kernel_core__lift(right_55, 1, 0), argument: Kernel_core__Variable(0) }, fuel_33)
},
}
},
_ => {
match right_55 {
Kernel_core__Lambda { body: body_193, .. } => {
kernel_core__convertible(_environment_1, Kernel_core__Apply { function: kernel_core__lift(left_38, 1, 0), argument: Kernel_core__Variable(0) }, body_193, fuel_33)
},
_ => {
(left_head_210, left_arguments_211) := kernel_core__spine(left_38);
(right_head_216, right_arguments_217) := kernel_core__spine(right_55);
if ((!(left_head_210 == right_head_216)) || (!(len(left_arguments_211) == len(right_arguments_217)))) {
return Ok(false)
};
for position_240 in (match core_collections__range(0, len(left_arguments_211)) { ranged => range(ranged.start, ranged.end) }) {
let same_245: Bool = (match kernel_core__convertible(_environment_1, left_arguments_211[position_240], right_arguments_217[position_240], fuel_33) {
Ok(local_255) => {
local_255
},
Err(local_259) => {
return Err(local_259)
},
});
if (!same_245) {
return Ok(false)
}
};
Ok(true)
},
}
},
}
}

fn kernel_core__as_sort(_environment_1: Kernel_core__Environment, _term_3: Kernel_core__Term, _fuel_5: Int) -> Result[Int, Kernel_core__KernelError] {
let reduced_11: Kernel_core__Term = (match kernel_core__weak_head(_environment_1, _term_3, _fuel_5) {
Ok(local_16) => {
local_16
},
Err(local_20) => {
return Err(local_20)
},
});
match reduced_11 {
Kernel_core__Sort(level_29) => {
Ok(level_29)
},
_ => {
Err(Kernel_core__NotASort { found: reduced_11 })
},
}
}

fn kernel_core__sort_of(_environment_1: Kernel_core__Environment, _context_5: List[Kernel_core__Term], _term_7: Kernel_core__Term, _fuel_9: Int) -> Result[Core_numbers__Natural, Kernel_core__KernelError] {
let found_15: Kernel_core__Term = (match kernel_core__infer(_environment_1, _context_5, _term_7, _fuel_9) {
Ok(local_21) => {
local_21
},
Err(local_25) => {
return Err(local_25)
},
});
kernel_core__as_sort(_environment_1, found_15, _fuel_9)
}

fn kernel_core__level_checked(_level_1: Int, _statement_3: Kernel_core__Term) -> Result[Kernel_core__Term, Kernel_core__KernelError] {
if (_level_1 < 0) {
return Err(Kernel_core__NegativeLevel)
};
Ok(_statement_3)
}

fn kernel_core__infer(_environment_1: Kernel_core__Environment, _context_5: List[Kernel_core__Term], _term_7: Kernel_core__Term, _fuel_9: Int) -> Result[Kernel_core__Term, Kernel_core__KernelError] {
if (_fuel_9 <= 0) {
return Err(Kernel_core__OutOfFuel)
};
let fuel_25: Int = (_fuel_9 - 1);
match _term_7 {
Kernel_core__Sort(level_31) => {
kernel_core__level_checked(level_31, Kernel_core__Sort((level_31 + 1)))
},
Kernel_core__Variable(index_40) => {
if ((index_40 < 0) || (index_40 >= len(_context_5))) {
return Err(Kernel_core__UnboundVariable { index: index_40 })
};
Ok(kernel_core__lift(_context_5[((len(_context_5) - 1) - index_40)], (index_40 + 1), 0))
},
Kernel_core__Pi { domain: domain_75, body: body_76 } => {
let domain_level_79: Int = (match kernel_core__sort_of(_environment_1, _context_5, domain_75, fuel_25) {
Ok(local_85) => {
local_85
},
Err(local_89) => {
return Err(local_89)
},
});
let body_level_97: Int = (match kernel_core__sort_of(_environment_1, (_context_5 + [domain_75]), body_76, fuel_25) {
Ok(local_106) => {
local_106
},
Err(local_110) => {
return Err(local_110)
},
});
if (domain_level_79 >= body_level_97) {
Ok(Kernel_core__Sort(domain_level_79))
} else {
Ok(Kernel_core__Sort(body_level_97))
}
},
Kernel_core__Lambda { domain: domain_132, body: body_133 } => {
_ := (match kernel_core__sort_of(_environment_1, _context_5, domain_132, fuel_25) {
Ok(local_142) => {
local_142
},
Err(local_146) => {
return Err(local_146)
},
});
let body_type_154: Kernel_core__Term = (match kernel_core__infer(_environment_1, (_context_5 + [domain_132]), body_133, fuel_25) {
Ok(local_163) => {
local_163
},
Err(local_167) => {
return Err(local_167)
},
});
Ok(Kernel_core__Pi { domain: domain_132, body: body_type_154 })
},
Kernel_core__Apply { function: function_182, argument: argument_183 } => {
let function_type_186: Kernel_core__Term = (match kernel_core__infer(_environment_1, _context_5, function_182, fuel_25) {
Ok(local_192) => {
local_192
},
Err(local_196) => {
return Err(local_196)
},
});
let reduced_204: Kernel_core__Term = (match kernel_core__weak_head(_environment_1, function_type_186, fuel_25) {
Ok(local_209) => {
local_209
},
Err(local_213) => {
return Err(local_213)
},
});
match reduced_204 {
Kernel_core__Pi { domain: domain_222, body: body_223 } => {
match kernel_core__check(_environment_1, _context_5, argument_183, domain_222, fuel_25) {
Ok(local_232) => {
local_232
},
Err(local_236) => {
return Err(local_236)
},
};
Ok(kernel_core__instantiate(body_223, argument_183, 0))
},
_ => {
Err(Kernel_core__NotAFunction { found: reduced_204 })
},
}
},
Kernel_core__Constant(id_260) => {
kernel_core__constant_statement(_environment_1, id_260)
},
Kernel_core__Inductive(id_266) => {
let entry_268: Kernel_core__InductiveEntry = (match kernel_core__inductive_entry(_environment_1, id_266) {
Ok(local_272) => {
local_272
},
Err(local_276) => {
return Err(local_276)
},
});
Ok(entry_268.statement)
},
Kernel_core__Constructor { inductive: inductive_289, index: index_290 } => {
let entry_293: Kernel_core__ConstructorEntry = (match kernel_core__constructor_entry(_environment_1, inductive_289, index_290) {
Ok(local_298) => {
local_298
},
Err(local_302) => {
return Err(local_302)
},
});
Ok(entry_293.statement)
},
Kernel_core__Recursor { inductive: inductive_315, level: level_316 } => {
if (level_316 < 0) {
return Err(Kernel_core__NegativeLevel)
};
kernel_core__recursor_statement(_environment_1, inductive_315, level_316)
},
Kernel_core__Equal(level_335) => {
kernel_core__level_checked(level_335, kernel_core__pis([Kernel_core__Sort(level_335), Kernel_core__Variable(0), Kernel_core__Variable(1)], Kernel_core__Sort(level_335)))
},
Kernel_core__Reflexive(level_350) => {
kernel_core__level_checked(level_350, kernel_core__pis([Kernel_core__Sort(level_350), Kernel_core__Variable(0)], kernel_core__equal(level_350, Kernel_core__Variable(1), Kernel_core__Variable(0), Kernel_core__Variable(0))))
},
Kernel_core__EqualRecursor { level: level_369, motive_level: motive_level_370 } => {
if (motive_level_370 < 0) {
return Err(Kernel_core__NegativeLevel)
};
kernel_core__level_checked(level_369, kernel_core__pis([Kernel_core__Sort(level_369), Kernel_core__Variable(0), kernel_core__pis([Kernel_core__Variable(1), kernel_core__equal(level_369, Kernel_core__Variable(2), Kernel_core__Variable(1), Kernel_core__Variable(0))], Kernel_core__Sort(motive_level_370)), kernel_core__apply(Kernel_core__Variable(0), [Kernel_core__Variable(1), kernel_core__apply(Kernel_core__Reflexive(level_369), [Kernel_core__Variable(2), Kernel_core__Variable(1)])]), Kernel_core__Variable(3), kernel_core__equal(level_369, Kernel_core__Variable(4), Kernel_core__Variable(3), Kernel_core__Variable(0))], kernel_core__apply(Kernel_core__Variable(3), [Kernel_core__Variable(1), Kernel_core__Variable(0)])))
},
Kernel_core__Integer => {
Ok(Kernel_core__Sort(0))
},
Kernel_core__IntegerLiteral(_) => {
Ok(Kernel_core__Integer)
},
Kernel_core__IntegerAdd => {
Ok(kernel_core__pis([Kernel_core__Integer, Kernel_core__Integer], Kernel_core__Integer))
},
Kernel_core__IntegerMultiply => {
Ok(kernel_core__pis([Kernel_core__Integer, Kernel_core__Integer], Kernel_core__Integer))
},
Kernel_core__LessEqual => {
Ok(kernel_core__pis([Kernel_core__Integer, Kernel_core__Integer], Kernel_core__Sort(0)))
},
Kernel_core__LiteralLessEqual { left: left_478, right: right_479 } => {
if (left_478 > right_479) {
return Err(Kernel_core__FalseLiteralFact { left: left_478, right: right_479 })
};
Ok(kernel_core__less_equal(Kernel_core__IntegerLiteral(left_478), Kernel_core__IntegerLiteral(right_479)))
},
Kernel_core__LiteralNotLessEqual { left: left_503, right: right_504, level: level_505 } => {
if (left_503 <= right_504) {
return Err(Kernel_core__FalseLiteralFact { left: left_503, right: right_504 })
};
kernel_core__level_checked(level_505, kernel_core__pis([kernel_core__less_equal(Kernel_core__IntegerLiteral(left_503), Kernel_core__IntegerLiteral(right_504)), Kernel_core__Sort(level_505)], Kernel_core__Variable(0)))
},
Kernel_core__Axiom(axiom_536) => {
Ok(kernel_core__axiom_statement(axiom_536))
},
}
}

fn kernel_core__check(_environment_1: Kernel_core__Environment, _context_5: List[Kernel_core__Term], _term_7: Kernel_core__Term, _expected_9: Kernel_core__Term, _fuel_11: Int) -> Result[(), Kernel_core__KernelError] {
let found_17: Kernel_core__Term = (match kernel_core__infer(_environment_1, _context_5, _term_7, _fuel_11) {
Ok(local_23) => {
local_23
},
Err(local_27) => {
return Err(local_27)
},
});
let same_35: Bool = (match kernel_core__convertible(_environment_1, found_17, _expected_9, _fuel_11) {
Ok(local_41) => {
local_41
},
Err(local_45) => {
return Err(local_45)
},
});
if (!same_35) {
return Err(Kernel_core__Mismatch { term: _term_7, expected: _expected_9, found: found_17 })
};
Ok(())
}

fn kernel_core__prove(_environment_1: Kernel_core__Environment, _statement_3: Kernel_core__Term, _proof_5: Kernel_core__Term) -> Result[Kernel_core__Theorem, Kernel_core__KernelError] {
_ := (match kernel_core__sort_of(_environment_1, [], _statement_3, kernel_core__default_fuel()) {
Ok(local_17) => {
local_17
},
Err(local_21) => {
return Err(local_21)
},
});
match kernel_core__check(_environment_1, [], _proof_5, _statement_3, kernel_core__default_fuel()) {
Ok(local_35) => {
local_35
},
Err(local_39) => {
return Err(local_39)
},
};
Ok(Kernel_core__Theorem { statement: _statement_3, proof: _proof_5 })
}

fn kernel_core__define(_environment_1: Kernel_core__Environment, _statement_3: Kernel_core__Term, _value_5: Kernel_core__Term) -> Result[(Kernel_core__Environment, Core_numbers__Natural), Kernel_core__KernelError] {
_ := (match kernel_core__sort_of(_environment_1, [], _statement_3, kernel_core__default_fuel()) {
Ok(local_19) => {
local_19
},
Err(local_23) => {
return Err(local_23)
},
});
match kernel_core__check(_environment_1, [], _value_5, _statement_3, kernel_core__default_fuel()) {
Ok(local_37) => {
local_37
},
Err(local_41) => {
return Err(local_41)
},
};
let id_49: Int = len(_environment_1.constants);
Ok((Kernel_core__Environment { .._environment_1, constants: (_environment_1.constants + [Kernel_core__ConstantEntry { statement: _statement_3, value: Some(_value_5) }]) }, id_49))
}

fn kernel_core__ends_in_sort(_term_1: Kernel_core__Term) -> Bool {
match _term_1 {
Kernel_core__Sort(_) => {
true
},
Kernel_core__Pi { body: body_9, .. } => {
kernel_core__ends_in_sort(body_9)
},
_ => {
false
},
}
}

fn kernel_core__declare(_environment_1: Kernel_core__Environment, _statement_3: Kernel_core__Term) -> Result[(Kernel_core__Environment, Core_numbers__Natural), Kernel_core__KernelError] {
_ := (match kernel_core__sort_of(_environment_1, [], _statement_3, kernel_core__default_fuel()) {
Ok(local_17) => {
local_17
},
Err(local_21) => {
return Err(local_21)
},
});
if (!kernel_core__ends_in_sort(_statement_3)) {
return Err(Kernel_core__NotAType { statement: _statement_3 })
};
let id_41: Int = len(_environment_1.constants);
Ok((Kernel_core__Environment { .._environment_1, constants: (_environment_1.constants + [Kernel_core__ConstantEntry { statement: _statement_3, value: None }]) }, id_41))
}

fn kernel_core__mentions_from(_term_1: Kernel_core__Term, _first_3: Int) -> Bool {
match _term_1 {
Kernel_core__Inductive(id_7) => {
(id_7 >= _first_3)
},
Kernel_core__Constructor { inductive: inductive_13, .. } => {
(inductive_13 >= _first_3)
},
Kernel_core__Recursor { inductive: inductive_20, .. } => {
(inductive_20 >= _first_3)
},
Kernel_core__Pi { domain: domain_27, body: body_28 } => {
(kernel_core__mentions_from(domain_27, _first_3) || kernel_core__mentions_from(body_28, _first_3))
},
Kernel_core__Lambda { domain: domain_39, body: body_40 } => {
(kernel_core__mentions_from(domain_39, _first_3) || kernel_core__mentions_from(body_40, _first_3))
},
Kernel_core__Apply { function: function_51, argument: argument_52 } => {
(kernel_core__mentions_from(function_51, _first_3) || kernel_core__mentions_from(argument_52, _first_3))
},
_ => {
false
},
}
}

fn kernel_core__recursive_target(_field_1: Kernel_core__Term, _first_3: Int, _size_5: Int, _parameters_7: Int, _depth_9: Int) -> Int {
(head_12, arguments_13) := kernel_core__spine(_field_1);
match head_12 {
Kernel_core__Inductive(id_19) => {
if (((id_19 < _first_3) || (id_19 >= (_first_3 + _size_5))) || (!(len(arguments_13) == _parameters_7))) {
return (-1)
};
for position_43 in (match core_collections__range(0, _parameters_7) { ranged => range(ranged.start, ranged.end) }) {
if (!(arguments_13[position_43] == Kernel_core__Variable((((_depth_9 + _parameters_7) - 1) - position_43)))) {
return (-1)
}
};
(id_19 - _first_3)
},
_ => {
(-1)
},
}
}

fn kernel_core__add_inductives(_environment_1: Kernel_core__Environment, _group_3: Kernel_core__InductiveGroup) -> Result[(Kernel_core__Environment, Core_numbers__Natural), Kernel_core__KernelError] {
if (_group_3.level < 0) {
return Err(Kernel_core__NegativeLevel)
};
mut context_22: List[Kernel_core__Term] = [];
for parameter_25 in _group_3.parameters {
_ := (match kernel_core__sort_of(_environment_1, context_22, parameter_25, kernel_core__default_fuel()) {
Ok(local_34) => {
local_34
},
Err(local_38) => {
return Err(local_38)
},
});
mut context_22.push(parameter_25)
};
let first_51: Int = len(_environment_1.inductives);
let size_56: Int = len(_group_3.types);
let parameters_61: Int = len(_group_3.parameters);
let statement_66: Kernel_core__Term = kernel_core__pis(_group_3.parameters, Kernel_core__Sort(_group_3.level));
mut bare_74: List[Kernel_core__InductiveEntry] = [];
for member_77 in (match core_collections__range(0, size_56) { ranged => range(ranged.start, ranged.end) }) {
mut bare_74.push(Kernel_core__InductiveEntry { statement: statement_66, parameters: _group_3.parameters, first: first_51, group_size: size_56, constructors: [] })
};
let provisional_93: Kernel_core__Environment = Kernel_core__Environment { .._environment_1, inductives: (_environment_1.inductives + bare_74) };
mut entries_102: List[Kernel_core__InductiveEntry] = [];
for member_105 in (match core_collections__range(0, size_56) { ranged => range(ranged.start, ranged.end) }) {
let declaration_109: Kernel_core__InductiveDeclaration = _group_3.types[member_105];
mut constructors_115: List[Kernel_core__ConstructorEntry] = [];
for index_118 in (match core_collections__range(0, len(declaration_109.constructors)) { ranged => range(ranged.start, ranged.end) }) {
let fields_124: List[Kernel_core__Term] = declaration_109.constructors[index_118].fields;
mut field_context_131: List[Kernel_core__Term] = _group_3.parameters;
mut recursive_135: List[Int] = [];
for field_138 in (match core_collections__range(0, len(fields_124)) { ranged => range(ranged.start, ranged.end) }) {
let target_143: Int = kernel_core__recursive_target(fields_124[field_138], first_51, size_56, parameters_61, field_138);
if (target_143 < 0) {
if kernel_core__mentions_from(fields_124[field_138], first_51) {
return Err(Kernel_core__NotStrictlyPositive { member: member_105, constructor: index_118, field: field_138 })
};
let level_172: Int = (match kernel_core__sort_of(provisional_93, field_context_131, fields_124[field_138], kernel_core__default_fuel()) {
Ok(local_180) => {
local_180
},
Err(local_184) => {
return Err(local_184)
},
});
if (level_172 > _group_3.level) {
return Err(Kernel_core__FieldTooLarge { member: member_105, constructor: index_118, field: field_138 })
}
};
mut recursive_135.push(target_143);
mut field_context_131.push(fields_124[field_138])
};
mut constructors_115.push(Kernel_core__ConstructorEntry { statement: kernel_core__pis(field_context_131, kernel_core__applied_to_variables(Kernel_core__Inductive((first_51 + member_105)), parameters_61, len(fields_124))), fields: fields_124, recursive: recursive_135 })
};
mut entries_102.push(Kernel_core__InductiveEntry { statement: statement_66, parameters: _group_3.parameters, first: first_51, group_size: size_56, constructors: constructors_115 })
};
Ok((Kernel_core__Environment { .._environment_1, inductives: (_environment_1.inductives + entries_102) }, first_51))
}

lemma kernel_core__theorem_is_well_typed(environment_1: Kernel_core__Environment, statement_3: Kernel_core__Term, proof_5: Kernel_core__Term, theorem_7: Kernel_core__Theorem)
  requires (kernel_core__prove(environment_1, statement_3, proof_5) == Ok(theorem_7))
  ensures (((kernel_core__statement_of(theorem_7) == statement_3) && (kernel_core__sort_of(environment_1, [], statement_3, kernel_core__default_fuel()) is Ok)) && (kernel_core__check(environment_1, [], kernel_core__proof_of(theorem_7), statement_3, kernel_core__default_fuel()) is Ok))

lemma kernel_core__inferred_type_checks(environment_1: Kernel_core__Environment, context_5: List[Kernel_core__Term], term_7: Kernel_core__Term, found_9: Kernel_core__Term, fuel_11: Int)
  requires (kernel_core__infer(environment_1, context_5, term_7, fuel_11) == Ok(found_9))
  ensures (kernel_core__check(environment_1, context_5, term_7, found_9, fuel_11) is Ok)

lemma kernel_core__reduction_preserves_types(environment_1: Kernel_core__Environment, context_5: List[Kernel_core__Term], term_7: Kernel_core__Term, found_9: Kernel_core__Term, reduced_11: Kernel_core__Term, fuel_13: Int)
  requires ((kernel_core__infer(environment_1, context_5, term_7, fuel_13) == Ok(found_9)) && (kernel_core__weak_head(environment_1, term_7, fuel_13) == Ok(reduced_11)))
  ensures (kernel_core__check(environment_1, context_5, reduced_11, found_9, fuel_13) is Ok)

lemma kernel_core__reduction_is_conversion(environment_1: Kernel_core__Environment, term_3: Kernel_core__Term, reduced_5: Kernel_core__Term, fuel_7: Int)
  requires (kernel_core__weak_head(environment_1, term_3, fuel_7) == Ok(reduced_5))
  ensures (kernel_core__convertible(environment_1, term_3, reduced_5, fuel_7) == Ok(true))

lemma kernel_core__conversion_is_reflexive(environment_1: Kernel_core__Environment, term_3: Kernel_core__Term, fuel_5: Int)
  ensures (kernel_core__convertible(environment_1, term_3, term_3, fuel_5) == Ok(true))

lemma kernel_core__conversion_is_symmetric(environment_1: Kernel_core__Environment, left_3: Kernel_core__Term, right_5: Kernel_core__Term, fuel_7: Int)
  requires ((kernel_core__convertible(environment_1, left_3, right_5, fuel_7) is Ok) && (kernel_core__convertible(environment_1, right_5, left_3, fuel_7) is Ok))
  ensures (kernel_core__convertible(environment_1, left_3, right_5, fuel_7) == kernel_core__convertible(environment_1, right_5, left_3, fuel_7))

lemma kernel_core__define_keeps_constants(environment_1: Kernel_core__Environment, larger_3: Kernel_core__Environment, statement_5: Kernel_core__Term, value_7: Kernel_core__Term, added_9: Core_numbers__Natural, id_11: Core_numbers__Natural)
  requires ((id_11 < kernel_core__constant_count(environment_1)) && (kernel_core__define(environment_1, statement_5, value_7) == Ok((larger_3, added_9))))
  ensures ((kernel_core__constant_statement(larger_3, id_11) == kernel_core__constant_statement(environment_1, id_11)) && (kernel_core__constant_value(larger_3, id_11) == kernel_core__constant_value(environment_1, id_11)))

lemma kernel_core__define_adds_its_constant(environment_1: Kernel_core__Environment, larger_3: Kernel_core__Environment, statement_5: Kernel_core__Term, value_7: Kernel_core__Term, added_9: Core_numbers__Natural)
  requires (kernel_core__define(environment_1, statement_5, value_7) == Ok((larger_3, added_9)))
  ensures (((added_9 == kernel_core__constant_count(environment_1)) && (kernel_core__constant_statement(larger_3, added_9) == Ok(statement_5))) && (kernel_core__constant_value(larger_3, added_9) == Ok(Some(value_7))))

lemma kernel_core__declare_keeps_constants(environment_1: Kernel_core__Environment, larger_3: Kernel_core__Environment, statement_5: Kernel_core__Term, added_7: Core_numbers__Natural, id_9: Core_numbers__Natural)
  requires ((id_9 < kernel_core__constant_count(environment_1)) && (kernel_core__declare(environment_1, statement_5) == Ok((larger_3, added_7))))
  ensures ((kernel_core__constant_statement(larger_3, id_9) == kernel_core__constant_statement(environment_1, id_9)) && (kernel_core__constant_value(larger_3, id_9) == kernel_core__constant_value(environment_1, id_9)))

lemma kernel_core__add_inductives_keeps_constants(environment_1: Kernel_core__Environment, larger_3: Kernel_core__Environment, group_5: Kernel_core__InductiveGroup, first_7: Core_numbers__Natural, id_9: Core_numbers__Natural)
  requires ((id_9 < kernel_core__constant_count(environment_1)) && (kernel_core__add_inductives(environment_1, group_5) == Ok((larger_3, first_7))))
  ensures ((kernel_core__constant_statement(larger_3, id_9) == kernel_core__constant_statement(environment_1, id_9)) && (kernel_core__constant_value(larger_3, id_9) == kernel_core__constant_value(environment_1, id_9)))

lemma kernel_core__define_keeps_types(environment_1: Kernel_core__Environment, larger_3: Kernel_core__Environment, statement_5: Kernel_core__Term, value_7: Kernel_core__Term, added_9: Core_numbers__Natural, context_13: List[Kernel_core__Term], term_15: Kernel_core__Term, found_17: Kernel_core__Term, fuel_19: Int)
  requires ((kernel_core__define(environment_1, statement_5, value_7) == Ok((larger_3, added_9))) && (kernel_core__infer(environment_1, context_13, term_15, fuel_19) == Ok(found_17)))
  ensures (kernel_core__infer(larger_3, context_13, term_15, fuel_19) == Ok(found_17))

lemma kernel_core__axioms_are_propositions(axiom_1: Kernel_core__IntegerAxiom)
  ensures (kernel_core__sort_of(kernel_core__empty_environment(), [], kernel_core__axiom_statement(axiom_1), kernel_core__default_fuel()) == Ok(0))

lemma kernel_core__instantiate_undoes_lift(term_1: Kernel_core__Term, value_3: Kernel_core__Term)
  ensures (kernel_core__instantiate(kernel_core__lift(term_1, 1, 0), value_3, 0) == term_1)

fn library__type_of_types() -> Names__Named {
Names__Name("Type")
}

fn library__natural() -> Names__Named {
Names__Name("Natural")
}

fn library__list_of(_item_1: Names__Named) -> Names__Named {
names__call("List", [_item_1])
}

fn library__with_logic(_library_1: Names__Library) -> Result[Names__Library, Names__ProofError] {
mut library_7: Names__Library = (match names__with_inductive(_library_1, "False", [], 0, []) {
Ok(local_14) => {
local_14
},
Err(local_18) => {
return Err(local_18)
},
});
library_7 = (match names__with_inductive(library_7, "True", [], 0, [("trivial", [])]) {
Ok(local_36) => {
local_36
},
Err(local_40) => {
return Err(local_40)
},
});
library_7 = (match names__with_definition(library_7, "Not", names__implies(library__type_of_types(), library__type_of_types()), names__function_of([("p", library__type_of_types())], names__implies(Names__Name("p"), Names__Name("False")))) {
Ok(local_65) => {
local_65
},
Err(local_69) => {
return Err(local_69)
},
});
library_7 = (match names__with_inductive(library_7, "And", [("p", library__type_of_types()), ("q", library__type_of_types())], 0, [("both", [("left", Names__Name("p")), ("right", Names__Name("q"))])]) {
Ok(local_101) => {
local_101
},
Err(local_105) => {
return Err(local_105)
},
});
library_7 = (match names__with_inductive(library_7, "Or", [("p", library__type_of_types()), ("q", library__type_of_types())], 0, [("in_left", [("left", Names__Name("p"))]), ("in_right", [("right", Names__Name("q"))])]) {
Ok(local_140) => {
local_140
},
Err(local_144) => {
return Err(local_144)
},
});
names__with_inductive(library_7, "Exists", [("carrier", library__type_of_types()), ("predicate", names__implies(Names__Name("carrier"), library__type_of_types()))], 0, [("witnessed", [("value", Names__Name("carrier")), ("proof", names__call("predicate", [Names__Name("value")]))])])
}

fn library__with_equality(_library_1: Names__Library) -> Result[Names__Library, Names__ProofError] {
let carrier_7: (String, Names__Named) = ("carrier", library__type_of_types());
mut library_12: Names__Library = (match names__with_definition(_library_1, "equal_symmetric", names__for_all([carrier_7, ("a", Names__Name("carrier")), ("b", Names__Name("carrier"))], names__implies(names__equals(Names__Name("carrier"), Names__Name("a"), Names__Name("b")), names__equals(Names__Name("carrier"), Names__Name("b"), Names__Name("a")))), names__function_of([carrier_7, ("a", Names__Name("carrier")), ("b", Names__Name("carrier")), ("h", names__equals(Names__Name("carrier"), Names__Name("a"), Names__Name("b")))], names__call("Equal.recursor", [Names__Name("carrier"), Names__Name("a"), names__function_of([("c", Names__Name("carrier")), ("_", names__equals(Names__Name("carrier"), Names__Name("a"), Names__Name("c")))], names__equals(Names__Name("carrier"), Names__Name("c"), Names__Name("a"))), names__call("Reflexive", [Names__Name("carrier"), Names__Name("a")]), Names__Name("b"), Names__Name("h")]))) {
Ok(local_102) => {
local_102
},
Err(local_106) => {
return Err(local_106)
},
});
library_12 = (match names__with_definition(library_12, "equal_transitive", names__for_all([carrier_7, ("a", Names__Name("carrier")), ("b", Names__Name("carrier")), ("c", Names__Name("carrier"))], names__implies(names__equals(Names__Name("carrier"), Names__Name("a"), Names__Name("b")), names__implies(names__equals(Names__Name("carrier"), Names__Name("b"), Names__Name("c")), names__equals(Names__Name("carrier"), Names__Name("a"), Names__Name("c"))))), names__function_of([carrier_7, ("a", Names__Name("carrier")), ("b", Names__Name("carrier")), ("c", Names__Name("carrier")), ("first", names__equals(Names__Name("carrier"), Names__Name("a"), Names__Name("b"))), ("second", names__equals(Names__Name("carrier"), Names__Name("b"), Names__Name("c")))], names__call("Equal.recursor", [Names__Name("carrier"), Names__Name("b"), names__function_of([("d", Names__Name("carrier")), ("_", names__equals(Names__Name("carrier"), Names__Name("b"), Names__Name("d")))], names__equals(Names__Name("carrier"), Names__Name("a"), Names__Name("d"))), Names__Name("first"), Names__Name("c"), Names__Name("second")]))) {
Ok(local_224) => {
local_224
},
Err(local_228) => {
return Err(local_228)
},
});
names__with_definition(library_12, "equal_congruent", names__for_all([("domain", library__type_of_types()), ("codomain", library__type_of_types()), ("f", names__implies(Names__Name("domain"), Names__Name("codomain"))), ("a", Names__Name("domain")), ("b", Names__Name("domain"))], names__implies(names__equals(Names__Name("domain"), Names__Name("a"), Names__Name("b")), names__equals(Names__Name("codomain"), names__call("f", [Names__Name("a")]), names__call("f", [Names__Name("b")])))), names__function_of([("domain", library__type_of_types()), ("codomain", library__type_of_types()), ("f", names__implies(Names__Name("domain"), Names__Name("codomain"))), ("a", Names__Name("domain")), ("b", Names__Name("domain")), ("h", names__equals(Names__Name("domain"), Names__Name("a"), Names__Name("b")))], names__call("Equal.recursor", [Names__Name("domain"), Names__Name("a"), names__function_of([("c", Names__Name("domain")), ("_", names__equals(Names__Name("domain"), Names__Name("a"), Names__Name("c")))], names__equals(Names__Name("codomain"), names__call("f", [Names__Name("a")]), names__call("f", [Names__Name("c")]))), names__call("Reflexive", [Names__Name("codomain"), names__call("f", [Names__Name("a")])]), Names__Name("b"), Names__Name("h")])))
}

fn library__with_naturals(_library_1: Names__Library) -> Result[Names__Library, Names__ProofError] {
let library_7: Names__Library = (match names__with_inductive(_library_1, "Natural", [], 0, [("zero", []), ("successor", [("previous", library__natural())])]) {
Ok(local_23) => {
local_23
},
Err(local_27) => {
return Err(local_27)
},
});
names__with_definition(library_7, "Natural.add", names__implies(library__natural(), names__implies(library__natural(), library__natural())), names__function_of([("a", library__natural()), ("b", library__natural())], names__call("Natural.recursor", [names__function_of([("_", library__natural())], library__natural()), Names__Name("b"), names__function_of([("previous", library__natural()), ("sum", library__natural())], names__call("successor", [Names__Name("sum")])), Names__Name("a")])))
}

fn library__with_lists(_library_1: Names__Library) -> Result[Names__Library, Names__ProofError] {
let item_7: (String, Names__Named) = ("item", library__type_of_types());
let items_12: Names__Named = library__list_of(Names__Name("item"));
mut library_17: Names__Library = (match names__with_inductive(_library_1, "List", [item_7], 0, [("empty", []), ("prepend", [("head", Names__Name("item")), ("tail", items_12)])]) {
Ok(local_38) => {
local_38
},
Err(local_42) => {
return Err(local_42)
},
});
library_17 = (match names__with_definition(library_17, "List.append", names__for_all([item_7], names__implies(items_12, names__implies(items_12, items_12))), names__function_of([item_7, ("xs", items_12), ("ys", items_12)], names__call("List.recursor", [Names__Name("item"), names__function_of([("_", items_12)], items_12), Names__Name("ys"), names__function_of([("head", Names__Name("item")), ("tail", items_12), ("appended", items_12)], names__call("prepend", [Names__Name("item"), Names__Name("head"), Names__Name("appended")])), Names__Name("xs")]))) {
Ok(local_107) => {
local_107
},
Err(local_111) => {
return Err(local_111)
},
});
names__with_definition(library_17, "List.length", names__for_all([item_7], names__implies(items_12, library__natural())), names__function_of([item_7, ("xs", items_12)], names__call("List.recursor", [Names__Name("item"), names__function_of([("_", items_12)], library__natural()), Names__Name("zero"), names__function_of([("head", Names__Name("item")), ("tail", items_12), ("counted", library__natural())], names__call("successor", [Names__Name("counted")])), Names__Name("xs")])))
}

fn library__base_library() -> Result[Names__Library, Names__ProofError] {
let logic_5: Names__Library = (match library__with_logic(names__empty_library()) {
Ok(local_8) => {
local_8
},
Err(local_12) => {
return Err(local_12)
},
});
let equality_20: Names__Library = (match library__with_equality(logic_5) {
Ok(local_23) => {
local_23
},
Err(local_27) => {
return Err(local_27)
},
});
let naturals_35: Names__Library = (match library__with_naturals(equality_20) {
Ok(local_38) => {
local_38
},
Err(local_42) => {
return Err(local_42)
},
});
library__with_lists(naturals_35)
}

fn main__main() -> Int {
match library__base_library() {
Ok(library_3) => {
print(join(["base library: ", to_string(kernel_core__constant_count(library_3.environment)), " constants, ", to_string(kernel_core__inductive_count(library_3.environment)), " inductive types"], ""));
0
},
Err(error_23) => {
print(join([to_string(error_23.step), ": ", to_string(error_23.reason), " (", to_string(error_23.goal), ")"], ""));
1
},
}
}

type Names__Named =
  | Names__Name(String)
  | Names__Number(Int)
  | Names__Call { function: Names__Named, arguments: List[Names__Named] }
  | Names__ForAll { name: String, domain: Names__Named, body: Names__Named }
  | Names__Function { name: String, domain: Names__Named, body: Names__Named }
  | Names__Exactly(Kernel_core__Term)

type Names__Library = { environment: Kernel_core__Environment, table: Dict[String, Kernel_core__Term], constant_names: List[String], inductive_names: List[String], constructor_names: List[List[String]] }

type Names__ProofError = { step: String, goal: String, reason: String }

fn names__call(_function_1: String, _arguments_5: List[Names__Named]) -> Names__Named {
Names__Call { function: Names__Name(_function_1), arguments: _arguments_5 }
}

fn names__for_all(_binders_5: List[(String, Names__Named)], _body_7: Names__Named) -> Names__Named {
mut result_10: Names__Named = _body_7;
for binder_13 in reversed(_binders_5) {
result_10 = Names__ForAll { name: binder_13.0, domain: binder_13.1, body: result_10 };
};
result_10
}

fn names__function_of(_binders_5: List[(String, Names__Named)], _body_7: Names__Named) -> Names__Named {
mut result_10: Names__Named = _body_7;
for binder_13 in reversed(_binders_5) {
result_10 = Names__Function { name: binder_13.0, domain: binder_13.1, body: result_10 };
};
result_10
}

fn names__implies(_condition_1: Names__Named, _conclusion_3: Names__Named) -> Names__Named {
Names__ForAll { name: "_", domain: _condition_1, body: _conclusion_3 }
}

fn names__equals(_carrier_1: Names__Named, _left_3: Names__Named, _right_5: Names__Named) -> Names__Named {
names__call("Equal", [_carrier_1, _left_3, _right_5])
}

fn names__empty_library() -> Names__Library {
mut table_2: Dict[String, Kernel_core__Term] = dict([]);
mut table_2.insert("Type", Kernel_core__Sort(0));
mut table_2.insert("Equal", Kernel_core__Equal(0));
mut table_2.insert("Reflexive", Kernel_core__Reflexive(0));
mut table_2.insert("Equal.recursor", Kernel_core__EqualRecursor { level: 0, motive_level: 0 });
mut table_2.insert("Integer", Kernel_core__Integer);
mut table_2.insert("Integer.add", Kernel_core__IntegerAdd);
mut table_2.insert("Integer.multiply", Kernel_core__IntegerMultiply);
mut table_2.insert("Integer.less_equal", Kernel_core__LessEqual);
Names__Library { environment: kernel_core__empty_environment(), table: table_2, constant_names: [], inductive_names: [], constructor_names: [] }
}

fn names__resolve(_library_1: Names__Library, _scope_5: List[String], _named_7: Names__Named) -> Result[Kernel_core__Term, Names__ProofError] {
match _named_7 {
Names__Name(name_14) => {
for distance_16 in (match core_collections__range(0, len(_scope_5)) { ranged => range(ranged.start, ranged.end) }) {
if (_scope_5[((len(_scope_5) - 1) - distance_16)] == name_14) {
return Ok(Kernel_core__Variable(distance_16))
}
};
match get(_library_1.table, name_14) {
Some(term_44) => {
Ok(term_44)
},
None => {
Err(Names__ProofError { step: "resolve", goal: name_14, reason: join(["no `", to_string(name_14), "` is in scope"], "") })
},
}
},
Names__Number(value_66) => {
Ok(Kernel_core__IntegerLiteral(value_66))
},
Names__Call { function: function_72, arguments: arguments_73 } => {
mut result_76: Kernel_core__Term = (match names__resolve(_library_1, _scope_5, function_72) {
Ok(local_81) => {
local_81
},
Err(local_85) => {
return Err(local_85)
},
});
for argument_93 in arguments_73 {
let resolved_95: Kernel_core__Term = (match names__resolve(_library_1, _scope_5, argument_93) {
Ok(local_100) => {
local_100
},
Err(local_104) => {
return Err(local_104)
},
});
result_76 = Kernel_core__Apply { function: result_76, argument: resolved_95 };
};
Ok(result_76)
},
Names__ForAll { name: name_125, domain: domain_126, body: body_127 } => {
let resolved_domain_130: Kernel_core__Term = (match names__resolve(_library_1, _scope_5, domain_126) {
Ok(local_135) => {
local_135
},
Err(local_139) => {
return Err(local_139)
},
});
let resolved_body_147: Kernel_core__Term = (match names__resolve(_library_1, (_scope_5 + [name_125]), body_127) {
Ok(local_155) => {
local_155
},
Err(local_159) => {
return Err(local_159)
},
});
Ok(Kernel_core__Pi { domain: resolved_domain_130, body: resolved_body_147 })
},
Names__Function { name: name_174, domain: domain_175, body: body_176 } => {
let resolved_domain_179: Kernel_core__Term = (match names__resolve(_library_1, _scope_5, domain_175) {
Ok(local_184) => {
local_184
},
Err(local_188) => {
return Err(local_188)
},
});
let resolved_body_196: Kernel_core__Term = (match names__resolve(_library_1, (_scope_5 + [name_174]), body_176) {
Ok(local_204) => {
local_204
},
Err(local_208) => {
return Err(local_208)
},
});
Ok(Kernel_core__Lambda { domain: resolved_domain_179, body: resolved_body_196 })
},
Names__Exactly(term_223) => {
Ok(term_223)
},
}
}

fn names__explain(_library_1: Names__Library, _error_3: Kernel_core__KernelError) -> String {
match _error_3 {
Kernel_core__UnboundVariable { index: index_7 } => {
join(["the variable ", to_string(index_7), " is not bound"], "")
},
Kernel_core__UnknownConstant { id: id_17 } => {
join(["no constant ", to_string(id_17)], "")
},
Kernel_core__UnknownInductive { id: id_26 } => {
join(["no inductive type ", to_string(id_26)], "")
},
Kernel_core__UnknownConstructor { inductive: inductive_35, index: index_36 } => {
join(["the inductive type ", to_string(inductive_35), " has no constructor ", to_string(index_36)], "")
},
Kernel_core__NegativeLevel => {
"a universe level is negative"
},
Kernel_core__NotASort { found: found_52 } => {
join(["a type is expected, found a value of `", to_string(names__show(_library_1, [], found_52)), "`"], "")
},
Kernel_core__NotAFunction { found: found_65 } => {
join(["a function is expected, found a value of `", to_string(names__show(_library_1, [], found_65)), "`"], "")
},
Kernel_core__Mismatch { term: term_78, expected: expected_79, found: found_80 } => {
join(["`", to_string(names__show(_library_1, [], term_78)), "` is a `", to_string(names__show(_library_1, [], found_80)), "`, where a `", to_string(names__show(_library_1, [], expected_79)), "` is expected"], "")
},
Kernel_core__FalseLiteralFact { left: left_105, right: right_106 } => {
join(["the fact about ", to_string(left_105), " and ", to_string(right_106), " is false"], "")
},
Kernel_core__NotStrictlyPositive { member: member_119, constructor: constructor_120, field: field_121 } => {
join(["field ", to_string(field_121), " of constructor ", to_string(constructor_120), " of type ", to_string(member_119), " uses the type being defined inside another type"], "")
},
Kernel_core__FieldTooLarge { member: member_137, constructor: constructor_138, field: field_139 } => {
join(["field ", to_string(field_139), " of constructor ", to_string(constructor_138), " of type ", to_string(member_137), " is in a larger universe than its type"], "")
},
Kernel_core__NotAType { statement: statement_155 } => {
join(["`", to_string(names__show(_library_1, [], statement_155)), "` is not a type or a family of types"], "")
},
Kernel_core__OutOfFuel => {
"the check ran out of steps"
},
}
}

fn names__refused(_library_1: Names__Library, _step_3: String, _goal_5: String, _error_7: Kernel_core__KernelError) -> Names__ProofError {
Names__ProofError { step: _step_3, goal: _goal_5, reason: names__explain(_library_1, _error_7) }
}

fn names__name_at(_names_3: List[String], _index_5: Int, _kind_7: String) -> String {
if ((_index_5 >= 0) && (_index_5 < len(_names_3))) {
_names_3[_index_5]
} else {
join([to_string(_kind_7), to_string(_index_5)], "")
}
}

fn names__axiom_name(_axiom_1: Kernel_core__IntegerAxiom) -> String {
match _axiom_1 {
Kernel_core__AddAssociative => {
"add_associative"
},
Kernel_core__AddCommutative => {
"add_commutative"
},
Kernel_core__AddZero => {
"add_zero"
},
Kernel_core__MultiplyAssociative => {
"multiply_associative"
},
Kernel_core__MultiplyCommutative => {
"multiply_commutative"
},
Kernel_core__MultiplyOne => {
"multiply_one"
},
Kernel_core__MultiplyZero => {
"multiply_zero"
},
Kernel_core__Distributive => {
"distributive"
},
Kernel_core__AddNegation => {
"add_negation"
},
Kernel_core__LessEqualReflexive => {
"less_equal_reflexive"
},
Kernel_core__LessEqualTransitive => {
"less_equal_transitive"
},
Kernel_core__LessEqualAntisymmetric => {
"less_equal_antisymmetric"
},
Kernel_core__LessEqualTotal => {
"less_equal_total"
},
Kernel_core__LessEqualAdd => {
"less_equal_add"
},
Kernel_core__LessEqualMultiply => {
"less_equal_multiply"
},
Kernel_core__LessEqualCancel => {
"less_equal_cancel"
},
}
}

fn names__show(_library_1: Names__Library, _scope_5: List[String], _term_7: Kernel_core__Term) -> String {
match _term_7 {
Kernel_core__Sort(level_11) => {
if (level_11 == 0) {
"Type"
} else {
join(["Type", to_string(level_11)], "")
}
},
Kernel_core__Variable(index_26) => {
if ((index_26 >= 0) && (index_26 < len(_scope_5))) {
_scope_5[((len(_scope_5) - 1) - index_26)]
} else {
join(["#", to_string(index_26)], "")
}
},
Kernel_core__Pi { domain: domain_53, body: body_54 } => {
let name_57: String = join(["x", to_string(len(_scope_5))], "");
join(["(for all ", to_string(name_57), ": ", to_string(names__show(_library_1, _scope_5, domain_53)), ", ", to_string(names__show(_library_1, (_scope_5 + [name_57]), body_54)), ")"], "")
},
Kernel_core__Lambda { domain: domain_88, body: body_89 } => {
let name_92: String = join(["x", to_string(len(_scope_5))], "");
join(["((", to_string(name_92), ": ", to_string(names__show(_library_1, _scope_5, domain_88)), ") -> ", to_string(names__show(_library_1, (_scope_5 + [name_92]), body_89)), ")"], "")
},
Kernel_core__Apply { .. } => {
(head_125, arguments_126) := kernel_core__spine(_term_7);
mut shown_131: List[String] = [];
for argument_134 in arguments_126 {
mut shown_131.push(names__show(_library_1, _scope_5, argument_134))
};
match head_125 {
Kernel_core__Equal(_) => {
if (len(shown_131) == 3) {
join(["(", to_string(shown_131[1]), " == ", to_string(shown_131[2]), ")"], "")
} else {
join(["Equal(", to_string(join(shown_131, ", ")), ")"], "")
}
},
Kernel_core__IntegerAdd => {
if (len(shown_131) == 2) {
join(["(", to_string(shown_131[0]), " + ", to_string(shown_131[1]), ")"], "")
} else {
join(["Integer.add(", to_string(join(shown_131, ", ")), ")"], "")
}
},
Kernel_core__IntegerMultiply => {
if (len(shown_131) == 2) {
join(["(", to_string(shown_131[0]), " * ", to_string(shown_131[1]), ")"], "")
} else {
join(["Integer.multiply(", to_string(join(shown_131, ", ")), ")"], "")
}
},
Kernel_core__LessEqual => {
if (len(shown_131) == 2) {
join(["(", to_string(shown_131[0]), " <= ", to_string(shown_131[1]), ")"], "")
} else {
join(["Integer.less_equal(", to_string(join(shown_131, ", ")), ")"], "")
}
},
_ => {
join([to_string(names__show(_library_1, _scope_5, head_125)), "(", to_string(join(shown_131, ", ")), ")"], "")
},
}
},
Kernel_core__Constant(id_287) => {
names__name_at(_library_1.constant_names, id_287, "constant")
},
Kernel_core__Inductive(id_295) => {
names__name_at(_library_1.inductive_names, id_295, "inductive")
},
Kernel_core__Constructor { inductive: inductive_303, index: index_304 } => {
if ((inductive_303 >= 0) && (inductive_303 < len(_library_1.constructor_names))) {
names__name_at(_library_1.constructor_names[inductive_303], index_304, "constructor")
} else {
join(["constructor", to_string(inductive_303), ".", to_string(index_304)], "")
}
},
Kernel_core__Recursor { inductive: inductive_335, .. } => {
join([to_string(names__name_at(_library_1.inductive_names, inductive_335, "inductive")), ".recursor"], "")
},
Kernel_core__Equal(_) => {
"Equal"
},
Kernel_core__Reflexive(_) => {
"Reflexive"
},
Kernel_core__EqualRecursor { .. } => {
"Equal.recursor"
},
Kernel_core__Integer => {
"Integer"
},
Kernel_core__IntegerLiteral(value_364) => {
join([to_string(value_364)], "")
},
Kernel_core__IntegerAdd => {
"Integer.add"
},
Kernel_core__IntegerMultiply => {
"Integer.multiply"
},
Kernel_core__LessEqual => {
"Integer.less_equal"
},
Kernel_core__LiteralLessEqual { left: left_383, right: right_384 } => {
join(["literal_less_equal(", to_string(left_383), ", ", to_string(right_384), ")"], "")
},
Kernel_core__LiteralNotLessEqual { left: left_397, right: right_398, .. } => {
join(["literal_not_less_equal(", to_string(left_397), ", ", to_string(right_398), ")"], "")
},
Kernel_core__Axiom(axiom_411) => {
names__axiom_name(axiom_411)
},
}
}

fn names__with_definition(_library_1: Names__Library, _name_3: String, _statement_5: Names__Named, _value_7: Names__Named) -> Result[Names__Library, Names__ProofError] {
let statement_13: Kernel_core__Term = (match names__resolve(_library_1, [], _statement_5) {
Ok(local_18) => {
local_18
},
Err(local_22) => {
return Err(local_22)
},
});
let value_30: Kernel_core__Term = (match names__resolve(_library_1, [], _value_7) {
Ok(local_35) => {
local_35
},
Err(local_39) => {
return Err(local_39)
},
});
names__with_constant(_library_1, _name_3, statement_13, value_30)
}

fn names__with_constant(_library_1: Names__Library, _name_3: String, _statement_5: Kernel_core__Term, _value_7: Kernel_core__Term) -> Result[Names__Library, Names__ProofError] {
match kernel_core__define(_library_1.environment, _statement_5, _value_7) {
Ok(defined_18) => {
mut table_20: Dict[String, Kernel_core__Term] = _library_1.table;
mut table_20.insert(_name_3, Kernel_core__Constant(defined_18.1));
Ok(Names__Library { .._library_1, environment: defined_18.0, table: table_20, constant_names: (_library_1.constant_names + [_name_3]) })
},
Err(error_45) => {
Err(names__refused(_library_1, join(["define ", to_string(_name_3)], ""), names__show(_library_1, [], _statement_5), error_45))
},
}
}

fn names__with_declaration(_library_1: Names__Library, _name_3: String, _statement_5: Names__Named) -> Result[Names__Library, Names__ProofError] {
let statement_11: Kernel_core__Term = (match names__resolve(_library_1, [], _statement_5) {
Ok(local_16) => {
local_16
},
Err(local_20) => {
return Err(local_20)
},
});
match kernel_core__declare(_library_1.environment, statement_11) {
Ok(declared_32) => {
mut table_34: Dict[String, Kernel_core__Term] = _library_1.table;
mut table_34.insert(_name_3, Kernel_core__Constant(declared_32.1));
Ok(Names__Library { .._library_1, environment: declared_32.0, table: table_34, constant_names: (_library_1.constant_names + [_name_3]) })
},
Err(error_59) => {
Err(names__refused(_library_1, join(["declare ", to_string(_name_3)], ""), names__show(_library_1, [], statement_11), error_59))
},
}
}

fn names__with_inductive(_library_1: Names__Library, _name_3: String, _parameters_9: List[(String, Names__Named)], _level_11: Core_numbers__Natural, _constructors_21: List[(String, List[(String, Names__Named)])]) -> Result[Names__Library, Names__ProofError] {
let id_27: Int = len(_library_1.inductive_names);
mut table_32: Dict[String, Kernel_core__Term] = _library_1.table;
mut table_32.insert(_name_3, Kernel_core__Inductive(id_27));
mut table_32.insert(join([to_string(_name_3), ".recursor"], ""), Kernel_core__Recursor { inductive: id_27, level: 0 });
mut constructor_names_54: List[String] = [];
for index_57 in (match core_collections__range(0, len(_constructors_21)) { ranged => range(ranged.start, ranged.end) }) {
mut table_32.insert(_constructors_21[index_57].0, Kernel_core__Constructor { inductive: id_27, index: index_57 });
mut constructor_names_54.push(_constructors_21[index_57].0)
};
let named_81: Names__Library = Names__Library { .._library_1, table: table_32, inductive_names: (_library_1.inductive_names + [_name_3]), constructor_names: (_library_1.constructor_names + [constructor_names_54]) };
mut visible_97: List[String] = [];
mut parameters_100: List[Kernel_core__Term] = [];
for parameter_103 in _parameters_9 {
let resolved_105: Kernel_core__Term = (match names__resolve(named_81, visible_97, parameter_103.1) {
Ok(local_111) => {
local_111
},
Err(local_115) => {
return Err(local_115)
},
});
mut parameters_100.push(resolved_105);
mut visible_97.push(parameter_103.0)
};
mut constructors_133: List[Kernel_core__ConstructorDeclaration] = [];
for constructor_136 in _constructors_21 {
mut field_scope_138: List[String] = visible_97;
mut fields_141: List[Kernel_core__Term] = [];
for field_144 in constructor_136.1 {
let resolved_147: Kernel_core__Term = (match names__resolve(named_81, field_scope_138, field_144.1) {
Ok(local_153) => {
local_153
},
Err(local_157) => {
return Err(local_157)
},
});
mut fields_141.push(resolved_147);
mut field_scope_138.push(field_144.0)
};
mut constructors_133.push(Kernel_core__ConstructorDeclaration { fields: fields_141 })
};
let group_182: Kernel_core__InductiveGroup = Kernel_core__InductiveGroup { parameters: parameters_100, level: _level_11, types: [Kernel_core__InductiveDeclaration { constructors: constructors_133 }] };
match kernel_core__add_inductives(_library_1.environment, group_182) {
Ok(added_196) => {
Ok(Names__Library { ..named_81, environment: added_196.0 })
},
Err(error_205) => {
Err(names__refused(named_81, join(["add the inductive type ", to_string(_name_3)], ""), _name_3, error_205))
},
}
}
