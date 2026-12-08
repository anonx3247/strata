// a name the printer writes resolves back to the key it was printed from
law printed_names_resolve(m: Module, d: Definition, at: NodeIndex, k: Key)
  requires refers_to(m, d, at, k)
  holds resolve(m, d, at, printed_name(m, d, at, k)) == Ok(k)

// a rename keeps every reference's meaning
law rename_keeps_meaning(p: Package, id: Id, name: Name, at: NodeKey)
  requires renamable(p, id, name)
  holds reference_at(rename(p, id, name), at) == reference_at(p, at)

// modules and packages form a graph without cycles
law no_cycles(p: Package, m: ModulePath)
  holds !reaches(dependencies(p), m, m)

// a reference to another module's definition is to a pub one
law references_are_visible(m: Module, k: Key)
  requires refers_to_key(m, k) && k.module != path_of(m)
  holds is_public(k)

// every stored name follows its convention
law names_follow_conventions(m: Module, id: Id)
  requires m.names.contains(id)
  holds follows_convention(kind_of(m, id), m.names[id])

contract Shape {
  fn area(self) -> f64
  fn describe(self) -> String {
    f"a shape of area {self.area()}"
  }
}

impl Shape for Circle {
  fn area(self) -> f64 {
    3.14159 * self.r * self.r
  }
}

impl Circle {
  fn diameter(self) -> f64 {
    2.0 * self.r
  }
}

// subtyping is a preorder
law subtype_reflexive(t: Type) holds subtype(t, t)
law subtype_transitive(a: Type, b: Type, c: Type)
  requires subtype(a, b) && subtype(b, c)
  holds subtype(a, c)

// at most one impl for a contract with its arguments and a type
law one_impl(p: Program, tr: ContractApplication, t: Type)
  holds count(impls_for(p, tr, t)) <= 1

// a method call resolves to exactly one target, or is refused
law one_target(p: Program, c: Call where stored(it))
  holds count(targets(p, c)) == 1

// every stored match covers its subject's type
law matches_exhaustive(m: Match where stored(it))
  holds covers(m.arms, m.subject._type)

// key_of gives each definition its own key, and different definitions different keys
law ids_one_to_one(a: Definition, b: Definition)
  holds (key_of(a) == key_of(b)) == (a == b)

// a sum's members never overlap, except error types meant to merge
law sum_members_disjoint(s: SumType where stored(it), a: Type, b: Type, i: u32, j: u32)
  requires i != j && member(s, i) == a && member(s, j) == b && !(is_error(a) && is_error(b))
  holds disjoint(a, b)

// a hash read while compiling is the hash the definition has
law hash_read_is_current(reader: Definition, d: Definition)
  requires reads_hash(reader, d)
  holds hash_read(reader, d) == code_hash(d) && depends_on(reader, d)

// every capability parameter is used, itself or through a callee
law capabilities_used(f: Function, p: Parameter where it.mode == Capability)
  holds uses(f, p)

// a function shown as pure reaches no capability, extern call other than a pure one, or spawn
law pure_is_pure(f: Function where shown_pure(it))
  holds !reaches_capability(f) && !reaches_impure_extern(f) && !reaches_spawn(f)

// run: a value has its node's type (preservation)
law values_have_their_types(d: Definition where stored(it), n: NodeIndex, run: Run)
  requires evaluates(run, d, n)
  holds has_type(value_at(run, d, n), type_of(d, n))

// run: a narrowed variable holds a value of the narrowed type where the narrowing holds
law narrowing_holds(d: Definition, v: NodeIndex, at: NodeIndex, run: Run)
  requires narrowed(d, v, at)
  holds has_type(value_of(run, v, at), narrowed_type(d, v, at))

// run: a variance computed for a parameter is safe for every subtype pair
law variance_safe(g: TypeDefinition where covariant(it, 0), s: Type, t: Type)
  requires subtype(s, t)
  holds subtype(apply(g, [s]), apply(g, [t]))

