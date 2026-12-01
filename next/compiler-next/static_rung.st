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
  | MadeBy { pub variable: String, pub variants: List[String], pub among: List[String] }
  | Both { pub parts: List[Formula] }
  | Either { pub parts: List[Formula] }
  | Unread

/// A value for each variable: 0, `false` and no variant for the ones it leaves out.
pub type World = { pub integers: Dict[String, Int], pub flags: Dict[String, Bool], pub makers: Dict[String, String] }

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
pub fn plus(_left: Linear, _right: Linear) -> Linear {
  mut parts: List[Part] = []
  mut i := 0
  mut j := 0
  while i < _left.parts.len() || j < _right.parts.len()
    decreases _left.parts.len() - i + _right.parts.len() - j {
    if j >= _right.parts.len() {
      mut parts.push(_left.parts[i])
      i += 1
    } else if i >= _left.parts.len() {
      mut parts.push(_right.parts[j])
      j += 1
    } else {
      a := _left.parts[i]
      b := _right.parts[j]
      if a.variable == b.variable {
        if a.coefficient + b.coefficient != 0 {
          mut parts.push(Part { variable: a.variable, coefficient: a.coefficient + b.coefficient })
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
  Linear { constant: _left.constant + _right.constant, parts }
}

/// A form times a whole number.
pub fn scaled(_form: Linear, times: Int) -> Linear {
  if times == 0 {
    return number(0)
  }
  Linear {
    constant: _form.constant * times,
    parts: _form.parts.map(part -> Part { variable: part.variable, coefficient: part.coefficient * times }),
  }
}

/// The difference of two forms.
pub fn minus(_left: Linear, _right: Linear) -> Linear {
  plus(_left, scaled(_right, times: -1))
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
pub fn value_in(_form: Linear, _world: World) -> Int {
  mut total := _form.constant
  for part in _form.parts {
    total += part.coefficient * (_world.integers.get(part.variable) or 0)
  }
  total
}

/// Whether a formula holds in a world, when the pass reads all of it.
pub fn holds_in(_formula: Formula, _world: World) -> Option[Bool] {
  match _formula {
    Truth { value } => Some(value),
    AtMostZero { form } => Some(value_in(form, _world) <= 0),
    IsZero { form } => Some(value_in(form, _world) == 0),
    NotZero { form } => Some(value_in(form, _world) != 0),
    Flag { variable: name, value } => Some((_world.flags.get(name) or false) == value),
    MadeBy { variable: name, variants, among } => {
      maker := _world.makers.get(name)?
      if !among.contains(maker) {
        return None
      }
      Some(variants.contains(maker))
    },
    Both { parts } => {
      mut unread := false
      for part in parts {
        match holds_in(part, _world) {
          Some(held) => if !held {
            return Some(false)
          },
          None => {
            unread = true
          },
        }
      }
      if unread { None } else { Some(true) }
    },
    Either { parts } => {
      mut unread := false
      for part in parts {
        match holds_in(part, _world) {
          Some(held) => if held {
            return Some(true)
          },
          None => {
            unread = true
          },
        }
      }
      if unread { None } else { Some(false) }
    },
    Unread => None,
  }
}

/// The formula that holds exactly where `formula` does not.
pub fn negated(_formula: Formula) -> Formula {
  match _formula {
    Truth { value } => Truth { value: !value },
    AtMostZero { form } => AtMostZero { form: plus(scaled(form, times: -1), number(1)) },
    IsZero { form } => NotZero { form },
    NotZero { form } => IsZero { form },
    Flag { variable: name, value } => Flag { variable: name, value: !value },
    MadeBy { variable: name, variants, among } => MadeBy {
      variable: name,
      variants: among.filter(variant -> !variants.contains(variant)),
      among,
    },
    Both { parts } => Either { parts: parts.map(part -> negated(part)) },
    Either { parts } => Both { parts: parts.map(part -> negated(part)) },
    Unread => Unread,
  }
}

/// Adds the variables of a form's parts to `names`.
fn form_names(_form: Linear, mut _names: List[String]) {
  for part in _form.parts {
    if !_names.contains(part.variable) {
      mut _names.push(part.variable)
    }
  }
}

/// Adds every integer variable of a formula to `names`.
fn formula_names(_formula: Formula, mut _names: List[String]) {
  match _formula {
    AtMostZero { form } => form_names(form, mut _names),
    IsZero { form } => form_names(form, mut _names),
    NotZero { form } => form_names(form, mut _names),
    Both { parts } => {
      for part in parts {
        formula_names(part, mut _names)
      }
    },
    Either { parts } => {
      for part in parts {
        formula_names(part, mut _names)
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
fn place_of(_names: List[String], _name: String) -> Int
  ensures -1 <= it && it < _names.len() {
  for place in 0.._names.len() {
    if _names[place] == _name {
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
      mut has.push(row == column || (row == 0 && is_length(_names[column])))
    }
  }
  Known { names: _names, bound, has, forms: [], nonzero: [], flags: Dict {}, makers: Dict {}, choices: [], contradiction: false }
}

/// `known`, with the difference of the variables at `high` and `low` at most `limit`.
fn with_difference(_known: Known, high: Int, low: Int, limit: Int) -> Known
  requires 0 <= high && high < _known.names.len() && 0 <= low && low < _known.names.len() {
  at := high * _known.names.len() + low
  if _known.has[at] && _known.bound[at] <= limit {
    return _known
  }
  mut bound := _known.bound
  mut has := _known.has
  mut bound[at] = limit
  mut has[at] = true
  Known { ..._known, bound, has }
}

/// `known`, with what a form at most zero says of one variable's range or of two variables' difference.
fn with_form(_known: Known, _form: Linear) -> Known {
  known := Known { ..._known, forms: _known.forms + [_form] }
  if _form.parts.len() == 0 {
    return Known { ...known, contradiction: known.contradiction || _form.constant > 0 }
  }
  if _form.parts.len() == 1 {
    part := _form.parts[0]
    place := place_of(known.names, part.variable)
    if place < 0 {
      return known
    }
    if part.coefficient > 0 {
      return with_difference(known, high: place, low: 0, limit: (0 - _form.constant) / part.coefficient)
    }
    return with_difference(known, high: 0, low: place, limit: (0 - _form.constant) / (0 - part.coefficient))
  }
  if _form.parts.len() == 2 {
    first := _form.parts[0]
    second := _form.parts[1]
    if first.coefficient + second.coefficient != 0 {
      return known
    }
    first_place := place_of(known.names, first.variable)
    second_place := place_of(known.names, second.variable)
    if first_place < 0 || second_place < 0 {
      return known
    }
    if first.coefficient > 0 {
      return with_difference(known, high: first_place, low: second_place, limit: (0 - _form.constant) / first.coefficient)
    }
    return with_difference(known, high: second_place, low: first_place, limit: (0 - _form.constant) / second.coefficient)
  }
  known
}

/// `known`, with a fact taken in. A choice is kept for later; what the pass does not read says nothing.
fn with_fact(_known: Known, _fact: Formula) -> Known {
  match _fact {
    Truth { value } => Known { ..._known, contradiction: _known.contradiction || !value },
    AtMostZero { form } => with_form(_known, form),
    IsZero { form } => with_form(with_form(_known, form), scaled(form, times: -1)),
    NotZero { form } => Known {
      ..._known,
      nonzero: _known.nonzero + [form],
      contradiction: _known.contradiction || (form.parts.len() == 0 && form.constant == 0),
    },
    Flag { variable: name, value } => {
      mut flags := _known.flags
      clash := match flags.get(name) {
        Some(before) => before != value,
        None => false,
      }
      mut flags.insert(name, value)
      Known { ..._known, flags, contradiction: _known.contradiction || clash }
    },
    MadeBy { variable: name, variants, among } => {
      mut makers := _known.makers
      before := makers.get(name) or among
      left := before.filter(variant -> variants.contains(variant))
      mut makers.insert(name, left)
      Known { ..._known, makers, contradiction: _known.contradiction || left.len() == 0 }
    },
    Both { parts } => {
      mut known := _known
      for part in parts {
        known = with_fact(known, part)
      }
      known
    },
    Either { parts } => Known { ..._known, choices: _known.choices + [parts] },
    Unread => _known,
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
            limit := bound[high * count + through] + bound[through * count + low]
            at := high * count + low
            if !has[at] || limit < bound[at] {
              mut bound[at] = limit
              mut has[at] = true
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
fn upper_bound(_known: Known, _place: Int) -> Option[Int]
  requires 0 <= _place && _place < _known.names.len() {
  at := _place * _known.names.len()
  if _known.has[at] { Some(_known.bound[at]) } else { None }
}

/// The least a variable may be.
fn lower_bound(_known: Known, _place: Int) -> Option[Int]
  requires 0 <= _place && _place < _known.names.len() {
  if _known.has[_place] { Some(0 - _known.bound[_place]) } else { None }
}

/// `known`, with each range end that a variable is known not to take moved in by one.
fn sharpened(_known: Known) -> Known {
  mut known := _known
  for form in _known.nonzero {
    if form.parts.len() == 1 {
      part := form.parts[0]
      place := place_of(known.names, part.variable)
      if place >= 0 && form.constant % part.coefficient == 0 {
        excluded := (0 - form.constant) / part.coefficient
        if upper_bound(known, place) == Some(excluded) {
          known = with_difference(known, high: place, low: 0, limit: excluded - 1)
        }
        if lower_bound(known, place) == Some(excluded) {
          known = with_difference(known, high: 0, low: place, limit: 0 - excluded - 1)
        }
      }
    }
  }
  closed(known)
}

/// The most a form may be, from its variables' ranges.
fn upper_of(_known: Known, _form: Linear) -> Option[Int] {
  mut total := _form.constant
  for part in _form.parts {
    place := place_of(_known.names, part.variable)
    if place < 0 {
      return None
    }
    if part.coefficient > 0 {
      total += part.coefficient * upper_bound(_known, place)?
    } else {
      total += part.coefficient * lower_bound(_known, place)?
    }
  }
  Some(total)
}

/// Whether the ranges, or one difference bound, give `form <= 0`.
fn bounded_at_most_zero(_known: Known, _form: Linear) -> Bool {
  match upper_of(_known, _form) {
    Some(most) => if most <= 0 {
      return true
    },
    None => (),
  }
  if _form.parts.len() != 2 {
    return false
  }
  first := _form.parts[0]
  second := _form.parts[1]
  if first.coefficient + second.coefficient != 0 {
    return false
  }
  first_place := place_of(_known.names, first.variable)
  second_place := place_of(_known.names, second.variable)
  if first_place < 0 || second_place < 0 {
    return false
  }
  count := _known.names.len()
  if first.coefficient > 0 {
    at := first_place * count + second_place
    _known.has[at] && _known.bound[at] <= (0 - _form.constant) / first.coefficient
  } else {
    at := second_place * count + first_place
    _known.has[at] && _known.bound[at] <= (0 - _form.constant) / second.coefficient
  }
}

/// The whole number of times `fact` goes into `goal` at the first variable they share with one sign, or 1.
fn multiple_of(_goal: Linear, _fact: Linear) -> Int
  ensures it >= 1 {
  for part in _goal.parts {
    for other in _fact.parts {
      if other.variable == part.variable && part.coefficient % other.coefficient == 0 && part.coefficient / other.coefficient >= 1 {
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
fn proves_at_most_zero(_known: Known, _form: Linear) -> Bool {
  if bounded_at_most_zero(_known, _form) {
    return true
  }
  for fact in _known.forms {
    if bounded_at_most_zero(_known, minus(_form, scaled(fact, times: multiple_of(_form, fact)))) {
      return true
    }
  }
  if _known.forms.len() > pairing_limit() {
    return false
  }
  for first in _known.forms {
    rest := minus(_form, first)
    for second in _known.forms {
      if bounded_at_most_zero(_known, minus(rest, second)) {
        return true
      }
    }
  }
  false
}

/// Whether what is known gives a formula.
fn proves(_known: Known, _formula: Formula) -> Bool {
  if _known.contradiction {
    return true
  }
  match _formula {
    Truth { value } => value,
    AtMostZero { form } => proves_at_most_zero(_known, form),
    IsZero { form } => proves_at_most_zero(_known, form) && proves_at_most_zero(_known, scaled(form, times: -1)),
    NotZero { form } => {
      opposite := scaled(form, times: -1)
      proves_at_most_zero(_known, plus(form, number(1)))
        || proves_at_most_zero(_known, plus(opposite, number(1)))
        || _known.nonzero.any(other -> other == form || other == opposite)
    },
    Flag { variable: name, value } => _known.flags.get(name) == Some(value),
    MadeBy { variable: name, variants, among } => {
      possible := _known.makers.get(name) or among
      possible.all(variant -> variants.contains(variant))
    },
    Both { parts } => parts.all(part -> proves(_known, part)),
    Either { parts } => parts.any(part -> proves(_known, part)),
    Unread => false,
  }
}

/// `known`, with each open choice that has one part left taken in, and a choice with none left a contradiction. Each choice is looked at once.
fn with_forced_choices(_known: Known) -> Known {
  mut known := _known
  for parts in _known.choices {
    left := parts.filter(part -> !proves(known, negated(part)))
    if left.len() == 0 {
      known = Known { ...known, contradiction: true }
    } else if left.len() == 1 {
      known = sharpened(closed(with_fact(known, left[0])))
    }
  }
  known
}

/// What the facts give, over the variables named.
fn settled(_names: List[String], _facts: List[Formula]) -> Known {
  mut known := nothing_known(_names)
  for fact in _facts {
    known = with_fact(known, fact)
  }
  with_forced_choices(with_forced_choices(sharpened(closed(known))))
}

/// A world from what is known: each variable at its upper end when `high`, else at its lower end; at the other end when that one is open; at 0 when both are.
fn world_of(_known: Known, high: Bool) -> World {
  mut integers: Dict[String, Int] = Dict {}
  for place in 1.._known.names.len() {
    up := upper_bound(_known, place)
    down := lower_bound(_known, place)
    value := if high { up or (down or 0) } else { down or (up or 0) }
    mut integers.insert(_known.names[place], value)
  }
  mut makers: Dict[String, String] = Dict {}
  for entry in _known.makers.items() {
    (name, variants) := entry
    match variants.first() {
      Some(variant) => mut makers.insert(name, variant),
      None => (),
    }
  }
  World { integers, flags: _known.flags, makers }
}

/// Whether a world gives no length a negative value.
pub fn lengths_are_natural(_world: World) -> Bool {
  _world.integers.items().all(entry -> !is_length(entry.0) || entry.1 >= 0)
}

/// Whether every fact holds in a world and the goal does not.
pub fn is_counterexample(_facts: List[Formula], _goal: Formula, _world: World) -> Bool {
  lengths_are_natural(_world)
    && _facts.all(fact -> holds_in(fact, _world) == Some(true))
    && holds_in(_goal, _world) == Some(false)
}

/// Rung 1's answer for a goal under facts. It proves what the facts give, or what the facts with the goal's negation contradict; it refutes only in a world it has checked; else it passes the goal up.
pub fn static_answer(_facts: List[Formula], _goal: Formula) -> StaticAnswer {
  mut names: List[String] = [""]
  for fact in _facts {
    formula_names(fact, mut names)
  }
  formula_names(_goal, mut names)
  known := settled(names, _facts)
  if known.contradiction {
    return StaticProven { facts_contradict: true }
  }
  if proves(known, _goal) {
    return StaticProven { facts_contradict: false }
  }
  against := settled(names, _facts + [negated(_goal)])
  if against.contradiction {
    return StaticProven { facts_contradict: false }
  }
  if !reads_all(_goal) || !_facts.all(fact -> reads_all(fact)) {
    return PassedUp
  }
  for high in [true, false] {
    world := world_of(against, high)
    if is_counterexample(_facts, _goal, world) {
      return StaticRefuted { world }
    }
  }
  PassedUp
}

/// Rung 1 never proves what is false: where every fact holds, a proven goal holds (SPEC.md 8.11, `static_sound`).
law static_sound(facts: List[Formula], goal: Formula, world: World)
  requires static_answer(facts, goal) is StaticProven { .. }
    && lengths_are_natural(world)
    && facts.all(fact -> holds_in(fact, world) == Some(true))
  holds holds_in(goal, world) != Some(false)

/// Rung 1 refutes only with a world where every fact holds and the goal does not.
law refuted_has_counterexample(facts: List[Formula], goal: Formula)
  holds match static_answer(facts, goal) {
    StaticRefuted { world } => is_counterexample(facts, goal, world),
    _ => true,
  }

/// A negated formula holds exactly where the formula does not.
law negated_is_negation(formula: Formula, world: World)
  holds match holds_in(formula, world) {
    Some(held) => holds_in(negated(formula), world) == Some(!held),
    None => holds_in(negated(formula), world) == None,
  }

/// The value of a sum is the sum of the values.
law plus_adds(left: Linear, right: Linear, world: World)
  holds value_in(plus(left, right), world) == value_in(left, world) + value_in(right, world)

/// The value of a scaled form is the value scaled.
law scaled_scales(form: Linear, times: Int, world: World)
  holds value_in(scaled(form, times), world) == times * value_in(form, world)

/// Taking a fact in keeps every world where the fact holds.
law with_fact_keeps_worlds(known: Known, fact: Formula, world: World)
  requires agrees(known, world) && holds_in(fact, world) == Some(true)
  holds agrees(with_fact(known, fact), world)

/// What is known proves only what holds in every world within it.
law proves_is_sound(known: Known, goal: Formula, world: World)
  requires agrees(known, world) && proves(known, goal)
  holds holds_in(goal, world) != Some(false)

/// Before any fact, every world with natural lengths is within what is known.
law nothing_known_agrees(names: List[String], world: World)
  requires lengths_are_natural(world)
  holds agrees(nothing_known(names), world)

/// Whether a world is within everything known: each difference bound, each known form, each flag and each variant.
fn agrees(_known: Known, _world: World) -> Bool {
  count := _known.names.len()
  for high in 0..count {
    for low in 0..count {
      if _known.has[high * count + low] {
        difference := (_world.integers.get(_known.names[high]) or 0) - (_world.integers.get(_known.names[low]) or 0)
        if difference > _known.bound[high * count + low] {
          return false
        }
      }
    }
  }
  !_known.contradiction
    && _known.forms.all(form -> value_in(form, _world) <= 0)
    && _known.nonzero.all(form -> value_in(form, _world) != 0)
    && _known.flags.items().all(entry -> (_world.flags.get(entry.0) or false) == entry.1)
    && _known.makers.items().all(entry -> match _world.makers.get(entry.0) {
      Some(maker) => entry.1.contains(maker),
      None => false,
    })
    && _known.choices.all(parts -> parts.any(part -> holds_in(part, _world) != Some(false)))
}

/// Closing the difference bounds, moving range ends in and taking forced choices keep every world within what is known.
law closed_keeps_worlds(known: Known, world: World)
  requires agrees(known, world)
  holds agrees(closed(known), world) && agrees(sharpened(known), world) && agrees(with_forced_choices(known), world)
