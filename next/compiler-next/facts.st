//! Facts, each named by where it comes from, with that origin's stamp (SPEC.md 8.2, 8.7), and obligations: a goal at a node under facts.

use smt_terms.{Terms, TermId, TermError, NoSuchTerm, NotASymbol, Assertion, Not, apply, has_term, is_symbol_text, well_formed}

/// Where a fact comes from. Callees, types and laws are named by their keys; a node by its index in the obligation's definition.
pub type Origin =
  | CalleeContract { pub callee: String }
  | CalleeBody { pub callee: String }
  | TypeRefinement { pub refined: String }
  | PathNode { pub node: Int }
  | GoalNode { pub node: Int }
  | OwnCode { pub node: Int }
  | LemmaStated { pub lemma_key: String }
  | EncodingAxiom { pub axiom: String }

/// A fact: a Boolean term, its origin, and the origin's stamp when the fact was made: a callee's interface hash for its contract and its code hash for its body, a type's or a law's interface hash, the definition's own code hash for its nodes, the prover's version for an axiom.
pub type Fact = { pub origin: Origin, pub stamp: String, pub term: TermId }

/// One thing to prove: the goal at a node of a definition, under the facts that hold there. `code_hash` and `stamp` are the definition's; `part` tells the obligations of one node apart, in the order they are stated.
pub type Obligation = {
  pub definition: String,
  pub code_hash: String,
  pub stamp: String,
  pub node: Int,
  pub part: Int,
  pub facts: List[Fact],
  pub goal: TermId,
}

/// An origin whose stamp a cache entry records, with that stamp.
pub type OriginStamp = { pub origin: String, pub stamp: String }

/// Whether a text is a hash as stored: the 32 lowercase hex digits of 16 bytes.
pub fn is_hash(_text: String) -> Bool {
  if _text.byte_len() != 32 {
    return false
  }
  for byte in _text.bytes() {
    if !((48 <= byte && byte <= 57) || (97 <= byte && byte <= 102)) {
      return false
    }
  }
  true
}

/// An origin as text: its kind, then what it names.
pub fn origin_text(_origin: Origin) -> String {
  match _origin {
    CalleeContract { callee } => "contract:" + callee,
    CalleeBody { callee } => "body:" + callee,
    TypeRefinement { refined } => "refinement:" + refined,
    PathNode { node } => f"path:{node}",
    GoalNode { node } => f"goal:{node}",
    OwnCode { node } => f"code:{node}",
    LemmaStated { lemma_key } => "lemma:" + lemma_key,
    EncodingAxiom { axiom } => "axiom:" + axiom,
  }
}

/// What an origin's stamp is the stamp of: the definition's own code for each of its nodes, else the origin itself.
pub fn stamped_origin(_origin: Origin) -> String {
  match _origin {
    PathNode { .. } => "own",
    GoalNode { .. } => "own",
    OwnCode { .. } => "own",
    _ => origin_text(_origin),
  }
}

/// The digits of a number in base 16.
pub fn hex(_value: Int) -> String
  requires _value >= 0 {
  digits := "0123456789abcdef"
  if _value < 16 {
    return digits.slice(_value, _value + 1)
  }
  mut text := ""
  mut rest := _value
  while rest > 0
    decreases rest {
    text = digits.slice(rest % 16, rest % 16 + 1) + text
    rest = rest / 16
  }
  text
}

/// The name a fact is asserted under: its origin and its term's structural hash. The order terms were made in never enters it.
pub fn fact_name(_terms: Terms, _fact: Fact) -> String
  requires has_term(_terms, _fact.term) {
  f"{origin_text(_fact.origin)}~{hex(_terms.nodes[_fact.term].hash)}"
}

/// The name the negated goal is asserted under.
pub fn goal_name() -> String {
  "goal"
}

/// The assertions of a query: each fact once under its name, then the goal negated.
pub fn assertions_of(mut _terms: Terms, _facts: List[Fact], goal: TermId) -> Result[List[Assertion], TermError] {
  mut assertions: List[Assertion] = []
  mut names: List[String] = []
  for fact in _facts {
    if !has_term(_terms, fact.term) {
      return Err(NoSuchTerm { id: fact.term })
    }
    name := fact_name(_terms, fact)
    if !is_symbol_text(name) {
      return Err(NotASymbol { name })
    }
    if !names.contains(name) {
      mut names.push(name)
      mut assertions.push(Assertion { name, term: fact.term })
    }
  }
  negated := apply(mut _terms, Not, [goal])!
  mut assertions.push(Assertion { name: goal_name(), term: negated })
  Ok(assertions)
}

/// The origins an obligation's facts come from, each once, with its stamp.
pub fn origin_stamps(_facts: List[Fact]) -> List[OriginStamp] {
  mut stamps: List[OriginStamp] = []
  for fact in _facts {
    origin := stamped_origin(fact.origin)
    if !stamps.any(known -> known.origin == origin) {
      mut stamps.push(OriginStamp { origin, stamp: fact.stamp })
    }
  }
  stamps
}

/// Two facts with one name are one fact: the same origin and the same term.
law fact_names_tell_facts_apart(terms: Terms where well_formed(it), first: Fact, second: Fact)
  requires has_term(terms, first.term) && has_term(terms, second.term)
    && fact_name(terms, first) == fact_name(terms, second)
  holds first.origin == second.origin && terms.nodes[first.term].hash == terms.nodes[second.term].hash

/// A fact's name does not change with its stamp.
law fact_names_ignore_stamps(terms: Terms, fact: Fact, stamp: String)
  requires has_term(terms, fact.term)
  holds fact_name(terms, Fact { ...fact, stamp }) == fact_name(terms, fact)
