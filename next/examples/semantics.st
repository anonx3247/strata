// equal arguments give equal results to a function without capabilities
law pure_is_deterministic(f: Function where shown_pure(it), a: Arguments, b: Arguments)
  requires a == b
  holds call(f, a) == call(f, b)

// Euclidean division
law euclidean(a: Int, b: Int where it != 0)
  holds a == b * (a / b) + a % b && 0 <= a % b < abs(b)

// a value bound once never changes
law values_never_change(run: Run, x: Binding, at: Time, later: Time)
  requires at <= later && !mutable(x)
  holds value_of(run, x, at) == value_of(run, x, later)

// a float operation gives a finite value or panics
law floats_stay_finite(run: Run, op: Operation where is_float(it))
  holds is_finite(result(run, op)) || panics_at(run, op)

// a check is left out of the compiled code only when it is proven
law checks_removed_only_when_proven(d: Definition, check: NodeIndex)
  requires !compiled_check(d, check)
  holds proven(d, check)

// a mut argument holds what the callee left in it
law in_place(run: Run, c: Call, p: Parameter where it.mode == Mutable)
  holds after_call(run, c, place_of(c, p)) == at_return(run, c, p)

law children_first(d: Definition, parent: NodeIndex, child: NodeIndex)
  requires is_child(d, parent, child) && !is_body(d, child)
  holds child < parent

law bodies_last(d: Definition, body: NodeIndex, other: NodeIndex)
  requires is_body(d, body) && !inside_a_body(d, other)
  holds other < body

law binder_in_scope(d: Definition, usage: NodeIndex)
  requires node(d, usage) is Local
  holds in_scope(d, binder_of(d, usage), usage)

law map_identity(n: Node)
  holds map_children(n, x -> x) == n

law map_children_maps(n: Node, f: (Node) -> Node)
  holds children(map_children(n, f)) == children(n).map(f)

// what termination proofs over trees rest on
law children_smaller(n: Node, c: Node)
  requires children(n).contains(c)
  holds size(c) < size(n)

type Module = {
  doc: Doc,
  imports: List[Import],
  definitions: List[Definition],
  names: Dict[Id, Name],
  local_names: Dict[NodeKey, Name],
  docs: Dict[NodeKey, Doc],
  comments: Dict[NodeKey, Comment],
}

type Import =
  | WholeModule { module: ModulePath, alias: Option[Name] }
  | Names { module: ModulePath, names: List[ImportedName] }

type ImportedName = { key: Key, alias: Option[Name] }

distinct type Doc = List[String]
distinct type Comment = List[String]

