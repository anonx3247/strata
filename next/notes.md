 I've gone through the following files:
  backend.strata
  binary_corpus.strata
  builtin_keys.strata
  bytes.strata
  command/
  conflicts.strata
  convert_names.strata
  dump.strata
  edit_alone.strata
  failures.strata
  files.strata
  fix_constructors.strata
  fix_invariants.strata
  fuzz_cases.strata
  fuzz_run.strata
  hash/
  infer.strata
  interim_hashes.strata
  layout.strata
  lex.strata
  lower/
  main.strata
  mir/
  nodes/
  number.strata
  tree.strata
  types.strata
  walk.strata
  written.strata
  verification/{proof_cache.strata,proven_checks.strata}

  some of these are reorganised into folders as everything was flat when I arrived, I also made changes, everything is staged afaict, I want you to go through the changes and comments on nitpicks and prepare a handoff to give to the rebuilder agent, then you and I will discuss the more 'philosophical' changes to the language outlined in the bottom here:


- lower/module.strata is 7937 lines of very complex code with very little reuse,
a lot could be made using traits, and all these functions need ensures on them to make sure we indeed lower
e.g. lower_pending should make sure that nothing is left pending after it's run.
- maybe a 'defer' keyword would be good.
- make all spawns supervised?
- rust, python, c, and ts compat can be relaxed, lets not make it binding at first, we can probably build a strong
std to start with, maybe just c ABI compat is already very good
- Process:  arguments, environment, exit code, programs run conflicts with CommandLine
- We could potentially nest arena allocators or arenas in Strata in order to do larger and larger sizes.
So for example, we allocate a large arena, and then for the smaller operations, we allocate smaller arenas for different th threads for example or actions or tasks or whatever.
and we and they clear up each e each one, but they add up in the larger overall arena.
Something like that.
- pub type IntegerKind = { pub width: Int, pub signed: Int } needs to be removed we already have MachineInteger, also integer_kind takes a str as a param (in lower_number)
instead of the symbols we track... -> points to deeper-level issues. (problem is apparently not in everyhting? e..g not in lower_types)
 type_key in lower_types should be TypeExpression.display()  no?
- in lower_index why is ImplEntry not an Entry?
- in lower index why do we index regular defs and only after do we do impls?
- why does 'add_function' not use the 'parameters' param?
- in lower_layout rename Interface to FnInterface ? (and associated functions)
- /// A function's interface laid out from `start`, its body left at -1; the index after the function's own node.
fn lay_interface(
  interface: Interface,
  outer: []Int,
  start: Int,
 rename `outer` to something better, (its also used elsewhere)
- why is default[i] = -1 meaning None? we shouldn't be using -1 for a meaning, or at the very least we should assign it to a const, 
- lower/module's find_kind uses string cmp to find core pkgs, instead we should use a hash table
  - same for e.g. foreign_call which uses 'string' symbols
  - sane for CallNamed's `function` param
  - mixes routines w/ rest of code, might be good to have a lower_concurrency.strata or something like it
  - hashing code here as well?
  - refinements can probs be moved to their own section
  - closures / lambdas code
  - regular function calls / instances / etc...
  - lower_record, lower_construct for some reason not in lower_types.strata???
  - pattern code
  - reference counting code / copying code
  - capability code
        mut l.next = 1000000000
  at line 1992????
  - ~500 line lower_form function...
  - fn leave_region( most likely will be removed once we do arenas corectly (this should also reduce coroutine code in lower)

/// Whether a C function of the runtime gives an `Int` the caller holds.
fn gives_int(_symbol: String) -> Bool {
  _symbol == "strata_int_add"
    || _symbol == "strata_int_sub"
    || _symbol == "strata_int_mul"
    || _symbol == "strata_int_div"
    || _symbol == "strata_int_rem"
    || _symbol == "strata_int_pow"
    || _symbol == "strata_int_neg"
    || _symbol == "strata_int_abs"
    || _symbol == "strata_int_shl"
    || _symbol == "strata_int_shr"
    || _symbol == "strata_int_and"
    || _symbol == "strata_int_or"
    || _symbol == "strata_int_xor"
    || _symbol == "strata_int_min"
    || _symbol == "strata_int_max"
    || _symbol == "strata_int_from_word"
    || _symbol == "strata_int_parse"
}
  - again a sign of code that should not have strings but should be an Enum / SUmtype
- in walk.strata <law identity_through> should be a generic law over T: Holder
- the {type,kind,values}_text functions in mir/text should be display() or debug()
- find what separates command/verify and plain verify/
- in backend.strata: we should not be doing anything E2E, ideally build_llvm only ever takes MIR as input, it doesn't lower the program itself, this should be in the `build` / `run` cmds.
- builtin keys using strings seems inefficient
- in bytes.strata constant vals like 18446744073709551616 should be made with let exprs.
- also look into what zigzag encoding is used for here

- need to check out count.strata's logic more in detail
- potentially useless: binary_fmt/* (maybe still for the cache, and then current.strata goes w/ it?), dump.strata, 
- this gets to another point but work done for `edit` cmd, and the cache is maybe overkill to have in the base compiler, if anything this use of the cache should
be optimised, instead of relying on it we should just have a global e.g. "get_content" which itself does 'if cache exists ... else parse_text'
- i started the rename but everything called 'alone' in e.g. edit_alone, planning, etc... shouldn't be called that
- files.strata has its built-in toml parser, not necessarily an issue in the compiler per se but its very tuned so very brittle
"//! `fix` for the functions `check` refuses because they only build a value from their parameters (SPEC.md 6.4): each call in the package becomes the literal the function's body is, and the function is taken out. It works on the text, by its tokens; the reprint that follows writes the canonical form. A call from another package, a call written `module.name(…)` and a use of the function as a value are left for `check` to name.
" -> top of fix_constructors file, illegible, i have no idea what it does from reading this
- EDIT: this file is for useless constructor functions to be disallowed, e.g.
fn mytype(a, b) -> MyType {
  MyType { a, b }
}
- note: too low level, it works at the tokenizer stage for some reason, and then uses Strings to map things
   if !message.contains(refusal()) {
  OH MY GOD we're checking for a string in an error message as a []String instead of getting typed errors from where they were stored or someshit, fucking hell
  then it fucking parses the error message (holy fuck how will it ever deal with a change to the error message?)
  then, since we're at tok stage we re-fucking parse the constructor's code to check it's shape:
  fn filled(made: Constructor, given: Dict[String, String]) -> String? {
  like fucking apes.
- in fix_invariants:
/// A `while` loop in a definition's text: the byte offset of its body's `{`, its condition as written, how many `invariant` clauses it has, and the candidates to try. A `loop` takes no clause: it has no candidate.
type Loop = {
  brace: Int,
  condition: String,
  written: Int,
  candidates: []String,
}
i think it should be:
/// A `while` loop in a definition's text: the byte offset of its body's `{`, its condition as written, how many `invariant` clauses it has, and the candidates to try. A `loop` takes no clause: it has no candidate.
distinct type ByteOffset = Int
type Loop = {
  brace_offset: ByteOffset,
  condition: String,
  n_invariants: Int,
  candidates: []String,
}
a note that here again we work at the tokenizer level rather than caching errors or calculating fixes on the fly and working from the 'tree' as we SHOULD
- another FUCKING LEXING PARSER in fuzz_cases now
- fuzz_run has no doc at the top??? It also again FUCKING PARSES STRING ERROR MESSAGES
WE ARE NOT BUILDING A SET OF INDEPENDENT PROGRAMS THAT RUN EACH OTHER AND PARSE EACH OTHER'S OUTPUTS
- Okay, so what we have here is a function fuzz that builds a program with tests.
 These tests being these fuzz cases that it generated.
 It generates these tests, builds an executable, and runs that executable with the run function, which by the way returns a ran value.
 And it's actually called ran, I think, even if it runs in the fucking present.
 But that's another issue.
 And then parses the fucking string output of the tests instead of making functions with tests.
 And having these functions outputs themselves be parsed in code AST form or as code with like, oh hey, test pass, or test didn't fucking pass, and then returning an actual resultant output, and running this as a function within itself, instead of running it as like this, this this should be fucking runtime code that gets generated by the fuzzer, and then that gets run live within the fuzzer.
 But it and this basically should be an interpreter business.
 This is what the fuzzer should be doing.
 or at the very least, it should just generate the outputs itself or create the code that generates the outputs of themselves, and then run that.
 But even then, that's probably not good.
 It should be running the fucking functions at JIT, like at runtime, at the very like at the very worst, but not building a fucking LLVM executable of tests running it and then parsing the fucking text output.
- world.strata has a bad name, it should be something like 'elaborated' or 'fully_typed' or something

pub fn structural_id(_name: String) -> Id {
  mut hash := 2166136261
  mut index := 0
  while index < _name.byte_len() {
    hash = bit_xor_small(value: hash, byte: Int(_name.byte_at(index)))
    hash = hash * 16777619 % 4294967296
    index += 1
  }
  2147483648 + hash % 2147483648
}

/// Exclusive or of a number below 2^32 and a byte.
fn bit_xor_small(value, byte: Int) -> Int {
  low := value % 256
  mut mixed := 0
  mut bit := 1
  mut left := low
  mut right := byte % 256
  mut count := 0
  while count < 8 {
    if left % 2 != right % 2 {
      mixed += bit
    }
    left /= 2
    right /= 2
    bit *= 2
    count += 1
  }
  value - low + mixed
}
- the bytes here should be u32s not Ints and this should not be in here, it should be in some helper module
- infer.strata is ~9500 LOC and should be split up into its own module fldr

/// A task's handle can't be stored in a value made outside its scope (SPEC.md 9.1): a variable bound outside the innermost `scope` block that holds a `Task` is not changed inside it.
fn stored_outside(mut state: State, position: Int, binding: LocalBinding) {
  if binding.scopes < state.scopes
    && type_holds(state, declared: binding.type_, key: state.core.task) {
    report(
      mut state,
      position,
      message: f"a task's handle can't be stored outside its scope: `{binding.name}` holds a `Task` and was made outside this `scope`",
    )
  }
}
As we can see here, infer.
strata also does static analysis, which is too much work for it.
 I agree in a sense that this is probably where it should happen because this is where we have the state when we run through the program to do typing to a certain extent, but maybe this should be a second pass.
 Or at least the code should be organized differently.
 So we have all of the code relating to type inference and all of the code relating to static analysis.
 And we can run the commands of both through the through a singular pass that goes through and updates the state as it's going, but that uses functions from both of these submodules.
 And I think that would be clear that we're doing these two things, at least.
We could also have a static analyzer and a type inferrer that both take this state and then walk through and update as they go.
 These could be like basically two walkers of a sense that both update the state as they move through the code.
 And I think that's probably what we want in each new section.
- I think we need much more efficient / fast string utils overall, part of which are RO slices over immutable strings, but also string creation, e.g.
/// That many spaces.
pub fn spaces_of(_count: Int) -> String {
  mut text := ""
  mut left := _count
  while left > 0 {
    text += " "
    left -= 1
  }
  text
}

in layout.strata will do `_count` allocations... (also why the fuck isn't it using a for loop?)
EDIT: i fixed the for loop issue:
/// That many spaces.
pub fn spaces_of(_count: Int) -> String {
  mut text := ""
  for _ in 0.._count { text += " " }
  text
}

but it doesn't solve the allocation issue. Also especially in the tokenizer but everywhere we have 'string' keys in places we should use e.g. a StringHash or something
for 1-1 comparison that doesn't store the string in mem everywhere. For the tokenizer we can be even better since we have the full text in memory as a single string, we can just
store pointers to where in the string we are, i.e. slices.
- lex.strata: "//! The lexer of SPEC.md section 1: a text's tokens, and the printer that writes tokens back as text." why is it also part of the printer??

/// A code point read from a text and the bytes it took. `code` is -1 for
/// bytes that are no UTF-8 sequence.
type Character = { code: Int, size: Int where it >= 1 }

/// One token read: its kind and the offset after it.
type Read = { kind: TokenKind, end: Int }

/// The tokens of a text as read, before layout, with the offsets where
/// each starts and ends: no token ends before its start or after the next
/// one's start.
pub type Scan = {
  pub tokens: []Token,
  pub starts: []Int,
  pub ends: []Int,
  pub end: Int,
} where it.ends.len() == it.starts.len()
  && it.tokens.len() == it.starts.len()
  && (0..it.starts.len()).all(i -> it.starts[i] <= it.ends[i])
  && (1..it.starts.len()).all(i -> it.ends[i - 1] <= it.starts[i])
- More general commentary here, but on everything in the compiler we should probably be using Primitive Integer types instead of these large ints because probability of us going beyond a U sixty four on these things or even a U 128 if we really want to be safe is basically zero. And yet these will be much faster and more compact to store in code than using large ints. it also ensures that our programs or what we're working with are in a manageable size to a certain extent as well. So for testing it's probably better as well.
- more generally as well `bytes` should be bytes, i.e. u8s, not Ints, words should be u32s, so on and so forth...
/// The value of a hexadecimal digit.
fn hex_digit_value(_byte: Int) -> HexDigit? {
  if _byte >= 48 && _byte <= 57 {
    _byte - 48
  } else if _byte >= 97 && _byte <= 102 {
    _byte - 87
  } else if _byte >= 65 && _byte <= 70 {
    _byte - 55
  } else {
    None
  }
}
should not return an optional for example...
- d at its position
test each_error_of_section_1_12_is_reported_at_its_position  -> should become laws instead




AI documentation you can talk to, for every repo
DeepWiki provides up-to-date documentation you can talk to, for every repo in the world. Think Deep Research for GitHub - powered by Devin.

73 min. readView original
anonx3247/strata
I'm now no longer sure we should write `mut` on everything. I think at call sites and functions it's definitely useful. I think at fun variable declarations it's definitely useful. And it is very us...

A few observations grounded in the current spec — some of what you're reconsidering is already decided the way you're leaning.

mut on assignments
The spec already draws the line you're describing. Whole-variable assignment is unmarked (x = 3); mut is required only on partial places — mut xs[i] = 3, mut p.x += 1, mut grid[r][c] = v SPEC.md:729-730 . The grammar allows [ "mut" ] place ( "=" | "+=" | … ) SPEC.md:705-707 .

So the open question is narrower: should mut xs[i] = v keep its mark? Arguments each way:

For dropping it: as you say, = vs := already signals mutation, and the desugared form (Index.set(mut xs, i, v)) is an implementation detail the writer shouldn't have to echo.
For keeping it: the mark distinguishes "rebind this variable" from "reach inside a value and change part of it" — which is exactly the distinction mut marks everywhere else (mut q.claim(2) vs q.claim(2)). xs[i] = v is semantically a mut method call on xs, so dropping the mark makes assignment the one place where a mutation isn't marked. There's also a real inconsistency to resolve: docs/language.md already shows xs[i] = v without mut language.md:529 , while SPEC.md requires it — the docs and spec currently disagree.
If you drop it, the rule becomes "mut marks calls and declarations only," which is simpler to state. If you keep it, the rule is "mut marks every mutation of a value's interior," which is more uniform semantically.

Traits vs generics
Your instinct matches the spec's existing division of labor. Traits already earn their place in exactly the cases you list:

Operators: a + b is stored as Add.add(a, b); implementing the trait is the only way to get the operator language.md:436 .
Laws and models: law associative(...) lives inside the trait and is checked per impl language.md:310-313 ; models give abstract state for contracts language.md:325-339 . A "trait as pure classification" can't express these — the law has to quantify over Self and its methods.
Capabilities: capability trait is the effect system; db: Db as a parameter type is already shorthand for a generic [D: Db] language.md:354 .
Meanwhile the "use generics instead" path also already exists: structural record bounds ({ f: T, .. } as a parameter type) give you the "works on anything with these fields" behavior without any impl SPEC.md:272 , and a trait used as a type is just sugar for a bound type parameter.

On your "traits as pure classifications" idea — that's essentially what a bound already is when the trait has no methods the caller uses. The thing you'd lose by removing method-carrying traits is dispatch: x.m() resolving to the one impl SPEC.md:1802 . Your "method syntax as sugar for Type.f(x)" proposal would work for inherent methods, but it can't replace trait dispatch for T: Combine bounds — acc.combine(x) inside combine_all has no concrete Type to qualify with. So traits-with-methods seem unavoidable for bounded generics regardless.

The real design lever, as you note, is guidance: the spec already nudges this way by making trait-as-type mean "generic with a bound" rather than an OOP-style boxed object.

comptime
The current spec is already close to your "restricted subset": comptime appears only as a parameter modifier, comptime e, comptime for (unrolling) SPEC.md:1823 , plus match comptime / if comptime in std.typing for type-level reflection typing.md:72-76 .

Your two "no keyword needed" cases hold up:

Types-as-values (comptime f: Field, Self.fields) — the parameter position already declares it; the keyword there is arguably redundant but harmless and makes the per-value compilation explicit typing.md:100-102 .
Top-level constants — nothing in the spec requires comptime on them.
The case for keeping the keyword on comptime e is that it's an opt-in guarantee, not just scheduling: "an expression that can't be [evaluated while compiling] is an error where it is" SPEC.md:1823 . If the compiler statically guessed, you'd get silent differences in when evaluation happens (and in what verify can assume is a constant). The keyword is the difference between "this must fold" and "this happened to fold." That's worth keeping for things like key_of/interface_hash results feeding into stamps SPEC.md:1824-1826 . comptime if/match on OS or type kind is the same story — the keyword marks where the other branch is guaranteed dead, which matters for exhaustiveness and for what the checker must prove.

So: narrowing comptime to parameters, explicit expressions, unrolled loops, and compile-time branches is roughly where the spec already is; the remaining question is whether comptime e should be inferred, and there the explicit mark is doing real work as a checked guarantee rather than ceremony.

anonx3247/strata
The real design lever, as you note, is guidance: the spec already nudges this way by making trait-as-type mean "generic with a bound" rather than an OOP-style boxed object what does that change fund...

Yes — it's fundamentally a runtime/codegen distinction, and the spec encodes it directly. Every call in Strata is stored with a Target that says how it resolves SPEC.md:1058-1062 :

Static — the exact definition is known at compile time; the call is a direct jump, inlinable.
Bound — a method on a type parameter's bound; "made static when the function is compiled for a type" SPEC.md:1086 .
Dynamic — "calls a method through a trait value's method table" SPEC.md:1087 .
What trait-as-type = generic bound changes
When db: Db means fn ship[D: Db](db: D), the function is compiled once per concrete type it's called with (monomorphization, like C++ templates). Inside, db.save(o) is a Bound target that becomes Static at compile time — the compiler knows it's Postgres.save, emits a direct call, and can inline it. No indirection, no method table, and the compiler sees the concrete type so it can optimize across the call (inline save, specialize on the record layout, etc.).

If instead Db were a boxed trait object (like dyn Db in Rust or a virtual base in C++), db would be a fat pointer — data pointer + vtable pointer — and db.save(o) would be a Dynamic call: load the function pointer from the table, indirect jump. That blocks inlining and forces every implementation behind one uniform representation.

Your C++ mental model is slightly off, by the way: x.method() in C++ is only dynamic if the method is virtual. Non-virtual calls are already static. The Strata distinction is the same one, but the default is flipped — generics give you static dispatch by default, and Dynamic exists only where a trait value is genuinely stored as "any implementation" (e.g., a heterogeneous List[Db]).

The tradeoffs
Static-by-default gets you:

Performance: direct calls, inlining, no vtable indirection — this is your "take a bunch of objects of a singular type, all same implementation" point.
Verification: verify reasons about the concrete impl's contracts, not an abstraction.
Simplicity: no object slicing, no fat pointers, no "which methods are object-safe" rules.
What you give up:

Code size: one compiled copy per instantiation.
Heterogeneity: List[Db] holding both Postgres and MockDb requires actual Dynamic trait values — which the spec still supports as a separate mechanism, just not as the default reading of db: Db.
Compile-time coupling: the caller's code is specialized per type, so changing an impl can recompile callers (though Strata's hash/stamp dependency system already tracks this).
So the "nudge" isn't removing dynamic dispatch — it's making the zero-cost form the path of least resistance, so you only pay for runtime polymorphism when you actually need heterogeneous values.

anonx3247/strata
the dynamic could still be reduced to a static with branching by e.g. looking up all the implementers of the trait that actually occur in code (e.g. Postgres and MockDb would be the only two here) and...

Yes — that's a real technique (devirtualization via a closed-world assumption, or "sealed" dispatch), and it would work mechanically: List[Postgres | MockDb] is a tagged union, and db.save(o) compiles to a match on the tag with a static call in each arm. Each arm is inlinable, so you often get better code than a vtable jump.

But it has real costs that explain why it's not the default:

It only works in a closed world. The compiler must know every implementation that can reach that value. That fails when trait values cross a boundary the compiler can't see: deserialized data, a plugin/FFI boundary, or — importantly for Strata — a separately compiled definition. Strata's whole dependency model is built on hashes and stamps so a definition can be recompiled without recompiling its dependents SPEC.md:1824-1826 . If ship were compiled as Postgres | MockDb, then adding a third impl SqliteDb in a downstream module would silently change the meaning of already-compiled code — the union type is fixed at the call site's compile time. A vtable handles a new impl with zero recompilation; a closed union doesn't.

Representation changes. Postgres | MockDb is a sum type: every element carries a tag and occupies max(size) bytes. A List[Db] of trait objects is homogeneous pointers; a List[Postgres | MockDb] bloats each element to the largest variant and changes the memory layout. For two small structs that's fine; for impls of very different sizes it's wasteful.

It leaks the impl set into the type. Postgres | MockDb is a different type from Db — you can match it exhaustively, which means downstream code can come to depend on the exact set of impls. That defeats the encapsulation the trait was providing: the point of db: Db is that callers can't know which impl they hold.

It doesn't scale with impl count. With N impls you get an N-way branch per call instead of one indirect jump. For N=2 that's a win; for N=50 it's often slower than the vtable.

Where your idea does apply cleanly: if the set is genuinely closed and known, you can already write type Db = Postgres | MockDb as a sum type today and get exactly this — static dispatch via match, no trait needed. So the feature you're describing is arguably "make the compiler auto-generate that union," which is a possible optimization, but the honest answer is that Dynamic exists for the cases where the world isn't closed — and in a language with content-hashed, separately compiled definitions, the world is open by default.

anonx3247/strata
i'd like to explore my earlier point on traits though, how can we push people to only using them for cases where it makes sense, and not using them for cases where a simple generic function would do t...

Your Sprite example is a good crystallization of the problem: the issue isn't traits vs generics per se, it's who controls whether a method can vary per type. Let me take the pieces in order.

The default-method problem
What you're describing is the classic default-method hazard: animation_step defined once on the trait, one impl overrides it, and now every call site that was a single inlined body becomes a branch (or a vtable jump). The person who wrote the override may be in a completely different module from the person who wrote animate — neither sees the cost they just introduced.

There are a few levers, roughly in order of how hard they push:

1. Make the override visible at the call site. The spec already stores whether a call is Static, Bound, or Dynamic SPEC.md:1058-1062 . A Bound call that resolves to a default body is statically the same function for every impl — the compiler can see that. So the information exists; the question is whether tooling surfaces it. A view --types-style annotation (the spec already has view --types to show inferred types SPEC.md:1118 ) could equally show "this call dispatches to N distinct bodies." That turns your invisible regression into something a reviewer can see in a diff: animate went from 1 body to 2.

2. Make overriding a default an explicit, greppable act. If a trait method with a body can be overridden only by writing e.g. override fn animation_step (or by the impl restating the full signature with a marker), then "someone overloaded it in one part of the codebase" leaves a fingerprint. Combined with (1), a lint can flag "this impl overrides a default that N call sites rely on being uniform." This is the cheap version of the nudge — it doesn't prevent anything, it makes the cost-bearing decision legible.

3. Non-overridable defaults. The strongest version: a trait method with a body is final — impls can't replace it, period. Then animation_step on the trait is guaranteed uniform, and the "1% different sprite" case must be expressed differently: either a different trait, a sum-type member, or a parameter the default reads (fn animation_step(self) = step(self, self.speed) where speed is the per-impl hook). This is the "template method" pattern enforced by the language: the trait defines the skeleton (uniform, inlinable) and impls only vary the primitives it calls. That directly addresses your "not always possible unless we define other trait methods just to build it" — yes, that's the cost, but those small primitives (speed, frame_count) are exactly the things that should vary per type, and they're honest about it.

Option 3 is interesting for Strata specifically because of laws: a law quantifies over Self's methods language.md:310-313 . If animation_step is final and defined in terms of primitives, the law only has to hold of the primitives — the derived method inherits correctness for free. If it can be overridden, every law that mentions it must be re-proven per impl, or the law is vacuous. So finality isn't just a performance nudge, it's what makes trait-level laws meaningful.

On encapsulation hiding implementations
Your concern cuts the other way too: encapsulation is why the mistake is invisible. List[S: Sprite] promises "I don't know which impls," which is good for the caller but means the compiler (and the reader) can't see that the set is {SpriteA, SpriteB, WeirdSprite} and that WeirdSprite is the odd one out.

The resolution I'd suggest: encapsulation should hide impls from the caller, not from the compiler. The type List[S: Sprite] stays abstract in the source, but the compiler knows the concrete instantiations at each call site (it compiled them). So the uniformity check in (1) doesn't require breaking encapsulation — it requires the compiler to report what it already knows. The mistake isn't that WeirdSprite exists; it's that nothing surfaces "this bound now has a non-uniform method" to the person who can act on it.

The function-vs-method nudge
On animation_step(s) as a free function vs s.animation_step(): the spec already collapses this distinction at the storage level — a.add(b) and Add.add(a, b) are one stored call, and len(xs) for xs.len() is "the same call, printed xs.len()" SPEC.md:1089 . So syntax isn't the real lever — a free function fn animation_step[S: Sprite](s: S) and a trait method are the same node kind. The real difference is where the body lives: a generic function has exactly one body, full stop; a trait method has one body per impl (or a default plus overrides).

That reframes the nudge cleanly: it's not "prefer functions over methods" (they're the same thing), it's "prefer one body over N bodies." A generic function over [S: Sprite] is a trait method that can't be overridden — which is option 3 again. So the coherent design might be:

Trait methods are either required (no body — impl must provide) or final (body — impl can't touch). No overridable defaults.
If you want per-type variation, you declare a required primitive and write the shared logic once, as a final method or a generic function — same thing under the hood.
Overriding a default simply doesn't exist as a concept, so your WeirdSprite scenario can't happen silently: the author is forced to name the varying piece (speed, step_behavior), which makes the variation explicit in the trait's API rather than smuggled into an impl.
The cost: cases where you genuinely want "same signature, wholly different body for one type" need a different mechanism — a separate trait, a sum member, or a function parameter. But arguably that's correct pressure: a wholly different body is a different behavior, and making it a different named thing is the "clearly visible at a specific place" property you wanted from banning overloading in the first place.

anonx3247/strata
I guess one way to do this would be to maybe have the type checker compiler or whatever the strata fix thing suggests moving generic implementations that have no overrides to an external function inst...

This works better in Strata than in most languages, for a reason already in the spec: the move changes zero call sites. A call is stored as one node regardless of whether it was written s.animation_step() or animation_step(s), and a free function whose first parameter is the receiver is printed as a method call — len(xs) and xs.len() are "the same call, printed xs.len()" SPEC.md:1089 . So "moving a generic function into a trait and replacing every call site with a method call" isn't a real operation here — the call sites are already identical stored nodes. The structural diff is exactly what you said: one function moves from inside the trait block to outside (and gains a [S: Sprite] bound or a Sprite param). The reticence you're worried about — "what if I need to override it later" — is cheap to reverse for the same reason.

A few refinements:

What the lint is actually detecting. "No impl overrides this default" is knowable per impl, but the stronger signal is the one from your Sprite example: no call site depends on it varying. Those differ — an impl might override a method that's only ever called on the concrete type, where the override is dead weight for generic callers. The useful warning is probably "this default is overridden in K impls but called through a bound at N sites," not just "this default is never overridden."

The bound question. Moving animation_step out of Sprite means it now needs [S: Sprite] only if it calls other Sprite methods. If it was fully self-contained, it becomes a plain function on a structural bound or even concrete fields — which is the purest version of your "generic over structural types" preference. The lint should probably suggest the weakest sufficient bound, not mechanically S: Sprite.

override keyword. Agreed, and it composes well with the lint: override makes the varying act greppable and reviewable, and it gives the checker a place to hang rules — e.g., an override that breaks a trait law mentioning the method is an error at the impl, not a surprise at the call site language.md:310-313 . It also gives the diff tool a clean signal: adding override to an impl is a one-line structural change that reviewers can weigh against "this turns a uniform call into a dispatched one."

One asymmetry to keep. Moving out of the trait is free; moving in should stay slightly deliberate — not because of call sites, but because it expands what every impl can vary. If the lint suggests the outward move and override marks the inward one, the default flow of code is toward uniformity, and variation is always an explicit, marked decision. That's the nudge you wanted, achieved without banning anything.

anonx3247/strata
What the lint is actually detecting. "No impl overrides this default" is knowable per impl, but the stronger signal is the one from your Sprite example: no call site depends on it varying. Those diffe...

Sure. Take the Sprite trait with a default method:

trait Sprite {  

  fn position(self) -> Vec2                    // required: every impl provides this  

  fn animation_step(mut self) -> Self {        // default body  

    step_toward(self, self.position())  

  }  

}

Now suppose three impls exist: Player, Enemy, and WeirdSprite — where WeirdSprite overrides animation_step with a custom body.

Case A — the override is dead weight for generic callers:

fn animate[S: Sprite](sprites: List[S]) {      // called only with List[Player]  

  for s in sprites { s.animation_step() }  

}  

fn debug(w: WeirdSprite) {  

  w.animation_step()                            // called on the concrete type  

}

Here WeirdSprite does override the default, so a naive "is this default ever overridden?" check says yes — no lint. But look at the call sites: animate is only ever instantiated with Player, so its Bound call to animation_step resolves to the default body for every value it actually sees. The only call that reaches WeirdSprite's override is debug, which calls it on the concrete type — a Static call that was never going to be inlined-through-a-bound anyway SPEC.md:1058-1062 .

So the override exists, but no generic call site depends on the method varying. The useful warning is the more precise one: "animation_step is overridden in 1 impl, and 0 bound call sites can reach that impl." That's actionable in both directions — either the override is suspicious (did the author mean to change behavior for generic callers who will never see it?), or it's fine and the lint stays quiet because it only fires when a bound call site can actually reach a divergent impl.

Case B — the override is live:

fn animate[S: Sprite](sprites: List[S]) {      // called with List[Player] AND List[WeirdSprite]  

  for s in sprites { s.animation_step() }  

}

Now animate[WeirdSprite] is instantiated, and its Bound call resolves to a different body than animate[Player]. The warning becomes: "animation_step is overridden in 1 impl and called through a bound at 1 site that reaches it — this call is no longer uniform." That's the Sprite scenario from before: someone in a far-away module changed animate's codegen from "one inlined body" to "per-type dispatch" without touching animate itself.

The distinction matters because Case A is common and benign — a type legitimately has its own specialized method used directly — while Case B is the one that silently costs performance and breaks the "one body" reasoning that laws and inlining rely on. A lint keyed on "is it overridden" fires on both; a lint keyed on "does a bound call site reach the divergence" fires only where it matters.

anonx3247/strata
Okay, let's just imagine that we got rid of traits completely. And we made this a purely functional and procedural language. How much would still be transferable, such as laws, operator overloading to...

Going trait-free is more feasible in Strata than in most languages — but not uniformly. Let me go through every place the spec actually uses traits and ask what survives.

Inventory: what traits currently do
From the spec, traits carry six distinct jobs:

Bounded generics — fn largest[T: Ord](items: List[T]) SPEC.md:1811
Operators — a + b is Add.add(a, b); implementing the trait is the only way to get + language.md:436
Laws — obligations every impl must prove SPEC.md:475
Ghost state / models — abstract state impls represent differently SPEC.md:473
Capabilities — Db, Console as effect parameters, mocked in tests language.md:354
Dynamic dispatch — trait values with method tables SPEC.md:1087
Derives — derive Json for runs a comptime fn derived(T: Type) -> Impl SPEC.md:470
Structural impls — Eq, Hash, Debug, Display auto-exist for every type whose parts have them SPEC.md:1805
What transfers cleanly
Structural impls (8) are already trait-free in spirit. Eq/Hash/Debug/Display are "structural impls for every type whose parts have one" — that's not really a trait mechanism, it's a compiler rule that synthesizes eq, hash, debug, display functions per type. In a trait-free world these become exactly what they already are: compiler-known functions with a structural derivation rule, plus the existing escape hatch ("a type's own impl replaces it" → a type's own eq function shadows the derived one). Nothing lost.

Derives (7) barely need traits. derived(T: Type) -> Impl is already a comptime function producing code. Without traits it produces a set of free functions instead of an Impl node. The mechanism survives; only the output node type changes.

Laws (3) mostly survive — this is the surprising one. Top-level laws already exist independently of traits: "at the top level a law is a theorem, proven once" SPEC.md:475 . A generic law like law agrees[T: Eq + Hash](a, b: T) requires a == b holds a.hash() == b.hash() doesn't need Eq to be a trait — it needs == and hash to be names the checker can resolve for any T. If operators become known functions with structural derivation, the law can be restated as law agrees[T](a, b: T) requires a == b holds hash(a) == hash(b) and checked for every T where those functions exist. What you lose is the obligation form: "every impl meets this" becomes "this law is checked at every instantiation," which is arguably equivalent in a monomorphizing compiler — the law fails to compile/prove for a T that violates it. The real loss is stating a law once for a category: without traits there's no Combine to hang associative on, so associative must be restated per function (add_assoc, mul_assoc, combine_assoc…) or as a generic law parameterized by the function itself: law associative[T](f: fn(T,T)->T, a,b,c: T) holds f(f(a,b),c) == f(a,f(b,c)). That last form is actually more general — laws over arbitrary functions, not just trait members — and fits a functional language well.

Capabilities (5) transfer with a real cost. fn ship(db: Db) becomes fn ship(db: DbOps) where DbOps is a record of function pointers: { save: fn(Order) -> Result, query: fn(Query) -> Rows }. This is the classic "traits as records of functions" encoding — it works, mocks are just record literals, and cap parameters already exist in the grammar SPEC.md:361 . The costs: (a) you lose the name — Db as a bound says "anything implementing this interface"; a record type says "anything with these exact fields," which is fine structurally but loses the declared intent and the doc-comment home for the interface contract; (b) trait-level ensures and ghost state (4) have nowhere to live — a record of functions can't state "every mut method keeps len(balances) non-decreasing" SPEC.md:474 . You'd have to push those contracts onto each function pointer's type via refinements, which is expressible but scattered — the invariant is repeated per field instead of stated once over the interface.

What's genuinely hard
Operators (2) are the crux. a + b must resolve to something. Options without traits:

Compiler-known operator functions (add, sub, mul…) resolved like the structural impls: + works if add exists for the type, where "exists" means derived structurally or defined in the type's module. This works and keeps a + b sugar, but you lose the bound — fn sum[T: Add] can't say "T has +" except by a structural bound like T: { add: fn(T,T)->T }, which the spec currently forbids as a bound ("a record type is never a bound" SPEC.md:1818 ). You'd need to reintroduce callable bounds some other way — e.g., T: Add where Add is now just a named set of required functions rather than a trait. Which is… a trait with the methods but no dispatch. This is your earlier "traits as pure classifications" idea, and it's probably the honest answer: you can remove trait values and dispatch, but you can't remove named function-set bounds without making generics inexpressible.

Overloading by name resolution: add is just a function name, resolved per type like impl T methods today. Then a + b on generic T is unresolvable — the checker can't prove add exists for all T. Dead end unless bounds exist.

Bounded generics (1) need something trait-shaped. largest[T: Ord] requires the checker to know lt exists for T while checking the body once SPEC.md:1820 . Without named bounds, every bound becomes a structural constraint ("T has a function lt: (T,T)->Bool"), which is either a kind-bound extension or implicit — and implicit constraints (inferring required ops from the body, like C++ templates pre-concepts) is exactly the error-message hell traits were invented to fix. So bounds survive in some form; the question is whether they're called trait.

Dynamic dispatch (6) is the only true casualty — and it's partly replaceable. Trait values exist for heterogeneous collections and open-world polymorphism. Without them: List[Postgres | MockDb] sum types (your earlier point) cover the closed-world case, and records-of-functions cover the open-world case — a Db record is a vtable, just hand-written. So Dynamic doesn't disappear; it becomes explicit. That's arguably better for your design goals: the fat pointer is visible in the source as a record of fn fields rather than hidden behind db: Db. The cost is ergonomics — db.save(o) on a record-of-functions works fine (field access + call), but you write the record type and its constructors manually, and there's no Self-receiver sugar making it feel like methods.

Ghost state (4) is the quiet loss. ghost name: T lets a trait state contracts over abstract state each impl maps to its own fields SPEC.md:473 . With records-of-functions there's no impl boundary to hang the mapping on — each function in the record would need its own ghost mapping, and the "one model, many representations" reasoning disappears. This is the deepest verification feature traits provide and the hardest to reconstruct.

Verdict
A trait-free Strata is doable and would look like: named function-set bounds (traits minus values, minus dispatch, minus defaults — pure interface declarations) + structural derivation for Eq/Hash/operators + records of functions for capabilities and open-world polymorphism + generic laws over functions for algebraic properties.

What you'd actually lose, in order of severity:

Ghost state / models — no replacement; verification of stateful abstractions gets much weaker.
Interface-level contracts — trait ensures over all mut methods has no home on a record of functions.
Coherence and the orphan rule SPEC.md:1803-1804 — these exist to keep resolution unambiguous; with free functions you need equivalent module-scoping rules or you get C++-style "which add did you mean" problems.
Default methods — though per our earlier discussion, you were already inclined to restrict these.
Ergonomics of capabilities — records of functions work but are noisier and lose the mock/ghost machinery.
What you'd gain: one less concept, no Dynamic/Bound/Static distinction in the node model (everything is Static or Value SPEC.md:1058-1062 ), no coherence/orphan rules, and forced explicitness about where dispatch happens.

My honest assessment: the endpoint you'd converge to is "traits, but only as bounds" — which is a subset of current traits, not their removal. The features that resist removal (bounds, laws-over-categories, ghost state) are precisely the ones that aren't OOP. The OOP-flavored parts (trait values, dynamic dispatch, overridable defaults) are the removable ones — and removing just those gets you most of the conceptual simplification while keeping the verification machinery that makes Strata distinctive.

anonx3247/strata
Okay, what would it look like to remove only the OOP flavored parts then?

Removing just the OOP-flavored parts means cutting three things: trait values (Dynamic dispatch), overridable default methods, and trait-as-type sugar where it implies a boxed object. Everything else — bounds, laws, ghost state, operators, derives, coherence — stays. Here's what that looks like concretely.

What gets removed
1. Trait values and Dynamic calls. The Target node type loses a variant SPEC.md:1058-1062 :

type Target =

  | Static { definition: Key, written_as: Option[Key] }  

  | Bound { type_parameter: NodeIndex, method: Key }  

  | Value { function: Expression }  

  // Dynamic is gone

db: Db no longer means "a value of any implementation" — it can only mean the generic shorthand fn ship[D: Db](db: D). There's no way to store "some Db" in a field or a List. The method-table call disappears from codegen entirely; every call is either statically known, resolved per-instantiation (Bound → Static), or an explicit function value (Value).

2. Overridable defaults. Per our earlier discussion: a trait method is either required (signature only, impl must provide) or final (body in the trait, impls can't touch it). The override keyword never exists because overriding never happens. This makes every Bound call to a final method resolve to one body for all impls — the Sprite problem becomes unrepresentable rather than linted.

3. Method-table machinery. No vtables, no fat pointers, no "object-safe" rules, no Dynamic in the checker. The spec's rule "on a trait value, it is a Dynamic call" SPEC.md:1802 is deleted; x.m(...) on a type parameter is always Bound, on a concrete type always Static.

What replaces the removed capability
The one real loss is heterogeneous/open-world polymorphism — List[Db] holding mixed impls, or a plugin providing an impl the compiler never saw. The replacements are already in the language:

Closed world: sum types. type Backend = Postgres | MockDb, with match dispatching statically. This is your sealed-dispatch idea, and it's more explicit than a trait value — the set of variants is visible in the type.
Open world: records of functions. type Db = { save: fn(mut Self, Order) -> Result, query: fn(Query) -> Rows } — a hand-written vtable. db.save(o) still works (field access, then a Value call). Mocks are record literals.
Both make the indirection visible in the source rather than hidden behind a trait name — which is the nudge you wanted: runtime dispatch is now a deliberate data representation choice, not the default reading of db: Db.

What stays, and why it's not OOP
Bounds (T: Ord, db: Db as generic shorthand): pure interface declarations — your "traits as pure classifications." No values, no dispatch.
Operators: a + b is still Add.add(a, b), resolved statically per impl language.md:436 .
Laws and ghost state: unchanged — they quantify over Self and its methods, which only requires bounds to exist SPEC.md:473-475 .
Coherence/orphan rules: still needed — they keep Bound resolution unambiguous SPEC.md:1803-1804 .
Derives: unchanged — they produce Impl nodes, which are just function sets SPEC.md:470 .
Capabilities: fn ship[D: Db](mut db: D) still works identically — it was already monomorphized. What changes is you can't store a Db in a record field as a trait value; type PrintWorker = { console: Console } must become type PrintWorker[C: Console] = { console: C } (generic struct) or a record-of-functions. This is the main ergonomic cost: capability fields now make their enclosing type generic, which propagates type parameters outward.
The honest accounting
Gains: one Target variant and an entire dispatch mechanism gone; no object-safety rules; uniformity of Bound calls is guaranteed by construction (final methods can't vary); the "is this a value or a bound?" ambiguity in db: Db disappears — it's always a bound.

Costs: heterogeneous collections need explicit sum types (fine when closed, annoying when the set changes often); capability-typed fields force generics to propagate (PrintWorker[C] instead of PrintWorker); genuinely open-world extension (plugins, FFI-provided impls) must be hand-encoded as function records, losing ghost state and interface-level ensures on those boundaries.

Net: the language keeps everything that makes traits Strata-flavored — laws, models, verified capabilities — and drops the part that was borrowed from OOP: the idea that an interface is also a runtime value. The spec change is mostly deletion: Dynamic from Target, the trait-value rules from method resolution, default-method overriding, plus a paragraph saying "a trait used as a type is always a bound; to store varying implementations, use a sum type or a record of functions."

anonx3247/strata
I think in such a case we could do two things. Either we allow dynamic dispatch only for capabilities. And we make capabilities special in this way. I mean capabilities to start with are already a bit...

Your reasoning holds up, and the spec already gives you most of the machinery to make it work. A few observations on each piece.

Capabilities as the only dynamic case
This is defensible because capabilities are already special in the spec: they have their own parameter mark (cap), their own argument mark (cap console), their own mocking machinery (mock T, with(Ghost | Generated)), and tests/examples take them in with(…) SPEC.md:565 SPEC.md:676 . Adding "capabilities are the one place Dynamic survives" is a small delta on an already-special construct, not a new concept.

But I'd argue your second option — capabilities stay generic, recompilation handles new impls — is more consistent with the rest of the design, for a reason already in the spec: the dependency system is built on hashes and stamps precisely so that "a change to a definition is seen through the reader's stamp" SPEC.md:1824-1826 . Adding SqliteDb as a new impl changes the impl set, which is a dependency of every function monomorphized over Db — the stamp machinery already knows how to invalidate and recompile those. You're right that "pre-compiled per instantiation" is an optimization choice; semantically a generic is checked once against the bound SPEC.md:1820 , so a new impl doesn't change any meaning, only which specializations get emitted. The world is closed at each compile, open across compiles — which is exactly what static linking gives you.

The one case where capability-dynamic genuinely earns its keep: FFI and foreign handles. extern c blocking fn sqlite3_step exists SPEC.md:449 , and if a capability can be implemented by a foreign handle whose code the compiler never sees, monomorphization can't reach it — you need either a function-pointer record or a real vtable. So the refined rule might be: Dynamic exists only for capability impls backed by extern/foreign code, where the impl boundary is a linkage boundary, not a type boundary. Everything else is Static/Bound/Value.

Banning Dynamic for non-capabilities
Clean and enforceable: the checker already knows whether a bound is a capability trait or an ordinary one, so "trait value of a non-capability trait" becomes a parse/edit error at the point where the trait is used as a value type. The Target type keeps Dynamic but it's only ever produced for capability receivers SPEC.md:1058-1062 . And since db: Db already means the generic shorthand, the only thing being banned is storing a non-capability trait value — which pushes people to sum types (closed) or function records (open), both of which make the dispatch visible in the source.

Final bodies
Your "annoying in a good way" framing is right, and there's a second benefit worth noting: it makes the Bound → Static resolution uniform. A Bound call to a required method resolves per-impl (real dispatch, but statically known at instantiation); a Bound call to a final method resolves to the same body for every impl — the compiler can inline it once and share it. So "final" isn't just a style rule, it's a codegen guarantee the compiler can exploit: final trait methods are effectively free functions with a bound-checked receiver.

The explicitness pressure you describe composes well with the existing resolution rule: "a type can't have its own m and a trait's m both" SPEC.md:1802 . If WeirdSprite wants a different animation_step, it must name it something else (animation_step_custom), and every call site that wants the variant behavior writes that name — the divergence is greppable, which is the property you wanted from banning overloading.

Derives
Worth noting as you rethink them: the current derive mechanism is already more general than "derive a trait" — it's comptime fn derived(T: Type) -> Impl run by edit, with hand-written arms kept and marked SPEC.md:470-471 . If you generalize derives to produce arbitrary definitions (functions, impls, constants) rather than only Impl nodes, the trait-dependence disappears naturally: derive Json for T becomes "run this comptime function and store whatever definitions it emits," and whether those definitions happen to form an impl is incidental. That also fits the final-body world — a derive emitting a function named to_json is indistinguishable from one emitting a trait impl, since call sites are the same stored node either way.

Net: the design you're converging on is coherent — Dynamic survives only at genuine linkage boundaries (foreign capability impls), trait bodies are final, and everything else is static-by-construction with recompilation absorbing impl-set changes. The spec edits are mostly deletions plus one sentence: "a trait used as a value type is an error unless the trait is a capability with a foreign impl."

anonx3247/strata
I think even for the external FFI and foreign handles, we just wrap them? I mean I think that'd be probably the better way of doing this. Regarding this. What could we rename traits to? Though traits ...

FFI: yes, wrapping is the right call
Agreed — and it's consistent with how the spec already treats externs: extern functions are declared, never called through a trait. A foreign library becomes a capability by writing a Strata impl whose methods call the externs — impl Db for SqliteDb { fn save(...) { extern sqlite3_step(...) } }. The wrapper is a static impl like any other; the foreignness lives inside the function bodies, not in the dispatch mechanism. That removes the last justification for keeping Dynamic at all: Target collapses to Static | Bound | Value, and "dynamic dispatch" as a language concept disappears entirely. If someone genuinely needs runtime-indirect calls, function values (Value target) already exist — a record of fn fields is the honest encoding, and it works for foreign code too since an extern function is already a value you can store.

Renaming trait
The name should say what the thing now is: a named set of function requirements used only as a bound, plus laws and contracts. Candidates:

Contract — your suggestion, and a good one. It accurately describes the remaining content: signatures + ensures + laws + ghost state are literally a contract an impl must satisfy. Risk: the spec already uses "contract" informally for requires/ensures on functions, so contract Db vs "the function's contract" could collide in conversation. Minor.
Interface — accurate (Go precedent), but carries OOP baggage you're trying to shed, and "interface hash" already means something in the spec (interface_hash).
Bound — maximally honest: the only thing you can do with it is write T: Db. bound Db { fn save(...) } reads well. Downside: "bound" is already the name of the Target variant and the concept T: Ord, so it overloads existing terminology.
Signature — precise (it's literally a set of signatures) but reads oddly for something containing laws and ghost state.
Protocol — Swift's name for the same thing; decent, but same OOP-adjacent connotations as interface.
Spec — "a Db spec"; fits the verification culture of the language, but collides with "the spec" as a document.
My ranking: Contract first — it's the only candidate that names the verification content (laws, ensures, ghost state) rather than just the method set, which is what distinguishes these from Rust traits. Bound second if you want the name to teach the usage. Honestly trait isn't bad either — Rust already de-OOPed the word — but Contract actively pushes the mental model you want: "this is a claim about behavior, not a class hierarchy."

stored_through / ROA: this is a representation-type mechanism
What you're describing is a view type or representation mapping: one logical type, two physical layouts, with a compiler-generated isomorphism between them. The good news is the machinery mostly exists — the Patch trial already built "types made by a function": type Patch[T: Record] = Record { fields: [for f in T.fields: ...] } is exactly your ROA shape IDEAS.md:79 , stored as a comptime fn returning a Type via std.typing.record IDEAS.md:82 . So ROA[K] as a type function is already expressible (modulo the where all(K.fields, ...) constraint, which needs kind-bounds to accept a predicate — currently T: Record bounds by kind only SPEC.md:3051 ).

The genuinely new part is stored_through — the declaration that List[Vec3] is represented as ROA[List[Vec3]] at runtime while keeping the List[Vec3] API. That raises four design questions:

1. Where does the conversion happen? Your example writes ROA(positions) explicitly, but stored_through implies implicit conversion at storage boundaries. The clean version: the logical type is List[Vec3] everywhere in source; stored_through ROA is an annotation on the type (or on a binding) telling codegen to lay it out as ROA[...] and insert to_repr/from_repr at the points where the representation is observed — construction, field reads, iteration. Iteration is the interesting one: for v in positions over an ROA must synthesize Vec3 { x: xs[i], y: ys[i], z: zs[i] } per element — a gather. That's fine and is exactly what SoA compilers do, but it means element access is no longer O(1) pointer arithmetic; it's N strided loads. The spec should probably say stored_through types keep value semantics but their cost model differs.

2. Does the representation leak into the type system? Two options:

Transparent: optimised: List[Vec3] — the type is unchanged, only the layout differs. ==, hashing, contracts all operate on the logical view. This is the ergonomic ideal but requires the compiler to intercept every operation.
Explicit: optimised: ROA[List[Vec3]] is a distinct type with to/from functions, and stored_through is just a lint/pragma choosing which one a field or variable holds. Much simpler — no implicit conversions, the isomorphism is ordinary code — and it fits the "explicit is good" direction you've been pushing (final bodies, override, visible dispatch). Your example syntax optimised : ROA[List[Vec3]] = ROA(positions) is already this.
3. Laws come free — and should be required. The isomorphism is a law: from_repr(to_repr(x)) == x and to_repr(from_repr(r)) == r. Since laws are first-class and a made type gets a key derived from its type function SPEC.md:2112-2113 , stored_through could require the type function to provide these two laws — proven once over the type function's definition, holding for every instantiation. That's a nice forcing function: you can't declare a representation mapping without stating the round-trip, which is exactly the correctness condition that matters.

4. The where all(K.fields, ...) constraint. Your ROA bound needs "all fields are lists of primitives" — a predicate over Type values evaluated at comptime. The lab already hit the adjacent problem: verify can't prove Patch laws because there's no sort for "any record" IDEAS.md:86 . For checking the bound it's easier — all(K.fields, f -> ...) is a comptime boolean, decidable by evaluation. For proving things about ROA[K] generically you hit the same wall. So: bounds with comptime predicates are feasible now; laws quantified over "any type satisfying a predicate" need the kernel's type-value logic the Patch-laws trial is already probing IDEAS.md:188 .

Suggested shape: keep ROA an ordinary type function (no new syntax), make stored_through a per-binding or per-field annotation (positions: List[Vec3] stored_through ROA) that only affects layout, and require the type function to expose to_repr/from_repr plus the round-trip laws. That gives you the ergonomic frontend/backend split without a new type-system concept — the representation is a normal type, the mapping is normal functions, and the only language feature is the annotation saying "store it as this."

anonx3247/strata
I think Ideally it would be a marked type so that people know it has a different representation, but it should enable this sort of automagical isomorphism in syntax, either by marking the ROA type so ...

The scoped-conversion idea is the right instinct, and I'd argue the direction should be: logical by default, explicit scope for the real representation — but with a caveat that the "automagic" part is smaller than it looks, because most of the isomorphism can live in ordinary functions rather than a new conversion mechanism.

Why logical-by-default
The whole point of stored_through is that the representation is an optimization detail. If the default view were the real ROA layout, every user of vs would need to know it's columnar — the leak you were trying to avoid. Making vs: ROA[List[Vec3]] behave as List[Vec3] in expression position, with an explicit escape (with ROA.repr { ... } or a .repr accessor) for the rare code that wants the columns directly, keeps the abstraction honest: the marked type tells you "this has a nonstandard layout," the default semantics tell you "but you don't need to care."

The magic is mostly already there
The key observation: for v in vs isn't primitive — iteration desugars to method calls, the same way comprehensions become xs.filter(...).map(...) SPEC.md:694-696 . So for v in vs { sqrt(v.x**2 + ...) } over an ROA doesn't need a conversion mechanism — it needs ROA[List[Vec3]] to have an iter/map that yields Vec3 values reconstructed per element (Vec3 { x: xs[i], y: ys[i], z: zs[i] }). That's an ordinary function the type function can emit alongside the type: ROA produces the record type and to_repr, from_repr, iter, get, len — all defined once over K.fields at comptime, exactly like Patch writes patched/apply once using T.make and self.(f.name) IDEAS.md:79 .

So the "automagical isomorphism" decomposes into:

Type function — already exists (comptime fn -> Type).
Generated API — iter, get, set, len emitted by the same function; ordinary code, no new machinery.
The marked-type rule — the only genuinely new bit: "a stored_through type's expression-level operations resolve against the logical API." Which is really just saying the generated functions have the logical signatures (iter yields Vec3, not List[f32] columns). If the generated API is defined to present the logical view, no implicit conversion is needed at all — the type just is a record with a Vec3-shaped interface.
That last point is the simplification I'd push: you may not need a conversion scope mechanism at all. vs[i] returns a Vec3 (gathered), vs.iter() yields Vec3s, len(vs) reads one column's length. The "real" access is just... field access: vs.fields[0] or a generated vs.columns(). A with ROA.repr scope is only needed if you want bare operations like vs[0] to mean "the first column" inside the scope — and that's arguably worse, since the same syntax changes meaning by scope, which cuts against the explicitness you've been pushing everywhere else (final bodies, override, visible dispatch).

Where it does get complicated
Your hesitation is warranted in two places:

Mutation. mut vs[i] = v on a logical element means scattering v across N columns — fine, generated set handles it. But mut vs[i].x = 5 is a nested place: read Vec3, modify one field, scatter back. The spec's inside-out place assignment handles this mechanically SPEC.md:729-730 , but it's a gather-modify-scatter per write — worth a doc note that element-wise mutation on columnar layouts is the pessimal case, and bulk columnar writes are what the .repr access is for.
Generics over representation. fn f[T](xs: List[T]) can't accept ROA[List[Vec3]] — it's a different type. Either functions take iterable bounds (structural: anything with iter yielding T), or stored_through is a per-binding layout annotation on List[Vec3] itself rather than a distinct type. The distinct-type version (your ROA[...]) is simpler and more honest; the annotation version is more transparent but needs the compiler to intercept every operation — the "too complex" scenario you're worried about.
Recommendation
Marked distinct type (ROA[List[Vec3]]), logical-view API generated by the type function, real access via ordinary field/generated accessors — no scoped conversion syntax. The round-trip laws (from_repr(to_repr(x)) == x) still required, proven once over the type function. That gives you the ergonomics of your first example (for v in vs just works) with zero new semantic machinery — the entire feature is "type functions can emit companion functions," which Patch already needs. The scoped with repr syntax is only worth adding later if real access proves common enough that vs.columns() feels noisy — and by then you'll have usage data to justify it.

anonx3247/strata
where I'm skeptical with the gathered vecs is that this seems to defeat the purpose of efficiency here, the typical case here would be: you want to do e.g. simd ops like translate a list of vectors b...

You're right — and your example exposes the flaw precisely: translating by {5,4,3} only touches x, but a gathered Vec3 forces loading y and z too. You'd pay 3× the memory traffic to do 1× the work, which is worse than the AoS layout you started from (where at least x, y, z come in one cache line). The gather isn't just unhelpful here — it actively destroys the win.

The resolution is that the logical view and the fast path are different operations on the same type, not a conversion between two types:

Element-wise ops (vs[i], for v in vs) gather — convenient, correct, and the slow path. Fine for occasional access, wrong for bulk math.
Column-wise ops are where the layout pays off, and they should be first-class generated members: vs.xs, vs.ys, vs.zs as List[f32] views (or slices) into the columns. Then your translate is just for x in mut vs.xs { x += 5 } — or better, vs.xs.map(x -> x + 5) — which is contiguous, vectorizable, and touches exactly one column.
So the type function emits, alongside to_repr/from_repr/iter/get, one accessor per field returning the column. That's still ordinary generated code — no new machinery — and it makes the fast path more ergonomic than the AoS equivalent, not less: vs.xs += 5 is shorter than the manual i*4+k indexing either way.

This also clarifies what the "marked type" buys you semantically: ROA[List[Vec3]] presents both interfaces — the Vec3-shaped element API and the column API — and the choice between them is explicit at each use site (vs[i] vs vs.xs[i]), which fits the explicitness direction you've been pushing. No scoped with repr needed: the columns are just fields.

Two refinements worth considering:

Whole-record columnar ops. For ops touching all fields (v * 2 on every element), per-field access means writing vs.xs *= 2; vs.ys *= 2; vs.zs *= 2. The type function could also emit lifted operations — vs.map(v -> v * 2) that the compiler lowers to per-column loops rather than gather-map-scatter. That's a codegen choice on a generated function, so it stays optimizable without gather. But it's sugar; the per-field columns are the fundamental mechanism.

The honest framing for the spec: stored_through types have two cost models. Element access is O(number-of-fields) loads; column access is O(1) stride. Code that iterates elements on a columnar type is a performance bug the same way your WeirdSprite override was — invisible at the call site. This is another candidate for the "surface what the compiler knows" lint idea: a warning on for v in vs over an ROA type saying "this gathers N fields per element; did you mean a column op?" — which is checkable, since the compiler knows the layout.

So: keep the gathered element API for convenience and isomorphism laws, but the point of the feature is the generated column accessors. If the spec presents vs.xs as the primary interface and vs[i] as the compatibility view, the efficiency story is coherent.

anonx3247/strata
Okay. I think this settles it, then it's a bit too complicated. So what we should do is just create the type application to be able to auto convert potentially an existing representation into another....

On the ROA point — agreed, and it's the cleaner design: ROA[List[Vec3]] is just a type produced by a type function, with its own API (columns, iter, get) and no pretense of being a List[Vec3]. Conversion is an explicit call (ROA(positions)), the layout is visible in the type name, and there's no isomorphism machinery, no dual cost model, no lint needed. The type function emits the type plus its functions; everything else is ordinary code.

Derives vs generic impls
You've identified the real tension precisely: a blanket impl impl[T: Bound] Tr for T is universal — it applies to every type meeting the bound, whether the type's author wanted it or not — while derive Tr for T is opt-in — the type's author requests it at the definition site. These are genuinely different semantics, not just different syntax.

The spec already has both mechanisms, which is telling:

Blanket impls exist but are restricted: "written only in Tr's package, and it is part of Tr's interface" SPEC.md:1803-1804 . That restriction exists precisely because a blanket impl is a claim about all types — it can only be made by the trait's owner, who can guarantee the impl is correct for every T.
Structural impls (Eq, Hash, Debug, Display for every type whose parts have them) are already the "universal" case — they're blanket impls in everything but name SPEC.md:1805 .
derive is the opt-in case: comptime fn derived(T: Type) -> Impl run per-type at the type's definition site SPEC.md:470 .
So the question isn't "can generic impls replace derives" — it's "which things should be universal vs opt-in." And there's a real reason opt-in must exist: correctness can't always be checked structurally. Json for User is derivable mechanically, but Ord for User might not be — field order determines sort order, and the author has to decide that User sorts by name then id, not the reverse. A blanket impl[T: Record] Ord for T would silently give every record a lexicographic ordering the author never chose. Derive's opt-in is the author saying "yes, the mechanical interpretation is the one I mean."

That said, your instinct to unify them is achievable — the clean version is:

derive becomes "instantiate a comptime impl-generator at my type." The trait provides comptime fn derived(T: Type) -> Impl (as now); derive Json for User is sugar for impl Json for User = Json.derived(User) — an explicit, per-type application of a type function that happens to return an impl. No special derive machinery beyond what type functions already need; the stored node is just an impl marked derived (as it already is SPEC.md:470 ). The opt-in is preserved because the application is explicit, even though the generator is generic.

Under that framing, the two mechanisms split by intent:

Universal: blanket impl / structural impl — used when the impl is definitionally correct for every T (Eq on fields, Hash on fields). Written once, in the trait's package.
Opt-in: derive — used when the impl is mechanically generatable but semantically a choice (Ord, Json field naming, CommandLine). Written per-type, at the type.
The thing you'd lose by going all-generic is exactly the author's veto — and given the direction you've taken elsewhere (explicit override, visible dispatch, marked representations), keeping an explicit opt-in marker at the type definition is more consistent with the language's philosophy than silent universal applicability. derive isn't a separate feature so much as the call site of a comptime impl function — which is probably the right way to spec it once type functions land.

anonx3247/strata
I'm trying to think, but there are certain cases where it makes perfect sense to be able to override operators. And others where it's actively harmful. And where functions specific to these types woul...

Your instinct is sound, and the spec already contains most of the machinery to express it — but the restriction is better understood as a gate on impls than a property of types, and there's a subtlety about what it can and can't guarantee.

What the restriction would look like
The predicate you want is a comptime function over Type values — the same machinery Patch and ROA already need: T.fields, f.type_, kind checks SPEC.md:3051 . Something like:

comptime fn numeric_leaves(T: Type) -> Bool {  

  match comptime T.kind {  

    Primitive => T.is_numeric,  

    Record => all(T.fields, f -> numeric_leaves(f.type_)),  

    Applied => numeric_leaves(T.element_type),   // List[Vec3] unwraps to Vec3  

    _ => false                                    // sums, atoms, strings, functions  

  }  

}

Then the rule is one sentence: "an impl of an operator trait (Add, Sub, Mul, Div, Rem, Neg) is an error unless numeric_leaves(T) holds for the target type." That's succinct enough to spec and to teach — "operators are for things that are numbers all the way down."

The gap in the current grammar: impl takes type params but no where clause SPEC.md:371 , and bounds are only traits or kinds SPEC.md:1818 . So you'd need either (a) comptime predicate bounds on impls — a small grammar addition, reusable for ROA's where all(K.fields, ...) constraint too — or (b) a hardcoded rule in edit for the operator traits specifically. Option (a) is more honest: the restriction becomes a declared bound on the trait (trait Add: NumericLeaves or similar), visible in core rather than magic in the checker.

On depth: don't limit it
Your "maybe only one level above primitives" hesitation — I'd allow arbitrary recursion, because it's both simpler to state and it covers the actual NumPy case: List[Vec3] + List[Vec3] elementwise is exactly what you want to permit, and that's two levels of wrapping. A depth limit would be an arbitrary number in the spec; "leaves are numeric primitives" is a fixed point with no number in it.

What the gate does and doesn't do
Be clear-eyed about the semantics: this is a structural proxy for "algebraic type," not a proof of it. It permits some nonsense — { name_hash: u64, id: u64 } is all-numeric leaves and would be allowed + even though adding two of them is meaningless. And it bans some things people will ask for — Option[f64] + Option[f64], Duration is fine (wraps s64) but a timestamp type wrapping a record-with-atom is out.

That's acceptable if you frame it correctly: the rule isn't "these types deserve operators," it's "operators exist only in the numeric domain, where readers can guess what + means." A reader seeing a + b in code should be able to assume roughly-additive behavior; restricting to numeric leaves makes that assumption almost always safe. The false positives (name_hash + id) are the type author's weird choice, not a reader trap — nobody writes user1 + user2 expecting concatenation.

Note that laws can't be the gate instead: the obvious alternative — "Add impls must prove associativity" — fails immediately because f64 addition isn't associative, and f32 SIMD arithmetic is even worse. The structural rule is cruder but actually enforceable.

On Eq specifically
Your "equality should be the built-in structural one, other equalities get names" is already 80% of the spec: Eq has a structural impl for every type whose parts have one, and "a type's own impl of one of them replaces it; this is the one replacement core allows" SPEC.md:1805 . Tightening it to "Eq is structural, period — no replacement" is a one-line change and arguably the right call: == then always means "same bits, recursively," which is a guarantee the prover and the reader can both rely on. Domain equalities become named functions — equivalent, approx_eq, same_file — which is more honest anyway, since approx_eq for floats was never really Eq (it's not even an equivalence relation). The cost: Money == Money where Money wraps cents works fine structurally; the only real loss is types that want == to ignore a field (a cache field, a timestamp) — and making those write a.data == b.data or same_account(a, b) is better, because "equality ignores field X" is exactly the kind of invisible semantic you've been trying to eliminate elsewhere.

On fold vs +
Agreed, and the restriction enforces your preference automatically: List[Order] + List[Order] is banned (leaves include whatever Order contains — strings, atoms), so sum(orders)/fold is the only path, while List[f64] + List[f64] elementwise survives. The rule does the nudging for you: collections of non-numeric things get named functions, numeric arrays get operators.

Net assessment
Worth doing, with this shape:

Add comptime predicate bounds (needed for ROA-style constraints anyway).
Declare the operator traits with a numeric_leaves-style bound in core.
Make Eq purely structural — remove the replacement allowance.
Keep Ord overridable or make sort_by(xs, key) the idiom — this one's a genuine judgment call; custom orderings are more legitimate than custom equalities.
The main risk is the one you named: users hitting "can't impl Add for Option[f64]" and not understanding why. Mitigated if the error names the rule and the failing leaf ("Option[f64] has a non-numeric member None"), which the comptime predicate can produce for free since it knows which branch returned false.

anonx3247/strata
Well, I just realized as well. Slight issue, but in the current version of the language, at least Addition is already used, for example, for lists to concatenate them. And also for strings to concaten...

Good catch — + for concatenation isn't hypothetical, it's already core: impl[T] Add for []T concatenates lists collections.strata:572-584 and impl Add for String does the same for text text.strata:476-483 . So the numeric_leaves gate as stated would forbid two existing core impls. But I think your "two kinds of overloading" observation is the sharper tool — it suggests a better rule than leaf-checking.

The real distinction: fixed output type vs free output type
Look at the trait definitions ops.strata:4-74 :

Add[Right = Self, Output = Self] — the output is a parameter. a + b can return anything an impl declares.
Eq / Ord — eq, lt, le, gt, ge all return Bool, hardcoded in the trait.
Your numpy a < b → Array[Bool] example is impossible to express in Ord — the signature won't allow it. That's not a limitation, it's the answer: the fixed-output operators and the free-output operators are different semantic families, and they should get different rules.

Family 1 — Eq, Ord (fixed Bool output): make them structural-only. == always means "same bits, recursively"; < always means structural lexicographic order. No impls, no replacement — remove the "one replacement core allows" carve-out SPEC.md:1805 . Then a < b on two arrays can only ever mean structural comparison returning Bool — the numpy elementwise thing can't be written as <, which is correct, because it isn't <: it's a different operation with a different type, so it gets a different name (a.lt_each(b), a .< b, whatever). The type signature itself prevents the confusing overload. You lose nothing real: sorting by a custom order is sort_by(xs, key) or a comparator argument, which is more explicit anyway.

Family 2 — Add/Sub/Mul/etc. (free Output): keep impls, but constrain the shape to "like with like." The succinct spec rule: an operator impl must have Right = Self and Output = Self — a + b combines two of the same type into that type. This permits everything you actually want:

[]T + []T concat — already Self -> Self -> Self collections.strata:572-573
String + String — same
f64 + f64, Vec3 + Vec3, Array[f64] + Array[f64] elementwise — all same-shape-in, same-shape-out
And it bans the reader-trap cases: s64 * Money → Money (the spec's own 3 * price example SPEC.md:1803-1804 ) becomes price.scale(3) or price * 3... which is also mixed-type, so it'd be price.scale(3) — a named method. That's the cost: scalar-array ops (2 * vec, arr * 0.5) lose operator syntax too, which for a NumPy analogue is a real ergonomic loss. If you want to keep those, the rule could allow Right to be a leaf type of Self (Array[f64] * f64 scales) — but that's back to needing the leaf machinery, and honestly arr.scaled(0.5) or arr.map(x -> x * 0.5) is fine.

This rule is better than numeric_leaves because it's about the operator's contract, not the type's contents: + means "merge two of these into one," which is true for concat, numeric add, and elementwise add alike — and a reader can always predict the result type (Self) and roughly the meaning. No comptime predicate needed, no leaf recursion, no false positives like {name_hash: u64} + {name_hash: u64} being allowed while List[String] + List[String] is banned.

On generic impl vs trait-final semantics
You sensed a real subtlety, but it resolves cleanly: a blanket impl already can't be overridden. Coherence says "two impls that could apply to one type are an error" SPEC.md:1803-1804 — so impl[T] Eq for T plus impl Eq for User is already a coherence error. The only reason Eq is replaceable today is the explicit carve-out in core SPEC.md:1805 . So "structural impl + ban overrides" isn't a new mechanism — it's deleting the exception. The difference you noticed (blanket impls can have bounds, trait bodies can't) doesn't matter here because the structural impl's "bound" — all fields have Eq — is a condition on the type's shape, which the structural-impl mechanism already evaluates.

So the concrete spec delta is small:

Eq, Ord: structural impls, replacement carve-out deleted. == and < are fixed language meanings.
Add-family: impls restricted to Right = Self, Output = Self (or Right ∈ leaves, if you want scalar ops).
Elementwise comparisons and mixed-type ops: named methods, which is where they belonged anyway — their result types were never what the operator's signature promises.
The one-line summary: operators with a fixed return type are fixed semantics; operators with a free return type are same-type combinators. Everything that doesn't fit either shape was never really that operator — it was a function borrowing the syntax.

anonx3247/strata
I mean yeah but sometimes it can be really annoying to not have a blanket implementation whilst still wanting to be able to overload one example here is display and debug for like 99% of types you don...

Fair pushback on both counts — let me take them in order, because the Display/Debug case actually reveals where the line should be drawn, and Scalar has a clean answer that doesn't need a new type at all.

Display/Debug: the carve-out should be per-trait, not global
You're right, and the spec already agrees with you more than my earlier suggestion did: the replacement allowance exists precisely for this case SPEC.md:1805 . The mistake in my earlier framing was treating "overridable" as a global property. It's not — it's a property of what the trait is for:

Eq, Ord, arithmetic: semantic operators where uniformity is a correctness guarantee (laws, sorting, hashing). A per-type override changes what == means. These want structural impls that can't be replaced.
Display, Debug: presentation traits where per-type override is the entire point — a Money should print as $3.50, not {cents: 350}. There's no law being violated; the "correct" output is authorial choice.
So the refined rule: whether a structural impl is replaceable is declared by the trait, not granted uniformly by core. Eq/Ord/Hash declare themselves non-replaceable (structural equality is a language invariant); Display/Debug declare themselves replaceable (presentation is per-type). That's a one-attribute change to the existing mechanism, not a new concept — and it keeps your "99% of types get Display = Debug for free" property, since the structural impl still exists for everything; only the exceptions write an impl.

Your "try display else fall back to debug" idea is worse for the reason you sensed: it makes resolution order-dependent and invisible — whether print(x) shows the debug or display form depends on which impls happen to exist, which is exactly the "invisible semantic" problem. The structural-impl-with-replacement version is strictly better: Display always exists, its default is the structural form, and overrides are explicit impl Display for T blocks.

3 * price: conceded — the orphan rule was already the guardrail
The Right = Self, Output = Self rule was too strict, and your counterexample exposes why: impl Mul[Money, Money] for s64 isn't a rogue overload — the orphan rule already forces it to live in Money's package SPEC.md:1803-1804 . The type's own author decided 3 * price should exist; it's not smuggled in from a distant module like the WeirdSprite override was. The danger I was guarding against (invisible per-type divergence) is mostly prevented by coherence + orphan rules already. Mixed-type operators are fine; the trait's type parameters (Add[Right, Output] ops.strata:4-6 ) exist precisely to express them.

Scalar: make it a bound, not a type
You don't want Scalar as a sum type — a distinct Scalar = S64 | F64 | ... sum would mean 3 isn't a Scalar without wrapping, and 3 * price would need literal coercion into the sum. What you actually want is "one impl that covers all numeric primitives," and the spec already has the mechanism: blanket impls over a marker bound.

Define Scalar as a marker trait (or a kind, like T: Record SPEC.md:1818 ) that core implements for s64, f64, BigInt, Real, etc. Then:

impl[S: Scalar] Mul[S, Money] for S { fn mul(self, m: Money) -> Money { ... } }

One impl gives 3 * price, 3.5 * price, big * price — every scalar, no per-type repetition. And in value position, x: Scalar already works via the trait-as-type shorthand (generic with a bound), so fn area(r: Scalar) accepts any numeric primitive.

One spec conflict to resolve: blanket impls must be "written only in Tr's package" SPEC.md:1803-1804 — so impl[S: Scalar] Mul[S, Money] for S would be forced into core (Mul's home), even though it's about Money and belongs in Money's package. The orphan rule's intent is "the impl is controlled by someone who owns a type involved," and Money is among the trait's arguments — so the rule probably needs relaxing to "a blanket impl lives in the package of its trait or of any concrete type it mentions." That keeps the protective property (no third-party blanket impls over types nobody owns) while letting Money's author write the scalar-ops impl where it belongs.

This also gives you the NumPy case for free: impl[S: Scalar] Mul[S, Array[f64]] for S — 0.5 * arr — is one impl in Array's package, covering every scalar type. The Scalar bound is doing exactly the work you wanted: "define the operation once for the whole numeric family" without a wrapper type, without reimplementation, and with the impl's location still governed by ownership.

anonx3247/strata
The thing else scalars doesn't work for two reasons. Number one, a kind like a record is something that can only be T as a value of a type, and we don't know what that type is, because it could have f...

You're right — I conflated two different things. T: Record is an open bound: infinitely many types satisfy it, the checker knows nothing about T beyond the kind, and the body is checked once against that ignorance SPEC.md:1818-1820 . Scalar is a closed bound: exactly s64 | f64 | BigInt | Real, finite, fully enumerable. They're fundamentally different, and the spec currently has no way to express the closed one — bounds are "traits, or a kind" only SPEC.md:1818 .

Why a sum type doesn't do it either
type Scalar = S64 | F64 | BigInt | Real as an ordinary sum fails for the reason you gave plus one more: it erases the link you need. NumpyArray[S: Scalar, shape] wants S to be a type parameter so that S * NumpyArray[S] -> NumpyArray[S] ties the scalar's type to the element type — 3.5 * arr gives NumpyArray[f64], 3 * arr gives NumpyArray[s64]. With a sum type, x: Scalar is one tagged type; x * arr can't express "the result has the same member as x" without a match, and NumpyArray[Scalar] would mean arrays of tagged unions — a different, worse representation. The whole point is that S stays a parameter: NumpyArray[f64] is the type, no wrapping, no tag.

What you'd actually need: an enumeration bound
A third bound kind alongside traits and kinds: S: s64 | f64 | BigInt | Real, or a named form — type Scalar = s64 | f64 | BigInt | Real where a type union is usable as a bound meaning "the parameter is one of these, literally." Semantics:

Checking: the body is checked once per member (or once against the intersection of members' operations — for scalars, the primitive numeric ops they all share). Finite set, so this is decidable and cheap.
Compilation: monomorphized per member, same as any generic — NumpyArray[f64] and NumpyArray[s64] are distinct compiled types. No new machinery.
Laws: provable by case analysis over the members — match comptime S { s64 => .., f64 => .. } already exists in std.typing for exactly this kind of per-type reasoning.
Refinement: your "integer scalars vs any scalar" case falls out naturally — S: s64 | u64 | BigInt for integer-scaled types, S: Scalar for fully-scaled ones. Subset bounds compose the way trait bounds can't.
This is strictly more expressive than the marker-trait version I suggested: a marker trait says "S has whatever Scalar's methods are," an enumeration bound says "S is one of these concrete types" — which is why the checker can let you use S's actual primitive operations rather than only trait-declared ones.

The spec delta
Small: bound gains "a union of concrete types" as an alternative to trait/kind. The grammar already has type_param = identifier [ ":" bound { "+" bound } ] SPEC.md:358 , so S: Scalar parses unchanged if Scalar is declared as a type union — the checker just needs a rule: "a bound that names a union of concrete types means the parameter is one of them." One subtlety to spec: whether S: Scalar + Ord (union bound plus trait bound) is allowed — probably yes, meaning "one of these, which also implements Ord," though for scalars it's redundant since primitives already have Ord.

The honest name for the feature is what you described: a bound that is a finite potentiality. It also generalizes beyond numerics — Format: Json | Toml, Backend: Postgres | Sqlite — anywhere you want "one of this closed set" as a parameter rather than a tagged value. Which connects back to your sealed-dispatch idea from earlier: an enumeration bound is the compile-time version of Postgres | MockDb, giving you closed-world dispatch without a sum type's runtime tag.

anonx3247/strata
Yeah, I think the general question is how do you mark the distinction between impl[T: A | B] for Add { comptime match T { A => ..., B => ... } } and impl Add for (A | B) { ... } i.e. a generic i...

The distinction falls out naturally if you keep the rule positional: a union in bound position means "one of these" (per-member expansion); a union in type position means "the sum type itself." Your two examples are already unambiguous under that rule:

impl[T: s64 | f64] Add for NumpyArray[T] { ... }  

// T is a parameter; the impl is a template.  

// Produces: impl Add for NumpyArray[s64], impl Add for NumpyArray[f64]  

impl Add for NumpyArray[s64 | f64] { ... }  

// s64 | f64 is a concrete sum type in argument position.  

// One impl, for the single type NumpyArray[s64 | f64],  

// whose elements are tagged values.

These are genuinely different types: NumpyArray[s64] has homogeneous untagged elements; NumpyArray[s64 | f64] has elements carrying a tag. So there's no ambiguity to resolve — the two impls have different target types and coexist without violating coherence SPEC.md:1803-1804 .

The case that needs an explicit rule is your first pair:

impl[T: A | B] Add for T { ... }   // expands to impl Add for A, impl Add for B  

impl Add for (A | B) { ... }        // impl on the sum itself

Here the bound T: A | B must mean "T is one member," never "T is the union" — otherwise impl[T: A|B] Add for T would be ambiguous between generating per-member impls and being a roundabout way to write impl Add for A|B. The rule "enumeration bounds always denote membership, never the union" resolves it: if you want the sum, you write the sum in type position. This matches how bounds already work — T: Record means T is a record, not the kind itself SPEC.md:1818 .

Three consequences worth speccing:

1. The bound on the type parameter controls whether the sum version is even expressible. If NumpyArray is declared type NumpyArray[S: Scalar, shape], then NumpyArray[s64 | f64] is rejected — the union isn't a member of Scalar. Heterogeneous arrays require declaring the parameter unbounded (or S: Scalar | (s64 | f64) if you want to be cute). This is a feature: the type's author decides whether element-wise ops assume homogeneity. self[i] + other[i] inside the per-member impl is a primitive add; inside the sum impl it's a match on tags — the bound makes that cost visible at the type declaration.

2. Dispatch cost is visible in which form you wrote. The generic version resolves self[i] + other[i] statically per instantiation — NumpyArray[s64] + NumpyArray[s64] is a direct primitive loop. The sum version's body must match each element's tag at runtime (or the impl is an error if + isn't defined on the sum). Same syntax a + b, different Target — which is exactly the explicitness distinction you've been enforcing elsewhere.

3. Coherence interacts correctly with expansion. If impl[T: A | B] Add for T expands to impl Add for A + impl Add for B, then a hand-written impl Add for A elsewhere is a coherence error — the generated impls are real impls for checking purposes. Worth speccing that the expansion happens before coherence checking, so conflicts surface as "two impls for A" rather than some vaguer template-level complaint.

One open question the syntax doesn't settle: impl[T: A | B] Add for Pair[T, T] vs impl[T: A | B] Add for Pair[T, s64] — both fine — but impl[T: A | B, U: A | B] Add for Pair[T, U] expands to 4 impls (Pair[A,A], Pair[A,B], Pair[B,A], Pair[B,B]). Cartesian expansion is the obvious semantics, but worth stating explicitly since the impl count is the product of the bound sizes — fine for Scalar (≈6 members), worth a doc note so nobody writes T: Scalar, U: Scalar, V: Scalar expecting one impl.

anonx3247/strata
Well in that case for the last thing you mentioned, then it has to be perfectly clear that scalar is not a subtype. And that it's a category, it's a kind. Like record or whatever. Which I think is a f...

The distinction you're drawing is the right one, and it's worth stating precisely because it resolves the ambiguity: Scalar as a bound is a constraint on a parameter, not a type. S: Scalar never means "S is the union s64 | f64 | ..." — it means "S is one of these, and which one is fixed at instantiation." Inside the generic body, S is opaque-but-concrete: the checker knows it's some member, so it can use operations all members share, but S itself is never a tagged value. That's exactly how T: Record already works — T is "some record," never "the kind Record" SPEC.md:1818 . So Scalar isn't a new semantic category; it's a finite kind where Record is an open one. Same grammar slot, same parameter semantics, different membership test: Record checks shape, Scalar checks identity against a list.

On the readability concern — "potentiality in the definition, concrete at instantiation" — that's inherent to all generics, not specific to enumeration bounds. List[T] has the same property: T is a potentiality in the declaration, s64 in List[s64]. What is new is that a reader seeing S: Scalar can't tell from the name whether Scalar is a trait, a kind, or a finite set — and that matters because the checking rules differ (interface vs shape vs membership). Options for making it legible:

Declaration-site marking: kind Scalar = s64 | f64 | BigInt | Real — declaring it with kind (or type_set, oneof) rather than type makes the category explicit where it's defined, and S: Scalar reads the same as T: Record. Minimal syntax cost; the reader learns "capitalized things after : are bounds, and bounds come in three flavors."
Inline enumeration: allow S: s64 | f64 | BigInt directly in the parameter list for one-off cases, reserving named kinds for reused sets. This makes the finite-ness visible at the use site — S: s64 | f64 can't be misread as a trait bound — at the cost of verbosity for Scalar used in many places.
Different bracket: NumpyArray[S ∈ Scalar] or NumpyArray[S of Scalar] — probably overkill; : already means "bounded by" and the ambiguity is about the bound's nature, not the bounding relation.
My lean: named finite kinds declared distinctly (kind Scalar = ...), plus inline unions allowed in bound position. That gives you type NumpyArray[S: Scalar, shape: Shape] reading cleanly, impl[T: s64 | f64] Add for NumpyArray[T] being unambiguous at a glance, and impl Add for (s64 | f64) remaining the only way to write the sum-type impl — three syntactically distinct positions for three genuinely different meanings.

One thing to spec carefully: since a finite kind is a closed set, match comptime S over its members is exhaustive — the checker knows s64 and f64 are the only cases. That's a small but real advantage over trait bounds, where match comptime T can never be exhaustive because the impl set is open.

anonx3247/strata
maybe that's not the distinction, and I mean there's another thing the scalar can't be that sum type because you cannot define a sum type over other types without having at least an atom that's only s...

Your instinct is confirmed by the spec on both counts — and the two proposals slot together cleanly.

Scalar can't be a sum type — the spec already forbids it
Two existing rules make your point for you:

Sums flatten: "A | (B | C) is A | B | C, and a member written twice is there once" SPEC.md:1724 . So type k = A | (B | C) is already defined as A | B | C — your non-flattening reading can't live in type position.
Pure aliases are errors: R1a — "a sum whose members, flattened, all come from outside its module is an alias, and an error" SPEC.md:1719 . So type Scalar = s64 | f64 | BigInt | Real written in any module outside core is literally refused today. Scalar cannot exist as a type, period — it can only exist as a bound.
Non-flattening in bound position works — because bounds aren't sums
This is the key insight that makes impl[T: A | (B | C)] unambiguous: a bound union never forms a type, so the flattening rule doesn't apply to it. T: A | B isn't "the sum A | B" — it's the set {A, B} of acceptable arguments. Once you read bound-position | as set enumeration rather than sum construction, parentheses naturally mean "this parenthesized sum is one element of the set":

T: A | B | C — T ∈ {A, B, C}, three alternatives
T: A | (B | C) — T ∈ {A, B|C}, two alternatives, the second being the sum type itself
T: (A | B) — T ∈ {A|B}, one alternative: T is the sum
No ambiguity is possible because the two positions have disjoint grammars: type position builds sums (flatten), bound position enumerates sets (don't flatten). And it composes with the earlier rule — impl Add for (B | C) in target position is still the impl on the sum, while impl[T: A | (B | C)] Add for T expands to two impls, one for A, one for B | C.

$-marked kinds: good, with one decision to make
Marking kinds distinctly — $Record, $Sum, $Primitive — solves the legibility problem from before: S: $Scalar can't be misread as a trait bound, and T: Record today has exactly the ambiguity you noticed (is Record a trait? a type? a kind?). It also correctly signals that kinds are closed and language-defined — users can't mint new ones, which is right, because kind-checking is baked into the compiler's notion of type shape.

But note that your two proposals are actually one mechanism with two spellings:

$Primitive, $Scalar are closed kinds — membership by identity against a finite list. match comptime T over them is exhaustive.
$Record, $Sum are open kinds — membership by shape test, infinitely many members SPEC.md:3051 .
T: s64 | f64 is an anonymous closed kind — a finite enumeration written inline.
So the clean spec shape is: $Name for the language's built-in kinds (open or closed), inline A | B | (C | D) for ad-hoc finite sets, and possibly a named declaration (kind Scalar = s64 | f64 | BigInt | Real in core, printed $Scalar) for reused finite sets. Whether user-declared named kinds get the $ prefix is the one open choice — I'd say yes if they're declared with kind, since semantically they're identical to built-in closed kinds; the $ then means "membership-tested bound, not an interface" regardless of who declared it.

One more thing this buys you: Primitive as a kind is better than Scalar for the reason you gave — it's a shape fact about machine types, parallel to Record. Then $Scalar (or kind Scalar) is defined over $Primitive plus BigInt/Real — a named finite set — and NumpyArray[S: $Scalar, shape] reads exactly as intended: S is one of these concrete types, fixed at instantiation, never a tagged value.

anonx3247/strata
I mean to be honest. The rule that you mentioned earlier about aliases says that it can't that you can't create an alias outside of the module. But if it's defined within the module, then it could be ...

This works, and it eliminates the need for $-kinds entirely — but there are two subtleties worth pinning down.

The logic holds, with one clarification
Your argument is: T: (A | B) interpreted as "T is the sum" is degenerate — exactly one instantiation — so the only useful reading of a top-level union in bound position is enumeration of members. Correct, but it's worth stating the rule precisely, because the spec has subtyping: "a member of a sum is a subtype of the sum" (SPEC.md:1734). So a naive "T is a subtype of the bound" reading of T: A | B would admit three instantiations — A, B, and A | B itself (every type is a subtype of itself). Your decomposition rule needs to explicitly say: a bound union denotes its member list, and the sum is not a member of itself. Then T: A | B = {A, B}, and T: (A | B) — fully parenthesized, a single member that happens to be a sum — = {A|B}, which is indeed equivalent to impl Add for (A | B) and could either be allowed as a degenerate one-member generic or rejected by edit as "not generic, write the impl directly."

Depth-0 flattening is consistent with existing sum semantics
T: A | (B | (C | D)) → {A, B|C|D} falls out naturally: the outer union is the enumeration (never flattened — it's the bound syntax itself), and each member is a type evaluated under normal sum rules, where B | (C | D) flattens to B | C | D per SPEC.md:1724. Same for named sums: type Num = Scalar | BigInt already flattens to s64 | f64 | BigInt at declaration, so T: Num decomposes to all three — no special handling of names needed. The bound never sees Scalar; it sees Num's flattened member list.

The R1a consequence is a feature, but know it's there
You're right that Scalar defined in core is legal — s64, f64 are core's own members, so it's not an alias under R1a (SPEC.md:1719). But the flip side: a user module can't declare type MySet = String | Int — all members come from outside, so it's an alias error. Named finite bounds are therefore effectively core-defined, or must include at least one of the module's own types. That's arguably good — it prevents proliferation of ad-hoc bound sets and keeps Scalar, Primitive, Id as curated vocabulary — but it means "user-defined closed bound" requires either an own type in the set or writing the union inline (T: s64 | f64), which is always available.

What this gives you
type Scalar = s64 | f64 | BigInt | Real in core — an ordinary sum, no comptime machinery, no new kind concept.
type NumpyArray[S: Scalar, shape: Shape] — S is one concrete member per instantiation; NumpyArray[s64 | f64] is rejected since the sum isn't a member.
impl[T: Scalar] Mul[T, NumpyArray[T]] for T — expands to one impl per member, 3 * arr and 3.5 * arr from one declaration.
match comptime T over a sum bound is exhaustive — closed membership, same advantage $Scalar had.
impl Add for Scalar (type position) vs impl[T: Scalar] Add for T (bound position) — the distinction you wanted, expressed with existing syntax and zero new notation.
The only spec text needed is one paragraph in the bounds section: "a bound that is a sum — named or written — denotes its members; the parameter is instantiated with one member. A member that is itself a sum denotes that sum type." Plus the coherence note that expansion happens before the one-impl-per-type check.

anonx3247/strata
Okay, can you make a summary of everything we've discussed this session? And the final decisions for everything.

Session summary: language design decisions
1. mut on assignments
Decision: drop the requirement for whole-variable assignment. x = 3 needs no mark — the = (vs :=) already signals mutation. The mut mark stays where it adds information: partial-place assignment (mut xs[i] = 3, mut p.x += 1), mut parameters/arguments, and mut self methods. Note: SPEC.md already matches this — the mark is only required on element/field places.

2. Traits — remove the OOP parts, keep the rest
Decision: traits survive, but only as bounds. The inventory showed six jobs: bounded generics, operators, laws, ghost state/models, capabilities, and trait values (dynamic dispatch). The first five are not OOP and stay. Removed:

Trait values / Dynamic dispatch — Target collapses to Static | Bound | Value. db: Db can only mean the generic shorthand fn ship[D: Db](db: D). Heterogeneous collections use explicit sum types (Postgres | MockDb) or records of functions.
FFI is no exception — foreign libraries are wrapped in ordinary static impls whose bodies call extern fns. No dynamic dispatch anywhere; runtime-indirect calls use function values (Value target).
Overridable default methods — a trait method is either required (signature only) or final (body in trait, untouchable). Per-type variation must be a differently-named method or a required primitive — divergence is always explicit and greppable at call sites.
Recompilation absorbs impl-set changes — adding an impl recompiles dependents via the existing hash/stamp dependency system; no closed-world assumption needed.
Open item: a lint surfacing "this default is overridden in K impls and reachable through N bound call sites" — detecting when a bound call stops being uniform, not merely whether overrides exist.

3. comptime
Decision: keep, in roughly its current restricted subset — parameter modifier, comptime e, comptime for, match comptime/if comptime. The keyword on comptime e is a checked guarantee ("this must fold"), not scheduling — inferring it would lose the distinction between "must fold" and "happened to fold."

4. Representation types (ROA / SoA)
Decision: marked distinct type, no isomorphism magic. ROA[List[Vec3]] is a type produced by a type function, exposing only its own API — generated column accessors (vs.xs, vs.ys), iter, get, to_repr/from_repr with round-trip laws. Explicit conversion (ROA(positions)), no stored_through annotation, no scoped with repr syntax, no automagic logical view. Rationale: gathered element access defeats the point (3× memory traffic for a 1-column op); the column API is the feature, and making it the only API keeps the cost model honest.

5. Derives
Decision: derive = opt-in application of a comptime impl-generator. derive Json for User is sugar for impl Json for User = Json.derived(User) — an explicit per-type call of a type function returning an Impl. Blanket/structural impls cover the universal case (Eq, Hash); derive covers mechanically generatable but semantically a choice (Ord, Json). The author's opt-in is preserved; no separate derive machinery beyond type functions.

6. Operators
Decisions:

Eq and Ord: purely structural, non-overridable. Delete the "one replacement core allows" carve-out. == always means recursive structural equality; domain equalities get names (equivalent, approx_eq). Custom orderings use sort_by(xs, key) or named functions. Mechanically this is just removing the exception — coherence already bans a second applicable impl.
Add-family: overridable, but constrained. + legitimately covers numeric add, list/string concat, and elementwise array ops — all "combine two of the same kind into one." Mixed-type ops like 3 * price stay allowed (spec already has impl Mul[Money, Money] for s64).
Elementwise comparisons (a < b → array of bools): named methods, not operators. Ord's fixed Bool return can't express them; a.lt(b) returning Array[Bool] is honest.
7. Sum types as bounds (the Scalar solution)
Decision: a union in bound position enumerates its members; in type position it's the sum type. No new kind machinery needed:

type Scalar = s64 | f64 | BigInt | Real in core — a legal ordinary sum (members are core's own, so not an R1a alias).
T: Scalar → T is instantiated with one member; NumpyArray[s64 | f64] is rejected (the sum isn't a member of itself).
impl[T: Scalar] Mul[T, NumpyArray[T]] for T expands to one impl per member — 3 * arr, 3.5 * arr from one declaration.
impl Add for Scalar (type position) = impl on the tagged sum itself.
Flattening at depth 0 only: T: A | (B | C) means T ∈ {A, B|C} — parentheses make a nested sum a single member. Justification: if T: (A|B) meant "T is the sum," it wouldn't be generic — the only instantiation is the sum itself, already expressible as impl Add for (A|B).
Expansion happens before coherence checking; multiple sum-bounded params expand Cartesian (T: Scalar, U: Scalar → |Scalar|² impls).
Bonus: match comptime T over a sum bound is exhaustive — closed membership, unlike open trait bounds.
Consequence to note: named finite bound sets are effectively core-defined, since a user-module sum of entirely external types is an R1a alias error. Inline unions (T: s64 | f64) remain available to everyone.

8. Renaming trait
No final decision. Contract was your leading candidate — accurate (signatures + ensures + laws + ghost state), but collides with the spec's existing informal use of "contract" for requires/ensures. Alternatives floated: Interface, Bound, keeping trait. Deferred.

9. Orphan rule relaxation (flagged, not decided)
impl[S: Scalar] Mul[S, Money] for S is a blanket impl currently forced into Mul's package (core), though it's about Money. Proposed relaxation: blanket impls may live in the package of the trait or of any concrete type they mention. Needs a decision.

Still open
Trait rename (§8)
Orphan rule relaxation (§9)
The "bound call uniformity" lint (§2)
Whether Ord gets any overridable escape hatch or relies entirely on sort_by-style key functions
anonx3247/strata
Okay, so no. regarding the decision to drop mute, I think that we would also drop mute on partial police assignment, because I think it's also clear we're already doing assignment in these areas, so i...

Taking your updates in order.

mut — further reduction
Consistent. The mark now survives only where it crosses a function boundary: mut parameters, mut x argument marks, and mut self. Within a function, all assignment — whole-variable or place — is unmarked, since = vs := already distinguishes mutation from binding. The spec delta is small: the grammar's [ "mut" ] place alternative loses its mut SPEC.md:705-707 , and the "changing part of a value is marked" rule gets rewritten to "assignment is =; declaration is :=" SPEC.md:729-730 . One thing to keep: edit refusing a wrong mark still applies — writing mut xs[i] = 3 becomes an error for a spurious mark, not just a missing one.

Structural impl vs generic impl — what the spec means
These are genuinely different mechanisms, and the distinction matters for your override question:

Structural impl (spec's term): no impl is written at all. The compiler derives Eq/Hash/Debug/Display from the type's shape — "a structural impl for every type whose parts all have one" SPEC.md:1805 . At the call level it's a Static target "whose definition is a trait's own method... which has no definition of its own" SPEC.md:1085 . There is no syntax — type User = { name: String } just has == because String does.
Generic (blanket) impl: a real written impl covering many types — impl[T: Bound] Tr for T — living in the trait's package SPEC.md:1803-1804 .
So the override question decomposes: replacing a structural impl requires writing an explicit impl Eq for User block at the type — that's already maximally visible, nothing like a hidden default-method override. The current rule "a type's own impl replaces it; this is the one replacement core allows" SPEC.md:1805 is therefore arguably fine to keep for Display/Debug (presentation, where per-type is the point) while removing it for Eq/Hash (semantics, where a custom == that ignores a field is exactly the invisible behavior you've been eliminating). Replacing a blanket impl is already impossible — coherence makes "two impls that could apply to one type" an error SPEC.md:1803-1804 . So the three cases collapse to: structural-replaceable (presentation only), structural-fixed (Eq/Hash/Ord), blanket-fixed (everything else).

comptime — reduced to expression and block
Agreed, and it simplifies the spec: comptime currently has three forms — parameter, comptime e, comptime for SPEC.md:1823 — plus match comptime/if comptime in std.typing. Your version: comptime marks a parameter or an expression/block, and inside a comptime context, if/match/for are just evaluated — no markers. comptime { mut acc := []; for x in xs { mut acc.push(f(x)) }; acc } replaces comptime for entirely, and match comptime Self { ... } becomes comptime match Self { ... } or just a match inside a comptime block. Top-level let constants are comptime by position — the grammar's let x: T = comptime expression SPEC.md:353 can drop the keyword and just require a comptime-evaluable expression. Type functions need no marker at all since the whole body runs while compiling. Net: one keyword, two positions (parameter, expression), zero statement-level forms.

Representation types
Settled as you say: ROA[List[Vec3]] is a type function application, same mechanism as Patch[User] SPEC.md:1815 . Its API is whatever the type function emits (columns, iter, get); conversion is an explicit call; no isomorphism, no stored_through, no dual view.

Operators — still open, but one observation on masks
The NumPy/pandas mask case may need less than you think: Index already accepts "any type" as key — "an integer, a string, a range, or a tuple of them" SPEC.md:3096 . So arr[mask] where mask: Mask or arr[arr.x > 0] is just Index with a boolean-array key — df[df.col > 0] is Index on the frame with a mask key, no new machinery. The elementwise arr.x > 0 producing the mask is a named method (arr.x.gt(0) or gt(arr.x, 0)) returning a lazy Mask/View type — and lazy views/reshapes are ordinary types with lazy at, which is a library design question, not an operator-overloading one. So the NumPy study can focus on: which operations deserve operators (arithmetic on Self-typed leaves) vs named methods returning views (comparisons, masks, broadcasts).

Rename: the actual diff vs Rust traits
Post-decisions, the differences are:

Rust trait	
Strata trait (post-decisions)
Trait objects (dyn)	
yes	
no — bounds only
Default methods	
overridable	
required or final only
Laws	
no	
yes — per-impl proof obligations
ensures/requires on methods	
no	
yes
Ghost state / models	
no	
yes
Structural impls	
no (derive macros approximate)	
yes, compiler-derived
Capabilities/mocks	
no	
yes — cap params, mock T
Associated types/consts	
yes	
no (type functions cover it)
The verification content (laws, ghost state, trait-level ensures) has no Rust analog, and you've removed the two most Rust-trait-flavored features (dyn, overridable defaults). What remains is closer to "a named bound with a contract attached" than to Rust's construct — so contract is defensible. The one collision: the spec already uses "contract" for requires/ensures/decreases on functions SPEC.md:364-365 . If that ambiguity bothers you, bound is the other honest name — the declaration literally is the thing that goes after : in T: Bound. But contract better captures that laws and ghost state are the point, not just the method set.

anonx3247/strata
Yeah, and rename structural to just built in implementations. Because they're not structural, like it hasn't nothing to do with the structure. It has to do with well, these are built-ins that we autom...

Noted on the corrections — updating the decisions:

mut scope (revised)
Drop it on partial-place assignment too. mut survives only at call sites (mut db.save(), mut x arguments) and mut self methods — the places where the mark tells you something the syntax doesn't. xs[i] = 3 and p.x += 1 are already visibly assignments; the spec's current rule requiring mut there SPEC.md:729-730 gets deleted along with the whole-variable case.

"Structural" → "built-in" impls
Agreed, better name — "structural" wrongly suggests it's about type structure when the point is "the compiler supplies it." And your split is coherent:

Eq, Hash, Ord, Debug, Display: built-in, non-overridable. Note this changes Ord — the spec currently says "Ord has none, and is written or derived" SPEC.md:3097 . Making it built-in means lexicographic field ordering for every record whose fields have Ord, which is the right default and kills the last overridable comparison. Custom orderings go through sort_by-style key functions.
The reason these can stay built-in rather than blanket impls is exactly what you said: a blanket impl is user-writable code subject to coherence, while a built-in is a compiler rule — no impl node, no override question, and the compiler can specialize codegen (e.g., hash a record field-wise without dispatching through a trait).
Removing comptime entirely
This is more feasible than it first looks, because the spec's uses cluster into contexts that are already compile-time by nature:

Current use	
Without the keyword
let x: T = comptime e 
SPEC.md:463	
Top-level let is always compile-time — the keyword is already redundant here
comptime fn derived for derives SPEC.md:470	
A fn returning Impl/Type is compile-time by signature — those types only exist while compiling
comptime f: Field param SPEC.md:361	
Params of type Type, Field, Key are compile-time by type — a Type value can't exist at runtime
comptime for 
SPEC.md:709	
Inside type functions it's already compile-time context; in runtime code, replaced by a named constant + ordinary for
match comptime Self, if comptime c	
Matching on a Type value is compile-time by the operand's nature — match Self needs no marker
comptime e in runtime code SPEC.md:1823	
Replaced by module constants: if you need it folded, name it
The unifying rule becomes: compile-time evaluation is determined by what an expression operates on, not by a keyword. Type/Field/Key/Impl values and top-level constants live at compile time; everything else lives at runtime; the boundary is inferred, and crossing it wrongly is an error where written — same enforcement, no annotation.

Two honest costs:

comptime e as an opt-in guarantee disappears. Today comptime expensive() in a function body is a checked "this must fold." Under the new rule you'd write let table: T = expensive() at module level and reference it — arguably better, since it also gives the folded result a name and a key for the dependency system SPEC.md:1824-1826 . But it does mean "fold this here, inline, once" has no expression-level form.
Compile-time functions lose their mark. Whether crc_table() is evaluable while compiling becomes an inference result (no capabilities, no runtime-only ops) rather than a declared property. The error surfaces at the constant/type-function that calls it, which is fine — but the function's own signature no longer advertises compile-time-ness. If that documentation value matters, pure (already a keyword SPEC.md:88 ) could double as the evaluability mark — though that's a separate decision.
Your Zig comparison is apt: Zig's comptime is doing double duty as the generics mechanism, which is why it needs to be a keyword. In Strata, generics are real generics with checked bounds, and type-level computation is already confined to type functions — so comptime as a keyword is marking a boundary the type system already draws. Removing it is consistent with the session's theme: the mark should exist only where it carries information the syntax doesn't.

anonx3247/strata
Just with a few things. For the compile time functions that lose their mark, no one cares because CRC table, for example, would only be called in one place to define a table. Constant. And this way th...

Noted on the settled points — comptime functions lose the mark (constants are the only named fold sites), Debug stays built-in and non-overridable, Display keeps the replacement carve-out (now the only one, narrowing line 1805's "the one replacement core allows" from four traits to one), and Ord becomes a closed set: Scalar members numerically, String lexicographically, nothing else — no structural Ord for records or lists, since ordering a record is genuinely ambiguous.

where conditions as values
This is a strong idea, and it's closer to the existing spec than it might look: refinements already are where predicates with it bound — requires divisor != 0 desugars to divisor: s64 where it != 0 SPEC.md:461 . What you're proposing is reifying that predicate as a first-class value: Where[T], written where it.x > 0 in expression position.

The critical difference from fn(T) -> Bool: a lambda is opaque — the checker can't see inside f to reason about what it selects. A Where[T] would carry its expression symbolically, which is what makes it powerful in three places:

1. Masks with type-level payoff. arr.where(where it.x > 0) doesn't just filter — it can return List[T where it.x > 0], a refined type. The predicate flows into the result type, so downstream code knows every element is positive. A filter(f) with an opaque lambda can't do that. For NumPy-style work, arr[where it.x > 0] as an index (the spec already allows Index keys of any type, including ranges and tuples SPEC.md:3096 ) gives you masked selection where the mask is a real value you can name, pass, and reuse.

2. Laziness for free. Because the Where is symbolic rather than a called function, arr.view(where it.x > 0) can be a lazy filtered view — the predicate is data the view holds and applies on access, not a computation performed eagerly. Same for reshapes/transforms: views are just "a base plus a symbolic description of how to read it."

3. Comptime and derives. Where[T] is inspectable while compiling, so it unifies with things you already need: the ROA bound where all(K.fields, f -> ...) is morally a Where[Type]; a derive could take a predicate parameter (derive Json for T with field-selection predicates); and a generic could take w: Where[T] as a value parameter alongside R: s64 SPEC.md:1818 .

Representation: Where[T] is essentially a quoted predicate — a distinct type wrapping fn(T) -> Bool that retains its AST for the checker and comptime. Runtime code calls it like a function; the prover and type functions read it like an expression. That dual nature is exactly what a refinement already is, so the feature is less "new machinery" than "let the existing refinement predicate exist as a standalone value."

Syntax: where it.x > 0 in expression position is consistent — where already introduces predicates in comprehensions and match arms SPEC.md:569-580 . The one ambiguity to spec: where currently only appears inside brackets/arms, so a bare mask := where it.x > 0 needs the grammar to accept where as an expression form — small addition, and it reads naturally.

One design question worth settling early: does Where[T] allow multi-parameter predicates (where it > other needs two things)? Refinements deliberately split single-value parts from relational contracts SPEC.md:461 — keeping Where[T] single-argument preserves that clean split, and relational conditions stay as contracts or ordinary lambdas.

anonx3247/strata
I think the case of multiparameter is definitely useful. It is only ever mapped to one thing. But we can definitely define them with other parameters or predicates. But they're just used within the ex...

Both refinements make sense, and they're consistent with how it already works in refinements.

Multi-parameter predicates
Agreed — the rule "exactly one bound variable (it), everything else must resolve to an enclosing scope" is the right constraint. It keeps Where[T] single-argument while allowing real predicates:

threshold: f64 = 0.5

mask: Where[Vec3] = where it.x > threshold && it.y < limit

threshold and limit are captured like a lambda captures — they're free variables resolved at the definition site, not parameters of the predicate. This is exactly the refinement split already in the spec: a where part mentioning one term becomes a refinement; parts relating multiple terms stay contracts SPEC.md:461 . Your version generalizes it: the predicate references multiple terms but is about one — it is the only variable the Where binds, the rest are closed over.

That also gives a clean answer for masks over multiple arrays: where it.x > other.x doesn't work if other is another array element — but where it.x > mean(xs) does, because mean(xs) is a pre-computed value captured in scope. NumPy's arr[arr > arr.mean()] maps directly.

Requiring the type on it
Correct, and necessary for two reasons:

Field access needs a concrete type. it.x requires knowing it: Vec3 — with no annotation, .x is unresolvable. This isn't just inference being lazy; it's genuinely ambiguous, since x could be a field of any record.
The Where[T] is the type. mask: Where[Vec3] = where it.x > 0 — the annotation on the binding gives it its type, and the predicate's type is Where[Vec3]. No inference needed; the declared type flows inward to it, the same way a lambda's parameter types come from an expected fn type.
So the grammar is: where expression in expression position, with it typed by the expected Where[T] — either from an explicit annotation (mask: Where[Vec3] = where ...) or from a parameter/field type that expects one (fn select(arr: Array[T], mask: Where[T])). A bare mask := where it.x > 0 with no expected type is an error — "cannot determine type of it" — which is the same error a lambda gives when its parameter types can't be inferred.

One consequence worth noting: since it is always concretely typed, Where[T] predicates can use it's fields and methods directly — it.x, it.len(), it.norm() > 1 — all statically checked. The predicate is just a function body with one typed parameter, which means the checker, the comptime evaluator, and the prover all already know how to handle it. The only new machinery is the Where[T] wrapper type itself and the where-as-expression grammar form.

anonx3247/strata
Oh, another thing as well is that the the captures, however, need to be immutable. For kind of obvious reasons that otherwise if the values can change around it, then the mask no longer means the same...

That's already the language's rule for lambdas, so Where[T] gets it for free: "a lambda captures the values of the variables it uses when it is made. A mut variable it uses is read then, and the lambda can't assign it" SPEC.md:1845 .

So mask: Where[Vec3] = where it.x > threshold reads threshold's value at definition time — a later mut threshold = 0.9 doesn't change what mask means. The predicate is a pure function of it plus frozen captured values, which is exactly what you want for three reasons beyond the obvious one:

Verification: the prover can treat mask as a fixed predicate — arr.where(mask) provably selects the same elements regardless of when it's applied. A mutable capture would make the mask's meaning time-dependent and unprovable.
Refinement reuse: if a Where[T] is used as a refinement or bound, its meaning must be fixed at the definition — a predicate that drifts can't be a type-level fact.
Comptime: a Where[T] evaluated while compiling (for derives, masks over comptime data) needs all its inputs frozen anyway.
The one consequence to note: since captures are by-value, capturing a large value copies it — where it.x > big_lookup[k] snapshots big_lookup. For scalars that's trivial; for large structures users would capture a field or a computed value rather than the whole structure, which is arguably good discipline anyway.

So the spec text for Where[T] can be one line: "a where expression captures as a lambda does" — no new mutability rules needed.

Another questioning I'm having right now is whether we want to actually do anything OOP like even traits.
 Right now traits are actually quite useful for some form of encapsulation and polymorphism, but they may not be that useful in so far as a lot of the functions we have are already generic, and a generic function is probably more useful than a OOP like thing for two reasons.
 Number one, it really is a singular write once use everywhere, because you don't have to implement everything everywhere, and you don't have to write that something inherits from this or that trait, and second of all, because it has the advantage, it has two possibilities.
 Either you allow function overloading for other cases, and you get the same sort of polymorphism at the function level that can be used over types, and here it's not like an object oriented pro paradigm anyway where the values of the type are attached to something else, and also because we already have functions that work over structural types, so they automatically work with anything that has certain arguments, but the other thing we could do is banction overloading, which is already the case currently, but in this paradigm of non-OOPness, and that would force any variant implementation for a particular type to actually have a different name, and that means that any different implementation at a particular location is clear clearly visible at a specific place.
 The only potential issue with that being that if the generic is capable of applying to the type already, and we only want it to change the implementation for that type, but the generic would already work by default, then both functions exist.
 So that's another issue.
 And then there's another potential paradigm, which is it's kind of annoying to work with functions purely, and part of the advantage of method notation is being able to use this notation that seems to work on the types themselves.
 we already have two things.
 We already have function piping, which already solves a pretty big section of that issue, and then another thing we can do is make is make method call syntax basically just sugar, which would mean that it would work the same way that passing structural type and calling dot dot dot dot dot dot dot dot dot dot dot dot dot dot dot dot dot dot dot dot dot on it would the type dot function, that's another thing.
 On the other hand, the advantage that traits do have here is in their ability to be used for laws to express things about categories of types, and to classify types into particular categories methods that exist on them.
 Perhaps in such a paradigm, what we need not necessarily traits that have methods on them, but instead traits as pure definitions of classifications of types, and defining functions over said traits, which is what a method is anyway, and which ensures that only things which we've said we use this type for, but yeah, I think this needs a bit more thought to explore.
 I think the traits do still bring us quite a bit of stuff like for operator overloading, it's pretty useful for laws, it's pretty useful.
 also for in general having a unified API over a particular kind of type, it's useful, but for the reasons I mentioned, a lot of times we can actually get by working with pure functions on generic types, and I think these have the advantage of being clearer about what they do, and having and being less error prone in these ways, and also being more sometimes much more efficient because they can take a bunch of objects of a singular type, and we know that they all have exactly the same implementation, and they can move much faster and be much more optimized.
 But in that case, what we need to do is to find a way to push towards this when it makes sense, and to only use traits for the things where it makes sense to not have people just default to an OOP paradigm in all cases.




More and more I'm questioning the usecases of 'comptime', either they're for Types as values (and in that case its clear it runs at comptime, so no need to say it), or they're
for a comptime expression, but if that expression is to be stored at comiple time then its either a top-level constant (and in that case comptime automatically), or we can probably
statically guess where to do this and not have to specify it? then again it might still be useful but only at that time? And then there's like comptime if / match etc. for e.g.
matching on OS? Maybe in this restricted subset of cases it makes more sense.



type Scalar = Real | Int | Integer[n] | Float[m, e]



Constant propagation	Replaces values known to be constant and removes branches that always go one way -> at O1 in llvm mayber we should tell it in the IR for nonmut vars
Loop-invariant motion	Moves invariant work out of loops; promotes invariant memory to registers when safe -> we can also use our `invariant` clauses to help llvm

In general, though. I think I agree with the instead of having the compiler do optimizations for you for free, it should suggest how to optimize your code at the code level and not at the LOVM bit code level by saying, Hey, I could do this cleanup here that would make this faster. Why don't you do this at a higher level? So, for example, what this loop invariant motion does is it checks things that are invariant in loops and moves them outside of loops. Well, it wouldn't it be great if the static analysis or whatever LVM just said this about a loop and then it just gave you a warning in the compiler that said, hey, this work you're doing here, it has it doesn't change across the loop. So you can probably remove it or move it outside of the loop. It also make it clearer that this thing is not changing for making the code more readable, so on and so forth. same thing with constant propagation for dead branches or dead code detection, this should automatically go to tell you, hey, by the way, you have dead code here. You should probably want to remove that.

Control-flow specialization	Copies or redirects paths when a condition is known on a particular path -> See this is another example where given this information I would rather we give it to the programmer.
Vectorization	Converts scalar operations into SIMD/vector operations when legal and profitable -> Here again. I think SIND should be clearly visible in the code if it ever uses it. Not something that's done automatically.

Also not having the compiler do all of this and only have it as a pass of optimization could make in general compilation much much much much much much much much much much much faster by for example not even even even even even even even even even even even in O0 removing a bunch of standard things that are being done to optimized so that we don't do them in general when we're building. We could have this part of like the profiling thing where the compiler could run every once in a while on demand in an optimization mode that would then instead of changing your code in this way tell you here are the things you should probably change in your code to make it run faster.

  An important point here is restrictions and friction caused by this language making things annoying.
   One is the fact that capabilities have to be passed through everywhere.
   We'll see how annoying that is, but it could get very annoying very quickly.
   Is that we only have local mutable state.
   And then finally, there's a whole thing about the verification process and the insurers and requires and stuff like that.
   For the standard library, having these requires and insures over everything, and it being compiled away so that it's very fast and efficient makes sense.
   And even then we don't have it over everything.
   We have it where it makes sense.
   We have laws.
   Those are great.
   And I think most of the time we will not be using an insurrection requires.
   Unless there's actually a really useful reason to say that.
   Similarly, most of the time, no one cares about the termination or not of a function.
   And so it's usually very fine to not do verifications over everything.
   And also most of the time, we really do not need refinement types.
   Ninety percent of the time.
   We can completely get by using base types.
   Because the cases where we would use refinement types aren't particularly useful.
   Now what we want is for people to not have to fight with the verifier while they're coding.
   For an agent, this can be a good hard line on which it needs to do things when it compiles, that is true, but it also can be a slowdown for the iteration speed of development.
   And so what you most likely want to do, because this is, for example, the issue with fighting with the borrow checker in Rust, which, yes, it means that once it's compiled, your program is memory safe.
   But it also means that it takes fucking an hour to program what you could have done in C in 10 minutes, because you're fighting with the borrow checker again and again and again and again until you finally do what it's happy with.
   Now we have less of an issue here because we don't have a borrow checker, and most of the checks that we have are usually pretty visible in the code in line.
   So that's at least a good thing.
   But we don't want this verification, for example, which is already taking quite a bit of time to slow down our development process.
   What this means is that ideally in development mode, we would for example, not even try to compile verifications most of the time.
   If we do put any refinements on any types, then we would just run them at runtime, not even try to compile them away most of the time, unless we do I mean we can for some of them with JIT compilation if it's fast enough, but for that we need to verify them.
   And unless we've run a verify that's already cached the result of the verification, then ideally, unless we unless static analysis proves it, which it should for most refinements, then we should just not compile them away.
   And this means that at least we can have two iteration speeds where we have one where we run the compiler a bunch, boom, boom, boom, boom, boom, and then we can run the verifier every once in a while.
   And when you run the verifier, which by the way needs to be made very fast as well, and this is why we want to put limits on Z3 and stuff like that.
   Now, obviously, you could put larger limits to try to prove things over a larger span, if you wanted to, or you could use full proofs with the kernel or whatnot.
   but as long as you've been able to prove at a certain point that something works.
   Great, and you can do that at the time where you make a release, for example.
   And you can have a cheaper version of the thing, for example, you could actually do a version of verification where we do only static analysis and kernel proofs.
   Because both of these are very fast and Z3 is slow.
   this could, and both of these could, in a sense, run on either every single compile if they're really, really fast, or even then you could probably turn them off for most compilations for JIT compilation and for being able to change code around at runtime and stuff like that.
   And with that, you at least get fast iteration speed while still being capable of writing verification when you need to.
   Another thing is that it this needs to all of these things need to be opt-in.
   In the sense that I want to be able to write tests or fuzz things out, or whatever it may be when that's actually useful.
   And I don't want my program to fuzz all of my functions when I test it out, or when I try to verify it.
   I don't want it to fuzz everything or to verify everything all the time.
   And I don't want these restrictions to make my life just waiting and waiting and waiting and waiting.
   I want to be able to iterate very, very fast and just be usually okay with the program just running and compiling and doing what it's supposed to, and just putting verifications where I need them.
   I think most of the time people will end up writing high level laws where they're useful on things, and that's it.
   And no need to write them elsewhere because they won't be particularly particularly annoying to work.
  What is still an issue though is this global state, global mutable state.
   Well, actually two things.
   I think that global immutable state already solves quite a bit of problems.
   Because a lot of times you have global immutable state that you want to access for a lot of things.
   This is basically data that you want to be able to access everywhere.
   And it's perfectly safe to use, and it should be and we already can do that.
   So that's pretty great.
   What's more annoying is is global immutable state in a program.
   And for that, we need to think about how it's used.
   part of this is about being thread type safe, but for that, we already kinda have a solution by doing our frozen or owned or whatever.
   And the other is how do we make sure that functions are still visible as pure or unpure if they can potentially modify this mutable state.
   And I think that can potentially be as simple as the functions not needing to see the thing is right now pure functions are still safe because there is no global mutable state.
   Because what it means is I can have a pure function, and it doesn't need to be colored, because even if it has a mutable function within it, that mutable function will only ever mutate something that was defined as mutable within the body of the function, and will never mutate something outside of it.
   Whereas if it can mutate global state, then the pure function inherits that ability to mutate global state.
   And so at that point it becomes really annoying to capture whether things are pure or not.
   maybe this is fine to a certain extent, because it allows us to just pass mutable values always, and so we can always see whether we're doing it or not.
   Same thing as what we're doing with capabilities.
   but maybe it's really way too annoying because there is mutable state that we want to change all the time.
   and that could be very much the case.
   at that point it becomes really annoying, and we have to think about how we're going to deal with that potentiality.
  
