Ideas for possible future changes to Strata and its tools: not built, not decided. Bugs are in BUGS.md, design problems in ISSUES.md, decisions in REBUILD.md.

## Language

### Named arguments at calls
Proposed (user, 2026-11-27): arguments named at every call (`send(to: user, message: text)`), as in Swift and Flutter, so parameters get full-word names that say what a comment would. Rules so far:
- **Punning** as in records: an argument that is a variable of the parameter's name is written bare (`send(to: admin, message)`).
- **One-parameter functions are named too** (the name is often useful). A parameter whose name starts with `_` may be written without its name at calls: any parameter, not only the first (`fn max(_a, _b: T)` is called `max(x, y)`), read as `_a` in the body. Every other parameter is named at calls. Unnamed arguments fill the `_` parameters in order, named ones go by name; the `_` parameters come before the named ones, so `f(x, y, limit: 3)` reads left to right (to settle in the spec). A bare `_` keeps its one meaning, a value thrown away (user, 2026-11-28). Note: in Rust and Python `_x` means "unused", which agents may read into it.
- **Grouped parameters**: `fn max(a, b: T)` means `a: T, b: T`, as in Go. Sugar only: the stored form lists each parameter with its type, and the printer groups them back (user, 2026-11-28).
- **`self`** is never named (method calls use dot syntax). **Spreads** give no names (the spread record's type says which fields fill which parameters).
- **`mut` and `cap` stay written**, on the value: `grow(items: mut list)`, punned `grow(mut items)`, the same text as the declaration `fn grow(mut items: List[T])`.
- **Function types carry parameter names** (user, 2026-11-27): `(item: T) -> U`, so calls through a function value are named too, and a lambda's parameters take the names its expected type gives (`xs.map(item -> item.price)`): the lambda passed to `map` always reads the same. A lambda may bind its own names (`xs.map(p -> p.price)`); a named function passed as a value must have the expected type's parameter names as well as its types, since equal types can mean different things; otherwise the call site wraps it in a lambda that maps the arguments, where the call shows each name (user, 2026-11-27).
- **Result names are optional**, as in Go: `-> (low: I64, high: I64)` names them for `ensures`; otherwise `it` is the result, `it.0`, `it.1` its parts. In `requires`, `it` is the parameter when there is only one.
- Stored as core in parameter order; the printer writes the names and leaves out punned ones, so renaming a parameter renames it at every call site with no edit.
- A parameter's name is part of the interface: renaming it is a breaking change, and `rename` rewrites every call site in the package (user, 2026-11-27).
- **Optional arguments can be left out**: a parameter with a default (`timeout: Duration = seconds(30)`, `limit: Option[I64] = None`) is omitted at calls that don't need it; no `None` written (user, 2026-11-27; see "Parameter defaults").
- **An impl may add parameters to a trait's method only if they have defaults**, so a call through the trait still fits. A capability can't have a default (that would be authority from nowhere), so a method that may need capabilities takes them as a trait argument chosen per impl (`Component[E, O, C]` with `C` the exact record of capabilities, `{}` for none). Where that record type is `{}`, the argument is left out at calls (sugar for passing `{}`), so pure impls show no capabilities anywhere (user, 2026-11-27).
### Richer mocks (user, 2026-12-06)
Removed for now, because the design needs more thought; `mock T` gives only do-nothing methods. Two kinds were tried: a mock that runs its contract's ghost state from what each `ensures` determines (`mock T with Ghost`, #926, merged, then removed), and one giving, for each call, a generated result meeting the method's `ensures` (`mock T with Generated`, #980, closed unmerged).

### A power operator: `x ** 2` (user, 2026-11-28)
`a ** b` is the trait call `Pow.pow(a, b)`, like every operator. It binds tighter than unary minus and is right-associative, as in Python: `-x ** 2` is `-(x ** 2)`, `2 ** 3 ** 2` is `2 ** (3 ** 2)`. Core implements it for the number types (integer powers with a natural exponent, floats); array types implement it per element, for NumPy-like code.

### Pipes: `print(t, view) |> parse |> desugar` (user, 2026-11-28; to try with lab trial 5)
- `a |> f` is `f(a)`: the piped value fills `f`'s first `_` parameter; a later step's other arguments go in parentheses (`|> parse(mode: strict)`). A function with no `_` parameter can't be piped into: an error at the pipe.
- A pipe starts from an ordinary call, whose arguments are all written as usual (`print(t, view) |> parse`). The parser also accepts a plain value first (`x |> print |> parse`), which gives the same tree.
- Sugar only: the stored form is the nested calls. The printer shows a call whose `_` argument is itself a call as a pipe, so only chains of two or more calls are piped (`print(x)` stays as it is). A call that gets the chain in another argument stays a call, with the pipe inside: `max(5, [x ** 2 for x in xs] |> sum |> sqrt)`.
- `|>` binds more loosely than calls and `!`/`?`, more tightly than comparisons, so laws read without parentheses: `holds print(t, view) |> parse |> desugar |> elaborate == t`. A pipeline as a value is a lambda: `x -> x |> parse |> desugar`.
- Open: `it` in a step's arguments to place the piped value elsewhere (`|> max(5, it)`); left out until the trial shows chains that read badly without it.

### `Option` and `Result` without wrapping
Proposed (user, 2026-11-27; to settle in the spec, section 6). The type notations here (`T?`, `A ! E`) are optional view settings; the default shows `Option[T]` and `Result[A, E]`, which read clearer (REBUILD.md "Notation is a reader's setting"). Aim: no `Some`, `Ok` or `Err` written, and errors from callees added to a function's errors with no wrapper types or conversions.
- **First idea: plain unions** (`T? = T | None`, `Result = T | E`). Two costs ended it: flattening (`T?` of a `U?` is `U?`, so `get` on a `Dict[K, V?]` can't tell a missing key from a stored `None`), and the need for success and error types to be disjoint, which needs negative bounds (`T` not `None`, `T` not `Error`). Negative bounds make adding an impl a breaking change and can't be checked once for generic code.
- **Recommended: sums with implicit wrapping**, as Swift does for `Optional`. `Option[T]` and `Result[T, E]` stay sums underneath, so nothing flattens and `T` may be anything, an error type or another option. But where a `T?` is expected, a `T` is wrapped as `Some` by the checker, and where a result is expected, a success value or an error value is wrapped as `Ok` or `Err` by its type. `None` is written as is. Patterns match the inner value directly (`u: User =>`, `None =>`, `NotFound { path } =>`). The stored tree holds the wrapping (it is sugar, rule 7), and the printer hides it.
- **The error side is a union of error types**: `fn load(...) -> Config ! NotFound | Denied | BadToml` (syntax to settle) is `Result[Config, NotFound | Denied | BadToml]`. `x!` returns `x`'s errors from the function (each must be in its declared union) and gives the value; `x?` does the same for `None`. `x except NotFound { … }` handles one error, and the rest remain. As in Zig's error sets: no wrapper enums, no `From`, no `map_err`. Members of the error union are distinct types, so they never overlap.
- **Merging in generic code**: `fn retry[T, E: Error](attempt: () -> T ! E) -> T ! E | TimedOut` called with an `attempt` whose `E` is itself `TimedOut` returns `T ! TimedOut`: the caller can't tell an attempt that timed out from `retry` giving up, and in `except { e: E => …, TimedOut => … }` both arms match one value. Wrappers would be common, since generic code over errors is common (user), so: the union merges and arms are tried in order (the first that matches wins, the same for every instance, so generic code is verified once). No `without` bounds (user, 2026-11-27): traces say which layer failed. Every error type with `Error` carries its trace, readable in code (`e.trace`: the sites it was raised at and passed up through, each `!` adding one), so a program can also act on it. Not a capability: the trace depends only on the code that ran, so a function stays pure.
- **Why the error side may merge and `Option` may not**: a union merges only equal types. `NotFound | NotFound` is one `NotFound`, the same error, whoever raised it (as in Zig; a caller that must know which callee failed names its own error type holding it). Two `None`s of a `V??` mean different things, so `Option` (and `Result`'s `Ok`/`Err`) stay sums.
- **Three forms of `except`** (user, 2026-11-27), each sugar for the next:
  - `x except { block }`: the error is ignored, the block (any code, ending in a value) gives the result: `get_user(name: "bob") except { None }`.
  - `x except { Pattern => … }`, arms over the error's members, is `x except e { match e { Pattern => … } }`.
  - `x except e { block }` is `match x { Ok(v) => v, Err(e) => block }`.
  The arms form is told from a plain block by its `=>`. With arms for every error the result is a `T`. With arms for some, the unhandled members stay errors (the core adds an arm per remaining member returning it as `Err`), so the result is `T ! Remaining`, followed by `!` or another handler. `or { block }` is the same for `None`.
- **Precedence in types**: `!` binds loosest and splits a whole type into success and errors, at most once at the top: `A ! B | C` is `Result[A, B | C]`, `A | B ! C | D` is `Result[A | B, C | D]`. Any other reading needs parentheses: `(A ! B) | C`, `A | (B ! C | D)`. Postfix `?` binds tightest: `User? ! DbError` is `Result[Option[User], DbError]`; `A | B?` is `A | Option[B]`, `(A | B)?` is `Option[A | B]`.
- Matching on `Ok`/`Err` is rarely needed (`except`, `or`, `!`); the core keeps the constructors, so a `match` can still name them.
- **Constructors are left out only where the types decide them** (user's concern, 2026-11-27: people who never see `Some`/`Ok`/`Err` must still meet them when they matter). Where the types don't decide, the checker asks for the constructor: the inner `None` of a `T??` is written `Some(None)` (a bare `None` is always the outermost); `Result[NotFound, Denied]`, whose sides overlap under `e: Error`, needs `Ok(…)`/`Err(…)` in its arms. A value is wrapped as many times as its expected type needs (`String` into `String??` is `Some(Some(s))`); a pattern of a bare type matches through every layer when that type is in only one place; `?`, `??`, `or` and `except` each handle one layer. Messages and hover show the full types; `view --core` prints the tree with every constructor.
- **An optional type always defaults to `None`** (user, 2026-11-27; replaces `p?: T`): a parameter or record field declared `Option[T]` (or `T?` in that view) may always be left out and is then `None`. One notation, one meaning: no TypeScript-style split between "may be left out" (`p?: T`) and "may hold nothing" (`p: T | undefined`, `null`). The default comes from the declared type as written, not from a type parameter that happens to be instantiated with an `Option`, so generic code means the same for every instance.
  Where `None` would carry a meaning that must not be forgotten ("never expires", "no timeout", "leave unchanged" in a patch), the type should be its own sum with no default (`Expiry = Never | At(Time)`, `Change[T] = Keep | Set(T)`), so every writer has to choose.
- Aliases name groups (`type ConfigError = NotFound | Denied | BadToml`); a tool can show or write the union a body actually returns.

### Sugar never depends on types (user, 2026-11-28, after lab trial 3, #648)
The pipeline is `parse` (text to a surface tree: the core nodes plus markers for what is left to infer: a type, a constructor), `desugar` (surface to surface, by syntax only, never by types), `elaborate` (type check, fill the markers, record call targets; gives the stored, fully typed core) and `print` (core to text, with a reader's settings). Rules:
1. Parsing only turns sugar into core, never the reverse: a hand-written `match` is stored as a `match` even when it has a handler's shape; only `except` makes an `except`.
2. Choosing sugar is the printer's, on the typed core, where every constructor is explicit: it shows a sugar or hides a constructor only where reading the text back gives the same node.
3. A left-out constructor is inference, like a left-out type: a marker the elaborator fills, not sugar.

The laws, with `t` a stored core tree, `s` any text and `view` a reader's settings:
```
law stored_round_trip(t: Core, view: Settings)
  holds elaborate(desugar(parse(print(t, view)))) == t

law printing_is_stable(t: Core, view: Settings)
  holds print(elaborate(desugar(parse(print(t, view)))), view) == print(t, view)   // follows from stored_round_trip

law sugar_choice(n: Node, context: Context, view: Settings)
  requires shown: chosen_sugar(n, context, view) == Some(text)
  holds elaborate_in(context, desugar(parse_node(text))) == n
```
`stored_round_trip` holds for every tree and every setting; `sugar_choice` is the per-node form the printer is checked against, and the whole law follows from it by induction over the tree. The other direction, text back to the same text (`print(elaborate(desugar(parse(s))), view) == s`), does not hold and isn't wanted: layout, a written `Some` the types decide, a hand-written handler-shaped `match`, or a written type that inference gives are all printed in the one canonical form. What holds instead is `printing_is_stable`: text the printer made comes back unchanged. Also from `stored_round_trip`: two different trees never print the same under one setting.

From #648 for the spec: constructors are decided at every path that stores a tree (`edit`, `merge-file`, upgrades); sites include list and dict elements and lambda bodies; traces cover sums as well as records; a pattern binding one member of an error union (`e: NotFound =>`) is needed; a hidden `Ok(())` prints as a plain `return`. Errors that must stay apart (a request never sent, a response failed) are different types; a union merges only values of one type.

### `derive Error` from a type's text
`derive Error` makes `message` the value's ordinary text (its `Debug`/`Display` form: `NotFound { path: "app.toml" }`), so an error type needs no hand-written method unless it wants a better message (user, 2026-11-27).
### `[]T` for lists
Proposed (user, 2026-11-27; spec sections 2 and 6): `[]T` is sugar for `List[T]`, as in Go and Zig. A prefix binds tighter than `|` and looser than postfix `?`:
- `[]A | B` is `List[A] | B`; a list of either is `[](A | B)`.
- `[]User?` is `List[Option[User]]`; an optional list is `([]User)?`.
- `[]T ! E` is `Result[List[T], E]` (`!` loosest, as above).
Why `[]T` and not Swift's `[T]`: with types as values (generics as functions over types, `comptime`), `[I64]` would also read as a list holding the type `I64`; `[]I64` can't be an expression. It also leaves `[4]T` for a fixed-size array ("Unboxed fixed-size arrays in the language"). `Dict[K, V]` and `Set[T]` keep their names.

### Types as values (lab trial; REBUILD.md "Types are values")
The test case (user, 2026-11-27): `type Patch[T: Record] = Record { fields: [for f in T.fields: Field { name: f.name, type: Change[f.type], default: Keep }] }`, and `impl[T: Record] Patchable for T` with `patched` and `apply` written once using `T.make(for f in T.fields: …)` and `self.(f.name)`. So `bob.patched(Patch[User] { title: Set(None) })` works for every record, with no derive. In the lab today only part of this exists (`derived fn`, `Self.fields`, `f.of(x)`, `Self.make`, `comptime for`); missing are types made by a function, generics applied to compile-time types, field access by a compile-time name, and writing a field by one. Laws to prove once: `x.patched(Patch[T] {}) == x`; a `Set(v)` field is `v` and the others unchanged; `apply` agrees with `patched`.

Built in the lab (branch `lab-types-as-values`, for everyone, no flag; Claude, 2026-11-28). Open points it raised:
- A type function is stored as `comptime fn Patch(comptime T: Type where it.kind is Record) -> Type`, and `Record { fields: e }`, `Change[t]` as calls of `std.typing.record` and `std.typing.applied("Change", …)`. `applied` names the type by a string: the stored form needs a reference by id. A `Type` made by `applied` has only its name and arguments (its kind is `Param`).
- A made type is a record keyed by its type function's id and its arguments' ids, named as its call is written with qualified names (`patching.Patch[shop.User]`); it exists only while compiling, never stored. `Patch[User] { .. }` is stored as a constructor named `Patch[User]`, read back by parsing the name: constructors need a type node.
- In a type function, `default: Keep` is code: stored as `Some(std.typing.default_of(Keep))`, it is the made type's default as an expression. `std.typing.Field.default` stays text for the descriptions derives read (`std.cli`'s help).
- A blanket impl's body is checked once against its kind (a model type whose field has an unknown type), then written out for each type the program uses, made types included; a type lacking what it requires gets none, and the use that needs it says why. Still per type: the checker's and `verify`'s view of the body, and its compile cost (a used patch type gets its own impl, so 40 records make 80 impls). Making an impl only where a call resolves to it needs the checker's resolution (the rebuild's "calls record what they resolved to"). Two blanket impls of one trait with the same parameter name are one definition (`impl Show for T`). A blanket impl outside its trait's package is an error.
- `verify` can't prove the Patch laws: not for every `T` (no sort for "any record", the template has `x.(e)`), and not per type (calls through a trait with type arguments see only the trait's contract; a law with a trait parameter isn't compiled for fuzzing).
### Parameter defaults
Only record fields have defaults. A parameter default would let a spread or a call leave that parameter out. Open: whether a default is filled in where it is stored or where it is called, as for record fields. (Claude, 2026-11-25)

### Operators through special methods
The syntax for ranges, slices and steps (`a..b`, `xs[a..b]`, `0..n by 2`) could desugar to special methods (`@range`, `@slice`, `@step`) that std traits implement. The same mechanism would give `==` and `<` on user types, so an ORM condition reads `Todo.done == false`. Open: which operators are special, and how the prover sees a user's `==`. (user, 2026-11-21)

### Indexing dicts: `d[k]` and `d[k] = v`
`at` has no `Dict` version. `d[k]` would require the key to be present, an obligation for `verify` as an index in range is. (Claude, 2026-11-20)

### A filter written on a value: `xs where it > 0`
The refinement syntax could filter a list. It reads like a refinement type, which may confuse. (user, 2026-11-20)

### More patterns in lambdas
Lambdas take patterns as parameters, but not an explicit tuple pattern `((i, x)) -> …`, a nested one `(acc, (k, v)) -> …`, or typed parameters where a pair is expected. A bare record pattern `{ x, y }` (without the type's name) is not a pattern anywhere. Each is a syntax change to ask about. (agent report, 2026-11-25)

### Defaults for refined aliases
`type Port = Int where … = 8080` would give a default to every field or option of that type. The user set it aside. (user, 2026-11-20)

### Structural records: a refinement that implies the bound's
A nominal record's refined field must have the same written type as the structural bound's. Accepting a refinement that implies it would need the solver at check time. (Claude, 2026-11-26)

### One form for builtin calls in printed code
`len(xs)` and `xs.len()` are both accepted. The printer could pick one form (the method form in chains) so code reads the same everywhere. (Claude, 2026-11-20)


### Capabilities marked in types
A capability parameter is marked with a keyword, the way `mut` marks a parameter changed in place: `fn main(cap console: Console, cap fs: Files)`. A reader sees at once which parameters reach the outside world. Clearer than a sigil (`*Console` reads as a pointer, `@Console` as an annotation), and agents already know the `mut` pattern. Call sites are marked too, as `mut` arguments are (`greet(cap console)`), so a reader sees a capability being handed on. That is the point (user): every call that hands on a capability, and so may have effects, is visibly marked. It is function colouring by a keyword, written at every signature and call site on the path, as `async` is; the threading refactor (REBUILD.md L5) is only an edit aid that writes the parameters and marks for you. To settle in the spec, sections 1 and 6: whether `cap` is also required on fields and locals that hold a capability. (user, 2026-11-27)
### Assurance levels
Per package or module, like SPARK's levels: default (unproven checks run, a broken one panics); checked (a function with unproven contracts gives callers a `Result` with a contract error); proven (the build refuses any unproven contract or partial operation); bounded (termination, stack depth and memory proven too). Open: names, and whether "bounded" is within reach with counted, immutable values. (user, 2026-11-22)

### Two solvers, each for its strengths
Z3 and cvc5 are both wired in. A query could go to cvc5 when it holds strings or large Unicode regex classes, to Z3 otherwise, or to both with the first definite answer taken. This pairs with full-Unicode regex proofs, which Z3 can't decide. (user, 2026-11-20)

### Verification fast enough to run with every check
Two tiers: a fast pass next to the type check with a small budget per query, then a slow pass in the background with full limits and fuzzing. A long-running verification server would keep the tree, the call graph and the verdicts, and re-verify on each change. Open: what an agent sees while the slow pass runs, and whether `edit` waits for the fast pass. (user, 2026-11-20)

### More loop invariants derived from the code
Not derived yet: a prefix fact for a list only pushed to (`take(xs, len(xs₀)) == xs₀`), frame facts for dicts (keys not inserted keep their entries), modular facts of induction variables (`i % 2 == i₀ % 2`), steps by a variable amount, and relevance by data dependence instead of by name. Each removes some written invariants. (Claude, 2026-11-25)

### Quantifiers over a dict's entries
`all(d.items(), f)` is modelled only at the keys the code reads, and `all(d, f)` on a `Dict` or `Set` itself has no overload. A real quantifier over the entries would let helpers over dicts become SMT definitions stated once per query, which examples/tasks needs. Mutually recursive helpers could be seen through the same way (`define-funs-rec`). (Claude, 2026-11-25)

### Fuzzing code that reaches `extern`
`verify` never runs code that reaches an `extern` function, so it stays unproven or skipped. Options: run only pure C, allow C only inside capabilities, or run such code in a child process. (user, 2026-11-26)

### Solver-made inputs when few random ones pass
Today the solver is asked for inputs only when every random one fails a `requires`. Asking it when the acceptance rate is low, and mutating its models, would help types the solver models that the program has no builder for. (Claude, 2026-11-25)

### State graphs, cheaper
`view --graph` is off: on examples/tasks it took minutes and gigabytes with most moves unknown. A cheaper design would ask fewer questions per function, give a cheap answer when the solver can't settle one, and bound memory. A run's graph could also show `mut` parameters if the trace printed them. (user, 2026-11-26)

### Laws under interleavings
A law says what one worker sees alone. Laws over interleaved calls on a `shared` trait would say what holds when workers race. (Claude, 2026-11-25)

### `assumed` for dependencies
A dependency's contracts could be taken as assumed, so a package is verified against them without verifying the dependency. (roadmap, 2026-11-22)

### Lemmas inside traits and impls
Lemmas are top-level only. Lemmas in `impl` and trait blocks, and a `calc` step with its own `by`, would let proofs sit next to what they are about. (Claude, 2026-11-26)

### Revisit the `decreases` defaults
Picked without asking: one clause per loop or function (a tuple for several), stored as the body's first statement, an unproven clause makes the verdict "may not terminate", and the runtime check covers only direct self-calls (mutual recursion has none). Each is easy to change. (Claude, 2026-11-25)

### Proofs for the kernel: laws, obligations and tactics
Proposed (user asked, 2026-11-28; spec section 8; tried by lab-trials.md trial 1).
- **`law` is the one keyword for a named, proven statement**; `lemma` and a trait's `invariant` fold into it. `invariant` stays only on loops. A law has parameters (the universally quantified variables), optional `requires` (hypotheses), `holds` (the statement: an expression, or a block of statements ending in one, so `mut` methods can be stated without `old`), and an optional `by` proof; with no `by`, the ladder tries static analysis, then Z3.
- **Where a law sits says who proves it**: at the top level or in a module, it is a theorem, proven once (generic laws by parametricity, from their bounds' laws); in a trait, an obligation every impl proves (`proof name by …` in the impl, or nothing for the ladder); a generic law at the top level (`law equal_means_same_hash[T: Eq + Hash](a: T, b: T)`) is a theorem too: it must follow from its bounds' laws, and if it doesn't, that is an error, never a silent new obligation. An obligation across traits goes in a trait: `trait Hash: Eq { law agrees_with_eq(a: Self, b: Self) requires a == b holds a.hash() == b.hash() }`, so the trait that adds the requirement names the other as a supertrait (user, 2026-11-28). A proven law is a fact callers can use (the lab's laws aren't).
- **A trait's invariant becomes a law over `Self`** (`law size_nonnegative(s: Self) holds s.size() >= 0`); each impl proves it, usually from a refinement on its own type. A type's own invariant is a refinement (`where`).
- **Induction is recursion**: a proof is a `match` on the value, and a recursive variant's arm calls the law on the smaller value (`append_assoc(rest, b, c)`), checked for termination like any recursive function. There is no separate `induction` or `cases`: splitting on a value is `match`, splitting on a condition is `if`, as in code (user, 2026-11-28).
- **Proof steps in programmers' words, not Lean's** (user, 2026-11-28): `match x { … }` and `if c { … } else { … }` split a proof; `simplify by law1, law2` rewrites with the named laws until nothing changes (`by` names laws as everywhere else; `simplify once by law` for a single step); `use law(args)` finishes with a proven law or a named assumption (Lean's `exact`/`apply`); `lemma h: p by …` proves and names a step; `unfold f` uses `f`'s definition; `calc` chains equalities and inequalities; `witness e` gives the value for an `exists`; `arithmetic` (linear integer arithmetic), `nonlinear`, `bits`, `compute` (evaluation); `auto` is the ladder. No `intro`: assumptions are named in `requires` and variables are the law's parameters, so nothing needs introducing; a `for all` or `==>` inside a goal is stated as a lemma with its own parameters and `requires` instead. Small Lean steps (`constructor`, `left`, `right`, `rfl`) are left to `simplify` and `auto` until a trial shows one is needed.
- **Proofs are Strata code**: laws and their proofs are definitions in modules, stored in the tree and checked by `verify`; no separate proof file format. The lab's `.kp` files are a trial convenience only.
- **Full names in the kernel** (user, 2026-11-28): `TypeVariable`, `TypeApplication { name, arguments }` (generic types and functions are both applications: `List[Int]` is `TypeApplication { name: "List", arguments: [Int] }`, `Int -> Bool` is `TypeApplication { name: "Function", arguments: [Int, Bool] }`); terms `Variable`, `Constant`, `Application`, `Lambda`, `LambdaParameter`; a theorem's parts `assumptions`, `conclusion`, `depends_on`; rules by what they do (`equal_to_itself`, `chain_equalities`, `for_all_from_arbitrary`, …), never `refl`, `mk`, `dest_eq`.

### Atoms from another module's type in your own unions (user, 2026-11-30)
Variants are atoms, so any union can list another type's variant: `X | None | Keep`. Proposal: forbid listing an atom that is a variant of another module's type (`None`, `Some`, `Ok`, `Keep`) in your own types; a module declares its own atom instead (std.sqlite's `type Null`). The reason: nested in `Option` or `Patch`, the borrowed atom reads as two things to a person (`Option[Int | None]`: `None`, or `Some(None)`), though the values stay distinct (unwrapping is only syntax and keeps `Some(None)`). Undecided: whether standalone atoms another module declares for sharing stay allowed.

### One keyword for `race` and `select`

(2026-12-09, not decided.) `race` starts each arm as a task, so two `recv` arms can both take a value before the loser is cancelled, and the loser's value is lost; a losing `send` arm may already have delivered. `select` performs exactly one channel operation. Proposal: one keyword, defined as a select over channel operations.

- Channel arms (`recv`, `send`, `clock.after`) are waited on together, and only the winner happens.
- Any other arm is desugared to a spawned task whose result goes to a one-shot channel, so it too is a channel operation, and a losing task is cancelled (its resources close as on any path).
- Ties: first written wins; in test runs the scheduler's seed picks among ready arms, so tests explore orderings.
- Hazard: arm kind is syntactic, so moving `ch.recv()` into a helper turns it into a task arm that can lose a value. The checker warns when a task arm's body can receive or send on a channel. Later, a helper could return the operation as a value (`-> Recv[Job]`, as Concurrent ML's events), which removes the hazard.

## Memory and speed

### Axioms as definitions (user, 2026-11-28)
Each kernel axiom is its own public function, taking the statements it is about and returning the theorem: `pub fn and_gives_left(p: Statement, q: Statement) -> Theorem` (`Statement`: a `Term` of type `Bool`, a refinement). No lookup by name (`axiom("…")`), no `Result` for a missing name, no placeholders `P`/`Q` substituted afterwards, no `axiom_names()` list (the list is made from the definitions). They are built as terms in the kernel, not written in law syntax, so the untrusted translator never makes an axiom.

### Datatypes for the kernel from type values (user, 2026-11-28)
The kernel's datatypes are made from the same `std.typing.Type` values as everything else ("Types are values"), by one ordinary function, replacing the type half of the lab's `kernel_translate`:
```strata
fn datatype_of(T: Type) -> DatatypeDefinition {
  DatatypeDefinition {
    name: T.name,
    type_parameters: T.parameters,
    variants: match T.kind {
      Record => [(T.name, [for f in T.fields: logic_type(f.type)])],
      Union => [for v in T.variants: (v.name, [for f in v.fields: logic_type(f.type)])],
    },
  }
}
```
- A function over types whose result is a `Type` is written `type` (`Patch[T]`); one whose result is any other value is a `fn` (`datatype_of`). Both run at compile time; a `Type` parameter needs no `comptime`.
- Made types (`Patch[User]`) become datatypes with no extra code.
- `datatype_of` is untrusted; the kernel's `define_datatype` still checks what it is given (nesting it supports, an inhabited type) before stating any fact.
- This gives laws per type. One law for every type (the Patch laws for every record `T`) needs the logic to talk about type values: records as maps from field names, `x.(f.name)` as a lookup. That is the Patch-laws trial's question.

### Mutability belongs to the variable, and reaches everything it holds (user, 2026-11-28; for the memory trial)
Values are values: `xs[i].age = 31` makes a list whose element `i` differs, so "an immutable list of mutable records" would change a value that is meant to be fixed, and its `==`, hash and proven facts (`ensures xs == old(xs)`) would stop holding. So, as in Swift (`let`/`var`) and Rust (`let`/`let mut` over owned data):
- `xs: List[Account]`: nothing reachable from `xs` changes. `mut xs: List[Account]`: its length, its elements and their fields may all change.
- No `mut` inside types (`List[mut T]`) and none in comprehensions.
- Changing one element without the rest: `bump(mut xs[i])`. The callee can change that record and nothing else of the list; the limit is in the call.
- Some fields fixed: the type's own API (private fields, methods, invariants), not each list of it.
- Many places seeing the same changing thing is shared identity, not mutability: a separate, visible type, `Shared[T]` (below, open). Most shared state stays in actors or channels.

It fits frozen snapshots (spec §10): an immutable value is immutable all the way down, so it can be shared between tasks unchanged. The memory trial checks the rule on its program.

`Shared[T]` (user, 2026-11-28; proposal for the memory trial):
- **What it is:** a box with its own count. Copying the handle shares the box. `s.snapshot()` returns the value inside, as an ordinary value (its count goes up). `s.mutate(mut x -> …)` writes inside the box in place, even when the box is shared. The value inside follows the usual rule, so a snapshot taken earlier is copied before the write and never changes. Only the box is changed from more than one place.
- **Example:** one document in two panes, `type Pane = { doc: Shared[Doc], scroll: Int }`. Typing in one pane shows in the other. With plain values each pane has a copy. With ids into a store (`docs: Dict[DocId, Doc]`), every function drawing or editing a pane needs `docs`. Ids into a store stay the first recommendation, and `Shared` is for when passing the store everywhere is too heavy.
- **Writes need `mut` on the handle:** `fn f(s: Shared[T])` reads, `fn f(mut s: Shared[T])` may change it, and the caller writes `mut s`.
- **Not across tasks:** no sending, no capture by `spawn`, so counts stay non-atomic and there are no races. Shared between tasks is an actor.
- **No `==` or hash:** content changes over time. `same(a, b)` compares identity.
- **Cycles:** a `Shared` type may reach itself only through `Weak[T]`, a handle that doesn't count. `w.shared()` gives `Option[Shared[T]]`: `None` once the box is freed, else a handle to snapshot or mutate through. A cycle of strong handles is a type error, so leaks are impossible. The error names the cycle and suggests where a `Weak` goes, for example: "`Doc` reaches `Pane` and `Pane` reaches `Doc` through `Shared`: they would keep each other alive. Make one of the links `Weak`, usually the one back to the owner: `panes: List[Weak[Pane]]`." Back pointers are `Weak` (`Doc` holds `List[Weak[Pane]]`). A general graph is a store holding every node strongly, `type Graph = { nodes: List[Shared[Node]] }`, with every edge `Weak[Node]`. It's the ids-into-a-store pattern with handles for ids, and a removed node's edges read `None`. No shape of data is ruled out. Rejected: freeing cycles per scope (a handle couldn't outlive its scope) and a cycle collector (pauses, costs you can't predict).
- **Verification:** facts about what a box held last until a call that may write a box of that type (one taking `mut Shared[T]`, directly or through its callees). `Shared[T] where invariant` is assumed on `snapshot` and required by `mutate`.
- **The trial measures:** how often the real program needs `Shared` beside ids and actors, and how often `Weak`.

Open: whether `Locked[T]` between tasks is ever needed beside actors.

### `Owned[T]`: one owner, no count, on the values that ask for it (user, 2026-11-30; for a memory trial)
Counting stays the default, and a better default than Rust's `Rc<T>`: values are immutable and updated in place when held once, so no `RefCell` or `make_mut`. `Owned[T]` is ownership asked for on a few values, as C++'s `unique_ptr` or Rust's `Box`: a borrow check on those values only.
- **One owner, no count word.** It can't be copied, only moved. It's freed at its owner's last use, which is the earliest correct moment, so there's no `free` to write.
- **Moves are written.** Every move says `move`, at a binding as at a call (user, 2026-11-30): `y := move x` is correct, and `y := x` is an error at edit ("`x` is `Owned`: write `move x` to give it to `y`"). The same for `return move x`, a field (`T { f: move x }`) and an assignment (`y = move x`). A later use of `x` is an error that names the line of the move. A plain parameter borrows (§10's parameters are borrowed), `mut x` changes it in place, and `move x` at a call gives it away, as `mut x` and `cap x` are written today. So a reader sees every place ownership changes hands, as `mut` and `cap` show changes and authority.
- **What it's for:**
  - handing a large value to another task with no copy and no `frozen`: the same memory changes hands, and no two threads ever count it;
  - foreign memory and handles (C buffers, GPU memory, mapped files, trial 17's device buffers) held without a count;
  - hot paths where counting must be absent by type, not by what the optimizer infers.
- **Checked like the duty to close.** "Moved, then used" is the same path analysis as §9.3's duty (#771). A value that must be freed explicitly, in an order of its own, is a `Resource`: leaks, double frees and uses after free are all errors at edit. No unchecked `free`.
- **Containers.** A record, list or sum holding an `Owned[T]` must be owned itself, or `filter` and `map` would have to free what they drop. First rule: an `Owned[T]` goes only into a type declared owned. Loosen it if a real program needs it.

Example:
```strata
buf: Owned[Bytes] := Owned(read_file(path)!)
alias := buf                  // error: `buf` is `Owned`: write `move buf`
total := checksum(buf)        // borrowed: buf is still yours
compress(mut buf)             // changed in place
tx.send(move buf)             // the receiving task owns it now, no copy
print(buf.len())              // error: `buf` was moved to `tx.send` on line 5
```

The trial measures first: how many count operations are left in std.http's server and the compiler's hot paths after Perceus and in-place updates, and what handing a large buffer to another task costs as `Owned`, `frozen` and a copy. If counting barely shows, only task handoff and foreign memory justify the type.

### Uniqueness inferred at compile time (user, 2026-12-11: the chosen direction)
Counting stays the language's model, with no annotations. The compiler finds the values that are never shared and treats them as owned: no count operations on them, freed at their last use, changed in place without a check. One analysis replaces three things done separately today: the in-place check (`count == 1` before a write), dup/drop removal in the count pass, and the moves of `Owned`.
- **Unique**, for a value made at an allocation site: it is only moved or lent, never kept twice, and stored only into a unique holder, by move. Lent means the callee does not keep it (`elaborate/keeping.strata` already tells kept from lent).
- **Across calls** through summaries: per parameter, kept or lent; per result, fresh (made in the callee and given back unshared) or not.
- **Generic bodies** made once for many types (`shared_class` in lowering) see no type, so they need a summary per instance or a unique variant of the instance.
- **Measure first** (step 1, `.claude/handoffs/l7-uniqueness.md`): how many allocation sites a simple analysis proves unique, and how many of the remaining count calls fall on them.
- `Owned[T]` stays for what must be unique by type (task handoff, foreign memory); inference covers the rest.

### Single owner by default (set aside, 2026-12-11)
The alternative to inference: every value has one owner, as in Rust. Moves are implicit, `clone()` is written, and `Shared[T]` is a counted value asked for where sharing is wanted. Set aside for its costs:
- **Deep clones for shared trees.** A tree read from two places (an index, a syntax tree kept by several passes) is either cloned whole or wrapped in `Shared` at every node.
- **Field reads.** Reading a field out of a borrowed record either moves it (not allowed from a borrow) or clones it, so `x.name` needs a borrow type or a clone.
- **Container noise.** Lists and dicts of shared values become `[]Shared[T]`, and every `get` returns a borrow or a clone.
- What it gives in exchange: no counts at all unless asked, and costs visible in the text. Inference gives the same where it can prove uniqueness, without the noise.

### Allocators as values, sticky placement (user, 2026-12-10)
One form for every allocator: arenas, frozen regions, pools, atomic counting. Each allocator decides how its blocks are counted. A value stays in the allocator it was made in. Discussion and measurements: PR body, and `.claude/handoffs/memory-rethink.md`.

- **Kinds.** The default heap has no name: values go there when nothing says otherwise. `pool` is a counted allocator with its own pages, so its values stay together and its memory goes back as a whole. `arena` is a region: uncounted inside, freed at once. `frozen` is a region that any task reads uncounted. `arc` counts with atomics, for values several tasks hold and release.
- **Counting belongs to the allocator.** Each page records its allocator, and a dup or drop does what the target block's allocator says: count normally, count atomically, or nothing (arena, frozen).
- **Forms.** `A { body }` runs the body with allocator `A` and has the body's value: `mut world := world_memory { World.new() }`. `A (inputs) { body }` names its inputs. Inputs have no modes at the use site: how an allocator takes them is its own definition (an arena borrows them uncounted, `frozen` freezes them, a pool captures them). An allocator that offers choices takes them as named arguments. The parentheses are optional when the kind allows captures. Inputs stay explicit and are never inferred. `arena (inputs)` with no braces is an allocator value: it holds its inputs for its whole life, and can be passed, stored, or put in a `global`.
- **Sticky.** Updates in place (`mut world.add(e)`, `push`, field writes) grow a value where it is. A new block stored into a value goes to that value's allocator. A value made elsewhere is stored by pointer and stays where it is.
- **Destinations.** `mut world.add(arena { enemies() })`: the arena's temporaries are freed at its end, and its result is built directly in `world`'s allocator (the destination is passed down). Where the compiler can't tell the destination, the result is copied once at the end. The same mechanism places what an outside value written in place receives (an arena body changing `tree`) in `tree`'s allocator.
- **No marker on signatures.** Placement never changes a result (`memory_invisible`), so allocators are used by name anywhere, including global ones, with no `alloc` parameter. Closing is a change to the allocator, checked like a channel's duty to close.
- **Closed while still held.** An allocator counts what is held from outside it, one count for the whole region. Closing it while something is still held panics in development builds (naming the allocator and the held value's type), and leaks in release builds. Where the duty-to-close analysis proves nothing is held, there is no check.
- **Open.** Parsing `name { … }` against record literals and `if`/`while`/`for` heads (resolve by what the name is; no allocator blocks in conditions without parentheses). A frozen value (`snapshot := frozen (routes)`) as the answer to SPEC §10.4's republished snapshots. `arc` against §10.5's captures shared by the scope. Whether an arena's inputs may still be changed in place while the arena lives.
- **First trial.** The compiler: `frozen` for the index, an arena for lowering each function, the results kept where they are made. Comes after the page allocator.

### Modules as single-instance objects (user, 2026-12-10)
A module's `global mut`s are the fields of its one instance, its functions are its methods, and its laws are invariants of that instance. Global state then always carries the name of the module it belongs to. Model: browse's `Session` singleton (static instance, static methods) becomes the module `session`.

- **Within the module**, globals are used freely, with no threading.
- **From outside**, a call that changes the module's state is marked: `mut session.go(tab, url)`. Only the module whose state changes directly is marked. The mark doesn't spread: `server.handle()`, which calls `mut session.go`, isn't marked at its own callers, as `mut x` marks only that `x` changes. The full set of state a function changes is inferred and shown by `view` and the editor. `pure`, and laws that need purity, are checked against it.
- **Prefixes.** A function that reads or writes global state is always called with its module's name or alias (`session.tabs_open()`, `mut s.go(…)`, after `use wbd.session as s`). A function that touches no global state can be imported bare. So a bare call is a helper, and a prefixed call touches a module's state. Types and helpers can be imported bare, or reached through an alias without listing them.
- **Module laws** must hold at every entry to and exit from a `pub` function, as class invariants do in Eiffel and Dafny. Internal functions may break them in between. A caller that knows nothing about a function's body still knows what it can't do to the module's state.
- **Tasks.** As in SPEC §10.8: a `global mut` is reached only by `main`'s task, unless it is an `Atomic` or a `Mutex`.
- **Related languages.** SPARK's `Global` aspects (inferred, checked when written), Koka's inferred effects, Dafny's `modifies` (mandatory, heavier).

### Self-compile in under a second
`check` after a one-function edit is under a second; `build` after one is about 4 s. Left: keep resolver errors, lint and unused-definition results per definition; decode lazily or hold the trees in a long-running process; keep each definition's expanded and typed tree by its key; make `unique` and `kept_by` incremental over the call graph; reuse each function's IR; link packages with C through lld; compile std's library in parts. (user, 2026-11-24)

### Names as symbols throughout the tree
Names in the tree are strings. Symbols (integers into one table) would make comparing and hashing names cheap, but the change touches about 3000 sites and gains a few percent now. Worth doing once the tree is stable. (user, 2026-11-24)

### The stored tree without sugar
Store the program desugared and let only the printer put sugar back. Fewer node kinds for every pass and nothing desugared twice. Each piece of sugar needs a shape of its own so the printer gives back what was written; sugar that depends on other definitions (`derive`, `comptime`) stays as written. (user, 2026-11-24)

### Codegen through LLVM's builder
Codegen writes IR text that is then read back. Calling the builder from codegen's emit sites, with operands as handles, would save the string building (about 0.3 s on compiler/). (Claude, 2026-11-24)

### Less counting
Ideas not built: values of types whose values are all constants (enums) as immortal; a dict lookup that returns a borrowed slot instead of an `Option`; arenas for decoding and compile-time values; string interpolation as one runtime call; tracking fields in the static uniqueness analysis; moving a variable at its last use (needs liveness). (Claude, 2026-11-24)

### Lanes for growing lists
After Goose: a list grown in a loop gets its own bump area, so it stays at the top while the loop's other objects go elsewhere. Large lists outside arenas are also not handled. (coordinator, 2026-11-26)


### Lists sized from the loop that fills them
A list made empty before a loop that pushes onto it in most iterations is made with room for the loop's count (`len(xs)` of a `for` over `xs`, `b - a` of a range), so it is never grown. Pushes under a branch still count: room for the count is at most one oversized block, freed or shrunk when the list is done. Growth itself stays lazy: a buffer grows only when a push finds it full (as the lab does: `list_push_owned` checks `used == cap` before writing), so filling a list to its capacity and emptying it never reallocates. (user, 2026-11-27)

### Flat and interned representations by derive
A sum type keeps its meaning in code (`type MyTree = Atom | Children(List[MyTree])`, built with constructors, taken apart with `match`, recursion as usual), and a derive picks how it is stored:
- `derive Flat`: the nodes of one tree in arrays, one entry per node in postorder (a tag array, a payload array, children as index ranges into a child array). A value of `MyTree` is a handle: the tree's arrays (counted once, as one block) and a node index. `match t { Children(cs) => … }` reads the tag at the index and gives `cs` as a list of handles into the same arrays; constructors append to the arrays of the tree being built, children first, which is the order a bottom-up build makes them anyway. Costs: a subtree is never changed in place (a change copies the path to the root, or rebuilds); keeping one small subtree keeps the whole tree's arrays alive.
- `derive Interned`: each distinct value stored once in a table; a constructor looks its value up before making it, so equal values are the same index and `==` is one comparison. For names, types and prover terms; diff, merge and the prover then compare subtrees in one step.
- Both are representation, not type: the derive generates the constructors, the pattern readers (the views `match` uses) and `Eq`, and proves them against the plain sum's (`match` on a flat value gives what it would on the plain one), so code and proofs never see the difference.
- Parallel: a frozen flat tree is read by any task without counting. Built in parallel, each task fills its own arrays and a join concatenates them, shifting the indices; an interned table is sharded by hash, or each task interns locally and a merge renumbers.
- Known in other systems as data-oriented ASTs (Zig's compiler, Carbon), struct-of-arrays layouts, and hash-consing. Without this, `derive Tree` gives only the traversal interface (fold, rewrite, find over the plain layout). (user, 2026-11-27; L6 for the derive, L7 for the layouts)
### Unboxed fixed-size arrays in core (user, 2026-11-24; updated 2026-11-29: wanted, for the lab)
A core array type with a fixed length and packed elements, for fast computation and for handing data to C, BLAS and GPUs without copying.
- **Fixed length:** set when it is made and never changed (no `push`); `[4]T` when the length is known at compile time, as a value type parameter (`Array[T, N]`, tried with `Matrix[R, C]` in #655), and a length chosen at run time otherwise. Indices are proven in bounds, so compiled code has no checks where the proof holds.
- **Packed:** elements stored at their own size, `[]U8` as bytes, `[]s32` as 4-byte ints, `[]Float` as C's `double[]`. Today a `List` stores every element in a 64-bit slot (runtime.c, "the elements as 64-bit slots"), so a `List[Float]` buffer is already a `double[]` from its offset, but a `List[I32]` or `List[U8]` isn't packed.
- **Written in place** with `mut`, as lists are, and copied only when held twice.
- **Crosses `extern c`** as a pointer and a length: read-only for a plain parameter, written back for `mut`. Today only numbers, `Bool`, `String` and handles cross, so `cudaMemcpy`, a BLAS `dgemm` or Metal can't be given data.
- **std.array** (n-dimensional, over a `List[Float]` today) would sit on it, and its `matmul` could call BLAS or the GPU.
- Open: whether views (slices sharing the buffer) are part of it or of std.array; alignment for SIMD and GPUs (16, 64 bytes); how it relates to `List` (a `List` built over one?).

### GPUs through `extern c`, then generated kernels (user, 2026-11-29; direction, not in REBUILD.md)
The PyTorch route first: Strata orchestrates, and precompiled libraries do the GPU work (CUDA's runtime, cuBLAS and cuDNN have C APIs; Metal and MPS on macOS through a small C shim, since their APIs are Objective-C). Big operations then run at full speed whatever the host language, and Strata's compiled calls cost less per launch than Python's. Needs: the arrays above crossing `extern c`; freeing a handle when its last reference goes (a device buffer's `cudaFree`), which `extern c type` handles can't do today; `blocking` (#714) on the calls that wait for the GPU; Linux for CUDA (the lab is macOS arm64 only). Shapes as value type parameters make a mismatched `matmul` a compile error. Later, Triton's step: kernels written in a restricted Strata subset (no allocation, no counting, no runtime calls; numbers, fixed arrays, records and loops, close to `noalloc`) compiled through LLVM's NVPTX, AMDGPU or SPIR-V backends; Apple publishes no backend for Metal's AIR, so Macs would go through generated Metal source. Low-precision floats (f16, bf16, FP8) matter there: `Float[e, m]` beside it.
First trial: a packed `[]Float` crossing `extern c`, a free function run when a handle's count reaches zero, and `Array.matmul` through Accelerate's BLAS or MPS on this Mac, timed against std.array's own `matmul` and NumPy.


### A Strata front end over PyTorch's libraries (user, 2026-11-29; long-term direction, after the GPU entry)
Keep PyTorch's kernels and C++ core (ATen and autograd, in libtorch) and give them a Strata front end, so models move between Python and Strata.
- **Generated, not hand-written:** every operator is described in `native_functions.yaml` (about 2,000). A generator writes a thin C wrapper over libtorch's C++ API (catching C++ exceptions and returning error codes) and the `extern c` declarations, as Rust's tch-rs does. A new PyTorch release is a regeneration.
- **Models in and out:** weights as safetensors (a JSON header and raw bytes), read and written in plain Strata over packed arrays. Whole models as TorchScript or `torch.export`/AOTInductor programs, loaded and run through libtorch. A model defined as Python code (an `nn.Module` subclass) can't come over, only its exported graph and weights.
- **A 1:1 API:** the operators come from the generated layer; `torch.nn`, the optimizers and the data loaders are Python over those operators, and would be rewritten in Strata.
- **What Strata adds:** shapes and dtypes as type parameters (`Tensor[Float32, [B, 784]]`), so a mismatched `matmul` is a compile error and index bounds are proven. The design work is each operator's shape rule (broadcasting, reductions, reshapes) as a type, with an escape for shapes known only at run time.
- **Needs first:** packed arrays crossing `extern c`, a handle freed when its count reaches zero, and C++ exceptions turned into `Result` (lab-trials-2 trials 17 and 18). libtorch is about 1 GB, with an MPS backend on macOS.
- **Order:** packed arrays and BLAS/MPS; safetensors in Strata; generated bindings with tensors as handles; a TorchScript or exported model run on the Mac's GPU against Python; then the typed layer; then `nn`, optimizers and a training loop in Strata.
### The runtime optimized with the program
The runtime is a native object linked into each program, so its calls are never inlined. LTO of the runtime into the program would need bitcode parts and LTO at each link. (Claude, 2026-11-25)

### A larger stack for native `main`
The JIT runs `main` on a larger stack; a native binary could too, so recursion depth doesn't depend on how a program is run. (Claude, 2026-11-23)

### SIMD, left open after SPEC §12.13 (user, 2026-12-07)
`ROA`, `Vector`, chunks and `Lanes` are in SPEC §12.13. Left open:
- `Add` and the other operators on `Lanes[T]`, lifted field by field from `T`'s own, so `points[c] = points[c] + offsets[c]` works on whole rows.
- Padding a partial chunk with a copy of a real row instead of 0, if "obligations hold only on the lanes on" proves hard to state for the kernel.
- A record mixing field widths (`f32` with `f64`): `Lanes` takes the widest field's width; whether another choice is ever better.
- Choosing a width while running, for one binary on several CPUs: written by the program as a `match` on `cpu.features()`, never generated.

### A deterministic scheduler for tests
`strata test` could run tasks on a seeded scheduler, try several orders and replay a failing one, as loom and shuttle do, chosen by the test runner's `RunMode`. (user, 2026-11-22)

### Blocking `extern c` calls on a scheduler
A blocked C call holds a whole OS thread. Go hands that thread's other tasks to a new one; Strata could do the same. (Claude, 2026-11-22)

### Cancelling a `blocking` C call
A `blocking` `extern c` call (#714) runs on a helper thread while its task is parked, and runs to its end: cancelling the task waits for it. It could be cancelled through a hook the declaration names (as `sqlite3_interrupt` does for SQLite), or by leaving the helper to finish alone while the task unwinds. (green-tasks merge, 2026-11-29)

### Logging as a value, and `debug`
(user, 2026-11-27; replaces an ambient log channel)
- **A log is a value**: `Logger` is a buffer of entries, made anywhere (`log := Logger {}`) and passed as `mut log: Logger` to what logs. Writing to it changes only that value, so a function that logs stays pure and verifiable, and its signature shows that it logs. Nothing is written out until a function with a capability does it: `fn main(cap files: Files) { … files.append("app.log", log.text()) }`. No singleton (an implicit global, written to by many tasks at once); a task logs into its own `Logger`, and the parts are joined when the tasks finish (in order, or by time).
- **`debug e`**, a statement for looking at a value while developing: `debug f"step {i}: {total}"`, or `debug total`, shown with its expression's text, like Rust's `dbg!`. It prints to stderr under `strata run` only; `build`, `test` and `verify` remove it, so it can appear in any function without a capability and never changes a result. Its expression must be pure (no capability, no `mut`), since it is removed.

### Supervision beyond one task
Memory budgets per supervised task (running out as that task's panic), restart helpers in std (one-for-one, all-for-one), supervised scopes, and cancelling every blocking I/O call, not only `read_line`. (user, 2026-11-22)


### Shared state across tasks
Values are never shared mutably; a task that owns state serves it to others (an actor). Sketch:

```strata
type CacheRequest =
  | Get { key: String, reply: Sender[Option[Bytes]] }
  | Put { key: String, value: Bytes }

/// A cache shared by any number of tasks; copies of it are cheap (a sender).
type Cache = { requests: Sender[CacheRequest] }

fn serve_cache(requests: Receiver[CacheRequest]) {
  mut entries: Dict[String, Bytes] = dict()
  for r in requests {          // ends when the last Cache is dropped
    match r {
      Get { key, reply } => reply.send(entries.get(key))
      Put { key, value } => entries[key] = value
    }
  }
}

impl Cache {
  fn get(self, key: String) -> Option[Bytes] {
    (reply, answer) := channel()
    self.requests.send(Get { key, reply })
    answer.receive() or None
  }
  fn put(self, key: String, value: Bytes) { self.requests.send(Put { key, value }) }
}

fn start_cache(s: Scope) -> Cache {
  (requests, inbox) := channel()
  s.spawn(serve_cache(inbox))
  Cache { requests }
}
```

- **A shared capability** is the same shape: `impl Db for Pool` where `Pool` is a handle to the task that owns the connections; tasks receive `db: @Db` (a copy of the handle), and the trait hides that a message is sent. A test passes a `mock Db` instead.
- **Read-mostly state** (configuration, route tables, a game world's static map): the owner publishes frozen snapshots on a watch channel (it keeps only the latest value); readers take the current snapshot and read it without counting or copying.
- **std could give the generic form**: `actor(initial, (state, request) -> state)` returning a handle, with `ask` for requests that reply, so most programs write only the state type and the update.
- Cost: one message hop per access on the green scheduler; batched requests or snapshots where that is too much. (user asked for the sketch, 2026-11-27; REBUILD.md L3)
### Proofs about allocation and copies (user, 2026-12-04; replaces "Cost of a function" and "Fully in-place functions")
Facts about memory a function uses, proven, in three levels from cheapest:
1. **No allocation** (`noalloc`; Koka's `fip` its strict form, constructors reusing what an input gave up). A fact about the counted MIR: no allocating instruction, every callee `noalloc`. Checked statically on the MIR stage types (no solver, no run-time cost); a failure names the instruction and its source line.
2. **No copies** (`inplace`): every `Unique` in the function is proven held once, so no copy happens at run time. Needs the static held-once proof that `update_in_place` wants; a failure names the value held twice.
3. **Bounds:** a contract over a ghost count of bytes allocated, `ensures allocated <= 2 * len(xs) + 64`, with sizes from the MIR's layouts; loops need invariants over the count. RAML (Hoffmann's automatic amortized resource analysis) shows bounds polynomial in input sizes can often be inferred; time bounds ("cost of a function": terminating but exponential) the same way, counting steps.
- **O notation as a contract** (user, 2026-12-04): `ensures allocated in O(len(xs))`, `ensures steps in O(n log n)`. Solvers are poor at "there exist constants", so the tool infers a concrete bound (`16 * len(xs) + 48`), proves that, and keeps the constants as the O contract's evidence; a hand-written concrete bound is the fallback.
  - Unproven, it is fuzzed by measurement: run many sizes and shapes, fit the growth (trend-prof, Aprof). One large value proves nothing (a naive quicksort is quadratic only on sorted input), so this stays a fuzzed verdict, never proven.
  - Time needs a unit (MIR steps, calls, or comparisons for a sort, the easiest). `log` comes from recurrences (`T(n) = 2T(n/2) + n`), solved by the master theorem or Akra–Bazzi (verified in Isabelle by Eberl) as one std lemma the kernel uses.
  - Size needs a measure: `len`, a derived `size` for trees (the one `decreases` uses).
  - Order: concrete bounds (allocation, comparisons); inferred constants for polynomial O; recurrences for `n log n`.
- Prior art: Koka `fip`/`fbip`; RAML; Liquid Haskell's amortized complexity; time and space credits in Iris and CFML; SPARK and Ada's `No_Allocators`; Zig's explicit allocators. Rust, Lean, Dafny, Verus and F* prove nothing about allocation.
- These are facts about compiled code, so they hold for one compiler (stamped like any proof). Until §10's compact layouts land (every record and `Some(x)` is a heap block today), little passes level 1.

### Specifications that matter: suggested laws, unused contracts, weak specs (user, 2026-12-04)
Benchmarks of agents writing verified code (vericoding, arXiv 2509.22908; "Verified but Vacuous", 2611.05590) find the weak point is the specification, not the proof: agents forget laws, write contracts nothing needs, or write ones too weak to mean anything. Contracts belong where something uses them, not on every function: refinements cover most input restrictions.
- **Suggested laws** (`strata suggest`, on demand). From a function's examples (SPEC section 2, `example`, built late) and its shape, `strata` proposes laws an agent would miss, each only if fuzzing finds no counterexample and the examples agree, proven ones first:
  - from shapes: inverse pairs (`encode`/`decode`, `parse`/`print`: a round-trip law), idempotence (`normalize`, `sort`, `dedupe`), length kept (`map`, `sort`), the output sorted or a permutation of the input (`sort`), commutativity and associativity of a binary operation on one type, monotonicity;
  - from examples: a generalisation of what the examples share (`clamp(5, lo: 0, hi: 3) => 3` gives `clamp(x, lo, hi) in lo..=hi`).
  - Prior art: QuickSpec, Hipster, Daikon (invariants guessed from runs).
- **Unused contracts** (`strata audit`, on demand, never in every `verify`). The prover records which facts each proof used (the unsat cores section 8 keeps), so:
  - an `ensures` no proof in the package uses is reported: removed for a private function; for a `pub` one it is a promise to others, so reported as unused here only;
  - a `requires` the body proves without, and that guards no partial operation, is reported for removal;
  - a refinement implied by the type or the other contracts is reported as redundant.
- **Checks nothing relies on.** A contract left unproven is checked at run time so that what relies on it stays sound. When nothing relies on it (no proof uses the fact, no partial operation needs it), the check buys nothing: `audit` reports it, and `build` may leave it out. Validating input is not a contract's job: that is a `Result` (errors are values).
- **Weak specifications** (`audit --strength`). Mutate a function's body (flip a comparison, drop a branch, return an argument): if every contract, law and example still holds for a mutant, the specification doesn't pin the behaviour that mutant changed, and `audit` shows it. Catches `ensures true` and its subtler kin.
- **Contracts that restate the body.** An `ensures` that is the body again (after inlining, the same normal form: `fn is_adult(p) -> Bool ensures result == (p.age >= 18) { p.age >= 18 }`) proves nothing and is reported for removal, whatever the return type. Not a ban on `ensures` for `Bool` functions: an `ensures` that gives a simpler reference for a faster body (`binary_search(xs, x)` with `ensures result == xs.contains(x)`), or a one-way fact (`result ==> overlaps(a, b)`), is the point of a contract.
- **Helpers not worth a name.** A private function used once (or twice), whose body is one short expression and which has no contract or law of its own, is reported with an inline rewrite (`fix --inline`), as the rule against trivial constructors does.
- **Checks as dear as the work.** An unproven contract checked at run time can cost as much as the function (a permutation check after a sort, a property over every pair). `audit` estimates each check's cost from its loops against the body's and reports the dear ones, each with the choices:
  - prove it (the obligation is shown as a hole);
  - check it only in tests and debug builds;
  - assume it: written `assume`, an unproven fact taken on trust like an `extern`'s contract, listed by `audit` and in a release's certificate as trusted, never silently.
- **What "vacuous" means: one test per kind.** A contract of `f` is a predicate on its inputs and result. Each kind has a check the prover can run:
  - *proven from nothing*: the assumptions contradict (a `requires` no input meets, an unreachable branch). Check: the unsat core holds only assumptions; or `assert false` proves there (Dafny's `--warn-contradictory-assumptions`).
  - *true of any body*: the `ensures` holds when `f`'s body is replaced by an arbitrary value of its type (`ensures len(result) >= 0`). Check: prove it with the body havocked. It says nothing about `f`.
  - *vacuous in a part* (Beer et al., Kupferman and Vardi, for temporal logic): a conjunct or atom can be replaced by `true` or `false` and the proof still goes through. Check: replace each in turn.
  - *the body again*: equivalent to the body and no simpler (cost, size). Check: equivalence by SMT plus a size comparison.
  - *weak*: wrong bodies satisfy it. Check: structural mutants that survive (nl2postcond's completeness, SpecFuzzer). Its strongest form: does the spec determine the result? Check `S(x, a) && S(x, b) ==> a == b`; if not, the counterexample shows which part of the result is free ("the order of `result` is unconstrained").
  - *unused*: no proof uses it (unsat cores; Tomb's static coverage). *Redundant*: implied by the rest (Dafny's `--warn-redundant-assumptions`).
- **A witness for every contract.** Each `requires` comes with a call it refuses and each `ensures` with a mutant body it rejects, shown with the contract (Kupferman and Vardi's "interesting witnesses"). An agent writing a contract sees at once whether it bites: "this `ensures` also accepts `fn sort(xs) = xs`".
- **Examples check the spec both ways.** Every example must satisfy the contracts (soundness), and the same example with its expected value changed must break them (completeness at that point). Cheap, and it ties examples to laws.
- **Contracts asked for by callers (abduction).** When a caller's proof fails for want of a fact about a callee's result, the prover proposes the weakest `ensures` on the callee that would close it, and proves it in the callee. Contracts appear where they're used, the counterpart of "unused".
- **Laws expected from traits.** A trait lists the laws its implementations usually have, as suggestions, not obligations: `Add` associativity and commutativity, `Mul` with `Add` distributivity, `Ord` totality, `Hash` agreeing with `Eq`. Each is fuzzed, then proven or offered; a refuted one is written down as an anti-law (`law not commutative for Concat`), so it isn't suggested again and readers see it.
- **Lazy laws and free theorems.** A generic law over a shape (`law [T, F: Fn(List[T]) -> List[T]] ...`) applies to every function of that shape without being written, and the prover pulls it in when a proof needs it. Parametricity gives many for free (Wadler, "Theorems for free!"): a generic `f: List[T] -> List[T]` commutes with `map`. Each lazy law a proof used is a suggestion to write it explicitly.
- **Proven laws as optimizations.** A proven equation is a sound rewrite: an e-graph saturates with the package's laws and picks the cheapest form by cost (egg). GHC's `RULES` do this unproven and fragile to inlining; here only proven laws are used, on user types as well as numbers (`map f . map g` fusion, a `Matrix` distributivity).
- **Theory exploration** (QuickSpec, Hipster, TheSy): enumerate small equations over a module's functions, test them, prove the survivors, and offer the ones not already implied. The source for suggested laws beyond shapes and traits.
- **Business theorems: small because they're about a model and are properties, not functions** (user and Claude, 2026-12-04, after spolu's question: business theorems risk being as long as the code). Don't formalise what the code computes; formalise the shapes that stay one line whatever the code's size: conservation (nothing added is lost or doubled), one-way states, never lost (a paid order is never deleted), agreement (the total shown is the sum of the lines), authority (only checkout charges), idempotence (a retried `pay` charges once), eventual outcome (every paid order ends shipped or refunded). Formulas that *are* the logic (pricing) get fences (never negative, discount within the total, monotone in quantity) and examples. Tools: states as members of a sum with transitions as functions between them; ghost state and trait-level `ensures` with `old` (exist); capabilities for authority; eventual outcomes checked at run time when unproven.
- **Laws about the program: `core.reflect`.** No new kind of law: a law whose `holds` calls compile-time reflection is evaluated while compiling, the static rung of the ladder.
  - `core.reflect` reads the package's definitions as values, as type values already are: `functions(module)` with their signatures, `callers(f)`, `calls(f)`, `transitions(T)` (the graph of functions from one member of the sum `T` to another). Like `key_of`, they exist only while compiling, and reading them makes the law depend on those interfaces, so stamps re-check it when a function is added or its signature changes.
  - `law no_way_back holds !transitions(Order).reaches(Paid, Cart)`; `law only_checkout_charges holds callers(Payments.charge).all(f -> f.module == "shop.checkout")`; layering (`domain` never imports `http`). Prior art: ArchUnit, CodeQL.
  - A closed world is needed: a law about a sum's transitions holds for all code only if its members' constructors are private to their module; `check` refuses one about a type anyone can build.
  - **Provenance and singletons** (user, 2026-12-04): `constructors_of(T)` (functions whose body builds a `T`), `holders(C)` (functions given a capability `C`), `call_sites(f)`, `runs_once(site)` (not in a loop, a recursive function or a spawned task, reached once from `main`).
    - Only one entry point: `law only_parse_builds_ast holds constructors_of(Ast).all(f -> f == key_of(parse))`, with `Ast`'s constructor private (closed world).
    - Provenance by composing them: `Ast` only from `parse(Tokens)`, `Tokens` only from `join([]TokenChunk)`, chunks only from `lex`, and `holders(Files)` only in `compiler.lex`: every `Ast` comes from what the lexer read. Parallel lexing makes chunks, a different type; only `join` makes the one `Tokens`.
    - One at a time: `Owned[Tokens]` (moved, never copied). Created once per run: `law tokens_made_once holds call_sites(join).len() == 1 && runs_once(call_sites(join)[0])`. Counted values can't be "one": `t2 := t` is the same value held twice.
  - Types aren't identities: `Paid -> []Item -> Cart` goes back through the items. Either `reaches` follows every type, or the real property (per order id) is a ghost law on the store (`rank(self.status[id]) >= rank(old self.status[id])`). The structural law catches design mistakes at once; the ghost law states the business fact.
- **Measuring it:** once the rebuild compiles, run a vericoding-style set (a slice of arXiv 2509.22908's Dafny and Verus tasks, translated) with agents in Strata, Dafny and Verus: success, proven fraction, vacuous-spec rate, cost.

## Tools

### A content-addressed store derived from the text files (user, 2026-12-11)
Text files stay the source and the default. Beside them, a store of definitions keyed by the hash of their content, built from the text as an index and a cache, and shared across worktrees (one store per machine, not per checkout).
- **Partial work.** `view`, `edit` and `check` of one definition read only it and what it depends on, from the store, not whole modules.
- **Structural diffs.** Two versions compare definition by definition: renamed, moved, changed, with the unchanged ones skipped by hash.
- **Derived, never authoritative.** It can be deleted and rebuilt from the text at any time; a worktree that changes a file updates its entries, and the others keep theirs by hash.

### Structure-aware views and automatic generalization (user, 2026-12-01)

Settled 2026-12-04: the folded views are dropped, since text is the source and has no reader settings. Generalization went into SPEC.md as `fix --generalize` (section 14.3) and derives with exceptions (section 2.3).

### Working on code: editor sessions, a canvas, and todos on nodes (user, 2026-12-01)
- **Edit sessions with a language server.** `edit --editor` writes its text to a session folder (`.strata/edit/`), with each file's source map: text range → `NodeKey`, and the hashes it was printed at.
  - A `strata lsp` reads these files. Go to definition prints the target's module into the session and jumps there. Hover shows the type, contracts, docs and verdict.
  - Diagnostics run `edit`'s path in memory as you type. Semantic tokens carry the "unusual impl" colour, and inlay hints show inferred types.
  - Code actions work on the subtree under a selection: generalize, rename by id, fill a hole, expand a derive, move, verify. An action that doesn't check leaves the buffer as it was.
  - Saving goes through `edit`, all or nothing. A definition changed underneath since it was printed is merged node by node, as `merge-file` does, and a conflict becomes a hole.
- **A canvas for the person, not a shared workspace.** The agent edits as it does now, mostly out of sight, since most of its edits are details the person doesn't care about. The canvas shows what is relevant to the person, as slices:
  - heuristics by default: what a definition refers to and what refers to it, top-level entry points with their call trees folded, and the structure-aware folding above;
  - plus what the agent is taught to bring up: a new trait, a changed signature, a law it can't prove;
  - plus what the person pins.

  - **automatically, from the agent's own words**, with no work by the agent. A name in backticks or a code example in its messages is matched against the definitions in scope, ranked first among those it changed in this session. Each match is drawn on the canvas as the message appears: "I changed `foo`" brings up `foo`, with its change.

  **A timeline.** The canvas keeps every state it showed, each tied to the message or change that caused it, so the person can step back to what it showed earlier and forward to now.

  It updates live from the stored hashes. Nodes in view blip when they change, and changes out of view gather in a short list. A tour is a sequence of slices. The person can type in it, rename and run actions, all through `edit`.
- **Todos on nodes, like holes.** A request about a piece of code is a todo attached to its node: "prove this", "rename to `withdraw`", "take a `Duration` here", "implement".
  - **Where they come from:** written in the canvas or the editor on a selection, or made by the agent from a spoken or typed message ("prove these three, rename that"), each placed on the node it is about.
  - **What's in one:** its text, who asked, and a kind where one fits (`prove`, `implement`, `rename`, or free text).
  - **Anchored to a `NodeKey`**, so it survives edits and renames. It sits in its own table beside `comments`, outside every hash.
  - **In text** it prints as a marked comment above its node, so writing one in the editor adds it.
  - **`strata todos`**, like `strata holes`, lists them with their node's goal and context. An agent works through them, alone or by subagents: `prove` climbs the ladder (`auto` first, then a subagent writing the proof) and pings when done.
  - **When one is done**, it is removed by the change that does it, so git's history shows what each request became. The canvas shows open todos on their nodes and marks the ones done since the person last looked.
- **Todos are committed** (user): they reach whichever agent or person picks up the work, and the open list is part of the project's state, as holes are.
- Open:
  - how an agent learns what the person wants on the canvas (notes in the project? rules learned from what the person pins?);
  - the first experiment: `strata serve` showing one module's slice with todos, `implement` and `prove`, and blips.

### Release proof certificates (user, 2026-11-30)
A release ships its executable with a proof certificate bound to it: the hash of the code each proof is about, the hash of the executable built from that code, and for each check its evidence, not a "proven" flag: the kernel's proof term, the static step (run again), or Z3's unsat core replayed. Anyone checks a release by recomputing the hashes and checking the evidence again with the trusted kernel, so a certificate edited by hand or by an agent fails, with no signing key to protect. It matters because a proven check has no runtime check in the build: a forged verdict would remove one from shipped code. Undecided: how Z3 verdicts are carried (unsat-core replay, or through the kernel), and that the build is reproducible enough for the executable's hash to be checked.

The local `strata.proofs` (#743) stays a cache for speed: it can be edited or rewritten, and is trusted on the machine that wrote it.

### Fuzzy pickers for people at a terminal (user, 2026-11-28; for the lab)
Commands given no target, at a terminal, open a fuzzy picker; with a target, or not at a terminal (agents, scripts), they behave as now.
- `strata` writes candidates as lines (`module.name  kind  first doc line`) and runs `fzf` with a preview of `strata view` on the highlighted line. fzf isn't shipped: without it on the PATH, a numbered list (or, later, our own matcher in Strata).
- `strata edit`: pick a definition, edit that definition's text in `$EDITOR`, store it on save as `edit` stores what it is given.
- `strata view`: pick a definition, view it with its slice folded around it (what it calls, what calls it); in the picker `ctrl-r` references, `ctrl-c` callers, `ctrl-t` tests and laws that mention it.
- `strata find`: fuzzy over names, doc lines and contracts at once, previewed in context.
- `strata log`, `strata tour`: pick a change or a stop, previewed as its node diff.
- Fuzzy ranks text; it complements `strata search` (structural), and can pick among a structural search's results.

### Structural search and rewrite: `strata search`
A pattern is Strata code with holes (`?x`, `...`, `(?x: T)` for a typed hole), with `--where` conditions on types, regexes and modules, `--text` over strings, comments and docs, and `--rewrite` that previews and applies an edit. Saved rules in strata.toml could run in `check` as lint. Names in a pattern mean what they resolve to. (user, 2026-11-24)

### Fault locations
Runtime faults could print each frame as a location (`DEF@HASH/PATH`) shown as code, with `view --last-fault`, `--trace` saying where each call came from, and refutations naming the failing call's place. Needs paths carried through desugaring and instantiation. (user, 2026-11-24)

### Undo and rebase on trees
Undo a change as a three-way merge with the roles turned (`tree.merge(after, now, before)`), per log entry or per node change. Rebase a branch by replaying each commit with the tree merge, conflicts as holes, `strata rebase --continue` once filled. The user said later, not now. (user, 2026-11-26)

### Better tree merges and history
Pair definitions by stable id instead of similarity, so a rename on one side and an edit on the other merge node by node. Keep both sides' items when both add to an unordered list (methods, fields). Show a conflict's three sides apart and pick one with `strata resolve --ours/--theirs NAME`. A `revert` that keeps later changes (three-way), and `history` that follows `strata move`. (user, 2026-11-26)

### Live edits that change types
Live edits swap function bodies only. Left: edits that change types, with values converted (a record gaining a field with a default); changes to `main` taking effect at its loop's next pass; edits sent straight to the running process instead of through the files; watching dependencies; per-function verify so a swap waits only for the changed functions' proofs. (user, 2026-11-24)

### References by hash and a names table
Unison's model: definitions stored by hash, references by hash, names in a separate table. Renames become free, merges of new code can't conflict, and several agents can add to one module at once. Open: how it relates to module files, and how a hole keeps what it replaced. (user, 2026-11-20)

### Agents working side by side
`--json` on every command, trace queries, and scoped workspaces with leases so several agents work on different slices at once. The CLI is the agent API. (roadmap, 2026-11-20)

### A Strata IDE
The viewer as a desktop app speaking ACP, so agents run inside it, with a Strata MCP server giving them structural tools (slices, check, edit, rename), and live marks of where each agent is working. Idea stage. (user, 2026-11-20)

### REPL: the package compiled once
A line compiles the package functions it reaches. A package library loaded once would make lines faster, if a line's redefinition can reach the library's callers. Also: tasks kept between lines, and output shown as it is printed. (user, 2026-11-25)

### Docs: checked examples and links
Compile and run the examples in doc comments; link a signature to the types it names; print links between pages as `strata doc PAGE#ANCHOR`; full-text search over the pages; pages for core's builtins. (user, 2026-11-25)

### Tour: jump, wrap, HTML
Jump to a definition by name in `strata tour`, wrap long lines instead of cutting them, and render a tour as HTML. (user, 2026-11-26)

### Faster decoding of module files
A built-in string table shared by every file (`Int`, `List`, `self`, …) with fixed indices, and a flat tree (nodes in arrays, children as indices) freed in one go. (user, 2026-11-20)

### Viewer hints
Holding a key could show hints in the viewer: a type expanded into its members, parameter names at a call. (user, 2026-11-21)

## Standard library

### Web pages and apps
Typed attributes (`href` taking a `Url` type instead of `safe_url` at render, `class` from a list); keyed lists in the client's morph; forms read into a typed record with per-field errors; typed route parameters checked against the handler, `*` wildcards, static files; an app and routes in one program; sessions kept through the ORM; Elm-style commands for slow work in `update`, run in tasks; the site's, terminal's and VS Code's highlighters knowing markup. Open: can `view` use capabilities, and whole page or diff per message. (user, 2026-11-20)

### Datastar as the web client (user, 2026-11-30; lab trial 27)
std.web renders typed `Html[Msg]`, but the session loop and its `app.js` left with Rust's `strata serve`, so the client has to be built again. Datastar (data-star.dev) is the same model, run from the server: the page posts events, and the server answers with SSE events that morph HTML into the page by id (`datastar-patch-elements`) or set client values (`datastar-patch-signals`). Its core is one MIT file of about 12.5 KiB, pinned and shipped as `app.js` was. It adds server push (a page updated by a timer, verification results as they arrive) and keyed morphing, which our client lacked.
- Every `data-*` attribute is generated by std.web from `Html[Msg]`: users write no Datastar expressions, `AttrName` still refuses `on…`, and no logic runs in the page.
- The free core only. Datastar Pro's features (`data-persist`, `data-query-string`, `data-replace-url`, view transitions, the inspector) are under a commercial licence that forbids open-source use.
- Each open page holds a connection, which needs green tasks (#725) to scale.
Open: what the generated subset can't express; whether pages stream by default.

### Apps in the browser
A WebAssembly build of a web app, so the same code runs client-side. (user, 2026-11-20)


### UI components with their own state
The Elm architecture keeps one model for the whole app, which grows unwieldy. Components with local state, as in React, SwiftUI, Flutter and Iced: a component is a type with its own state, an `update` from its events, and a `view`; the runtime keeps each component's state at its place in the view tree (by position, or by a key in lists), so its parent never holds it.

```strata
type Button = { label: String }                 // what the parent passes in
type ButtonState = { pressed: Bool }            // private to the module
type ButtonEvent = | Down | Up

impl Component for Button {
  type State = ButtonState
  type Event = ButtonEvent
  fn initial(self) -> ButtonState { ButtonState { pressed: false } }
  fn update(self, state: ButtonState, e: ButtonEvent) -> (ButtonState, Option[Clicked]) {
    match e { Down => ({ pressed: true }, None), Up => ({ pressed: false }, Some(Clicked)) }
  }
  fn view(self, state: ButtonState) -> Html[ButtonEvent] {
    button(color: if state.pressed { dark } else { light }, on_down: Down, on_up: Up, self.label)
  }
}
```

- Encapsulation: the state type isn't public, so a parent sees only what goes in (the props, `Button`) and what comes out (`Clicked`), as an object's private fields and public methods would give.
- State stays a value: `update` returns the new state; the runtime stores it. Nothing is mutated behind the program's back, so updates stay provable (`ensures` on `update`) and replayable.
- When `update` runs: on events, not every frame. A `view` attaches each handler to its component's place in the tree (`on_down: Down`), so the runtime knows which component an event belongs to. Events are queued and handled one at a time on the UI's loop. For each event the runtime:
  1. calls that component's `update` with its stored state;
  2. stores the new state;
  3. if the state changed (equality on immutable values is cheap), calls that component's `view` again, and its children's only where their props changed;
  4. diffs the new tree against the old one and patches the screen.
  An event the component sends out (`Clicked`) is delivered to its parent's `update` the same way. Async work (a request, a timer) is a task that posts an event back when it is done. Per-frame work (a game, an animation) subscribes to a `Tick(dt)` event, which only subscribed components receive. Finer-grained updates later, as in Solid or Svelte: record which state each part of a view reads and change only those nodes, with no diff.
- Nothing global is threaded into components. The runtime owns the event sources, and only it holds capabilities (`run_app(cap screen, cap net, App {})`). A component describes, as data, what it wants:
  - the handlers in its `view`;
  - `subscriptions(self, state) -> List[Sub[Event]]` (`every_frame(Tick)`, `key_down(Pressed)`), read again after each update;
  - commands returned from `update` (`Fetch { url, done: Loaded }`), which the runtime runs with its own capabilities and whose results come back as events.
  So `update` and `view` stay pure: provable, and tested by calling them, with no mocks. A child is placed with `mount(child, on_out: f)`, which maps the child's output events to the parent's events.
- **Types inside an impl.** The sketch uses associated types (`type State = ButtonState` in an `impl`), which the lab doesn't have. Either the spec adds them (section 6), or the trait takes them as arguments, as operator traits already do (`impl Component[ButtonState, ButtonMessage, Clicked] for Button`). Associated types read better and let `C.Out` be named; tried in the lab first.
- **Messages.** A component's own message type (Elm's `Msg`) is what its view's handlers send to its own `update`; its `Out` is the message it sends up. Unlike Elm, the parent doesn't wrap and forward its children's messages: the runtime routes each message straight to the instance whose view made it, and only `Out` goes up, through `mount`'s `on_out`.
- **The runtime keeps the whole instance tree.** Each mounted component is an instance (its props, its state, its children); a node of the screen's tree records the path of the instance that rendered it (child indices from the root, or keys in lists) and its handler's index. A click is routed down that path; the target's `update` runs, its `Out` is mapped by the parent's `on_out` and handed to the parent's `update`, and so on up. Typed with no `Any`: an instance is a trait value `Live[P]`, where `P` is its parent's message type.
- **Sending nothing**: a component that never sends anything up has `update` return `None`, the variant type, which is a subtype of every `Option[T]` (variants are types), so it fits the trait's `-> Option[O]` with no `Never`; `mount` then needs no `on_out`. `None` is a value, not `()`: the only value it can send.
- **Props and state are one**: every field is state; a parent's constructor may set any of them, the others take their defaults. When the parent renders again, the fields its constructor writes take the new values and the rest are kept. Which fields a parent may not set is the question of private fields, separate (user, 2026-11-27).
- **State in `self`, changed in place** (user, 2026-11-27; replaces the Elm shape above): a component is a record whose fields have defaults (`type CounterPage = { count: I64 = 0, panel_open: Bool = false }`), so no `initial`. `fn update(mut self, event: E) -> Option[O]` changes the fields in place and maybe sends one event up; `fn view(self) -> Html[E]`. Strata's `mut` has no aliasing, so this keeps Elm's safety (nothing else sees the change) with React's ease. Open: when the parent renders again with new field values, which fields are its props (taken from the new value) and which are state (kept): marked fields, or "fields the parent's constructor wrote are props".
- **I/O in components** (user, 2026-11-27): a component may take capabilities in `update`, so it can fetch without sending a message all the way to the runtime. The trait can't know which ones, so `update` takes one extra argument whose type each component chooses: `fn update(self, cap world: W, state, message)`, with `W` a record of capabilities (`{ net: Net }`, or `{}` for a button). The runtime passes the app's record of capabilities, which must have every field some mounted component asks for (a structural bound, checked at `mount`). Long requests run in a task that posts a message back, so the UI loop never waits.
- **Testing with do-nothing capabilities** (user, 2026-11-27; the default for every `mock`, see "Mocks do nothing by default"): a test passes capabilities that do nothing and hold no state (`noop Net`): methods returning `()` do nothing, `Option` gives `None`, `Result` an error variant named for it (`Unavailable`), other results a value from `Default`, or a compile error naming the methods that need a choice. A test could take them all at once (`test "x" with noop { … }`). The lab's `mock T = {}` with every method left out comes close (its missing methods are generated); what those return isn't recorded, so the spec states the rule.
- Shared state (the signed-in user, a cart): one or two stores passed down as context, each an ordinary state and update, which any component may read and send events to. (user, 2026-11-27)
### `std.http` and `std.net`
Streaming bodies (server-sent events), a client connection pool, `expect: 100-continue`, timeouts beyond a caller's `race`, binary bodies. (Claude, 2026-11-26)

### ORM: relations and keys
Joins and relations (a project's to-dos), a `Key[T]` over several columns, `WeakKey[T]` without `REFERENCES` for history that outlives its row (the user's call, later), and a second model of each key column's values so `verify` can require a delete to leave no reference behind. (user, 2026-11-25)

### Mocks do nothing by default
(user, 2026-11-27) `mock T` with no methods written gives a value that does nothing and holds no state: `()` results do nothing, `Option` gives `None`, `Result` an error variant, other results a `Default` value or a compile error naming the methods that need a choice. Anything more is asked for: a method written in the mock, data in its record, a simulated model (today's `mock Db` for a trait with models simulates them by default; under this rule it would be opt-in), random answers. A test can take do-nothing mocks for every capability at once (`test "x" with mocks { … }`).

### Mocks: recording and inline mocks
Recording a mock's calls (open: per value or per type), inline mocks (`mock Db { find(id) => None }`, the rest generated), and std's stand-ins as `pub mock`s. (user, 2026-11-21)

### `std.array`
`exp`, `log` and the trigonometric functions, `concatenate`, masks, `cumsum`, `linspace`, `solve`, and operators once special methods exist. (user, 2026-11-26)

### `std.toml` writer that keeps layout
A writer that keeps comments and layout, so `strata.toml` can be edited in place. (Claude, 2026-11-22)

### String functions in Strata
`trim`, case mappings, `is_digit`/`is_alpha`/`is_space` and number parsing are still C. Moving them to Strata needs the compiled prelude to reach std.unicode's tables. (user, 2026-11-22)

## Interop

### Foreign objects by handle
Values cross `extern python` and friends as JSON, which is slow for large data. Opaque handles to foreign objects (`extern python type Model`) or a binary path would keep NumPy arrays and models on their side. (user, 2026-11-21)

### More from `derive C for f`
Static libraries, Linux `.so`, `mut` parameters, calls from several host threads, wrappers that check a function's `requires` and answer an error, and a trait giving a file's head once. (user, 2026-11-25)

### `derive Rust for f`
Calling Strata from Rust, the other direction of `extern rust`. (user, 2026-11-25)

### Linking Rust with lld
Built executables with `extern rust` are linked by clang. Linking with lld would need a libSystem stub with what Rust's std calls. (Claude, 2026-11-26)

### The host layer as `extern c`
The `host_*` I/O layer as `extern c` declarations over the runtime, instead of cases per builtin. (Claude, 2026-11-21)

### A pool of foreign workers
`extern python` and `extern ts` use one worker per program with calls serialized. A pool would let tasks call at once. (Claude, 2026-11-25)

### Scoped `Shared`
`shared (graph, view) { … }`, in the form of `arena` and `frozen`: inside, each name is a `Shared[T]`; at the end each is written back as a plain value, and no handle leaves the block, so cycles and parent links are freed when it ends and `Weak` is rarely needed. Open: requiring a block may be too restrictive, and a library type holding a `Shared` would then need its users to open one. Two ways around that were raised: a trait marking a type as needing a shared block, checked where it is used; or `Shared` and `Weak` written freely, with the compiler deciding where back links are weak, which a tree can't always say. `shared(v)` stays as it is until one is chosen. (user, 2026-12-04)

## Reference docs generated from core and std

A one-off runner, written in Strata against the compiler's libraries, that reads `core/` and `std/`, collects each public definition's signature and doc comment, and writes reference pages in the site's style next to the hand-written language docs.

## A pipeline per module (user, 2026-12-10)

Each module goes through every stage (parse, elaborate, lower, count, LLVM text) as soon as the modules it imports are ready, the import graph read from the `use` lines; generics are instantiated when a module asks for them. Steps toward it: modules parsed apart (done), each module numbering its own ids (done), `Key` as `Id { module_id: u32, id: u32 }` in one word (done), then elaboration spread over the modules once task results are moved rather than copied back.

## A REPL and debugger (user, 2026-12-12)

- A REPL on the JIT whose interaction looks like PureScript's "iris": a header line naming the tool, its version and the project, with key hints (Tab complete, Shift-Enter new line, Ctrl-R history, `:?` help); numbered input lines `01 › …`; each definition entered answered under it by its inferred type as a branch, `└ greet :: String -> String`; a completion menu inline under the cursor (the selected item highlighted, the others beside it, a line describing the selected one with its type); `:`-commands offered as a menu while `:` is typed; brackets matched; syntax highlighting everywhere; full line editing (delete, move, history).
- A debugger in the same interface: the REPL attaches to a running program; at a breakpoint the user runs code, prints values, reads globals, changes code (hot swap), then continues.
- The same highlighting across the tooling: the REPL, the debugger, `strata` output, the site.
- Built so far: std.term (terminal capability, key decoder, styled commands, line editor, drawing, Strata highlighter), examples/term_line, and `strata repl` (definitions kept when they check, expressions run by `run --jit` on a program holding them, value under the entry, `:help` `:defs` `:reset` `:quit`). Left: one live JIT session taking a module per entry (with precompiled core and std), types under entries, Ctrl-R search, wide characters and wrapping of long lines.

## Building a value generically (user, 2026-12-12)
A generic impl can read any record's fields (`f.get(self)`) and match any sum's members, but can't build a `T` from field values. Adding that (a `T.make(fields)`, or per member for sums) would let one generic impl, over the tree's types or any `T: Record` / `T: Sum`, encode and decode values: a binary codec for the tree, JSON, TOML, the ORM. Preferred as a plain generic impl over the members, not a `derive`.
