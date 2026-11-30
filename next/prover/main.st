//! Tries the prover's parts.

use terms.{
  Terms, TermId, TermError, Sort, IntegerSort, BooleanSort, BitVectorSort, SequenceSort, DatatypeSort,
  Standing, Assertion, DatatypeDeclaration, ConstructorDeclaration, FieldDeclaration, FunctionDeclaration,
  Not, And, Add, Multiply, Less, Greater, Equal, SequenceLength, IsConstructor, Construct, FieldOf, Call,
  empty_terms, unknown, integer, boolean, apply, declare_datatype, declare_function, script, print_term, well_formed,
}

use solver.{find_solver, ask, default_budget}

use verdict.{verdict_of, verdict_text}

fn sample(mut _terms: Terms, _which: Int) -> Result[List[Assertion], TermError] {
  x := unknown(mut _terms, Standing { definition: "sample.f", node: 1, role: "parameter" }, IntegerSort)!
  y := unknown(mut _terms, Standing { definition: "sample.f", node: 2, role: "parameter" }, IntegerSort)!
  z := unknown(mut _terms, Standing { definition: "sample.f", node: 3, role: "parameter" }, IntegerSort)!
  two := integer(mut _terms, 2)
  ten := integer(mut _terms, 10)
  above := apply(mut _terms, Greater, [x, two])!
  below := apply(mut _terms, Less, [x, ten])!
  goal := if _which == 0 {
    zero := integer(mut _terms, 0)
    apply(mut _terms, Greater, [x, zero])!
  } else if _which == 1 {
    five := integer(mut _terms, 5)
    apply(mut _terms, Greater, [x, five])!
  } else {
    cube_x := apply(mut _terms, Multiply, [x, x, x])!
    cube_y := apply(mut _terms, Multiply, [y, y, y])!
    cube_z := apply(mut _terms, Multiply, [z, z, z])!
    sum := apply(mut _terms, Add, [cube_x, cube_y, cube_z])!
    target := integer(mut _terms, 114)
    equal := apply(mut _terms, Equal, [sum, target])!
    apply(mut _terms, Not, [equal])!
  }
  negated := apply(mut _terms, Not, [goal])!
  Ok([Assertion { name: "above", term: above }, Assertion { name: "below", term: below }, Assertion { name: "goal", term: negated }])
}

fn main() -> Int {
  z3 := find_solver(arguments()) except problem {
    print_line(problem)
    return 1
  }
  for which in 0..3 {
    mut terms := empty_terms()
    match sample(mut terms, which) {
      Ok(assertions) => print_line(verdict_text(verdict_of(ask(z3, terms, assertions, budget: default_budget()), goal: "goal", budget: default_budget()))),
      Err(_) => print_line("a term was refused"),
    }
  }
  0
}
