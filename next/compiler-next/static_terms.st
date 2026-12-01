//! Terms as rung 1 reads them: linear forms and formulas over the terms' unknowns, with a stand-in variable for each term it does not read.

use smt_terms.{
  Terms,
  TermId,
  IntegerSort,
  BooleanSort,
  Unknown,
  IntegerLiteral,
  BooleanLiteral,
  Apply,
  Not,
  And,
  Or,
  Implies,
  Equal,
  Distinct,
  Add,
  Subtract,
  Multiply,
  Negate,
  Less,
  LessEqual,
  Greater,
  GreaterEqual,
  SequenceLength,
  IsConstructor,
  has_term,
  standing_name,
  datatype_named,
}
use static_rung.{
  Linear,
  Formula,
  Truth,
  AtMostZero,
  IsZero,
  NotZero,
  Flag,
  MadeBy,
  Both,
  Either,
  Unread,
  number,
  variable,
  plus,
  minus,
  scaled,
  negated,
}

/// The stand-in variable of a term: its place in the store, where equal terms are one term.
fn stand_in(terms: Terms, id: TermId) -> String
  requires has_term(terms, id) {
  f"term:{id}"
}

/// The name of a term as a variable: an unknown's own name, else a stand-in.
fn variable_name(terms: Terms, id: TermId) -> String
  requires has_term(terms, id) {
  match terms.nodes[id].form {
    Unknown { standing } => standing_name(standing),
    _ => stand_in(terms, id),
  }
}

/// An integer term as a linear form. A term that is not linear is one variable.
pub fn linear_of(terms: Terms, id: TermId) -> Linear
  requires has_term(terms, id)
  decreases id {
  match terms.nodes[id].form {
    IntegerLiteral { value } => number(value),
    Apply { operator, arguments } => {
      if !arguments.all(argument -> 0 <= argument < id) {
        return variable(variable_name(terms, id))
      }
      match operator {
        Add => {
          mut sum := number(0)
          for argument in arguments {
            sum = plus(left: sum, right: linear_of(terms, id: argument))
          }
          sum
        },
        Subtract => if arguments.len() == 2 {
          minus(
            left: linear_of(terms, id: arguments[0]),
            right: linear_of(terms, id: arguments[1]),
          )
        } else {
          variable(variable_name(terms, id))
        },
        Negate => if arguments.len() == 1 {
          scaled(form: linear_of(terms, id: arguments[0]), times: -1)
        } else {
          variable(variable_name(terms, id))
        },
        Multiply => {
          mut factor := 1
          mut rest: Option[Linear] = None
          for argument in arguments {
            form := linear_of(terms, id: argument)
            if form.parts.len() == 0 {
              factor *= form.constant
            } else if rest is None {
              rest = Some(form)
            } else {
              return variable(variable_name(terms, id))
            }
          }
          match rest {
            Some(form) => scaled(form, times: factor),
            None => number(factor),
          }
        },
        SequenceLength => if arguments.len() == 1 {
          variable("len:" + variable_name(terms, id: arguments[0]))
        } else {
          variable(variable_name(terms, id))
        },
        _ => variable(variable_name(terms, id)),
      }
    },
    _ => variable(variable_name(terms, id)),
  }
}

/// `left <= right + slack` over two integer terms.
fn at_most(terms: Terms, left, right: TermId, slack: Int) -> Formula
  requires has_term(terms, id: left) && has_term(terms, id: right) {
  AtMostZero {
    form: plus(
      left: minus(
        left: linear_of(terms, id: left),
        right: linear_of(terms, id: right),
      ),
      right: number(0 - slack),
    ),
  }
}

/// A Boolean term as a formula. A term the pass does not read is a flag of its own, which says only that the same term is the same Boolean.
pub fn formula_of(terms: Terms, id: TermId) -> Formula
  requires has_term(terms, id)
  decreases id {
  if terms.nodes[id].sort != BooleanSort {
    return Unread
  }
  opaque := Flag { variable: variable_name(terms, id), value: true }
  match terms.nodes[id].form {
    BooleanLiteral { value } => Truth { value },
    Apply { operator, arguments } => {
      if !arguments.all(argument -> 0 <= argument < id) {
        return Unread
      }
      match operator {
        Not => if arguments.len() == 1 {
          negated(formula_of(terms, id: arguments[0]))
        } else {
          opaque
        },
        And => Both {
          parts: [formula_of(terms, id: argument) for argument in arguments],
        },
        Or => Either {
          parts: [formula_of(terms, id: argument) for argument in arguments],
        },
        Implies => if arguments.len() == 2 {
          Either {
            parts: [
              negated(formula_of(terms, id: arguments[0])),
              formula_of(terms, id: arguments[1]),
            ],
          }
        } else {
          opaque
        },
        LessEqual => if arguments.len() == 2 {
          at_most(terms, left: arguments[0], right: arguments[1], slack: 0)
        } else {
          opaque
        },
        Less => if arguments.len() == 2 {
          at_most(terms, left: arguments[0], right: arguments[1], slack: -1)
        } else {
          opaque
        },
        GreaterEqual => if arguments.len() == 2 {
          at_most(terms, left: arguments[1], right: arguments[0], slack: 0)
        } else {
          opaque
        },
        Greater => if arguments.len() == 2 {
          at_most(terms, left: arguments[1], right: arguments[0], slack: -1)
        } else {
          opaque
        },
        Equal => if arguments.len() == 2
          && terms.nodes[arguments[0]].sort == IntegerSort {
          IsZero {
            form: minus(
              left: linear_of(terms, id: arguments[0]),
              right: linear_of(terms, id: arguments[1]),
            ),
          }
        } else {
          opaque
        },
        Distinct => if arguments.len() == 2
          && terms.nodes[arguments[0]].sort == IntegerSort {
          NotZero {
            form: minus(
              left: linear_of(terms, id: arguments[0]),
              right: linear_of(terms, id: arguments[1]),
            ),
          }
        } else {
          opaque
        },
        IsConstructor { datatype, constructor } => match datatype_named(
          terms,
          name: datatype,
        ) {
          Some(declaration) => if arguments.len() == 1 {
            MadeBy {
              variable: variable_name(terms, id: arguments[0]),
              variants: [constructor],
              among: [declared.name for declared in declaration.constructors],
            }
          } else {
            opaque
          },
          None => opaque,
        },
        _ => opaque,
      }
    },
    _ => opaque,
  }
}
