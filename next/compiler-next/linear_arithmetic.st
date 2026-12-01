//! Linear integer arithmetic: our own procedure, which decides the easy cases and builds the kernel term from the integer axioms. An equality is proven by bringing both sides to one normal form; an inequality by a combination of the hypotheses with whole coefficients, found by eliminating the variables one at a time. Untrusted: `kernel_core` checks the term.

use kernel_core.{
  Term,
  Variable,
  Reflexive,
  Integer,
  IntegerLiteral,
  IntegerAdd,
  IntegerMultiply,
  LessEqual,
  LiteralLessEqual,
  LiteralNotLessEqual,
  Axiom,
  AddAssociative,
  MultiplyCommutative,
  LessEqualAntisymmetric,
  LessEqualAdd,
  LessEqualMultiply,
  LessEqualCancel,
  spine,
  apply,
  lift,
  add,
  multiply,
  less_equal,
}
use kernel_names.{Library, ProofError, Goal, failed, refused_goal}
use kernel_rewrite.{normalize, equality_sides}

/// A whole multiple of an atom: a term the procedure doesn't look inside, numbered in the order met.
type LinearTerm = { atom: Natural, coefficient: Int }

/// A sum of multiples of atoms, by rising atom and with no zero coefficient, and a constant.
type Linear = { terms: List[LinearTerm], constant: Int }

/// The lemmas of the base library the procedure builds its terms from.
type Tools = {
  symmetric: Term,
  transitive: Term,
  add_congruent: Term,
  multiply_congruent: Term,
  add_left_commute: Term,
  add_same: Term,
  drop_zero: Term,
  scale_step: Term,
  zero_multiply: Term,
  as_term: Term,
  add_both: Term,
  rewritten: Term,
  equal_gives: Term,
}

/// A hypothesis `left <= right` with its proof.
type Bound = { proof: Term, left: Term, right: Term }

/// `form >= 0`, as the sum of the hypotheses and the goal's opposite, each taken `combination` times.
type Constraint = { form: Linear, combination: List[Int] }

fn tool(
  library: Library,
  name: String,
  goal: Goal,
) -> Result[Term, ProofError] {
  match library.table.get(name) {
    Some(term) => term,
    None => failed(
      library,
      step: "arithmetic",
      goal,
      reason: f"the library has no `{name}`",
    ),
  }
}

fn tools_of(library: Library, goal: Goal) -> Result[Tools, ProofError] {
  symmetric := tool(library, name: "equal_symmetric", goal)!
  transitive := tool(library, name: "equal_transitive", goal)!
  add_congruent := tool(library, name: "Integer.add_congruent", goal)!
  multiply_congruent := tool(library, name: "Integer.multiply_congruent", goal)!
  add_left_commute := tool(library, name: "Integer.add_left_commute", goal)!
  add_same := tool(library, name: "Integer.add_same", goal)!
  drop_zero := tool(library, name: "Integer.drop_zero", goal)!
  scale_step := tool(library, name: "Integer.scale_step", goal)!
  zero_multiply := tool(library, name: "Integer.zero_multiply", goal)!
  as_term := tool(library, name: "Integer.as_term", goal)!
  add_both := tool(library, name: "Integer.less_equal_add_both", goal)!
  rewritten := tool(library, name: "Integer.less_equal_rewritten", goal)!
  equal_gives := tool(library, name: "Integer.equal_gives_less_equal", goal)!
  Tools {
    symmetric,
    transitive,
    add_congruent,
    multiply_congruent,
    add_left_commute,
    add_same,
    drop_zero,
    scale_step,
    zero_multiply,
    as_term,
    add_both,
    rewritten,
    equal_gives,
  }
}

fn literal(_value: Int) -> Term {
  IntegerLiteral(_value)
}

fn same(_term: Term) -> Term {
  apply(function: Reflexive(0), arguments: [Integer, _term])
}

/// `first: a == b` and `second: b == c` give `a == c`.
fn joined(tools: Tools, a, b, c, first, second: Term) -> Term {
  apply(
    function: tools.transitive,
    arguments: [Integer, a, b, c, first, second],
  )
}

/// The term a form stands for: `k1 * x1 + (k2 * x2 + (… + constant))`.
fn rendered(form: Linear, atoms: List[Term]) -> Term {
  mut result := literal(form.constant)
  for term in form.terms.reversed() {
    result = add(
      left: multiply(left: literal(term.coefficient), right: atoms[term.atom]),
      right: result,
    )
  }
  result
}

fn rest_of(_form: Linear) -> Linear {
  Linear { terms: _form.terms.drop(1), constant: _form.constant }
}

fn with_first(term: LinearTerm, form: Linear) -> Linear {
  Linear { terms: [term] + form.terms, constant: form.constant }
}

/// The sum of two forms, and the proof that the sum of their terms equals its term.
fn merged(
  tools: Tools,
  atoms: List[Term],
  left, right: Linear,
) -> (Linear, Term) {
  left_term := rendered(form: left, atoms)
  right_term := rendered(form: right, atoms)
  if left.terms.len() == 0 && right.terms.len() == 0 {
    return (
      Linear { terms: [], constant: left.constant + right.constant },
      same(add(left: left_term, right: right_term)),
    )
  }
  take_right := left.terms.len() == 0
    || right.terms.len() > 0 && right.terms[0].atom < left.terms[0].atom
  if take_right {
    first := right.terms[0]
    head := multiply(left: literal(first.coefficient), right: atoms[first.atom])
    tail := rendered(form: rest_of(right), atoms)
    (inner, inner_proof) := merged(tools, atoms, left, right: rest_of(right))
    inner_term := rendered(form: inner, atoms)
    proof := joined(
      tools,
      a: add(left: left_term, right: right_term),
      b: add(left: head, right: add(left: left_term, right: tail)),
      c: add(left: head, right: inner_term),
      first: apply(
        function: tools.add_left_commute,
        arguments: [left_term, head, tail],
      ),
      second: apply(
        function: tools.add_congruent,
        arguments: [
          head,
          head,
          add(left: left_term, right: tail),
          inner_term,
          same(head),
          inner_proof,
        ],
      ),
    )
    return (with_first(term: first, form: inner), proof)
  }
  first := left.terms[0]
  head := multiply(left: literal(first.coefficient), right: atoms[first.atom])
  tail := rendered(form: rest_of(left), atoms)
  take_left := right.terms.len() == 0 || first.atom < right.terms[0].atom
  if take_left {
    (inner, inner_proof) := merged(tools, atoms, left: rest_of(left), right)
    inner_term := rendered(form: inner, atoms)
    proof := joined(
      tools,
      a: add(left: left_term, right: right_term),
      b: add(left: head, right: add(left: tail, right: right_term)),
      c: add(left: head, right: inner_term),
      first: apply(
        function: Axiom(AddAssociative),
        arguments: [head, tail, right_term],
      ),
      second: apply(
        function: tools.add_congruent,
        arguments: [
          head,
          head,
          add(left: tail, right: right_term),
          inner_term,
          same(head),
          inner_proof,
        ],
      ),
    )
    return (with_first(term: first, form: inner), proof)
  }
  other := right.terms[0]
  atom := atoms[first.atom]
  other_tail := rendered(form: rest_of(right), atoms)
  (inner, inner_proof) := merged(
    tools,
    atoms,
    left: rest_of(left),
    right: rest_of(right),
  )
  inner_term := rendered(form: inner, atoms)
  coefficient := first.coefficient + other.coefficient
  both := multiply(left: literal(coefficient), right: atom)
  proof := joined(
    tools,
    a: add(left: left_term, right: right_term),
    b: add(left: both, right: add(left: tail, right: other_tail)),
    c: add(left: both, right: inner_term),
    first: apply(
      function: tools.add_same,
      arguments: [
        literal(first.coefficient),
        literal(other.coefficient),
        atom,
        tail,
        other_tail,
      ],
    ),
    second: apply(
      function: tools.add_congruent,
      arguments: [
        both,
        both,
        add(left: tail, right: other_tail),
        inner_term,
        same(both),
        inner_proof,
      ],
    ),
  )
  if coefficient != 0 {
    return (
      with_first(
        term: LinearTerm { atom: first.atom, coefficient },
        form: inner,
      ),
      proof,
    )
  }
  (
    inner,
    joined(
      tools,
      a: add(left: left_term, right: right_term),
      b: add(left: both, right: inner_term),
      c: inner_term,
      first: proof,
      second: apply(function: tools.drop_zero, arguments: [atom, inner_term]),
    ),
  )
}

/// A form times `factor`, and the proof that `factor` times its term equals the product's term.
fn scaled(
  tools: Tools,
  atoms: List[Term],
  factor: Int,
  form: Linear,
) -> (Linear, Term) {
  term := rendered(form, atoms)
  if factor == 0 {
    return (
      Linear { terms: [], constant: 0 },
      apply(function: tools.zero_multiply, arguments: [term]),
    )
  }
  if form.terms.len() == 0 {
    return (
      Linear { terms: [], constant: factor * form.constant },
      same(multiply(left: literal(factor), right: term)),
    )
  }
  first := form.terms[0]
  atom := atoms[first.atom]
  tail := rendered(form: rest_of(form), atoms)
  (inner, inner_proof) := scaled(tools, atoms, factor, form: rest_of(form))
  inner_term := rendered(form: inner, atoms)
  head := multiply(left: literal(factor * first.coefficient), right: atom)
  proof := joined(
    tools,
    a: multiply(left: literal(factor), right: term),
    b: add(left: head, right: multiply(left: literal(factor), right: tail)),
    c: add(left: head, right: inner_term),
    first: apply(
      function: tools.scale_step,
      arguments: [literal(factor), literal(first.coefficient), atom, tail],
    ),
    second: apply(
      function: tools.add_congruent,
      arguments: [
        head,
        head,
        multiply(left: literal(factor), right: tail),
        inner_term,
        same(head),
        inner_proof,
      ],
    ),
  )
  (
    with_first(
      term: LinearTerm {
        atom: first.atom,
        coefficient: factor * first.coefficient,
      },
      form: inner,
    ),
    proof,
  )
}

/// The form of an atom: once itself.
fn atom_form(
  tools: Tools,
  term: Term,
  mut atoms: List[Term],
) -> (Linear, Term) {
  mut position := -1
  for index in 0..atoms.len() {
    if atoms[index] == term {
      position = index
    }
  }
  if position < 0 {
    position = atoms.len()
    mut atoms.push(term)
  }
  (
    Linear {
      terms: [LinearTerm { atom: position, coefficient: 1 }],
      constant: 0,
    },
    apply(function: tools.as_term, arguments: [term]),
  )
}

/// The form of an integer term, and the proof that the term equals the form's term. Sums, products by a constant and literals are looked inside; every other term is an atom, added to `atoms` when new.
fn normalized(
  tools: Tools,
  term: Term,
  mut atoms: List[Term],
) -> (Linear, Term) {
  (head, arguments) := spine(term)
  match head {
    IntegerLiteral(value) => (
      Linear { terms: [], constant: value },
      same(term),
    ),
    IntegerAdd => {
      if arguments.len() != 2 {
        return atom_form(tools, term, mut atoms)
      }
      (left, left_proof) := normalized(tools, term: arguments[0], mut atoms)
      (right, right_proof) := normalized(tools, term: arguments[1], mut atoms)
      (sum, sum_proof) := merged(tools, atoms, left, right)
      left_term := rendered(form: left, atoms)
      right_term := rendered(form: right, atoms)
      (
        sum,
        joined(
          tools,
          a: term,
          b: add(left: left_term, right: right_term),
          c: rendered(form: sum, atoms),
          first: apply(
            function: tools.add_congruent,
            arguments: [
              arguments[0],
              left_term,
              arguments[1],
              right_term,
              left_proof,
              right_proof,
            ],
          ),
          second: sum_proof,
        ),
      )
    },
    IntegerMultiply => {
      if arguments.len() != 2 {
        return atom_form(tools, term, mut atoms)
      }
      (left, left_proof) := normalized(tools, term: arguments[0], mut atoms)
      (right, right_proof) := normalized(tools, term: arguments[1], mut atoms)
      left_term := rendered(form: left, atoms)
      right_term := rendered(form: right, atoms)
      if left.terms.len() == 0 {
        (product, product_proof) := scaled(
          tools,
          atoms,
          factor: left.constant,
          form: right,
        )
        return (
          product,
          joined(
            tools,
            a: term,
            b: multiply(left: left_term, right: right_term),
            c: rendered(form: product, atoms),
            first: apply(
              function: tools.multiply_congruent,
              arguments: [
                arguments[0],
                left_term,
                arguments[1],
                right_term,
                left_proof,
                right_proof,
              ],
            ),
            second: product_proof,
          ),
        )
      }
      if right.terms.len() == 0 {
        (product, product_proof) := scaled(
          tools,
          atoms,
          factor: right.constant,
          form: left,
        )
        swapped := multiply(left: arguments[1], right: arguments[0])
        return (
          product,
          joined(
            tools,
            a: term,
            b: swapped,
            c: rendered(form: product, atoms),
            first: apply(
              function: Axiom(MultiplyCommutative),
              arguments: [arguments[0], arguments[1]],
            ),
            second: joined(
              tools,
              a: swapped,
              b: multiply(left: right_term, right: left_term),
              c: rendered(form: product, atoms),
              first: apply(
                function: tools.multiply_congruent,
                arguments: [
                  arguments[1],
                  right_term,
                  arguments[0],
                  left_term,
                  right_proof,
                  left_proof,
                ],
              ),
              second: product_proof,
            ),
          ),
        )
      }
      atom_form(tools, term, mut atoms)
    },
    _ => atom_form(tools, term, mut atoms),
  }
}

/// The proof of `left == right`, when both have one form.
fn ring_equal(
  tools: Tools,
  left, right: Term,
  mut atoms: List[Term],
) -> Option[Term] {
  (left_, left_proof) := normalized(tools, term: left, mut atoms)
  (right_, right_proof) := normalized(tools, term: right, mut atoms)
  if left_ != right_ {
    return None
  }
  middle := rendered(form: left_, atoms)
  joined(
    tools,
    a: left,
    b: middle,
    c: right,
    first: left_proof,
    second: apply(
      function: tools.symmetric,
      arguments: [Integer, right, middle, right_proof],
    ),
  )
}

fn coefficient_of(form: Linear, atom: Int) -> Int {
  for term in form.terms {
    if term.atom == atom {
      return term.coefficient
    }
  }
  0
}

/// `first` taken `first_times` and `second` taken `second_times`, added.
fn combined(
  tools: Tools,
  atoms: List[Term],
  first: Constraint,
  first_times: Int,
  second: Constraint,
  second_times: Int,
) -> Constraint {
  (left, _) := scaled(tools, atoms, factor: first_times, form: first.form)
  (right, _) := scaled(tools, atoms, factor: second_times, form: second.form)
  (form, _) := merged(tools, atoms, left, right)
  mut combination: List[Int] = []
  for index in 0..first.combination.len() {
    mut combination.push(
      first_times * first.combination[index]
        + second_times * second.combination[index],
    )
  }
  Constraint { form, combination }
}

/// A combination of the constraints whose form is a negative constant, found by eliminating each atom between the constraints where it counts positively and those where it counts negatively.
fn refutation(
  tools: Tools,
  atoms: List[Term],
  constraints: List[Constraint],
) -> Option[Constraint] {
  mut current := constraints
  for atom in 0..atoms.len() {
    mut next: List[Constraint] = []
    mut positive: List[Constraint] = []
    mut negative: List[Constraint] = []
    for constraint in current {
      coefficient := coefficient_of(form: constraint.form, atom)
      if coefficient == 0 {
        mut next.push(constraint)
      } else if coefficient > 0 {
        mut positive.push(constraint)
      } else {
        mut negative.push(constraint)
      }
    }
    for upper in positive {
      for lower in negative {
        mut next.push(
          combined(
            tools,
            atoms,
            first: upper,
            first_times: 0 - coefficient_of(form: lower.form, atom),
            second: lower,
            second_times: coefficient_of(form: upper.form, atom),
          ),
        )
      }
    }
    if next.len() > 400 {
      return None
    }
    current = next
  }
  for constraint in current {
    if constraint.form.constant < 0 {
      return constraint
    }
  }
  None
}

fn unit_combination(size, position: Int) -> List[Int] {
  mut combination: List[Int] = []
  for index in 0..size {
    if index == position {
      mut combination.push(1)
    } else {
      mut combination.push(0)
    }
  }
  combination
}

/// The proof of `left <= right` from `bounds`: whole multiples of the bounds, added, give `factor * left <= factor * right` up to equal forms, and the factor is cancelled. When the bounds contradict each other, the proof goes through a false fact about two literals.
fn bounded(
  library: Library,
  goal: Goal,
  tools: Tools,
  bounds: List[Bound],
  left, right: Term,
  mut atoms: List[Term],
) -> Result[Term, ProofError] {
  (left_, _) := normalized(tools, term: left, mut atoms)
  (right_, _) := normalized(tools, term: right, mut atoms)
  mut forms: List[Linear] = []
  for bound in bounds {
    (lower, _) := normalized(tools, term: bound.left, mut atoms)
    (upper, _) := normalized(tools, term: bound.right, mut atoms)
    (negated, _) := scaled(tools, atoms, factor: -1, form: lower)
    (difference, _) := merged(tools, atoms, left: upper, right: negated)
    mut forms.push(difference)
  }
  size := bounds.len() + 1
  mut constraints: List[Constraint] = []
  for index in 0..bounds.len() {
    mut constraints.push(
      Constraint {
        form: forms[index],
        combination: unit_combination(size, position: index),
      },
    )
  }
  (negated_right, _) := scaled(tools, atoms, factor: -1, form: right_)
  (opposite, _) := merged(tools, atoms, left: left_, right: negated_right)
  mut constraints.push(
    Constraint {
      form: Linear { terms: opposite.terms, constant: opposite.constant - 1 },
      combination: unit_combination(size, position: bounds.len()),
    },
  )
  match refutation(tools, atoms, constraints) {
    Some(found) => {
      factor := found.combination[bounds.len()]
      slack := if factor > 0 {
        0 - found.form.constant - factor
      } else {
        0
      }
      if slack < 0 {
        return failed(
          library,
          step: "arithmetic",
          goal,
          reason: "the goal follows only by rounding to whole numbers, which this procedure doesn't do",
        )
      }
      mut lower_sum := literal(0)
      mut upper_sum := literal(slack)
      mut proof := LiteralLessEqual { left: 0, right: slack }
      for index in 0..bounds.len() {
        times := found.combination[index]
        if times > 0 {
          bound := bounds[index]
          lower := multiply(left: literal(times), right: bound.left)
          upper := multiply(left: literal(times), right: bound.right)
          multiple := apply(
            function: Axiom(LessEqualMultiply),
            arguments: [
              bound.left,
              bound.right,
              literal(times),
              LiteralLessEqual { left: 0, right: times },
              bound.proof,
            ],
          )
          proof = apply(
            function: tools.add_both,
            arguments: [lower, upper, lower_sum, upper_sum, multiple, proof],
          )
          lower_sum = add(left: lower, right: lower_sum)
          upper_sum = add(left: upper, right: upper_sum)
        }
      }
      if factor > 0 {
        shift := add(
          left: multiply(left: literal(factor), right: left),
          right: multiply(left: literal(-1), right: lower_sum),
        )
        shifted := apply(
          function: Axiom(LessEqualAdd),
          arguments: [lower_sum, upper_sum, shift, proof],
        )
        scaled_left := multiply(left: literal(factor), right: left)
        scaled_right := multiply(left: literal(factor), right)
        match ring_equal(
          tools,
          left: scaled_left,
          right: add(left: lower_sum, right: shift),
          mut atoms,
        ) {
          Some(left_equal) => match ring_equal(
            tools,
            left: scaled_right,
            right: add(left: upper_sum, right: shift),
            mut atoms,
          ) {
            Some(right_equal) => apply(
              function: Axiom(LessEqualCancel),
              arguments: [
                left,
                right,
                literal(factor),
                LiteralLessEqual { left: 1, right: factor },
                apply(
                  function: tools.rewritten,
                  arguments: [
                    add(left: lower_sum, right: shift),
                    scaled_left,
                    add(left: upper_sum, right: shift),
                    scaled_right,
                    left_equal,
                    right_equal,
                    shifted,
                  ],
                ),
              ],
            ),
            None => failed(
              library,
              step: "arithmetic",
              goal,
              reason: "the combination found doesn't add up",
            ),
          },
          None => failed(
            library,
            step: "arithmetic",
            goal,
            reason: "the combination found doesn't add up",
          ),
        }
      } else {
        shift := multiply(left: literal(-1), right: lower_sum)
        shifted := apply(
          function: Axiom(LessEqualAdd),
          arguments: [lower_sum, upper_sum, shift, proof],
        )
        zero := literal(0)
        negative := literal(found.form.constant)
        match ring_equal(
          tools,
          left: zero,
          right: add(left: lower_sum, right: shift),
          mut atoms,
        ) {
          Some(left_equal) => match ring_equal(
            tools,
            left: negative,
            right: add(left: upper_sum, right: shift),
            mut atoms,
          ) {
            Some(right_equal) => apply(
              function: LiteralNotLessEqual {
                left: 0,
                right: found.form.constant,
                level: 0,
              },
              arguments: [
                apply(
                  function: tools.rewritten,
                  arguments: [
                    add(left: lower_sum, right: shift),
                    zero,
                    add(left: upper_sum, right: shift),
                    negative,
                    left_equal,
                    right_equal,
                    shifted,
                  ],
                ),
                less_equal(left, right),
              ],
            ),
            None => failed(
              library,
              step: "arithmetic",
              goal,
              reason: "the combination found doesn't add up",
            ),
          },
          None => failed(
            library,
            step: "arithmetic",
            goal,
            reason: "the combination found doesn't add up",
          ),
        }
      }
    },
    None => failed(
      library,
      step: "arithmetic",
      goal,
      reason: "no combination of the hypotheses gives the goal",
    ),
  }
}

/// The proof of `goal`, a linear equality or inequality over the integers that follows from the goal's linear hypotheses.
pub fn linear(library: Library, goal: Goal) -> Result[Term, ProofError] {
  environment := library.environment
  tools := tools_of(library, goal)!
  statement := normalize(
    environment,
    term: goal.statement,
    fuel: 1000,
  ) except error {
    return refused_goal(library, step: "arithmetic", goal, error)
  }
  size := goal.context.len()
  mut bounds: List[Bound] = []
  for index in 0..size {
    hypothesis := normalize(
      environment,
      term: lift(term: goal.context[index], amount: size - index, cutoff: 0),
      fuel: 1000,
    ) except error {
      return refused_goal(library, step: "arithmetic", goal, error)
    }
    proof := Variable(size - 1 - index)
    (head, arguments) := spine(hypothesis)
    if head == LessEqual && arguments.len() == 2 {
      mut bounds.push(Bound { proof, left: arguments[0], right: arguments[1] })
    }
    match equality_sides(hypothesis) {
      Some(sides) => {
        if sides.0 == Integer {
          mut bounds.push(
            Bound {
              proof: apply(
                function: tools.equal_gives,
                arguments: [sides.1, sides.2, proof],
              ),
              left: sides.1,
              right: sides.2,
            },
          )
          mut bounds.push(
            Bound {
              proof: apply(
                function: tools.equal_gives,
                arguments: [
                  sides.2,
                  sides.1,
                  apply(
                    function: tools.symmetric,
                    arguments: [Integer, sides.1, sides.2, proof],
                  ),
                ],
              ),
              left: sides.2,
              right: sides.1,
            },
          )
        }
      },
      None => {},
    }
  }
  mut atoms: List[Term] = []
  (head, arguments) := spine(statement)
  if head == LessEqual && arguments.len() == 2 {
    return bounded(
      library,
      goal,
      tools,
      bounds,
      left: arguments[0],
      right: arguments[1],
      mut atoms,
    )
  }
  match equality_sides(statement) {
    Some(sides) => {
      if sides.0 != Integer {
        return failed(
          library,
          step: "arithmetic",
          goal,
          reason: "the goal is not about integers",
        )
      }
      match ring_equal(tools, left: sides.1, right: sides.2, mut atoms) {
        Some(proof) => proof,
        None => {
          below := bounded(
            library,
            goal,
            tools,
            bounds,
            left: sides.1,
            right: sides.2,
            mut atoms,
          )!
          above := bounded(
            library,
            goal,
            tools,
            bounds,
            left: sides.2,
            right: sides.1,
            mut atoms,
          )!
          apply(
            function: Axiom(LessEqualAntisymmetric),
            arguments: [sides.1, sides.2, below, above],
          )
        },
      }
    },
    None => failed(
      library,
      step: "arithmetic",
      goal,
      reason: "the goal is not a linear equality or inequality",
    ),
  }
}
