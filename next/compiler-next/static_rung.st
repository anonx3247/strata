//! Rung 1: one deterministic pass over an obligation's facts, with no search: integer ranges, values known nonzero, difference bounds, lengths, Booleans, the variants a value may be made by, and linear combinations of one or two facts (SPEC.md 8.2).
//! It reads formulas over named variables, so the same pass serves terms now and the stored tree later.

/// A variable times a whole number.
pub type Part = { pub variable: String, pub coefficient: Int }

/// A sum of parts and a constant. Its parts are in the order of their variables, each variable once, no coefficient zero.
pub type Linear = { pub constant: Int, pub parts: List[Part] }

/// What the pass reads of a condition. A variable named `len:…` is a length, never negative. A variable named `term:…` or `len:term:…` stands in for something the pass does not read: it may prove with it, never refute.
pub type Formula =
  | Truth { pub value: Bool }
  | AtMostZero { pub form: Linear }
  | IsZero { pub form: Linear }
  | NotZero { pub form: Linear }
  | Flag { pub variable: String, pub value: Bool }
  | MadeBy {
    pub variable: String,
    pub variants: List[String],
    pub among: List[String],
  }
  | Both { pub parts: List[Formula] }
  | Either { pub parts: List[Formula] }
  | Unread

/// A value for each variable: 0, `false` and no variant for the ones it leaves out.
pub type World = {
  pub integers: Dict[String, Int],
  pub flags: Dict[String, Bool],
  pub makers: Dict[String, String],
}

/// What rung 1 answers: proven, refuted in a world it checked, or passed up.
pub type StaticAnswer =
  | StaticProven { pub facts_contradict: Bool }
  | StaticRefuted { pub world: World }
  | PassedUp

/// What the facts give: the variables (the first, with no name, stands for zero), for each two the largest their difference may be, the forms known at most zero and known nonzero, the Booleans, the variants, and the choices still open.
type Known = {
  names: List[String],
  bound: List[Int],
  has: List[Bool],
  forms: List[Linear],
  nonzero: List[Linear],
  flags: Dict[String, Bool],
  makers: Dict[String, List[String]],
  choices: List[List[Formula]],
  contradiction: Bool,
}

/// The form of a whole number.
pub fn number(_value: Int) -> Linear {
  Linear { constant: _value, parts: [] }
}

/// The form of one variable.
pub fn variable(_name: String) -> Linear {
  Linear { constant: 0, parts: [Part { variable: _name, coefficient: 1 }] }
}

/// The sum of two forms.
pub fn plus(left, right: Linear) -> Linear {
  mut parts: List[Part] = []
  mut i := 0
  mut j := 0
  while i < left.parts.len() || j < right.parts.len()
    decreases left.parts.len() - i + right.parts.len() - j {
    if j >= right.parts.len() {
      mut parts.push(left.parts[i])
      i += 1
    } else if i >= left.parts.len() {
      mut parts.push(right.parts[j])
      j += 1
    } else {
      a := left.parts[i]
      b := right.parts[j]
      if a.variable == b.variable {
        if a.coefficient + b.coefficient != 0 {
          mut parts.push(
            Part {
              variable: a.variable,
              coefficient: a.coefficient + b.coefficient,
            },
          )
        }
        i += 1
        j += 1
      } else if a.variable < b.variable {
        mut parts.push(a)
        i += 1
      } else {
        mut parts.push(b)
        j += 1
      }
    }
  }
  Linear { constant: left.constant + right.constant, parts }
}

/// A form times a whole number.
pub fn scaled(form: Linear, times: Int) -> Linear {
  if times == 0 {
    return number(0)
  }
  Linear {
    constant: form.constant * times,
    parts: [Part {
      variable: part.variable,
      coefficient: part.coefficient * times,
    } for part in form.parts],
  }
}

/// The difference of two forms.
pub fn minus(left, right: Linear) -> Linear {
  plus(left, right: scaled(form: right, times: -1))
}

/// Whether a variable is a length.
pub fn is_length(_name: String) -> Bool {
  _name.starts_with("len:")
}

/// Whether a variable stands in for something the pass does not read.
pub fn is_stand_in(_name: String) -> Bool {
  _name.starts_with("term:") || _name.starts_with("len:term:")
}

/// A form's value in a world.
pub fn value_in(form: Linear, world: World) -> Int {
  mut total := form.constant
  for part in form.parts {
    total += part.coefficient * (world.integers.get(part.variable) or 0)
  }
  total
}

/// Whether a formula holds in a world, when the pass reads all of it.
pub fn holds_in(formula: Formula, world: World) -> Option[Bool] {
  match formula {
    Truth { value } => value,
    AtMostZero { form } => value_in(form, world) <= 0,
    IsZero { form } => value_in(form, world) == 0,
    NotZero { form } => value_in(form, world) != 0,
    Flag { variable: name, value } => (world.flags.get(name) or false) == value,
    MadeBy { variable: name, variants, among } => {
      maker := world.makers.get(name)?
      if !among.contains(maker) {
        return None
      }
      variants.contains(maker)
    },
    Both { parts } => {
      mut unread := false
      for part in parts {
        match holds_in(formula: part, world) {
          Some(held) => if !held {
            return false
          },
          None => {
            unread = true
          },
        }
      }
      if unread {
        None
      } else {
        true
      }
    },
    Either { parts } => {
      mut unread := false
      for part in parts {
        match holds_in(formula: part, world) {
          Some(held) => if held {
            return true
          },
          None => {
            unread = true
          },
        }
      }
      if unread {
        None
      } else {
        false
      }
    },
    Unread => None,
  }
}

/// The formula that holds exactly where `formula` does not.
pub fn negated(_formula: Formula) -> Formula {
  match _formula {
    Truth { value } => Truth { value: !value },
    AtMostZero { form } => AtMostZero {
      form: plus(left: scaled(form, times: -1), right: number(1)),
    },
    IsZero { form } => NotZero { form },
    NotZero { form } => IsZero { form },
    Flag { variable: name, value } => Flag { variable: name, value: !value },
    MadeBy { variable: name, variants, among } => MadeBy {
      variable: name,
      variants: among.filter(variant -> !variants.contains(variant)),
      among,
    },
    Both { parts } => Either { parts: [negated(part) for part in parts] },
    Either { parts } => Both { parts: [negated(part) for part in parts] },
    Unread => Unread,
  }
}

/// Adds the variables of a form's parts to `names`.
fn form_names(form: Linear, mut names: List[String]) {
  for part in form.parts {
    if !names.contains(part.variable) {
      mut names.push(part.variable)
    }
  }
}

/// Adds every integer variable of a formula to `names`.
fn formula_names(formula: Formula, mut names: List[String]) {
  match formula {
    AtMostZero { form } => form_names(form, mut names),
    IsZero { form } => form_names(form, mut names),
    NotZero { form } => form_names(form, mut names),
    Both { parts } => {
      for part in parts {
        formula_names(formula: part, mut names)
      }
    },
    Either { parts } => {
      for part in parts {
        formula_names(formula: part, mut names)
      }
    },
    _ => (),
  }
}

/// Whether the pass reads all of a formula, with no stand-in.
fn reads_all(_formula: Formula) -> Bool {
  match _formula {
    Truth { .. } => true,
    AtMostZero { form } => form.parts.all(part -> !is_stand_in(part.variable)),
    IsZero { form } => form.parts.all(part -> !is_stand_in(part.variable)),
    NotZero { form } => form.parts.all(part -> !is_stand_in(part.variable)),
    Flag { variable: name, .. } => !is_stand_in(name),
    MadeBy { variable: name, .. } => !is_stand_in(name),
    Both { parts } => parts.all(part -> reads_all(part)),
    Either { parts } => parts.all(part -> reads_all(part)),
    Unread => false,
  }
}

/// The place of a variable among the names, or -1.
fn place_of(names: List[String], name: String) -> Int where -1 <= it
  ensures it < names.len() {
  for place in 0..names.len() {
    if names[place] == name {
      return place
    }
  }
  -1
}

/// What is known before any fact: each variable differs from itself by zero, and each length is at least zero.
fn nothing_known(_names: List[String]) -> Known {
  count := _names.len()
  mut bound: List[Int] = []
  mut has: List[Bool] = []
  for row in 0..count {
    for column in 0..count {
      mut bound.push(0)
      mut has.push(row == column || row == 0 && is_length(_names[column]))
    }
  }
  Known {
    names: _names,
    bound,
    has,
    forms: [],
    nonzero: [],
    flags: Dict {},
    makers: Dict {},
    choices: [],
    contradiction: false,
  }
}

/// `known`, with the difference of the variables at `high` and `low` at most `limit`.
fn with_difference(
  known: Known,
  high, low: Int where 0 <= it,
  limit: Int,
) -> Known
  requires high < known.names.len() && low < known.names.len() {
  at := high * known.names.len() + low
  if known.has[at] && known.bound[at] <= limit {
    return known
  }
  mut bound := known.bound
  mut has := known.has
  mut bound[at] = limit
  mut has[at] = true
  Known { ...known, bound, has }
}

/// `known`, with what a form at most zero says of one variable's range or of two variables' difference.
fn with_form(known: Known, form: Linear) -> Known {
  known_ := Known { ...known, forms: known.forms + [form] }
  if form.parts.len() == 0 {
    return Known {
      ...known_,
      contradiction: known_.contradiction || form.constant > 0,
    }
  }
  if form.parts.len() == 1 {
    part := form.parts[0]
    place := place_of(names: known_.names, name: part.variable)
    if place < 0 {
      return known_
    }
    if part.coefficient > 0 {
      return with_difference(
        known: known_,
        high: place,
        low: 0,
        limit: (0 - form.constant) / part.coefficient,
      )
    }
    return with_difference(
      known: known_,
      high: 0,
      low: place,
      limit: (0 - form.constant) / (0 - part.coefficient),
    )
  }
  if form.parts.len() == 2 {
    first := form.parts[0]
    second := form.parts[1]
    if first.coefficient + second.coefficient != 0 {
      return known_
    }
    first_place := place_of(names: known_.names, name: first.variable)
    second_place := place_of(names: known_.names, name: second.variable)
    if first_place < 0 || second_place < 0 {
      return known_
    }
    if first.coefficient > 0 {
      return with_difference(
        known: known_,
        high: first_place,
        low: second_place,
        limit: (0 - form.constant) / first.coefficient,
      )
    }
    return with_difference(
      known: known_,
      high: second_place,
      low: first_place,
      limit: (0 - form.constant) / second.coefficient,
    )
  }
  known_
}

/// `known`, with a fact taken in. A choice is kept for later; what the pass does not read says nothing.
fn with_fact(known: Known, fact: Formula) -> Known {
  match fact {
    Truth { value } => Known {
      ...known,
      contradiction: known.contradiction || !value,
    },
    AtMostZero { form } => with_form(known, form),
    IsZero { form } => with_form(
      known: with_form(known, form),
      form: scaled(form, times: -1),
    ),
    NotZero { form } => Known {
      ...known,
      nonzero: known.nonzero + [form],
      contradiction: known.contradiction
        || form.parts.len() == 0 && form.constant == 0,
    },
    Flag { variable: name, value } => {
      mut flags := known.flags
      clash := match flags.get(name) {
        Some(before) => before != value,
        None => false,
      }
      mut flags.insert(key: name, value)
      Known { ...known, flags, contradiction: known.contradiction || clash }
    },
    MadeBy { variable: name, variants, among } => {
      mut makers := known.makers
      before := makers.get(name) or among
      left := before.filter(variant -> variants.contains(variant))
      mut makers.insert(key: name, value: left)
      Known {
        ...known,
        makers,
        contradiction: known.contradiction || left.len() == 0,
      }
    },
    Both { parts } => {
      mut known_ := known
      for part in parts {
        known_ = with_fact(known: known_, fact: part)
      }
      known_
    },
    Either { parts } => Known { ...known, choices: known.choices + [parts] },
    Unread => known,
  }
}

/// `known`, with every difference bound that follows from two others through a third variable. A variable below itself is a contradiction.
fn closed(_known: Known) -> Known {
  count := _known.names.len()
  mut bound := _known.bound
  mut has := _known.has
  for through in 0..count {
    for high in 0..count {
      if has[high * count + through] {
        for low in 0..count {
          if has[through * count + low] {
            limit := bound[high * count + through]
              + bound[through * count + low]
            at := high * count + low
            if !has[at] || limit < bound[at] {
              mut bound[at] = limit
              mut has[at] = true
              ()
            }
          }
        }
      }
    }
  }
  mut contradiction := _known.contradiction
  for place in 0..count {
    if bound[place * count + place] < 0 {
      contradiction = true
    }
  }
  Known { ..._known, bound, has, contradiction }
}

/// The most a variable may be.
fn upper_bound(known: Known, place: Int where 0 <= it) -> Option[Int]
  requires place < known.names.len() {
  at := place * known.names.len()
  if known.has[at] {
    known.bound[at]
  } else {
    None
  }
}

/// The least a variable may be.
fn lower_bound(known: Known, place: Int where 0 <= it) -> Option[Int]
  requires place < known.names.len() {
  if known.has[place] {
    0 - known.bound[place]
  } else {
    None
  }
}

/// `known`, with each range end that a variable is known not to take moved in by one.
fn sharpened(_known: Known) -> Known {
  mut known := _known
  for form in _known.nonzero {
    if form.parts.len() == 1 {
      part := form.parts[0]
      place := place_of(names: known.names, name: part.variable)
      if place >= 0 && form.constant % part.coefficient == 0 {
        excluded := (0 - form.constant) / part.coefficient
        if upper_bound(known, place) == Some(excluded) {
          known = with_difference(
            known,
            high: place,
            low: 0,
            limit: excluded - 1,
          )
        }
        if lower_bound(known, place) == Some(excluded) {
          known = with_difference(
            known,
            high: 0,
            low: place,
            limit: 0 - excluded - 1,
          )
        }
      }
    }
  }
  closed(known)
}

/// The most a form may be, from its variables' ranges.
fn upper_of(known: Known, form: Linear) -> Option[Int] {
  mut total := form.constant
  for part in form.parts {
    place := place_of(names: known.names, name: part.variable)
    if place < 0 {
      return None
    }
    if part.coefficient > 0 {
      total += part.coefficient * upper_bound(known, place)?
    } else {
      total += part.coefficient * lower_bound(known, place)?
    }
  }
  total
}

/// Whether the ranges, or one difference bound, give `form <= 0`.
fn bounded_at_most_zero(known: Known, form: Linear) -> Bool {
  match upper_of(known, form) {
    Some(most) => if most <= 0 {
      return true
    },
    None => (),
  }
  if form.parts.len() != 2 {
    return false
  }
  first := form.parts[0]
  second := form.parts[1]
  if first.coefficient + second.coefficient != 0 {
    return false
  }
  first_place := place_of(names: known.names, name: first.variable)
  second_place := place_of(names: known.names, name: second.variable)
  if first_place < 0 || second_place < 0 {
    return false
  }
  count := known.names.len()
  if first.coefficient > 0 {
    at := first_place * count + second_place
    known.has[at] && known.bound[at] <= (0 - form.constant) / first.coefficient
  } else {
    at := second_place * count + first_place
    known.has[at] && known.bound[at] <= (0 - form.constant) / second.coefficient
  }
}

/// The whole number of times `fact` goes into `goal` at the first variable they share with one sign, or 1.
fn multiple_of(goal, fact: Linear) -> Int where it >= 1 {
  for part in goal.parts {
    for other in fact.parts {
      if other.variable == part.variable
        && part.coefficient % other.coefficient == 0
        && part.coefficient / other.coefficient >= 1 {
        return part.coefficient / other.coefficient
      }
    }
  }
  1
}

/// The most known forms the pass combines two by two.
fn pairing_limit() -> Int {
  48
}

/// Whether what is known gives `form <= 0`: by ranges and differences, or after taking away a multiple of one known form, or two known forms.
fn proves_at_most_zero(known: Known, form: Linear) -> Bool {
  if bounded_at_most_zero(known, form) {
    return true
  }
  for fact in known.forms {
    if bounded_at_most_zero(
      known,
      form: minus(
        left: form,
        right: scaled(form: fact, times: multiple_of(goal: form, fact)),
      ),
    ) {
      return true
    }
  }
  if known.forms.len() > pairing_limit() {
    return false
  }
  for first in known.forms {
    rest := minus(left: form, right: first)
    for second in known.forms {
      if bounded_at_most_zero(known, form: minus(left: rest, right: second)) {
        return true
      }
    }
  }
  false
}

/// Whether what is known gives a formula.
fn proves(known: Known, formula: Formula) -> Bool {
  if known.contradiction {
    return true
  }
  match formula {
    Truth { value } => value,
    AtMostZero { form } => proves_at_most_zero(known, form),
    IsZero { form } => proves_at_most_zero(known, form)
      && proves_at_most_zero(known, form: scaled(form, times: -1)),
    NotZero { form } => {
      opposite := scaled(form, times: -1)
      proves_at_most_zero(known, form: plus(left: form, right: number(1)))
        || proves_at_most_zero(
          known,
          form: plus(left: opposite, right: number(1)),
        )
        || known.nonzero.any(other -> other == form || other == opposite)
    },
    Flag { variable: name, value } => known.flags.get(name) == Some(value),
    MadeBy { variable: name, variants, among } => {
      possible := known.makers.get(name) or among
      possible.all(variant -> variants.contains(variant))
    },
    Both { parts } => parts.all(part -> proves(known, formula: part)),
    Either { parts } => parts.any(part -> proves(known, formula: part)),
    Unread => false,
  }
}

/// `known`, with each open choice that has one part left taken in, and a choice with none left a contradiction. Each choice is looked at once.
fn with_forced_choices(_known: Known) -> Known {
  mut known := _known
  for parts in _known.choices {
    left := parts.filter(part -> !proves(known, formula: negated(part)))
    if left.len() == 0 {
      known = Known { ...known, contradiction: true }
    } else if left.len() == 1 {
      known = with_fact(known, fact: left[0]) |> closed |> sharpened
    }
  }
  known
}

/// What the facts give, over the variables named.
fn settled(names: List[String], facts: List[Formula]) -> Known {
  mut known := nothing_known(names)
  for fact in facts {
    known = with_fact(known, fact)
  }
  closed(known) |> sharpened |> with_forced_choices |> with_forced_choices
}

/// A world from what is known: each variable at its upper end when `high`, else at its lower end; at the other end when that one is open; at 0 when both are.
fn world_of(known: Known, high: Bool) -> World {
  mut integers: Dict[String, Int] = Dict {}
  for place in 1..known.names.len() {
    up := upper_bound(known, place)
    down := lower_bound(known, place)
    value := if high {
      up or { down or 0 }
    } else {
      down or { up or 0 }
    }
    mut integers.insert(key: known.names[place], value)
  }
  mut makers: Dict[String, String] = Dict {}
  for entry in known.makers.items() {
    (name, variants) := entry
    match variants.first() {
      Some(variant) => mut makers.insert(key: name, value: variant),
      None => (),
    }
  }
  World { integers, flags: known.flags, makers }
}

/// Whether a world gives no length a negative value.
pub fn lengths_are_natural(_world: World) -> Bool {
  _world.integers.items().all(entry -> !is_length(entry.0) || entry.1 >= 0)
}

/// Whether every fact holds in a world and the goal does not.
pub fn is_counterexample(
  facts: List[Formula],
  goal: Formula,
  world: World,
) -> Bool {
  lengths_are_natural(world)
    && facts.all(fact -> holds_in(formula: fact, world) == Some(true))
    && holds_in(formula: goal, world) == Some(false)
}

/// Rung 1's answer for a goal under facts. It proves what the facts give, or what the facts with the goal's negation contradict; it refutes only in a world it has checked; else it passes the goal up.
pub fn static_answer(facts: List[Formula], goal: Formula) -> StaticAnswer {
  mut names := [""]
  for fact in facts {
    formula_names(formula: fact, mut names)
  }
  formula_names(formula: goal, mut names)
  known := settled(names, facts)
  if known.contradiction {
    return StaticProven { facts_contradict: true }
  }
  if proves(known, formula: goal) {
    return StaticProven { facts_contradict: false }
  }
  against := settled(names, facts: facts + [negated(goal)])
  if against.contradiction {
    return StaticProven { facts_contradict: false }
  }
  if !reads_all(goal) || !facts.all(fact -> reads_all(fact)) {
    return PassedUp
  }
  for high in [true, false] {
    world := world_of(known: against, high)
    if is_counterexample(facts, goal, world) {
      return StaticRefuted { world }
    }
  }
  PassedUp
}

/// Rung 1 never proves what is false: where every fact holds, a proven goal holds (SPEC.md 8.11, `static_sound`).
law static_sound(facts: List[Formula], goal: Formula, world: World)
  requires static_answer(facts, goal) is StaticProven { .. }
    && lengths_are_natural(world)
    && facts.all(fact -> holds_in(formula: fact, world) == Some(true))
  holds holds_in(formula: goal, world) != Some(false)

/// Rung 1 refutes only with a world where every fact holds and the goal does not.
law refuted_has_counterexample(facts: List[Formula], goal: Formula)
  holds match static_answer(facts, goal) {
    StaticRefuted { world } => is_counterexample(facts, goal, world),
    _ => true,
  }

/// A negated formula holds exactly where the formula does not.
law negated_is_negation(formula: Formula, world: World)
  holds match holds_in(formula, world) {
    Some(held) => holds_in(formula: negated(formula), world) == Some(!held),
    None => holds_in(formula: negated(formula), world) == None,
  }

/// The value of a sum is the sum of the values.
law plus_adds(left, right: Linear, world: World)
  holds value_in(form: plus(left, right), world)
    == value_in(form: left, world) + value_in(form: right, world)

/// The value of a scaled form is the value scaled.
law scaled_scales(form: Linear, times: Int, world: World)
  holds value_in(form: scaled(form, times), world)
    == times * value_in(form, world)

/// Taking a fact in keeps every world where the fact holds.
law with_fact_keeps_worlds(known: Known, fact: Formula, world: World)
  requires agrees(known, world) && holds_in(formula: fact, world) == Some(true)
  holds agrees(known: with_fact(known, fact), world)

/// What is known proves only what holds in every world within it.
law proves_is_sound(known: Known, goal: Formula, world: World)
  requires agrees(known, world) && proves(known, formula: goal)
  holds holds_in(formula: goal, world) != Some(false)

/// Before any fact, every world with natural lengths is within what is known.
law nothing_known_agrees(names: List[String], world: World)
  requires lengths_are_natural(world)
  holds agrees(known: nothing_known(names), world)

/// Whether a world is within everything known: each difference bound, each known form, each flag and each variant.
fn agrees(known: Known, world: World) -> Bool {
  count := known.names.len()
  for high in 0..count {
    for low in 0..count {
      if known.has[high * count + low] {
        difference := (world.integers.get(known.names[high]) or 0) -
          (world.integers.get(known.names[low]) or 0)
        if difference > known.bound[high * count + low] {
          return false
        }
      }
    }
  }
  !known.contradiction
    && known.forms.all(form -> value_in(form, world) <= 0)
    && known.nonzero.all(form -> value_in(form, world) != 0)
    && known.flags.items().all(
      entry -> (world.flags.get(entry.0) or false) == entry.1,
    )
    && known.makers.items().all(entry -> match world.makers.get(entry.0) {
      Some(maker) => entry.1.contains(maker),
      None => false,
    })
    && known.choices.all(
      parts -> parts.any(part -> holds_in(formula: part, world) != Some(false)),
    )
}

/// Closing the difference bounds, moving range ends in and taking forced choices keep every world within what is known.
law closed_keeps_worlds(known: Known, world: World)
  requires agrees(known, world)
  holds agrees(known: closed(known), world)
    && agrees(known: sharpened(known), world)
    && agrees(known: with_forced_choices(known), world)
