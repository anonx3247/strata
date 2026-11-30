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
use names.{Library, ProofError, Goal, failed, refused_goal}
use rewrite.{normalize, equality_sides}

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

fn tool(_library: Library, _name: String, _goal: Goal) -> Result[Term, ProofError] {
  match _library.table.get(_name) {
    Some(term) => Ok(term),
    None => Err(failed(_library, "arithmetic", _goal, f"the library has no `{_name}`")),
  }
}

fn tools_of(_library: Library, _goal: Goal) -> Result[Tools, ProofError] {
  symmetric := tool(_library, "equal_symmetric", _goal)!
  transitive := tool(_library, "equal_transitive", _goal)!
  add_congruent := tool(_library, "Integer.add_congruent", _goal)!
  multiply_congruent := tool(_library, "Integer.multiply_congruent", _goal)!
  add_left_commute := tool(_library, "Integer.add_left_commute", _goal)!
  add_same := tool(_library, "Integer.add_same", _goal)!
  drop_zero := tool(_library, "Integer.drop_zero", _goal)!
  scale_step := tool(_library, "Integer.scale_step", _goal)!
  zero_multiply := tool(_library, "Integer.zero_multiply", _goal)!
  as_term := tool(_library, "Integer.as_term", _goal)!
  add_both := tool(_library, "Integer.less_equal_add_both", _goal)!
  rewritten := tool(_library, "Integer.less_equal_rewritten", _goal)!
  equal_gives := tool(_library, "Integer.equal_gives_less_equal", _goal)!
  Ok(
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
    },
  )
}

fn literal(_value: Int) -> Term {
  IntegerLiteral(_value)
}

fn same(_term: Term) -> Term {
  apply(Reflexive(0), [Integer, _term])
}

/// `first: a == b` and `second: b == c` give `a == c`.
fn joined(_tools: Tools, _a: Term, _b: Term, _c: Term, _first: Term, _second: Term) -> Term {
  apply(_tools.transitive, [Integer, _a, _b, _c, _first, _second])
}

/// The term a form stands for: `k1 * x1 + (k2 * x2 + (… + constant))`.
fn rendered(_form: Linear, _atoms: List[Term]) -> Term {
  mut result := literal(_form.constant)
  for term in _form.terms.reversed() {
    result = add(multiply(literal(term.coefficient), _atoms[term.atom]), result)
  }
  result
}

fn rest_of(_form: Linear) -> Linear {
  Linear { terms: _form.terms.drop(1), constant: _form.constant }
}

fn with_first(_term: LinearTerm, _form: Linear) -> Linear {
  Linear { terms: [_term] + _form.terms, constant: _form.constant }
}

/// The sum of two forms, and the proof that the sum of their terms equals its term.
fn merged(_tools: Tools, _atoms: List[Term], _left: Linear, _right: Linear) -> (Linear, Term) {
  left_term := rendered(_left, _atoms)
  right_term := rendered(_right, _atoms)
  if _left.terms.len() == 0 && _right.terms.len() == 0 {
    return (Linear { terms: [], constant: _left.constant + _right.constant }, same(add(left_term, right_term)))
  }
  take_right := _left.terms.len() == 0 || (_right.terms.len() > 0 && _right.terms[0].atom < _left.terms[0].atom)
  if take_right {
    first := _right.terms[0]
    head := multiply(literal(first.coefficient), _atoms[first.atom])
    tail := rendered(rest_of(_right), _atoms)
    (inner, inner_proof) := merged(_tools, _atoms, _left, rest_of(_right))
    inner_term := rendered(inner, _atoms)
    proof := joined(
      _tools,
      add(left_term, right_term),
      add(head, add(left_term, tail)),
      add(head, inner_term),
      apply(_tools.add_left_commute, [left_term, head, tail]),
      apply(_tools.add_congruent, [head, head, add(left_term, tail), inner_term, same(head), inner_proof]),
    )
    return (with_first(first, inner), proof)
  }
  first := _left.terms[0]
  head := multiply(literal(first.coefficient), _atoms[first.atom])
  tail := rendered(rest_of(_left), _atoms)
  take_left := _right.terms.len() == 0 || first.atom < _right.terms[0].atom
  if take_left {
    (inner, inner_proof) := merged(_tools, _atoms, rest_of(_left), _right)
    inner_term := rendered(inner, _atoms)
    proof := joined(
      _tools,
      add(left_term, right_term),
      add(head, add(tail, right_term)),
      add(head, inner_term),
      apply(Axiom(AddAssociative), [head, tail, right_term]),
      apply(_tools.add_congruent, [head, head, add(tail, right_term), inner_term, same(head), inner_proof]),
    )
    return (with_first(first, inner), proof)
  }
  other := _right.terms[0]
  atom := _atoms[first.atom]
  other_tail := rendered(rest_of(_right), _atoms)
  (inner, inner_proof) := merged(_tools, _atoms, rest_of(_left), rest_of(_right))
  inner_term := rendered(inner, _atoms)
  coefficient := first.coefficient + other.coefficient
  both := multiply(literal(coefficient), atom)
  proof := joined(
    _tools,
    add(left_term, right_term),
    add(both, add(tail, other_tail)),
    add(both, inner_term),
    apply(_tools.add_same, [literal(first.coefficient), literal(other.coefficient), atom, tail, other_tail]),
    apply(_tools.add_congruent, [both, both, add(tail, other_tail), inner_term, same(both), inner_proof]),
  )
  if coefficient != 0 {
    return (with_first(LinearTerm { atom: first.atom, coefficient }, inner), proof)
  }
  (
    inner,
    joined(
      _tools,
      add(left_term, right_term),
      add(both, inner_term),
      inner_term,
      proof,
      apply(_tools.drop_zero, [atom, inner_term]),
    ),
  )
}

/// A form times `factor`, and the proof that `factor` times its term equals the product's term.
fn scaled(_tools: Tools, _atoms: List[Term], _factor: Int, _form: Linear) -> (Linear, Term) {
  term := rendered(_form, _atoms)
  if _factor == 0 {
    return (Linear { terms: [], constant: 0 }, apply(_tools.zero_multiply, [term]))
  }
  if _form.terms.len() == 0 {
    return (
      Linear { terms: [], constant: _factor * _form.constant },
      same(multiply(literal(_factor), term)),
    )
  }
  first := _form.terms[0]
  atom := _atoms[first.atom]
  tail := rendered(rest_of(_form), _atoms)
  (inner, inner_proof) := scaled(_tools, _atoms, _factor, rest_of(_form))
  inner_term := rendered(inner, _atoms)
  head := multiply(literal(_factor * first.coefficient), atom)
  proof := joined(
    _tools,
    multiply(literal(_factor), term),
    add(head, multiply(literal(_factor), tail)),
    add(head, inner_term),
    apply(_tools.scale_step, [literal(_factor), literal(first.coefficient), atom, tail]),
    apply(
      _tools.add_congruent,
      [head, head, multiply(literal(_factor), tail), inner_term, same(head), inner_proof],
    ),
  )
  (with_first(LinearTerm { atom: first.atom, coefficient: _factor * first.coefficient }, inner), proof)
}

/// The form of an atom: once itself.
fn atom_form(_tools: Tools, _term: Term, mut atoms: List[Term]) -> (Linear, Term) {
  mut position := -1
  for index in 0..atoms.len() {
    if atoms[index] == _term {
      position = index
    }
  }
  if position < 0 {
    position = atoms.len()
    mut atoms.push(_term)
  }
  (
    Linear { terms: [LinearTerm { atom: position, coefficient: 1 }], constant: 0 },
    apply(_tools.as_term, [_term]),
  )
}

/// The form of an integer term, and the proof that the term equals the form's term. Sums, products by a constant and literals are looked inside; every other term is an atom, added to `atoms` when new.
fn normalized(_tools: Tools, _term: Term, mut atoms: List[Term]) -> (Linear, Term) {
  (head, arguments) := spine(_term)
  match head {
    IntegerLiteral(value) => (Linear { terms: [], constant: value }, same(_term)),
    IntegerAdd => {
      if arguments.len() != 2 {
        return atom_form(_tools, _term, mut atoms)
      }
      (left, left_proof) := normalized(_tools, arguments[0], mut atoms)
      (right, right_proof) := normalized(_tools, arguments[1], mut atoms)
      (sum, sum_proof) := merged(_tools, atoms, left, right)
      left_term := rendered(left, atoms)
      right_term := rendered(right, atoms)
      (
        sum,
        joined(
          _tools,
          _term,
          add(left_term, right_term),
          rendered(sum, atoms),
          apply(
            _tools.add_congruent,
            [arguments[0], left_term, arguments[1], right_term, left_proof, right_proof],
          ),
          sum_proof,
        ),
      )
    },
    IntegerMultiply => {
      if arguments.len() != 2 {
        return atom_form(_tools, _term, mut atoms)
      }
      (left, left_proof) := normalized(_tools, arguments[0], mut atoms)
      (right, right_proof) := normalized(_tools, arguments[1], mut atoms)
      left_term := rendered(left, atoms)
      right_term := rendered(right, atoms)
      if left.terms.len() == 0 {
        (product, product_proof) := scaled(_tools, atoms, left.constant, right)
        return (
          product,
          joined(
            _tools,
            _term,
            multiply(left_term, right_term),
            rendered(product, atoms),
            apply(
              _tools.multiply_congruent,
              [arguments[0], left_term, arguments[1], right_term, left_proof, right_proof],
            ),
            product_proof,
          ),
        )
      }
      if right.terms.len() == 0 {
        (product, product_proof) := scaled(_tools, atoms, right.constant, left)
        swapped := multiply(arguments[1], arguments[0])
        return (
          product,
          joined(
            _tools,
            _term,
            swapped,
            rendered(product, atoms),
            apply(Axiom(MultiplyCommutative), [arguments[0], arguments[1]]),
            joined(
              _tools,
              swapped,
              multiply(right_term, left_term),
              rendered(product, atoms),
              apply(
                _tools.multiply_congruent,
                [arguments[1], right_term, arguments[0], left_term, right_proof, left_proof],
              ),
              product_proof,
            ),
          ),
        )
      }
      atom_form(_tools, _term, mut atoms)
    },
    _ => atom_form(_tools, _term, mut atoms),
  }
}

/// The proof of `left == right`, when both have one form.
fn ring_equal(_tools: Tools, _left: Term, _right: Term, mut atoms: List[Term]) -> Option[Term] {
  (left, left_proof) := normalized(_tools, _left, mut atoms)
  (right, right_proof) := normalized(_tools, _right, mut atoms)
  if left != right {
    return None
  }
  middle := rendered(left, atoms)
  Some(
    joined(
      _tools,
      _left,
      middle,
      _right,
      left_proof,
      apply(_tools.symmetric, [Integer, _right, middle, right_proof]),
    ),
  )
}

fn coefficient_of(_form: Linear, _atom: Int) -> Int {
  for term in _form.terms {
    if term.atom == _atom {
      return term.coefficient
    }
  }
  0
}

/// `first` taken `first_times` and `second` taken `second_times`, added.
fn combined(_tools: Tools, _atoms: List[Term], _first: Constraint, _first_times: Int, _second: Constraint, _second_times: Int) -> Constraint {
  (left, _) := scaled(_tools, _atoms, _first_times, _first.form)
  (right, _) := scaled(_tools, _atoms, _second_times, _second.form)
  (form, _) := merged(_tools, _atoms, left, right)
  mut combination: List[Int] = []
  for index in 0.._first.combination.len() {
    mut combination.push(_first_times * _first.combination[index] + _second_times * _second.combination[index])
  }
  Constraint { form, combination }
}

/// A combination of the constraints whose form is a negative constant, found by eliminating each atom between the constraints where it counts positively and those where it counts negatively.
fn refutation(_tools: Tools, _atoms: List[Term], _constraints: List[Constraint]) -> Option[Constraint] {
  mut current := _constraints
  for atom in 0.._atoms.len() {
    mut next: List[Constraint] = []
    mut positive: List[Constraint] = []
    mut negative: List[Constraint] = []
    for constraint in current {
      coefficient := coefficient_of(constraint.form, atom)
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
            _tools,
            _atoms,
            upper,
            0 - coefficient_of(lower.form, atom),
            lower,
            coefficient_of(upper.form, atom),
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
      return Some(constraint)
    }
  }
  None
}

fn unit_combination(_size: Int, _position: Int) -> List[Int] {
  mut combination: List[Int] = []
  for index in 0.._size {
    if index == _position {
      mut combination.push(1)
    } else {
      mut combination.push(0)
    }
  }
  combination
}

/// The proof of `left <= right` from `bounds`: whole multiples of the bounds, added, give `factor * left <= factor * right` up to equal forms, and the factor is cancelled. When the bounds contradict each other, the proof goes through a false fact about two literals.
fn bounded(_library: Library, _goal: Goal, _tools: Tools, _bounds: List[Bound], _left: Term, _right: Term, mut atoms: List[Term]) -> Result[Term, ProofError] {
  (left, _) := normalized(_tools, _left, mut atoms)
  (right, _) := normalized(_tools, _right, mut atoms)
  mut forms: List[Linear] = []
  for bound in _bounds {
    (lower, _) := normalized(_tools, bound.left, mut atoms)
    (upper, _) := normalized(_tools, bound.right, mut atoms)
    (negated, _) := scaled(_tools, atoms, -1, lower)
    (difference, _) := merged(_tools, atoms, upper, negated)
    mut forms.push(difference)
  }
  size := _bounds.len() + 1
  mut constraints: List[Constraint] = []
  for index in 0.._bounds.len() {
    mut constraints.push(Constraint { form: forms[index], combination: unit_combination(size, index) })
  }
  (negated_right, _) := scaled(_tools, atoms, -1, right)
  (opposite, _) := merged(_tools, atoms, left, negated_right)
  mut constraints.push(
    Constraint {
      form: Linear { terms: opposite.terms, constant: opposite.constant - 1 },
      combination: unit_combination(size, _bounds.len()),
    },
  )
  match refutation(_tools, atoms, constraints) {
    Some(found) => {
      factor := found.combination[_bounds.len()]
      slack := if factor > 0 {
        0 - found.form.constant - factor
      } else {
        0
      }
      if slack < 0 {
        return Err(failed(_library, "arithmetic", _goal, "the goal follows only by rounding to whole numbers, which this procedure doesn't do"))
      }
      mut lower_sum := literal(0)
      mut upper_sum := literal(slack)
      mut proof := LiteralLessEqual { left: 0, right: slack }
      for index in 0.._bounds.len() {
        times := found.combination[index]
        if times > 0 {
          bound := _bounds[index]
          lower := multiply(literal(times), bound.left)
          upper := multiply(literal(times), bound.right)
          multiple := apply(
            Axiom(LessEqualMultiply),
            [bound.left, bound.right, literal(times), LiteralLessEqual { left: 0, right: times }, bound.proof],
          )
          proof = apply(_tools.add_both, [lower, upper, lower_sum, upper_sum, multiple, proof])
          lower_sum = add(lower, lower_sum)
          upper_sum = add(upper, upper_sum)
        }
      }
      if factor > 0 {
        shift := add(multiply(literal(factor), _left), multiply(literal(-1), lower_sum))
        shifted := apply(Axiom(LessEqualAdd), [lower_sum, upper_sum, shift, proof])
        scaled_left := multiply(literal(factor), _left)
        scaled_right := multiply(literal(factor), _right)
        match ring_equal(_tools, scaled_left, add(lower_sum, shift), mut atoms) {
          Some(left_equal) => match ring_equal(_tools, scaled_right, add(upper_sum, shift), mut atoms) {
            Some(right_equal) => Ok(
              apply(
                Axiom(LessEqualCancel),
                [
                  _left,
                  _right,
                  literal(factor),
                  LiteralLessEqual { left: 1, right: factor },
                  apply(
                    _tools.rewritten,
                    [add(lower_sum, shift), scaled_left, add(upper_sum, shift), scaled_right, left_equal, right_equal, shifted],
                  ),
                ],
              ),
            ),
            None => Err(failed(_library, "arithmetic", _goal, "the combination found doesn't add up")),
          },
          None => Err(failed(_library, "arithmetic", _goal, "the combination found doesn't add up")),
        }
      } else {
        shift := multiply(literal(-1), lower_sum)
        shifted := apply(Axiom(LessEqualAdd), [lower_sum, upper_sum, shift, proof])
        zero := literal(0)
        negative := literal(found.form.constant)
        match ring_equal(_tools, zero, add(lower_sum, shift), mut atoms) {
          Some(left_equal) => match ring_equal(_tools, negative, add(upper_sum, shift), mut atoms) {
            Some(right_equal) => Ok(
              apply(
                LiteralNotLessEqual { left: 0, right: found.form.constant, level: 0 },
                [
                  apply(
                    _tools.rewritten,
                    [add(lower_sum, shift), zero, add(upper_sum, shift), negative, left_equal, right_equal, shifted],
                  ),
                  less_equal(_left, _right),
                ],
              ),
            ),
            None => Err(failed(_library, "arithmetic", _goal, "the combination found doesn't add up")),
          },
          None => Err(failed(_library, "arithmetic", _goal, "the combination found doesn't add up")),
        }
      }
    },
    None => Err(failed(_library, "arithmetic", _goal, "no combination of the hypotheses gives the goal")),
  }
}

/// The proof of `goal`, a linear equality or inequality over the integers that follows from the goal's linear hypotheses.
pub fn linear(_library: Library, _goal: Goal) -> Result[Term, ProofError] {
  environment := _library.environment
  tools := tools_of(_library, _goal)!
  statement := normalize(environment, _goal.statement, 1000) except error {
    return Err(refused_goal(_library, "arithmetic", _goal, error))
  }
  size := _goal.context.len()
  mut bounds: List[Bound] = []
  for index in 0..size {
    hypothesis := normalize(environment, lift(_goal.context[index], size - index, 0), 1000) except error {
      return Err(refused_goal(_library, "arithmetic", _goal, error))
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
            Bound { proof: apply(tools.equal_gives, [sides.1, sides.2, proof]), left: sides.1, right: sides.2 },
          )
          mut bounds.push(
            Bound {
              proof: apply(
                tools.equal_gives,
                [sides.2, sides.1, apply(tools.symmetric, [Integer, sides.1, sides.2, proof])],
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
    return bounded(_library, _goal, tools, bounds, arguments[0], arguments[1], mut atoms)
  }
  match equality_sides(statement) {
    Some(sides) => {
      if sides.0 != Integer {
        return Err(failed(_library, "arithmetic", _goal, "the goal is not about integers"))
      }
      match ring_equal(tools, sides.1, sides.2, mut atoms) {
        Some(proof) => Ok(proof),
        None => {
          below := bounded(_library, _goal, tools, bounds, sides.1, sides.2, mut atoms)!
          above := bounded(_library, _goal, tools, bounds, sides.2, sides.1, mut atoms)!
          Ok(apply(Axiom(LessEqualAntisymmetric), [sides.1, sides.2, below, above]))
        },
      }
    },
    None => Err(failed(_library, "arithmetic", _goal, "the goal is not a linear equality or inequality")),
  }
}
