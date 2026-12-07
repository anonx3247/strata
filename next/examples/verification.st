/// Appending is associative.
law append_associative[T](a, b, c: List[T])
  holds (a + b) + c == a + (b + c)
  by {
    match a {
      [] => simplify,
      [head, ..rest] => {
        append_associative(rest, b, c)
        simplify
      },
    }
  }

contract Hash: Eq {
  fn hash(self) -> u64
  law agrees_with_eq(a, b: Self)
    requires a == b
    holds a.hash() == b.hash()
}

impl Hash for Point {
  fn hash(self) -> u64 {
    combine(self.x.hash(), self.y.hash())
  }
  law agrees_with_eq by auto
}

type Definition =
  ?rest
  | Law {
      type_parameters: List[TypeParameter],
      parameters: List[Parameter],
      _requires: Option[Expression],
      _holds: Expression,
      proof: Option[Expression],
    }

type LawProof = { _law: Key, proof: Option[Expression] }

type Statement =
  ?rest
  | Simplify { laws: List[Expression], _once: Bool }
  | Fact { _law: Expression }
  | Unfold { functions: List[Key] }
  | Witness { value: Expression }
  | Assume { condition: Expression }
  | Lemma { condition: Expression, proof: Expression }
  | Calc { first: Expression, steps: List[CalcStep] }
  | Decide { procedure: Procedure }

type CalcStep = { relation: Key, value: Expression, proof: Option[Expression] }
type Procedure = | Arithmetic | Nonlinear | Bits | Compute | Auto

// checked: a proven obligation's check is not in the compiled code
law proven_removed(d: Definition, o: Obligation where verdict(it) is Proven)
  holds !compiled_checks(d).contains(o.node)

// a proven obligation holds on every run that reaches it
law proven_holds(run: Run, o: Obligation where verdict(it) is Proven)
  requires reaches(run, o.node)
  holds condition_holds(run, o)

// checked, by the kernel alone: rung 1 never proves what is false
law static_sound(o: Obligation where static_answer(it) is Proven)
  holds valid(o)

// checked: every untrusted kernel function agrees with kernel_core
law checker_agrees(env: Environment, name: Name, term_type, value: Term)
  holds define(env, name, term_type, value).map(core) == kernel_core.define(core(env), name, term_type, value)

// checked: a cached verdict is used only for the code it was found for
law cache_exact(entry: CachedVerdict, d: Definition)
  requires used_for(entry, d)
  holds entry.code_hash == code_hash(d) && entry.stamp == stamp(d)

// a renamed definition keeps every proof
law rename_keeps_proofs(m: Module, id: Id, name: Name, o: Obligation)
  holds verdict_in(rename(m, id, name), o) == verdict_in(m, o)

// checked: a certificate's proofs replay on the code it names
law certificate_replays(c: Certificate, source: Package)
  requires executable_hash(build(source)) == c.executable
  holds c.proofs.all(p -> replays(p, source))

