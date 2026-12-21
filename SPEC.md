# The Strata language

This document specifies the Strata language as the rebuild implements it. Each section states the rules exactly; nothing is left to convention. Where a rule is a law, it is written as a law.

**What binds.** Every rule binds a first implementation, except what is marked: *to try in the lab* is a proposal, not required until a trial keeps it; *built late* is required, after the rest. *open* marks a question not yet decided, which binds nothing. The lab's history, its measurements and the trials behind each rule are in REBUILD.md, not here.

Notation. Code examples follow section 2's syntax, and functions they call with unnamed arguments (the helpers laws use, such as `lex(s)` or `in_scope(d, b, u)`) are taken to declare `_` parameters. Grammars are EBNF: `=` defines, `|` separates choices, `[ x ]` is optional, `{ x }` repeats zero or more times, `"x"` is literal text, `'a'..'z'` is a range of characters, and `-` removes a set (`any - "\""`). A rule is followed by an example. Helpers an example calls but doesn't define (`fetch`, `save`, `show`, `respond`) are taken to be declared elsewhere with whatever capabilities they need; the example leaves those out to keep to its point.

## 0. Overview

Strata is a language for programs that are proven correct where they can be and checked where they can't, written by people and coding agents together.

- **One canonical text, checked as a tree.** Each module is a text file in the one form the printer writes, so it reads the same to everyone and in any tool. `strata` reads it into a typed tree with ids, kept in memory only; `strata fmt` and an editor's save reprint the file canonically, and the pre-commit hook refuses text that isn't (user, 2026-12-08). `strata edit` and `strata rename` check a change before writing it.
- **Contracts are proven.** Refinements, `requires`, `ensures` and laws are obligations, proven by a ladder (a static pass, then Z3, then a small kernel for written proofs). What is proven runs with no check; what isn't is checked when it runs.
- **Effects are capabilities.** Files, the network, the console and the clock are values a function is given. A function given none is pure, and tests give mocks.
- **Values never change.** Memory is counted, never by two threads at once; tasks are structured and run on one thread each; channels have a duty to close.
- **C libraries** are read from their headers into typed bindings.
- **The runtime does as little as possible**: allocation and system calls. Counting is code the compiler emits; nothing is measured or adapted while a program runs.

It is not a scripting language with optional types, and it has no garbage collector, no exceptions, and no `null`. Global state is declared (`global`, `global mut`, section 2.3) and reached as a capability.

```strata
use std.io.{Console, IoError}
use std.fs.Files
use std.process.Process

/// Counts the lines of each file named on the command line.
fn main(cap console: Console, cap files: Files, cap process: Process) -> Result[(), IoError] {
  for path in process.arguments() {
    text := files.read(path)!
    console.print(f"{path}: {text.lines().len()} lines")
  }
}

fn mean(_xs: NonEmpty[f64]) -> f64 {
  _xs.fold(0.0, (sum, x) -> sum + x) / f64(_xs.len())
}
```

`main` takes the capabilities it uses; its loop gives `()`, which R2 makes `Ok(())`; `!` passes a read error on, and `main`'s `Err` ends the program with exit code 1. `mean` is pure, and its `NonEmpty` refinement is what makes the division safe: a caller must prove its list isn't empty.

## 1. Lexical structure

The lexer turns a module's text into a list of tokens. The parser (section 2) reads the tokens. Tokens are never stored: the stored form of a module is its tree (section 3), and text exists only to be read and edited.

### 1.1 Source text

- A source text is a sequence of bytes that must be valid UTF-8. Invalid UTF-8 is an error at the first byte that is not part of a valid sequence.
- A byte order mark (U+FEFF) at the very start is skipped. Anywhere else it is an error, inside strings too: a string holding U+FEFF is written `"\u{FEFF}"`, and the printer writes it so.
- Each CR LF pair is read as one LF. A CR not followed by LF is an error.
- Outside string literals and comments, the only characters allowed are printable ASCII (U+0020 to U+007E), tab (U+0009) and LF (U+000A). Any other character there is an error.
- Inside comments, any character but LF is allowed. Inside string literals, section 1.6 says which characters are allowed.
- A position is a byte offset into the text. Messages show it as `line:column`, both counted from 1, the column in code points.

### 1.2 Tokens

```ebnf
token     = identifier | keyword | wildcard | hole
          | integer | decimal | string | raw_string | f_string
          | module_doc | doc_comment | comment
          | punctuation | newline ;
space     = " " | "\t" ;
```

- The lexer reads from left to right. At each point it skips spaces and tabs, then reads the longest token that starts there.
- Each token records its kind, its value, its position, and `space_before`: true when a space, a tab, an LF or a comment comes directly before it, or when it is the first token.
- After the last token comes `end`.
- The lexer is total. It returns the whole list of tokens, or the first error with its position. It never skips a character it cannot read.

### 1.3 Identifiers and keywords

```ebnf
identifier = ( letter | "_" ) { letter | digit | "_" } - keyword - "_" ;
letter     = 'a'..'z' | 'A'..'Z' ;
digit      = '0'..'9' ;
wildcard   = "_" ;
```

Example: `total`, `Point`, `_x`, `s12`, `u3`.

- Identifiers are ASCII only. Case has no lexical meaning; section 5 states the naming conventions.
- `_` alone is the wildcard token, not an identifier. A leading or trailing `_` is part of a name: `_x` and `type_` are identifiers. A leading `_` means something only on a function's parameter, which is then passed without its name (section 2). A trailing `_` means nothing: it is how a name that would be a keyword is written (`type_`, `contract_`).
- A letter, digit or `_` directly after an identifier is part of it. So `x1` is one identifier.

The keywords are reserved: none of them can be an identifier anywhere, including as a field name after `.`.

| group | keywords |
|---|---|
| definitions | `fn` `type` `distinct` `contract` `impl` `test` `example` `prints` `law` `lemma` `extern` `pub` `use` `as` `mock` `derive` `derived` `with` `blocking` `pure` `ghost` |
| bindings | `let` `global` `mut` `cap` `move` `defer` |
| control | `if` `else` `match` `while` `for` `in` `loop` `return` `break` `continue` `assert` `dbg` `except` `or` |
| values | `true` `false` `is` `self` `Self` `it` `old` |
| tasks | `spawn` `scope` `await` `select` `race` `supervised` |
| contracts | `requires` `ensures` `modifies` `holds` `invariant` `decreases` `where` `assumed` `by` |
| proof steps | `assume` `calc` `simplify` `once` `unfold` `witness` `arithmetic` `nonlinear` `bits` `compute` `auto` |

The groups are only for reading; every keyword is reserved alike. `arena` and `frozen` are no keywords: they are `core.allocator`'s functions that make an arena and a frozen region (sections 10.3, 10.4). `self`, `Self` and `it` are keywords read as expressions: they can't be names. `debug` is no keyword: it is the method of core's `Debug` contract, `x.debug()`, while the statement is `dbg e`.

The proof steps are section 8.4's.

The names of built-in types and core's collections (`Int`, `Natural`, `Real`, `Bool`, `String`, `List`, `Dict`, `Set`, `Option`, `Result`, `s1` … `s128`, `u1` … `u128`, `usize`, `f16`, `f32`, `f64`, `bf16`) are identifiers, not keywords. Core declares them, and no binder or definition may take one: core gives way for its other names (section 5.3), never for these. So `Set { a, b }` and `Dict { k: v }` are always the collections' literals, never a record of a type of that name.

### 1.4 Holes

```ebnf
hole = "?" identifier ;
```

Example: `?body`, `?conflict_1`.

- A `?` followed directly by a letter or `_` starts a hole, and the hole takes the longest identifier that follows. Any other `?` is punctuation.

### 1.5 Number literals

```ebnf
integer     = decimal_digits | "0x" hex_digits | "0b" binary_digits ;
decimal_digits = "0" | '1'..'9' { [ "_" ] digit } ;
hex_digits  = hex_digit { [ "_" ] hex_digit } ;
hex_digit   = digit | 'a'..'f' | 'A'..'F' ;
binary_digits = binary_digit { [ "_" ] binary_digit } ;
binary_digit = "0" | "1" ;
decimal     = decimal_digits "." digit { [ "_" ] digit } [ exponent ]
            | decimal_digits exponent ;
exponent    = ( "e" | "E" ) [ "+" | "-" ] digit { digit } ;
```

Examples: `0`, `1_000`, `0xff`, `0b1010`, `1.5`, `0.000_1`, `6.02e23`, `1e-3`.

- An integer literal's value is a natural number of any size. A decimal literal's value is the exact rational number its digits write. Neither has a type of its own: section 6 gives each literal its type from where it is used. Section 6 also says when a decimal literal is a `Real` (exact) or a float (the nearest float, ties to even).
- `_` stands only between two digits. A leading zero followed by another digit (`007`) is an error.
- A letter, digit or `_` directly after a literal is an error (`12abc`, `0xfg`, `1_`, `5u8`). There are no suffixes: a literal's type comes from its context or from `(e: T)`.
- A literal has no sign. `-1` is the operator `-` applied to `1` (section 2 gives its stored form).
- After the punctuation `.`, a number is read as an integer only, with no fraction and no exponent. So `pair.0.1` is `pair`, `.`, `0`, `.`, `1`.
- `1.` and `.5` are not decimal literals: both sides of the `.` need digits. `1..n` is `1`, `..`, `n`.

### 1.6 String literals

```ebnf
string      = "\"" { string_char | escape } "\"" ;
string_char = any code point - "\"" - "\\" - control ;
control     = U+0000..U+001F | U+007F ;
escape      = "\\n" | "\\t" | "\\r" | "\\0" | "\\\\" | "\\\"" | "\\{" | "\\}"
            | "\\u{" hex_digit { hex_digit } "}" ;
raw_string  = "r\"" { any code point - "\"" - control } "\"" ;
```

Examples: `"total: 3\n"`, `"tab\there"`, `"\u{e9}"`, `r"\d+\.\d+"`.

- A string literal's value is a sequence of Unicode scalar values, as UTF-8 bytes.
- The escapes stand for: LF, tab, CR, U+0000, `\`, `"`, `{`, `}`, and the code point with that hexadecimal number. `\u{…}` takes 1 to 6 hex digits, and its value must be a scalar value (at most U+10FFFF and not a surrogate, U+D800 to U+DFFF).
- Any other character after `\` is an error.
- A string can't hold a raw control character, LF included. Write it as an escape.
- A raw string has no escapes. Its value is exactly the characters between its quotes, so it can't hold a `"` or a control character.
- Where a token starts, `r"` starts a raw string and `f"` an f-string. So a variable `r` or `f` followed by a string needs a space between them. Inside a longer identifier (`for"x"`) the identifier is read first.
- `\{` and `\}` mean `{` and `}` in plain strings too, so text can move between a string and an f-string unchanged.
- The printer writes a raw string when the value holds a `\` and can be raw (no `"`, no control character), else a plain one (section 2.10).

### 1.7 f-strings

```ebnf
f_string      = "f\"" { string_char - "{" - "}" | escape | interpolation } "\"" ;
interpolation = "{" tokens "}" ;
```

Example: `f"{name} has {len(xs)} items"`, `f"\{literal braces\}"`.

- The text parts follow the rules of plain strings, escapes included. A `{` or `}` in the text is written `\{` or `\}`. A raw `}` in the text is an error.
- An interpolation holds the tokens of one expression, read by the rules of this section. Its end is the `}` that matches its `{`: the lexer counts `{` and `}` tokens, and braces inside string tokens don't count.
- An interpolation can hold strings and f-strings. It can't hold an LF, a comment or an empty expression (`{}` is an error).
- `{{` is an error: an interpolation can't start with a block. So text written for older rules, where `{{x}}` meant literal braces, never silently changes meaning. A block is written `{ {…} }` or `{({…})}`, and since an interpolation holds no LF, only a block on one line can be interpolated.
- There are no format specs. A `:` in an interpolation is part of the expression: `f"{(n: u8)}"` is the expression `(n: u8)`.
- The token's value is a list of parts, each a text or a list of tokens. Section 2 gives its stored form, the concatenation of each part's `Display` text.

### 1.8 Comments and doc comments

```ebnf
module_doc  = "//!" { any code point - LF } ;
doc_comment = "///" { any code point - LF } ;   (* the fourth character is not "/" *)
comment     = "//" { any code point - LF } ;    (* neither of the above *)
```

Example:

```strata
//! Totals of orders, per customer.

/// The sum of a customer's orders, in cents.
fn total(orders: List[Order]) -> s64 {
  // Kahan summation would go here if amounts were floats.
  …
}
```

- Every comment runs to the end of its line. There are no block comments.
- A comment's text is what follows `//!`, `///` or `//`, with one leading space removed if there is one, and trailing spaces and tabs removed. `////` starts a plain comment.
- `//!` lines are the module's doc. They may come only before the module's first token that isn't a comment. A `//!` anywhere else is an error.
- `///` lines are the doc of the definition, field, member or method that follows them. Section 2 says where one may stand. A `///` anywhere else is an error.
- All three are tokens, kept in order in the lexer's list. The parser keeps plain comments aside, at their place, and section 3 says where each is stored in the tree. A comment also counts as space for `space_before`.

### 1.9 Punctuation

```ebnf
punctuation = "<=>" | "==>" | "..." | "..=" | ".." | "|>" | "**" | "<<" | ">>"
            | ":=" | "->" | "=>" | "==" | "!=" | "<=" | ">=" | "&&" | "||"
            | "+=" | "-=" | "*=" | "/=" | "%="
            | "(" | ")" | "[" | "]" | "{" | "}" | "," | ":" | "." | "="
            | "<" | ">" | "+" | "-" | "*" | "/" | "%" | "!" | "?" | "|" | "&" | "^" ;
```

- The longest match wins: `a!=b` is `a`, `!=`, `b`, and `x..=y` is `x`, `..=`, `y`.
- `..=` is a range only. `..` is a range (`a..b`, a slice with an open end `xs[..b]`), the rest of an open record type (`{ x: f64, .. }`) and a rest pattern (`[x, ..rest]`, `P { a, .. }`). Which one is decided by where it stands, never by types.
- `**` is the power operator: `a ** b` is `Pow.pow(a, b)`, its exponent always an integer (section 12.4), and `x**2` is `x`, `**`, `2` (section 2 gives its precedence).
- `|>` is the pipe: `a |> f` is the call `f(a)` (section 2).
- `...` is the spread: it puts a record's fields where fields are expected, in a call (`f(a, ...p)`) or in a record literal (`T { ...r, f: v }`, a record update).
- `$`, `;`, `@`, `#`, `~`, `` ` ``, `'` and `\` outside a string are errors. No program can write a generated name. The tree tells generated nodes apart by their node ids and core forms (section 3).

### 1.10 Newlines

Each LF is a `newline` token. Plain comments (`//`) take no part in layout: the rules below and the grammar of section 2 read the tokens with plain comments set aside, and there two or more `newline` tokens in a row count as one. Indentation never matters. Braces delimit blocks.

A newline ends a statement unless the lexer drops it. It drops a newline when any of these holds:

1. The innermost bracket open at that point is `(` or `[`.
2. The token before the newline is `{`, `,`, or a continuing operator.
3. The token after the newline is `}`, `)`, `]`, `.`, a continuing operator other than `-`, or a continuing keyword.

The continuing operators are `<=>` `==>` `|>` `**` `<<` `>>` `:=` `->` `=>` `==` `!=` `<=` `>=` `&&` `||` `+=` `-=` `*=` `/=` `%=` `:` `=` `<` `>` `+` `-` `*` `/` `%` `|` `&` `^`. `..` and `..=` don't continue a line, since a range may end open (`xs[2..]`).

The continuing keywords are `else` `or` `except` `with` `where` `requires` `ensures` `modifies` `holds` `decreases` `invariant` `by` `as`. A line ending in `derive Tr for` also continues: the definition it derives for follows on the next line.

- A line that begins with `-` starts a new statement, because `-x` can begin one. To continue a sum onto the next line, end the line with the operator: `total +` then `-x`.
- A line that begins with `!` or `?` starts a new statement.

Examples:

```strata
total := price
  * quantity          // continues: the line starts with `*`
ok := a &&
  b                   // continues: the line ends with `&&`
xs.map(f)
  .sum()              // continues: the line starts with `.`
print(t, view)
  |> parse
  |> desugar         // continues: the lines start with `|>`
f(a,
  b)                  // dropped: inside `(`
print(x)
(y)                   // two statements: the newline is kept
```

Calls and indexing need their bracket to touch the token before it. The parser (section 2) reads `(` or `[` as a call, type arguments or an index only when its `space_before` is false. So `f (x)` and `f` followed by `(x)` on the next line are not calls.

### 1.11 Laws

Two tokens are equal when their kinds, values and `space_before` are equal. Positions are not compared.

The lexer and the token printer `render` are tied by a law, proven on their code:

```strata
law lex_render(ts: Tokens where lexable(it)) holds lex(render(ts)) == Ok(ts)
```

- `lexable(ts)` holds for every token list that `lex` can return. So for any text `s` that lexes, `lex(s)! |> render |> lex == lex(s)`.
- `render` writes each token in one canonical form:
  - an integer in decimal, without `_`;
  - a decimal literal positionally (`1000.0`, `0.001`), unless the shortest text with an exponent the `decimal` rule accepts for its value is at least 4 bytes shorter; an exponent is written with a lowercase `e` and no `+` (`1e-6`, `602e21`);
  - a string with `\"`, `\\`, control characters and U+FEFF escaped (`\n`, `\t`, `\r`, `\0`, else `\u{…}` in lowercase hex), and every other character as itself;
  - a raw string as it was written;
  - a comment as `//`, `///` or `//!`, then a space and its text when the text isn't empty;
  - a newline as one LF.
- Between two tokens, `render` writes one space when the second's `space_before` is true, or when the two would otherwise read as one token. It also writes one before a `.` that comes between an integer and a number (`1 .5`), since `1.5` would read back as one decimal.
- This law is about tokens only. Section 2 states the round-trip law of the parser and printer on trees.

Further laws, sketched. Each is proven on the lexer's code.

```strata
// tokens come in the order of the text, and never overlap
law tokens_in_order(s: String where lex(it) is Ok, i: u32)
  requires i + 1 < len(lex(s)!)
  holds end_of(lex(s)![i]) <= start_of(lex(s)![i + 1])

// an identifier is never a keyword
law identifiers_are_not_keywords(t: Token where it is Identifier)
  holds !is_keyword(t.text)

// a string's value survives rendering
law strings_round_trip(v: String)
  holds string_value(render_string(v)) == v

// a number literal's value survives rendering
law numbers_round_trip(n: LiteralValue)
  holds literal_value(render_number(n)) == n

// the layout rules only ever drop newlines
law layout_drops_only_newlines(ts: Tokens)
  holds without_newlines(layout(ts)) == without_newlines(ts)

// lexing never fails on what the printer wrote
law printed_text_lexes(t: Module, view: View)
  holds lex(print(t, view)) is Ok
```

### 1.12 Errors

The lexer reports the first of these, at its position:

| error | example |
|---|---|
| invalid UTF-8 | a lone byte `0xFF` |
| byte order mark not at the start | |
| CR not followed by LF | |
| a character not allowed outside strings and comments | `é`, `$`, `;`, a control character |
| a malformed number | `007`, `1_`, `0x`, `12abc`, `5u8` |
| an unknown escape | `"\d"` |
| an escape `\u{…}` out of range or a surrogate | `"\u{d800}"` |
| a control character in a string | an LF inside `"…"` |
| a string not closed on its line | `"abc` |
| `}` alone in an f-string's text | `f"a}b"` |
| an empty or unclosed interpolation | `f"{}"`, `f"{x"` |
| `{{` in an f-string | `f"{{x}}"` |
| `//!` after the first token | |

## 2. Syntax

The parser reads the tokens of section 1 into a tree of section 3. This section gives the grammar, each sugar with the core form it is stored as, and how the printer writes a tree back.

### 2.1 The pipeline

`parse` gives a tree of core nodes, with `Inferred` where a type was left out (section 3.7). `desugar` turns each sugar into its core form, by syntax alone. `elaborate` checks the tree (section 6), fills in what inference gives (types, constructors, call targets) and stores it. `print` writes a stored tree as its one canonical text (section 2.10).

1. Parsing only ever turns sugar into core. A hand-written `match` is stored as a `match`, even when it is written like a handler.
2. Choosing sugar is the printer's: it writes a sugar, or leaves out a type or a constructor, only where reading the text back gives the same tree.
3. A type or a constructor left out is inference, not sugar.
4. No parse depends on types. Where a form could mean two things, the grammar decides by its tokens alone. What names and types settle is `elaborate`'s, after parsing, and the parsed tree keeps the form as written until then: the constructors left out (section 6.4), a call's target, a bare argument's pun (section 2.6), a spread `...r` (which fields `r` gives), `x[a, b]` as a type application or an index, and which conversion a call names (section 12.4).

### 2.2 Modules

```ebnf
module      = { module_doc } { import } { definition } ;
import      = "use" module_path [ "as" identifier ]
            | "use" module_path "." "{" imported { "," imported } [ "," ] "}" ;
imported    = identifier [ "as" identifier ] ;
module_path = identifier { "." identifier } ;
```

Every `///` line belongs to the definition, field, parameter or member that follows it; any other is an error.

### 2.3 Definitions

```ebnf
definition  = { doc_comment } [ "pub" ] [ derive ] ( function | type_def | contract | impl | test | example | extern | law | constant | global ) ;
constant    = "let" identifier ":" type "=" expression ;
global      = "global" [ "mut" ] identifier ":" type [ "=" expression ] ;
derive      = "derive" bound { "," bound } "for" ;
function    = "fn" identifier [ type_params ] "(" [ params ] ")" [ "->" result ]
              { contract } block ;
type_params = "[" type_param { "," type_param } "]" ;
type_param  = identifier [ ":" bound { "+" bound } ] [ "=" type ] ;
params      = param_group { "," param_group } [ "," ] ;
param_group = [ "mut" ] "self"
            | { doc_comment } [ "mut" | "cap" ] identifier { "," identifier }
              ":" type [ "=" expression ] ;
result      = type | "(" identifier ":" type "," identifier ":" type { "," identifier ":" type } ")" ;
contract    = [ "assumed" ] ( "requires" expression | "ensures" expression )
            | "decreases" expression { "," expression }
            | "modifies" expression { "," expression } ;
type_def    = [ "distinct" ] "type" identifier [ type_params ] "=" type_value [ "align" integer ] ;
contract       = "contract" identifier [ type_params ] [ ":" bound { "+" bound } ]
              "{" { contract_item } "}" ;
contract_item  = method | { doc_comment } "ghost" identifier ":" type
            | "ensures" expression | { doc_comment } law ;
impl        = "impl" [ type_params ] [ type "for" ] type [ "{" { impl_item } "}" ] ;
impl_item   = method | "ghost" identifier "=" expression
            | "law" identifier "by" proof ;
law         = "law" identifier [ type_params ] "(" [ params ] ")"
              [ "requires" expression ] "holds" ( expression | block ) [ "by" proof ] ;
proof       = step | proof_block ;   (section 8.4)
method      = { doc_comment } ( function | "fn" identifier [ type_params ] "(" [ params ] ")"
              [ "->" result ] { contract } ) ;
test        = "test" identifier [ "(" [ params ] ")" ] block ;
example     = "example" [ "for" path ":" ] [ "with" "(" params ")" ] expression "=>" [ "prints" ] expression ;
path        = identifier { "." identifier } ;
extern      = "extern" language [ string ] [ "blocking" ] [ "pure" ] "fn" identifier "(" [ params ] ")"
              [ "->" type ] { contract } ;
language    = "c" ;
```

Examples:

```strata
pub fn clamp(_x, lo, hi: s64) -> s64
  requires lo <= hi
  ensures lo <= it <= hi {
  if _x < lo {
    lo
  } else if _x > hi {
    hi
  } else {
    _x
  }
}

fn divide(_n: s64, divisor: s64 where it != 0) -> (quotient: s64, remainder: s64)
  ensures quotient * divisor + remainder == _n {
  (_n / divisor, _n % divisor)
}

type Point = { x: f64 = 0.0, pub y: f64 = 0.0 }

type Shape =
  | Circle { r: f64 }
  | Square(f64)
  | Empty

distinct type Meters = f64

derive Json for
type Order = { id: s64, total: Cents }

contract Area {
  /// The area, in square units.
  fn area(self) -> f64
  fn describe(self) -> String {
    f"an area of {self.area()}"
  }
}

impl Area for Circle {
  fn area(self) -> f64 {
    3.14159 * self.r * self.r
  }
}

impl Summary for Item

/// A clamped value never passes the upper bound.
test clamps_high {
  assert clamp(5, lo: 0, hi: 3) == 3
}

/// Values above the range are clamped to `hi`.
example clamp(5, lo: 0, hi: 3) => 3

/// Amounts add in their own currency.
example for Money.add: Money(100, Eur) + Money(250, Eur) => Money(350, Eur)

/// Printing writes the total with its currency.
example with(console: Console) show(cap console, Money(1250, Eur)) => prints "12.50 €\n"

extern c blocking fn sqlite3_step(statement: Statement) -> s32
```

- **Grouped parameters.** `x, lo, hi: s64` is three parameters of type `s64`. ⇒ each `Parameter` with its type.
- A parameter whose name starts with `_` is passed without its name (section 2.6). Every such parameter comes before the others.
- `self`, or `mut self`, is a method's first parameter, with no type: its type is the impl's target, or `Self` in a contract.
- A parameter is always a name, never a pattern: a tuple is taken whole and taken apart in the body (`(p1, q1) := a`), so every parameter has a name to be passed and documented by.
- A parameter with `= e` has a default. ⇒ `Parameter.default`.
- A function with no `->` returns `()`.
- **Named results** need two or more elements, so `-> (a: s64) -> s64` is a function type. `-> (quotient: s64, remainder: s64)` ⇒ a `TupleType` result whose elements are named in `local_names`. Contracts read them by name; they are stored as `it.0`, `it.1`.
- A function's body is always a block. A method in a contract may have none (each impl gives it).
- Contracts each take a line of their own after the signature; the body's `{` ends the last of them.
- **Contracts about one value are refinements.** `desugar` splits each `requires` and `ensures` at its top-level `&&`. A `requires` part that mentions exactly one parameter becomes that parameter's refinement, and an `ensures` part that mentions only the result (`it`, or one named result) becomes the result's refinement: `requires divisor != 0` ⇒ `divisor: s64 where it != 0`, `ensures it >= 0` ⇒ `-> s64 where it >= 0`. A part about `self` alone becomes `self: Self where …`. A part that relates two or more terms stays a contract: `fn sqrt(_x: Real) -> Real ensures it ** 2 == _x` relates the result and `_x`; `requires lo <= hi` relates two parameters. A `mut` parameter, `mut self` included, gets no refinement, nor does a parameter of a contract's method: a refinement holds for the variable's whole life, and a `mut` one changes, while a contract's method is a promise each impl keeps; their parts stay contracts. A part that mentions no term is refused as saying nothing about the call. The printer writes the refinement, and `edit` says so in a warning that shows the rewritten signature, so whoever wrote the contract (a person or an agent) sees what is stored. An `ensures` is a promise about what the function gives back: a part about the result alone refines the result's type, which only narrows it, so a caller may still treat the result as the wider type. An `ensures` part that mentions one parameter and not the result stays an `ensures`: it promises something about that parameter, and is never turned into a refinement of it, which would make it a condition on the caller.
- `impl Tr for T` with no methods to give is written with no block.
- **Constants.** `let NAME: T = value` at the top level, `pub let` for a public one, is a constant: never `mut`, its type always written, its name in `CAPITAL_SNAKE_CASE` (section 5.6), or in `snake_case` when its type implements `Allocator`, since `name { body }` opens an allocator's block only for a lowercase name (`core.allocator`'s `arc`). Its value is any expression that can be evaluated while compiling (section 7.7), and is: `let PI: f64 = 3.141592653589793`, `pub let CRC_TABLE: List[u32] = crc_table()`. An expression that can't be (it needs a capability, or doesn't end) is an error where it is written. A constant is used like any value, anywhere. `let` appears nowhere else.
- **Globals** (user, 2026-12-06). `global name: T` at the top level is a value made at run time and never changed afterwards; `global mut name: T` is one that may change. Its type is always written. It has a value only from its declaration (`global mut score: u64 = 0`, an expression evaluated at the start of the run, before `main`) or from one assignment in `main`'s body (`session = Session.new(cap browser)`); there is no default value. `edit` checks that `main` assigns every global without one before any call that may read it, as it checks a local is assigned before it is read, and refuses an assignment to a `global` anywhere else, and a second one. A `global` is read like a constant: reading it is pure. A `global mut` is a state capability (section 6.9).
- **Globals: who assigns, and start values** (2026-12-16). `main` may assign any global of the program, its own module's or a dependency's (`tensor.device = metal.gpu()`), as it may read any `pub` one. A function of a `global mut`'s own module assigns it; every other assignment is refused, naming the global. The values written in declarations are made before `main`, one global after another; a start value reads no other global. `global` is a word only at the start of a definition, so a variable or a field may still be named `global`.
- **Tests** are named like functions. A `///` doc comment above one is its description, which `strata test` shows. A test takes capability parameters in parentheses when it needs them (section 6.10), else none.
- **Examples** (built late) show how to use one function or method: a call, `=>`, and the value it gives, with a `///` doc saying what it shows. They are documentation that is checked; std's less obvious functions are their main use. ⇒ `Definition.Example`.
  - **Which symbol.** An example belongs to its **target**: the function or method its outermost call resolves to. When the call is an operator, or the example is about another function than the outer one, `for path:` names the target, a function or method (`for Money.add:`). The printer writes `for` only when the target isn't the one the call gives. The target is a definition of the example's module.
  - **The result** is compared with `==`, so its type implements `Eq`.
  - **`=> prints text`** checks instead what the call writes to the console. The example takes exactly one `Console` parameter, in `with(…)`.
  - **Capabilities** an example needs are its parameters, in `with(…)`, mocked as a test's are (section 6.10).
- `derive Tr for` before a definition derives `Tr` for it (user, 2026-12-09): the contract's module provides a **`derived impl`**, a generic impl written once over a kind bound with `for f in T.fields` unrolled per type (section 6.7): `derived impl[T: Record] Json for T { … }`. Unlike a plain generic impl it applies only to the types that derive its contract, not to every type meeting its bound. It is checked and verified once, and compiled per type that derives it. Its body reads a field's value with `f.get(self)`, `f` a `Field` of its type parameter's (`for f in t.fields`, `t := T`): the value's type is a fresh type parameter bound by the contract being derived, so the body checks once, and each type that derives the contract has fields that all implement it, checked where it derives it (user, 2026-12-10). Over a sum (`derived impl[T: Sum]`), the body matches on the member with an arm comprehension, `match self { m => … for f in m.fields { f.get(self) } … for m in T.members }` (section 2.5): `self` is narrowed to the member in its arm, and each record member's fields implement the contract, checked where the sum derives it. **Building values** (user, 2026-12-12). A generic impl builds what it reads: a record literal takes its fields from a list known while compiling, `T { f: value for f in T.fields }`, one field per item, where `T` is known to be a record (`T: Record`, or a record member's arm); in an arm comprehension a member known while compiling is a constructor of its kind, `m` for an atom, `m(value)` for a wrapper, `m { f: value for f in fields }` for a record; and a contract's function with no `self` is chosen by the expected type, so `f: Decode.decode(mut reader)!` decodes a value of `f`'s type through that type's impl, bound by the contract being derived as `f.get` is. A `BuiltinKind` member is built only through its own impl: **Fields in plain generic code** (user, 2026-12-14). A plain generic function or impl over `T: Record` also reads and builds by field, with no derived contract: `f.get(x)`, `f` a field of `T`'s, reads `x`'s field of `f`'s name when `x` is a `T`, typed as the field's type `F`, or a value of a type function applied to `T` (`ROA[[..]T]`, `Lanes[T]`), typed as the field that function makes: a made field written `type_: G[f.type_]` has the type `G[F]`. Likewise `ROA[[..]T] { f: value for f in T.fields }` builds the made record, `value` of the made field's type, and `for f in T.fields { … }` is unrolled per instance. So `rows[i]` is `T { f: f.get(rows)[i] for f in T.fields }`, written once in core. A bound `T: Record[C]` (user, 2026-12-14), `C` a contract or a sum, says every field's type of `T` meets `C`: it is checked where `T` is given, and in the body each field's type has the bound `C`, so `Lanes[T] { f: f.get(rows)[c] for f in T.fields }` checks once under `T: Record[MachineScalar]`. It is the special case of a `where` over the fields, `T.fields.all(f -> f.type_ is C)` (IDEAS.md), which it is to become sugar for. **Fields of a known type** (user, 2026-12-17). A field loop over a type known while compiling, `for f in Pair.fields` or `for c in Row[Definition, k, Never].fields`, reads `f.get(x)` as above, with no bound on the field's type `F`. A method call on a value of `F`, or of a type built from it (`[]F`, a column `f.get(rows)` of `ROA[[]Pair]`), is a call of the one contract with a method of that name, `Self` that value's type. The impl is chosen in each unrolled pass, and a field whose type has none is refused when that pass is compiled. A name that several contracts give a method is refused, `Contract.method(…)` picks one.

```strata
derived impl[T: Record] Decode for T {
  fn decode(mut reader: Reader) -> Self ! DecodeError {
    T { f: Decode.decode(mut reader)! for f in T.fields }
  }
}

derived impl[T: Sum] Decode for T {
  fn decode(mut reader: Reader) -> Self ! DecodeError {
    match reader.tag()! {
      i => match m.kind {
        AtomKind => m,
        WrapperKind => m(Decode.decode(mut reader)!),
        RecordKind { fields } => m { f: Decode.decode(mut reader)! for f in fields },
        BuiltinKind => Decode.decode(mut reader)!,
      } for (i, m) in T.members.enumerate(),
      _ => DecodeError.UnknownTag,
    }
  }
}
```

A member's `kind` is a `MemberKind`, core's `Kind` without `SumKind` (user, 2026-12-12): a sum's members are flattened, so none is a sum, and a `match m.kind` over a member covers `AtomKind`, `WrapperKind`, `RecordKind` and `BuiltinKind`. The reading side mirrors the building side (user, 2026-12-12): `f.get(self)` reads a field, and the pattern `m(x)` reads a wrapper's payload (section 2.5):

```strata
derived impl[T: Sum] Encode for T {
  fn encode(self, mut out: []s64) {
    match self {
      m(payload) => {
        mut out.push(s64(i) except 0)
        payload.encode(mut out)
      } for (i, m) in T.members.enumerate(),
      m => {
        mut out.push(s64(i) except 0)
        match m.kind {
          RecordKind { fields } => {
            for f in fields {
              f.get(self).encode(mut out)
            }
          },
          BuiltinKind => self.encode(mut out),
          AtomKind => (),
          WrapperKind => (),
        }
      } for (i, m) in T.members.enumerate(),
    }
  }
}
```

A type known while compiling, a comprehension variable's (`f`, `m`) or a member's payload, is stored as `KnownType`, apart from a type parameter's `Local`: the printer writes a call through it `Contract.function(…)`, and leaves out the constructor that wraps a value of it.

The `match m.kind` is decided while compiling: each member compiles one arm. A contract may have one `derived impl` over `T: Record` and one over `T: Sum`: they never apply to one type, and a type deriving the contract takes the one of its kind, refused when there is none. There are no `Impl` values. std derives `Json`, `Toml` and `CommandLine`; any contract may provide one. Core's `Eq`, `Hash`, `Debug` and `Display` are built in and `Ord` has no impl outside core (section 6.6), so none of them is derived: `derive` of one is refused, as is `derive` of a contract with no `derived impl`. A type's own `impl Tr for T` beside its derive is two impls of one contract, refused. The derive is stored as an impl with no methods that names the contract it derives (`Impl.derived_`), and the printer writes the `derive Tr for` line back above the type instead of the impl; a `derived impl` is stored with `Impl.for_derives`.
- **Derives with exceptions.** `derive Tr for T { Member { … } => … }` keeps the arms written by hand, and the `derived impl` fills in the members not written. The stored impl records which arms were written by hand. The printer writes the `derive` line with those arms and nothing else. A call that reaches a hand-written arm, or an impl that isn't the derived one, is marked by `view` and the editor, so the exceptions stay visible.
- Repeated code is turned into an abstraction, never hidden by a view: text is the source, and there is no reader setting to fold code with (`fix --generalize`, section 14.3).
- **Ghost state.** A contract may declare `ghost name: T`, state its implementations represent differently (a ledger's balances), and each impl gives it: `ghost name = e`. Contracts and laws may read ghost state; code may not. `ghost` is the one keyword for it: `model` is an ordinary name.
- **Footprints: `modifies`** (user, 2026-12-16; first step of proven disjoint writes, IDEAS.md). `modifies p.f, q` names the parts of its `mut` parameters a function may change: each place is a `mut` parameter (`self` included), or a path from one through fields and indexes of lists, at any depth: a field (`world.types`, `world.types.size`), one item (`world.modules[i]`), the items of a range (`world.counts[a..b]`, from `a` up to `b`, as `N*i..N*(i+1)` for a chunk per task), a field of an item (`world.modules[i].state`). An index or a range is an integer or a `Range` of one, read on entry. A list named through an index keeps its length, and its items off the footprint; an index or a range that is not inside the list names nothing. A function with a `modifies` clause promises that every other part is as it was on entry: a `mut` parameter it doesn't name is unchanged, and of one named only through paths, each field and item not on a named path is unchanged. A function with no `modifies` clause promises nothing of the kind. `verify` proves the promise at each return as an `ensures` (`p.g == old p.g` for each field `g` off the footprint, on the logic's values, so no `Eq` is needed), and a caller takes it as a fact after the call, so a write through a callee keeps what the caller knew of the rest. A write outside the footprint leaves that `ensures` unproven (refuted where the prover finds a counterexample), and the build checks nothing for it: the logic's equality has no run-time form. `check` refuses a place that is not a `mut` parameter or a path of one, and an index of something other than a list or by something other than an integer or a `Range`. Two places are **disjoint** when their paths part at a field (`world.types` and `world.names`), at indexes proven distinct (`modules[i]` and `modules[j]` with `i != j`), or at ranges proven not to meet (`b1 <= a2 || b2 <= a1`), or one at an index proven outside the other's range; a place and one below it (`world.modules` and `world.modules[i].state`) meet. Disjointness is of memory, not of values: items and fields narrower than a byte are packed (section 10.2: a `[]u3` takes 3 bits an item, a `Bool` field 1 bit), and a write of one is a load, mask, or and store of its whole word, so two such places are disjoint only when they share no word. For a list of items narrower than 8 bits, indexes and ranges are proven apart at word granularity (the words `i*w/64` that each covers, `w` the item's width in bits); two narrow fields of one record are disjoint only when the packing puts them in different words; otherwise the split is refused. Items and fields of 8, 16, 32 or 64 bits, and blocks, are written by their own store, so a byte apart is enough. Each is a query to the prover, made by the scoped split (section 9.6) over the spawns' arguments. Example: `examples/verify/modifies`. Options weighed: footprints inferred from bodies (as "may write a `Ref`" is) were set aside for this step: a declared footprint is a promise callers and tasks can rely on that a change of body can't widen unseen; an inferred one may be added beside it later (IDEAS.md). Indexes and ranges are proven without quantifiers: a list named through them equals its entry value with each named item and range taken from its value on return.
- **Contract-level `ensures`** states a rule every `mut` method of the contract keeps, those an impl adds included: `ensures len(self.balances) >= old len(self.balances)`. A contract's `ghost` declarations and its own `ensures` come before its laws and methods; `parse` refuses one written after a method.
- **Laws.** `law name(params) requires … holds … by …`, with `requires` and `by` optional. `holds` takes an expression, or a block of statements ending in one (so `mut` methods can be stated without `old`). At the top level a law is a theorem, proven once; a generic one (`law agrees[T: Eq + Hash](a, b: T) requires a == b holds a.hash() == b.hash()`) must follow from its bounds' laws. In a contract, a law is an obligation every impl meets, by the prover or by `law name by …` in the impl. A contract-level invariant is a law over `Self`.
- **Proofs.** `by` takes a single step (`by arithmetic`, `by auto`, `by simplify by append_assoc`, `by other_law(a, b)`) or a block holding a whole proof (`by { match xs { … } }`). Section 8.4 gives the steps, and section 8.9 the nodes.
- A law, like a test, takes a `///` doc comment as its description. `verify` shows it with the law's verdict.
- **Sums.** `| A { … } | B(T) | C` ⇒ a `SumType` of a `Named` record, a `Named` tuple and an `Atom`. `with { … }` after the last member ⇒ each shared field in every member's record (section 3.4). A member may be a type declared elsewhere: `type Error = NotFound | Denied`.
- **Records.** A field is `name: type`, with `= default` and `pub` before it as needed.
- **Impls.** `impl Tr for T` implements a contract; `impl T` gives `T` methods of its own.

### 2.4 Types

A type is an expression (section 6). In the places that hold a type (after `:` in a parameter, field, binding or annotation, after `->`, inside the brackets of a type application, and to the right of `type X =`), these forms read as types:

```ebnf
type        = error_type ;
error_type  = sum_type [ "!" sum_type ] ;
sum_type    = [ "|" ] list_type { "|" list_type } ;
list_type   = { "[" [ expression | ".." ] "]" } option_type ;
option_type = type_atom { "?" } ;
type_atom   = named_type | "(" [ type { "," type } ] ")" | record_type
            | function_type | type_atom "where" expression ;
named_type  = identifier { "." identifier } [ "[" type_argument { "," type_argument } "]" ] ;
type_argument = type | expression ;
record_type = "{" [ field { "," field } ] [ "," ".." ] "}" ;
field       = { doc_comment } [ "pub" ] identifier ":" type [ "=" expression ] ;
function_type = "(" [ function_param { "," function_param } ] ")" "->" type ;
function_param = [ "mut" | "cap" ] [ identifier ":" ] type ;
bound       = bound_member { "|" bound_member } ;
bound_member = named_type | "(" type ")" ;
type_value  = type | member { member } [ "with" record_type ] | expression ;
member      = "|" identifier [ "(" type { "," type } ")" | record_type ] ;
```

| written | core |
|---|---|
| `T?` | `Option[T]` |
| `[]T` | `List[T]` |
| `[n]T` | `Array[T, n]` |
| `[..]T` | `Array[T]` |
| `(A, B)` | `Tuple[A, B]` |
| `A ! E` | `Result[A, E]` |
| `A \| B` | `SumType { members: [A, B] }` |
| `T where p` | `Refinement { base: T, predicate: p }` |
| `{ x: f64, .. }` | `RecordType { open: true, … }` |

- A function type's parameters may be unnamed, `(Reply[s64]) -> Get`: each is then a `_` parameter, passed positionally (section 2.6). Unnamed parameters are named by position, `_0`, `_1`, …, so each has its own id.
- A `type_value` that isn't a type is a type function's body (section 6.7), an expression giving a `Type`. A `type_argument` that isn't a type is a value argument (`Matrix[3, 4]`).
- Postfix `?` binds tightest, then prefix `[]`, `[n]` and `[..]`, then `|`, then `!`, which splits a whole type at most once: `A | B ! C | D` is `Result[A | B, C | D]`. `[]User?` is `List[Option[User]]`; `([]User)?` is an optional list.
- `[n]T` is an array of exactly `n` items, `Array[T, n]`, stored inline; `n` is a `usize` known while compiling (`[3]f64`, `[n * 2]u8`). `[..]T` is `Array[T]`, an array whose length is known only while running (section 12.6); `..` stands for that length, as it stands for the rest of an open record. `[]T` stays `List[T]` (user, 2026-12-07).
- `(A, B)` is `Tuple[A, B]`, with any number of elements of any types (`("hi", 2.3)` has type `Tuple[String, Real]`). `Tuple[T, n]`, with a value as its second argument, is `n` elements all of type `T` (section 6.7). A value's tuple type always has a known length; `Tuple[T, ..]` is only a value parameter's type (section 6.7).
- A `?` must touch the type before it, with no space or newline.
- These shorthands are the canonical text: the printer always writes `T?`, `[]T`, `[n]T`, `[..]T` and `A ! E`, never the applications they stand for.
- Elsewhere, `|`, `!` and `?` are the value operators of section 2.5.

### 2.5 Expressions and precedence

The whole expression grammar, from the loosest form to the tightest. Section 2.4 gives `type`, section 2.6 `argument`, section 2.8 `block` and `statement`, section 2.9 the handlers' forms, section 8.4 `proof`.

```ebnf
expression   = iff ;
iff          = implies [ "<=>" implies ] ;
implies      = disjunction [ "==>" implies ] ;
disjunction  = conjunction { "||" conjunction } ;
conjunction  = comparison { "&&" comparison } ;
comparison   = piped [ "==" piped { "==" piped } | "!=" piped
                     | less piped { less piped } | greater piped { greater piped }
                     | "is" pattern ] ;
less         = "<" | "<=" ;
greater      = ">" | ">=" ;
piped        = range { "|>" range } ;
range        = bit_or [ ( ".." | "..=" ) bit_or ] | ".." bit_or | bit_or ".." ;
bit_or       = bit_xor { "|" bit_xor } ;
bit_xor      = bit_and { "^" bit_and } ;
bit_and      = shift { "&" shift } ;
shift        = additive { ( "<<" | ">>" ) additive } ;
additive     = multiplicative { ( "+" | "-" ) multiplicative } ;
multiplicative = prefix { ( "*" | "/" | "%" ) prefix } ;
prefix       = ( "-" | "!" | "mut" | "move" ) prefix | power ;
power        = postfix [ "**" prefix ] ;
postfix      = primary { "(" [ argument { "," argument } [ "," ] ] ")"
                       | "[" expression { "," expression } "]"
                       | "." identifier | "." digits
                       | "!" | "?"
                       | ( "except" | "or" ) handler } ;
handler      = block | "{" { pattern "=>" expression "," } "}" | identifier block
             | tight | "break" | "continue" | "return" ;
tight        = primary { "(" [ argument { "," argument } ] ")" | "[" expression "]"
                       | "." identifier | "." digits } | "-" number ;
primary      = literal | identifier | "self" | "Self" | "it" | hole
             | "(" expression ")" | "(" expression ":" type ")" | tuple
             | list | comprehension | record | collection
             | block | if | match | lambda
             | "return" [ expression ] | "break" { "break" } | "continue"
             | "old" postfix | "await" postfix | "where" expression
             | spawn | "scope" block | select | race
             | identifier { "." identifier } [ "(" identifier { "," identifier } [ "," ] ")" ] block
             | "mock" type ;
literal      = number | string | raw_string | f_string | "true" | "false" ;
tuple        = "(" ")" | "(" expression "," expression { "," expression } [ "," ] ")" ;
list         = "[" [ expression { "," expression } [ "," ] ] "]" ;
comprehension = "[" expression for_clause { for_clause } [ "where" expression ] "]" ;
for_clause   = "for" pattern "in" expression ;
record       = [ named_type ] "{" [ field_value { "," field_value } [ "," ] ] "}" ;
field_value  = identifier [ ":" expression ] | "..." expression ;
collection   = "Dict" "{" [ entry { "," entry } [ "," ] ] "}"
             | "Dict" "{" entry for_clause { for_clause } [ "where" expression ] "}"
             | "Set" "{" [ expression { "," expression } [ "," ] ] "}" ;
entry        = expression ":" expression ;
if           = "if" expression block { "else" "if" expression block } [ "else" block ] ;
match        = "match" expression [ "as" identifier ] "{" { arm "," } "}" ;
arm          = ( pattern [ "where" expression ] | "where" expression ) "=>" expression
               [ "for" pattern "in" expression ] ;
lambda       = lambda_params "->" expression ;
lambda_params = identifier | "(" [ lambda_param { "," lambda_param } ] ")" ;
lambda_param = [ "mut" | "cap" ] identifier [ ":" type ] ;
spawn        = [ "supervised" ] "spawn" [ "(" identifier ":" expression { "," identifier ":" expression } ")" ] expression ;
select       = "select" "{" { expression [ "as" pattern ] "=>" expression "," } "}" ;
race         = "race" "{" { [ "supervised" ] expression [ "as" pattern ] "=>" expression "," } "}" ;
pattern      = alternative { "|" alternative } ;
alternative  = "_" | [ "mut" ] identifier | literal | "-" number
             | identifier ":" type
             | named_type [ "(" [ pattern { "," pattern } ] ")" | "{" field_patterns "}" ]
             | "(" [ pattern { "," pattern } ] ")"
             | "[" [ pattern { "," pattern } ] [ "," ".." [ identifier ] ] "]"
             | "{" field_patterns "}" ;
field_patterns = [ identifier [ ":" pattern ] { "," identifier [ ":" pattern ] } ] [ "," ".." ] ;
place        = identifier { "." identifier | "[" expression { "," expression } "]" } ;
```

- A comparison's operands are `piped`, so a comparison is never an operand of another without parentheses; `less` chains and `greater` chains are the one form that reads several.
- In the head of `if`, `while`, `match` and `for` (between the keyword and its block), `record` and the `named_type { … }` pattern are not read: `{` starts the block (below).
- `identifier ":" type` in a pattern tests the value's type and binds it narrowed (`e: NotFound`). In a `record`, `identifier ":"` is a field.
- A bare name in a pattern is a constant when it refers to an atom or another value in scope (`None`), and a new binding otherwise (`x`). By section 5.6 atoms are capitalised and bindings aren't, so a reader sees which; `elaborate` decides by what the name refers to.
- A refinement's predicate runs as far as an expression can, so a refined member of a sum is parenthesized: `(Int where it > 0) | String`. A parenthesized type is grouping: `-> ({ x: f64 })` gives a structural record as a result, where a bare `{` would open the body.
- A `type_value` is read as a type when its tokens form one whole type, and as an expression otherwise (`Record { … }` in a type function).
- In `type X = | A | B`, a name in scope is that type, and any other declares a new atom of the module. A misspelt type therefore becomes an atom nobody uses, which R4 reports (section 6.1).
- `extern c` declarations are generated from a C library's headers into its bindings module (section 11.2); a program writes one by hand only for a function no header declares.
- **Arm comprehensions** (user, 2026-12-10). `pattern => body for x in list`, in any `match`, stands for one arm per item of `list`, a list known while compiling, in its order, each with `x` known while compiling. A pattern that is `x` alone is a constant pattern of the item: for a `Type` item (a sum's member, `for m in T.members`), it matches that member whatever its shape (atom, wrapper or record), and the subject is narrowed to it in the arm, so `f.get(self)` for `f` in `m.fields` reads its fields; a subject written as a type's or a member's name is that `Type`, with no variable (`match Square { m => m.fields.len() for m in Shape.members }`, user, 2026-12-10); a pattern `m(x)` (user, 2026-12-12), the mirror of the constructor `m(value)`, takes a member that is a wrapper and matches its payload with `x`, whose type is known in each pass and bound by the contract being derived; for a member that is no wrapper the arm is left out, so a later comprehension (`m => …`) takes it. There is no `value: m` form, and `pattern as name` is not built. Hand-written arms of the same match take precedence: a member a hand-written arm names (with no `where`) is left to it, wherever the comprehension stands. Exactly one arm runs, and a comprehension over the subject's members covers it by construction. The arm is stored with its `for` (`Arm.generator`), its pattern `m(x)` as a `MemberPayload`, its pattern `x` as a `TypeTest` of the variable (a `LiteralPattern` for an item that is no type), and printed back as written.
- A `where` arm is a pattern, not a guard: it narrows like one (section 6.5). `match e as name { … }` names the matched value, which `where` conditions and bodies read.
- A handler's `identifier block` is the binding form only for a lowercase identifier; an uppercase one is a `tight` value followed by a block (section 2.9).
- `return` with a value is `primary` here, but as a handler's operand only the bare jumps are allowed; `break` and `continue` never take a value.
- A `tight` operand's `primary` is never a lambda: `x or a -> b` is an error, written `x or (a -> b)`.
- In an expression, `{` starts a block. A structural record literal writes each field's name, `{ x: 1, y: 2 }` (no puns), so `{ x }` is a block giving `x`, and `{}` an empty block. A `{` whose first item is `name:` followed by an expression and then `,` or `}` is a structural record; one whose first item holds `=` or `:=` at its top level is a block. After `except {` or `or {`, the arms form when the first item holds `=>` at its top level, else the block form.
- A `Bind`'s pattern can't fail: a tuple, a record, a name. A pattern that can (`Some(v) := opt`) is an error; write `v := opt or …`, or a `match`. A type test is never a `Bind`'s pattern.
- A prefix `mut` marks the last call of the chain it stands before: `mut a.f().g()` marks `g`; `f`'s mark needs parentheses, `(mut a.f()).g()`.
- A pattern in parentheses with no comma is grouped, never a one-element tuple: `(Circle { r })` is the record pattern.

From tightest to loosest (17 levels):

| level | forms | associativity |
|---|---|---|
| 1 | literals, names, `(e)`, `(e: T)`, tuples, lists, records, blocks, `if`, `match`, lambdas, `spawn`, `scope`, `await`, `select`, `race`, `where e`, `old e`, `mock T`, holes | |
| 2 | calls `f(…)`, `[…]`, `.f`, `.0`, `.m(…)`, postfix `!` and `?`, `except` and `or` | left |
| 3 | `**` | right |
| 4 | prefix `-`, `!`, `mut`, `move` | |
| 5 | `*` `/` `%` | left |
| 6 | `+` `-` | left |
| 7 | `<<` `>>` | left |
| 8 | `&` | left |
| 9 | `^` | left |
| 10 | `\|` | left |
| 11 | `..` `..=` | none |
| 12 | `\|>` | left |
| 13 | `==` `!=` `<` `<=` `>` `>=` `is` | none |
| 14 | `&&` | left |
| 15 | `\|\|` | left |
| 16 | `==>` | right |
| 17 | `<=>` | none |

- `-x ** 2` is `-(x ** 2)`, and `2 ** 3 ** 2` is `2 ** (3 ** 2)`.
- **Handlers bind tight.** `except` and `or` sit with the postfix forms, read left to right. Without braces, their operand is one tight operand: a level 1 or 2 form with no handler of its own, or a negative number literal. So `x or d.f` is `x or (d.f)`, `-x or d` is `-(x or d)`, and a handler used as a receiver or a field's base is parenthesized: `(x or d).f`. The prefix `mut` takes the whole handler, and `mut q.pop() except ()` marks the call inside the handler.
- **Ranges** sit at level 11, tighter than comparisons and pipes. Whether they read better looser than comparisons is to try in the lab.
- **Comparisons don't associate.** A comparison can't be the operand of another without parentheses: `a != 0 == b` is an error, written `(a != 0) == b`, and the printer writes the parentheses. Chained `<`/`<=` and `>`/`>=` are the one form that reads several (below).
- **Chained comparisons.** `a < b <= c` means `a < b && b <= c`, with `b` evaluated once. A chain uses `<` and `<=` only, `>` and `>=` only, or `==` only: `gcd(p1, q1) == gcd(p2, q2) == 1` means each pair is equal. `a < b > c`, `a == b < c`, and any chain with `!=` or `is`, are errors. ⇒ `And` of the comparisons, with the middle operand bound first when it isn't a name or a literal.
- `(e: T)` checks `e` against `T`. It is no node: it sets `e`'s type.
- A call's `(` and an index's `[` must touch what comes before them (section 1.10), and so must a postfix `!` or `?`.
- `x[a, b]` is one form whatever `x` is. `elaborate` makes it a `TypeApplication` when `x` names a type or a type function (`Matrix[3, 4]`), and a call of `Index` when `x` is a value. Several indices are one tuple key: `m[3, 4]` is `Index.at(m, (3, 4))`, and `grid[r, 1..]` passes a tuple of an integer and a range, as NumPy's arrays take them. That is name resolution, not typing: what a name refers to is known before any type is. The naming conventions (section 5.6) show it to a reader too: types are capitalised, and the lowercase machine types take no arguments.
- `old e` takes a whole level-2 expression, handlers included: `old len(x)` is `old (len(x))`. `where e` takes a whole expression: it is a predicate (section 6.7).

**Operators are calls** of core's contracts (section 12):

| written | core |
|---|---|
| `a + b`, `a - b`, `a * b`, `a / b`, `a % b`, `a ** b` | `Add.add(a, b)`, `Sub.sub`, `Mul.mul`, `Div.div`, `Rem.rem`, `Pow.pow` |
| `-a` | `Neg.neg(a)` |
| `a == b`, `a != b` | `Eq.eq(a, b)`, `Not { Eq.eq(a, b) }` |
| `a < b`, `a <= b`, `a > b`, `a >= b` | `Ord.lt(a, b)`, `Ord.le`, `Ord.gt`, `Ord.ge` |
| `a & b`, `a \| b`, `a ^ b`, `a << b`, `a >> b` | `BitAnd.bit_and(a, b)`, `BitOr.bit_or`, `BitXor.bit_xor`, `Shl.shl`, `Shr.shr` |
| `xs[i]`, `xs[a..b]` | `Index.at(xs, i)`, `Index.at(xs, Range { start: a, end: b })` |
| `a..b`, `a..=b`, `..b`, `a..` | `Range { start: a, end: b }`, `RangeInclusive { start: a, last: b }`, `RangeTo { end: b }`, `RangeFrom { start: a }`: record literals of core's range types |
| `a && b`, `a \|\| b`, `a ==> b`, `a <=> b`, `!a` | the nodes `And`, `Or`, `Implies`, `Iff`, `Not` |

Each call is stored with the contract method as `written_as` (section 3.4), so the printer writes the operator back.

### 2.6 Calls and arguments

```ebnf
call     = expression "(" [ argument { "," argument } [ "," ] ] ")" ;
argument = [ ( identifier | "or" ) ":" ] [ "mut" | "cap" | "move" ] expression
         | "..." expression ;
```

Examples: `send(to: admin, message)`, `max(x, y)`, `grow(items: mut list)`, `grow(mut items)`, `report(cap console)`, `connect(host, port: 80, ...options)`, `mut queue.claim(2)`.

- An argument for a parameter named `_x` is written without a name, in order. Every other argument is named: `name: value`. A named argument whose value is a variable of the parameter's name is written bare (punning): `send(to: admin, message)` passes `message` to `message`.
- A bare variable named like one of the callee's named parameters is a pun for it, unless a `_` parameter without a default is still to be filled: then it fills that one. So for `fn f(_a: s64 = 0, b: s64)`, `f(b)` passes `b` to `b` and `_a` keeps its default; for `fn f(_a: s64, b: s64 = 0)`, `f(b)` passes `b` to `_a`. The rule reads only the callee's parameters, never types. `elaborate` applies it once the callee is known: a method's callee, by its receiver's type. The parsed tree keeps the bare argument until then.
- Arguments come in the order of the parameters. ⇒ `Call.arguments`, by parameter id, in parameter order.
- A parameter with a default may be left out.
- `mut x` and `cap x` mark an argument passed to a `mut` or `cap` parameter. The marks are required and checked (section 6.9), never stored.
- A method that takes `mut self` is called with the mark before the receiver: `mut queue.claim(2)`. Inside another call it is parenthesized: `f((mut queue.pop()), x)`.
- **Spawn options.** `spawn(stack: s, on: p) e` gives a task its stack size and its placement (sections 9.1 and 9.9), each optional, named as arguments are. After `spawn`, `(` always opens the options, whatever space comes before it: a task that evaluates a parenthesized expression is written `spawn { … }`. ⇒ `Spawn.stack`, `Spawn.on`.
- **Spreads.** `...r` fills every parameter not given otherwise from the field of `r` with its name. ⇒ the arguments written out, `f(a, r.b, r.c)`, with `r` bound first when it isn't a variable.
- **Pipes.** `a |> f` is `f(a)`, and `a |> f(limit: 3)` is `f(a, limit: 3)`: the piped value fills `f`'s `self` when it has one, else its first `_` parameter: `text |> trimmed` is `text.trimmed()`. A step may instead say where the value goes with a `_` among its arguments: `sum(xs) |> sqrt |> max(5, _)` is `max(5, sqrt(sum(xs)))`. (Written `xs |> sum |> max(5, _)`, it is the same tree, with two calls, and is printed `max(5, sum(xs))`.) The `_` may also sit inside one argument's expression (`print(_!, view)`, `area(_.shape)`). A step holds at most one `_`, never inside a lambda, and a step with none into a function with no `_` parameter is an error. `_` in an expression anywhere else is an error. ⇒ the nested calls. The printer writes a pipe only for a chain of three or more calls, each feeding the next one's first `_` parameter: The chain starts with its first call written in full, arguments and all: `h(g(f(a, b)))` is printed `f(a, b) |> g |> h`, never `a |> f(b) |> g |> h` (which reads back the same and is valid to write). `g(f(a))` stays as it is. Where the value goes to a parameter other than the first `_` one, the step is printed with `_`. A chain that is an argument of another call, an operand of an operator or a method's receiver is printed nested.

### 2.7 Values made of parts

| written | core |
|---|---|
| `(a, b)`, `()` | `Tuple`: none, or two elements or more. `(x)` is `x`, and there is no one-element tuple; a single value is wrapped by a named type (`Replace(x)`), which shows it. |
| `[a, b]` | `ListLiteral` |
| `Point { x: 1.0, y }` | `Construct { named: Point, value: RecordLiteral { … } }`; `y` is punned |
| `Point { ...p, y: 3.0 }` | `RecordLiteral { base: p, … }` under `Construct` |
| `{ x: 1, y: 2 }` | `RecordLiteral` alone, a structural record |
| `Some(x)` | `Construct { named: Some, value: x }` |
| `None`, `true` | `Global` of the atom |
| `Dict { "a": 1 }`, `Set { 1, 2 }` | `dict([("a", 1)])`, `set([1, 2])` |
| `[x * x for x in xs where x > 0]` | `xs.filter(x -> x > 0).map(x -> x * x)` |
| `[(a, b) for a in xs for b in ys]` | `xs.flat_map(a -> ys.map(b -> (a, b)))` |
| `Dict { w: len(w) for w in words }` | `dict(words.map(w -> (w, len(w))))` |
| `f"{name} has {n} items"` | `concat([Display.text(name), " has ", Display.text(n), " items"])` |

- Fields, like arguments, are written in the order the type declares them, so the order written is the order evaluated (section 7.1) and the order stored. `edit` refuses another order and gives the declared one.

### 2.8 Statements and blocks

```ebnf
block     = "{" [ statement { newline statement } ] "}" ;
statement = [ "mut" ] pattern ":=" expression
          | [ "mut" ] identifier ":" type "=" expression
          | place ( "=" | "+=" | "-=" | "*=" | "/=" | "%=" ) expression
          | "while" expression { loop_clause } block
          | "defer" expression
          | "for" pattern "in" expression { loop_clause } block
          | "loop" block
          | "assert" expression [ "by" proof ]
          | "dbg" expression
          | expression ;
loop_clause = "invariant" expression | "decreases" expression { "," expression } ;
```

| written | core |
|---|---|
| `x := e`, `(a, b) := e` | `Bind` |
| `mut total: s64 = 0` | `Bind` of a mutable `Binding` of type `s64` |
| `x += e` | `Assign { place: x, value: Add.add(x, e) }` |
| `xs[i] = v` | `Evaluate { Index.set(mut xs, i, v) }` |
| `loop { … }` | `While { condition: true, … }` |
| `dbg e` | `Debug { value: e }` |
| `mut grid[r][c] = v` | a block of three: `row := Index.at(grid, r)`, `Index.set(mut row, c, v)`, `Index.set(mut grid, r, row)`, with `row` a nameless binder |
| `xs[i].f = v` | `Index.set(mut xs, i, RecordLiteral { base: Index.at(xs, i), f: v })` |
| `p.f[i] = v` | `Evaluate { Index.set(mut p.f, i, v) }`: the item set where the place holds the list, with no copy of it (user, 2026-12-16) |

- **Assignment is unmarked** (user, 2026-12-06). `=` and the compound forms assign, whether to a whole `mut` variable (`x = 3`), an element or a field (`xs[i] = 3`, `p.x += 1`, `grid[r][c] = v`); `:=` declares. `=` versus `:=` already says a value changes, so `mut` is written only where a value is passed to be changed: a `mut` parameter, its argument (`bump(mut xs[i])`), and a call of a `mut self` method (`mut q.claim(2)`). `edit` refuses a `mut` written on an assignment.
- **Compound assignment is sugar** (user, 2026-12-07). `a op= b` is `a = a op b` for every binary operator, with the place `a` evaluated once, and uses `op`'s contract; there is no separate contract for `+=` and no impl can give it another meaning. A value held once is already updated in place (section 10.1), so a separate in-place operator would add nothing but a way for `a += b` to differ from `a = a + b`.
- **`defer e`** runs `e` when the block it is written in ends, by any way out: its end, `return`, `?`, `break`, `continue`, cancellation (section 9.5), or a panic (section 9.2). Defers run last first. `e` is a call whose value is dropped; it can't leave by `return`, `?`, `break` or `continue`. A `defer` that closes a value discharges its duty to close on every path (section 9.3): `source := files.open(from)?` then `defer source.close()`. On a panic the task's defers run from a list the task keeps; a panic inside a deferred call is printed and the remaining defers still run.
- **Nested places** are assigned from the inside out: each outer place is set to its old value with the inner place changed, as the table shows. An item of a place with no index above it, `p.f[i]`, is set in place. A field place of a record is a record update. The value is read once, at the innermost place's base.
- A block's value is its last statement when that is an expression, else `()`. No newline is needed before `}` (section 1.10).
- An expression used as a statement, other than the last, must give `()`; a value thrown away is written `_ := e`, so a dropped `Result` is always visible.
- `if c { a } else { b }` is an expression. Without `else`, its value is `()`.
- **`dbg e`** prints `e`'s text and value (`total = 42`) under `strata run --debug`, and is removed from every other build: `strata run` without the flag, `test`, `build`, `verify`. Its expression must be pure: no capability, no `mut`.

### 2.9 Handlers

| written | core |
|---|---|
| `x!` | `match x { Ok(v) => v, Err(e) => return Err(e) }` |
| `x?` | `match x { Some(v) => v, None => return None }` |
| `x except { b }` | `match x { Ok(v) => v, Err(_) => b }` |
| `x except e { b }` | `match x { Ok(v) => v, Err(e) => b }` |
| `x except { P => b, … }` | `match x { Ok(v) => v, Err(e) => match e { P => b, … } }` when the arms cover every member of the error; otherwise a `Result` of the members left: `match x { Ok(v) => Ok(v), Err(e) => match e { P => Ok(b), …, r => Err(r) } }`, which `!` after it passes on |
| `x or { b }` | `match x { Some(v) => v, None => b }` |
| `x except d`, `x or d` | as `x except { d }`, `x or { d }`, for a tight `d` |

- **Heads before a block.** In the head of `if`, `while`, `match` and `for`, and in a function's signature after its parameters (its result type, refinements and contracts), and in a loop's clauses, a `{` always starts the block: a record literal or a record pattern in a head is written in parentheses, `if s is (Circle { r }) { … }`, `match (Point { x, y }) { … }`, `ensures it == (Point { x, y }) {`. The rule is by position. (The handler's binding form, section 2.9, is the one place case decides, through the enforced naming conventions.)
- After `except` or `or`, a `{` starts the block or arm form, and a lowercase identifier followed by `{` starts the binding form: `x except e { … }`. An uppercase name before `{` is a value: `x except Header { module, entries: [] }`.
- Anything else is a tight operand (section 2.5: a literal, a name, a call, a field or index access) or a bare jump (`break`, `continue`, `return` with no value): `setting("port") or 8080`, `tx.send(v) except return`, `next() or break`.
- A fallback with an operator, and every jump with a value, goes in a block: `x except { return e + 1 }`. `x except return e` and `x or a + b` are errors.
- The binders the core forms introduce (`v`, `e` above) have no names in the tree (section 3.2).
- `!` returns only errors that fit the function's error type (section 6.8).

### 2.10 Printing

- **One canonical text.** `print(t)` writes a stored tree in the one form a module file holds. There are no reader settings: no notations, no indentation or width to choose. Text read anywhere (an editor, a diff, GitHub) is the text everyone reads.
- The printer writes the shortest form inference gives back exactly: a type left out wherever inference rebuilds it, a constructor left out wherever section 6.4 puts it back, and each sugar for the core form it stands for.
- Layout is fixed: 2 spaces of indentation, lines broken at 100 columns (line breaks are printing, never stored), fields, named arguments on lines of their own and end-of-line comments aligned in columns across neighbouring lines of one indentation, a broken line continued with its operator first, a list broken one item per line with a trailing comma. Comments go above definitions and statements, and at the end of the line for parameters, fields and members (section 3.2).
- `view` alone may show more, never differently: `--types` writes every type as `(e: T)`, `--core` every sugar as its core form and every constructor inference put in, `--proofs` the proof material views hide. These are views, never written to a file.
- **Canonical files.** A module file is canonical when it is `print` of the tree read from it. `fmt` and an editor's save (through the language server) reprint a file that isn't, as gofmt does; `fmt --check` names each and writes nothing, and the pre-commit hook of `setup-git` runs it (section 14.6). No other command prints a module or compares its text with the printer's (user, 2026-12-08): `check`, `run`, `build`, `test` read the tree of the text as written, canonical or not, so reading a package costs no printing; `edit` and `rename` write canonical text for what they write.

### 2.11 Laws

```strata
// a module file is canonical: reading it and printing it gives the same bytes
law files_canonical(file: ModuleText where canonical(it))
  holds file |> parse |> desugar |> elaborate |> print(_!) == file

// printing then reading gives back the stored tree, under every view but `--core`, its ids matched by name in the module (section 3.1)
law stored_round_trip(t: Module where stored(it), view: View where !it.core)
  holds print(t, view) |> parse |> desugar |> elaborate_into(t, _) == Ok(t)

// text the printer wrote prints the same again
law printing_is_stable(t: Module where stored(it), view: View where !it.core)
  holds print(t, view) |> parse |> desugar |> elaborate_into(t, _) |> print(_!, view) == print(t, view)

// the printer chooses a sugar only where reading it back gives the same node
law sugar_choice(n: Node, context: Context, view: View, text: String)
  requires chosen_sugar(n, context, view) == Some(text)
  holds text |> parse_node |> desugar |> elaborate_in(context) == Ok(n)

// one tree for each text: two stored trees with the same ids for the same names never print the same under one view
law print_injective(a: Module where stored(it), b: Module where stored(it), view: View where !it.core)
  requires print(a, view) == print(b, view) && same_names_same_ids(a, b)
  holds a == b

// each sugar's builder and reader are inverse (one pair per form)
law sugar_pairs(form: Sugar, n: Node)
  requires reads_as(form, n)
  holds build(form, read(form, n)) == n
```

`sugar_choice` follows from `stored_round_trip`: the node read back at the same place is the node printed (the user, 2026-12-14: no elaboration of one node in its scope). Text back to the same text does not hold and isn't wanted: layout, a written constructor the types decide, a written type inference gives, and a hand-written handler-shaped `match` are all printed in their one canonical form.

## 3. The tree

A module is stored as a tree. This section lists every node and its fields. Section 4 gives the bytes, section 2 the text each node is written as, and section 6 the typing rules a stored tree obeys.

The tree is written here as Strata types. `Option[T]`, `List[T]`, `Dict[K, V]` and `String` are core's. A field whose name would be a keyword takes a trailing `_` (`type_`, `contract_`), as any name does (section 5.6).

### 3.1 Ids, keys and node indices

```strata
type Id = { module_id: u32, id: u32 where it != 0 }
distinct type NodeIndex = u32
type Modules = { paths: List[ModulePath], numbers: Dict[ModulePath, u32] }
type NodeKey = { definition: Id, node: NodeIndex }
distinct type TypeIndex = u32
type ModulePath = { package: Name, path: List[Name] }
type Name = String where is_identifier(it)
```

- These have an `Id`: definitions (methods included), named types and atoms declared inside a sum (section 3.4), fields, parameters of functions, methods and function types, a contract's models, and laws (section 8). `edit` gives each its id, so a call's target, a field access and a stamp's dependency can name any of them.
- **Ids live in one run, never in the text.** An id is unique among the ids of its module. `strata` numbers them each time it reads a module (section 4), from 1, in the order the module's definitions and the names declared inside them are met, so a module's ids follow from its text alone (not from other modules or the order modules are read in) and two readers of one text give the same ids. Nothing keeps an id between runs (user, 2026-12-09): a definition's identity across runs, commits and machines is its name in its scope.
- **An id names its module by number** (user, 2026-12-10): `module_id` is the module's number in the run, so an `Id` names something in any module and is one machine word. Before elaborating, a run lists every module it reads (core's, std's, each listed package's and the command's package's) and numbers them: the command package's `main` 0 (no module has 0 when there is none), then the others by package name, then by module path. A module a command adds later takes the next number. Numbers are not discovery or parse order, and they too live in one run: what is kept between runs (hashes, verdict keys in `strata.proofs`, symbol names) writes the module's path, from the run's `Modules` table, never its number.
- **How a change keeps its ids.** Within one run, a change (`edit`, `rename`) is read against the package as it was read, matching names, each only within its own scope:
  - a definition written in a module keeps the id of the module's definition of that name;
  - a field keeps the id of its type's field of that name, a member its sum's, a parameter its function's, a method its contract's or impl's;
  - an impl, which has no name, keeps the id of the module's impl of the same contract for the same target type (section 6.6 allows one); its methods are matched by name within it, its law proofs by the law they prove;
  - an example, which has no name either, keeps the id of the module's example with the same target and the same call;
  - a name is never matched outside its scope: a field `name` of one record is never matched to a field `name` of another, nor a parameter to a definition.
  - A name with no match gets a new id. A name that disappears takes its id with it: `edit` reports each definition, field or member removed.
  - `strata rename old new` rewrites the name and every use of it in the package's text, and keeps the id with the new name within its run. The next run draws the new name's id from its place: a rename is then a removal and an addition, and what was kept for the old name (verdicts of the definition and of those that depend on it) is computed again.
- A definition's nodes are every value of the types `Definition`, `Expression`, `Pattern`, `Statement`, `Parameter`, `TypeParameter`, `Field`, `Arm`, `SelectArm`, `RaceArm` and `Clause` reachable from it, except through the `type_` field of an expression or a pattern. That field holds a place in the module's list of types (below), so a type found by the check is not a node of the definition and has no index. A type written in the text (a parameter's, a field's) is an expression, and its nodes are numbered.
- The nodes are numbered from 0 in postorder: a node's children first, in the order of their fields in this section and of their lists, then the node. Bodies are numbered last, so the interface can be read alone (section 4):
  1. first the definition with each body left out, in postorder, which ends with the definition itself;
  2. then each body (a function's or a test's body, an example's call and expected value, a law's proof, an impl's proof of a law), in postorder, in the order the definition's fields hold them.
- **A module's types** (proposed). A module holds each type its nodes have once, in one list, and a node's `type_` is its type's place there, a `TypeIndex`.
  - A type's parts are places before its own. Place 0 is core's `Type`, whose own type is itself. Equal types of a module have one place.
  - A type parameter is written by its **position** in the scope the type is read in, outermost first: the type parameters of the contract or impl around the definition (a contract's `Self` is position 0), then the definition's own, then the variables known while compiling (`for f in T.fields`) whose scope holds the node. So a type has one place in every definition that reads it, and a scope inside another keeps the positions of the outer one.
  - A refinement names its predicate by its place in the module's list of **predicates**. A predicate is a tree apart from the definition's: its nodes have their own numbers and their types are places of the same list. The refined type lists what its predicate reads from around it: a value parameter of a type by position, a variable by its binder's node. In the predicate, `Local { binder: i }` below the count of those is the `i`-th of them, so equal predicates are one even when they read different variables.
  - Places are the module's own: they are stored as they are, and compared only within it. A run gives every type of every loaded module an id, the same for equal types, in an array by place. Types of two modules are compared by those ids, which are never written.
  - The list is built in the order of the module's definitions and, in each, of its nodes, so it follows from the module's text.
- A `NodeKey` names a node in its module: its definition's id and its index. Passes keep their results in tables keyed by it.
- A local variable, a type parameter, a lambda's parameter and a pattern's binding have no id (a lambda's `Parameter.id` is `None`). A use refers to its binder by node index: `Local { binder }`.
- **Children.** Each node's children are its node-valued fields, in the order this section lists them, each list's items in order. `children(n)` gives them, and `map_children(n, f)` gives `n` with `f` applied to each. Postorder numbering follows the same order. Every pass reads and changes trees through these two, and has its own recursion only where it gives each form a meaning of its own (lowering, inference, printing, encoding) or decides an order and joins (a flow analysis); for the forms it doesn't treat, it calls them. Nodes inside a field that is a record but not a node (`Argument.value`, `FieldValue.value`, `FieldPattern.pattern`, `CalcStep`) are children too, in that record's field order.

```strata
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

law map_children_maps(n: Node, f: Node -> Node)
  holds children(map_children(n, f)) == children(n).map(f)

// what termination proofs over trees rest on
law children_smaller(n: Node, c: Node)
  requires children(n).contains(c)
  holds size(c) < size(n)
```

Section 5 defines `in_scope`.

### 3.2 Modules, names, docs and comments

No node holds a name, a doc or a comment. The module holds them in tables, keyed by id or by node.

```strata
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

type ImportedName =
  | ImportedDefinition { key: Id, alias: Option[Name] }
  | ImportedModule { name: Name, alias: Option[Name] }

distinct type Doc = List[String]
distinct type Comment = List[String]
```

Example: `use std.time as t` is `WholeModule { module: std.time, alias: Some("t") }`. `use std.time.Clock` is `Names { module: std.time, names: [ImportedDefinition { key: <Clock's key>, alias: None }] }`. `use core.mem.{arena}` is `Names { module: core.mem, names: [ImportedModule { name: "arena", alias: None }] }`.

- `names` gives the name of every id in the module, except an `Impl`'s and an `Example`'s, which have none, and of every structural field and function type's parameter the module uses, under its derived id (section 3.4).
- `local_names` gives the name of every node that binds a variable without an id (`Binding`, `TypeParameter`, the elements of named results) and of every `Hole`. A binder that a sugar's core form introduces (section 2.9) has no name: the text never shows it, and `view --core` gives it a fresh one. `--core` text is for reading: the round-trip laws of section 2.11 hold under every setting but `--core`. A hand-written `match` whose binders have names is printed as a `match`, never as the handler whose binders have none.
- `docs` holds the `///` lines of definitions and fields. `comments` holds the `//` lines of definitions, statements, arms, fields and parameters. A comment written above a node and one at the end of its line are both stored for that node. A comment after a `,` belongs to the item before the comma: `a, // the first` comments `a`. The printer chooses where to write it by the kind of node: above definitions and statements, at the end of the line for parameters and fields. A comment anywhere else (between arguments, inside a multi-line expression, before a closing `}`) is moved by `edit` to the nearest statement, arm, field or parameter that holds it, written above it, and `edit` says so: no comment is ever dropped.
- `doc` is the module's `//!` lines. The file gives the module's path, so a module doesn't store it.
- A rename changes one entry of `names` or `local_names`, and no node.

```strata
law every_id_named(m: Module, id: Id)
  requires declared_in(m, id) && !is_impl(m, id) && !is_example(m, id)
  holds m.names.contains(id)

law every_binder_named(m: Module, n: NodeKey)
  requires (binds_without_id(m, n) && !made_by_sugar(m, n)) || node_of(m, n) is Hole
  holds m.local_names.contains(n)
```

### 3.3 Definitions

```strata
type Definition =
  | Function {
      type_parameters: List[TypeParameter],
      parameters: List[Parameter],
      result: Expression,
      contracts: List[Clause],
      body: Option[Expression],
    }
  | Extern {
      language: ForeignLanguage,
      blocking_: Bool,
      pure_: Bool,
      parameters: List[Parameter],
      result: Expression,
      contracts: List[Clause],
    }
  | TypeDefinition {
      distinct_: Bool,
      type_parameters: List[TypeParameter],
      value: Expression,
    }
  | Contract {
      type_parameters: List[TypeParameter],
      supercontracts: List[Expression],
      models: List[ModelDeclaration],
      contracts: List[Clause],
      laws: List[Definition.Law],
      methods: List[Definition.Function],
    }
  | Impl {
      type_parameters: List[TypeParameter],
      contract_: Option[Expression],
      target: Expression,
      models: List[ModelValue],
      laws: List[LawProof],
      derived_: Option[Id],
      for_derives: Bool,
      methods: List[Definition.Function],
    }
  | Test { parameters: List[Parameter], body: Expression }
  // built late (section 2.3)
  | Example {
      target: Id,
      parameters: List[Parameter],
      call: Expression,
      expected: Expression,
      prints: Bool,
    }
  // a merge conflict that no smaller node can hold (section 4.3)
  | Conflict { ours: Definition, theirs: Definition }
  | Constant { type_: Expression, value: Expression }
with {
  id: Id,
  public: Bool,
}

type ForeignLanguage = | C

type ModelDeclaration = { id: Id, type_: Expression }
type ModelValue = { model: Id, value: Expression }
```

Examples:
- `fn area(s: Shape) -> f64 { … }` is a `Function` with one parameter, `result` the expression `f64`, no contracts, and a body. `names` maps its id to `area`.
- `type Positive = Int where it > 0` is a `TypeDefinition` whose `value` is a `Refinement` (section 3.4). `distinct type Meters = f64` is one with `distinct_: true`.
- `impl Mul[s64, Money] for Money { … }` is an `Impl` whose `contract_` is the expression `Mul[s64, Money]` and `target` the expression `Money`.

- A `Function` at the top level, or in an `Impl`, has a body. A method of a `Contract` may have none; then each impl gives it.
- Named results (`-> (low: s64, high: s64)`) are a `TupleType` result whose elements are named in `local_names`. Contracts refer to the result as `it` (section 3.6) and to its parts as `it.0`, `it.1`; the printer writes them by their names.
- An `Impl` has no name. Section 5 states how a reader finds it, by its contract and target. An `Impl` with no `contract_` gives its target type methods of its own (section 6.6).
- A method is a `Definition.Function`, so it has an id of its own. A contract's methods, and those of an impl of a contract, are as visible as the contract. A method of an own `impl T` has its own `public`, so a type's module can keep helper methods private.
- A contract's `ghost name: T` is a `ModelDeclaration`, with an id. An impl's `ghost name = e` is a `ModelValue`: a field of the impl, not a node; its `value` is.
- A contract's first type parameter is always its `Self`, never written; a use of the contract (`Mul[s64, Money]`) gives the ones after it. In a default method, a call of another method of the contract is `Bound { type_parameter: <that Self>, … }`, and `SelfType` is that parameter's type.
- Laws are definitions too, with proofs as their bodies. Section 8.9 gives their nodes.

### 3.4 Expressions

Every expression has a type (section 6). Its field `type_` holds the type's place in the module's list of types (section 3.1); `None` is an expression not checked yet.

```strata
type Expression =
  // literals
  | Integer { value: LiteralNumber }
  | Decimal { digits: LiteralNumber, exponent: s64 }
  | Text { value: String }
  // names
  | Local { binder: NodeIndex }
  | Global { key: Id }
  | SelfType
  // calls
  | Call { target: Target, arguments: List[Argument] }
  | Lambda { parameters: List[Parameter], body: Expression }
  // values made of parts
  | Construct { named: Id, value: Expression }
  | RecordLiteral { base: Option[Expression], fields: List[FieldValue] }
  | Tuple { elements: List[Expression] }
  | ListLiteral { elements: List[Expression] }
  | FieldAccess { record: Expression, field: Id }
  | TupleElement { tuple: Expression, index: u32 }
  // control
  | Block { statements: List[Statement], result: Expression }
  | If { condition: Expression, then: Expression, otherwise: Expression }
  | Match { subject: Expression, name: Option[Pattern], arms: List[Arm] }
  | Return { value: Expression }
  | Break { loops: u32 where it >= 1 }
  | Continue
  // logic that skips its right side
  | And { left: Expression, right: Expression }
  | Or { left: Expression, right: Expression }
  | Implies { left: Expression, right: Expression }
  | Iff { left: Expression, right: Expression }
  | Not { value: Expression }
  | Is { subject: Expression, pattern: Pattern }
  // tasks (section 9)
  | Scope { body: Expression }
  | Spawn { supervised_: Bool, stack: Option[Expression], on: Option[Expression], task: Expression }
  | Await { tasks: Expression }
  | Select { arms: List[SelectArm] }
  | Race { arms: List[RaceArm] }
  // memory (section 10)
  // each input a variable read
  | Arena { inputs: List[Expression], body: Expression }
  // `allocator { body }`: the body run under an allocator, a variable or a field read
  | Allocated { allocator: Expression, body: Expression }
  // `move x`, giving an `Owned` value away (section 10.7)
  | Move { value: Expression }
  // the value a refinement, an ensures or a where-arm is about
  | It
  // `self` where no parameter declares it: a contract's own `ensures`, an impl's ghost value
  | SelfValue
  // tests
  | Mock { contract_: Expression }
  // contracts and compile time
  | Old { value: Expression }
  // types
  | RecordType { fields: List[Field], open: Bool }
  | TupleType { elements: List[Expression] }
  | Named { id: Id, type_: Expression }
  | Atom { id: Id }
  | SumType { members: List[Expression] }
  | FunctionType { parameters: List[Parameter], result: Expression }
  | Refinement { base: Expression, predicate: Expression }
  | TypeApplication { generic: Expression, arguments: List[Expression] }
  // `_` as a value argument: every value the value parameter's type allows (section 6.7)
  | AnyValue
  // unfinished code
  | Hole { choices: List[Expression] }
  // a marker, never stored (section 3.7)
  | Inferred
with {
  type_: Option[TypeIndex],
}

type LiteralNumber = | Small(s64) | Large { bytes: [..]u8, negative: Bool }

type Target =
  | Static { definition: Id, written_as: Option[Id] }
  | Bound { type_parameter: NodeIndex, method: Id }
  | Value { function: Expression }

type Argument = { parameter: Id, value: Expression }
type FieldValue = { field: Id, value: Expression }
type SelectArm = { operation: Expression, binding: Option[Pattern], body: Expression }
type RaceArm = { supervised_: Bool, task: Expression, binding: Option[Pattern], body: Expression }
```

Literals:
- A `LiteralNumber` is an integer, and each integer has one form. `Small` holds it when it fits `s64`, so most literals take one word and no allocation. `Large` holds any other as its magnitude's bytes, least significant first, with no trailing zero byte, and its sign. The lexer reads only naturals, so it gives `Large` from 2^63 up, never negative; a value computed while compiling (a type's value argument, section 6.7) may be negative.
- `Integer` holds the literal's value, with no sign. `-1` is the call `Neg.neg(1)`. Checking that a literal fits its type (section 6.4) reads `-` and the literal together: `-128` fits `s8`, though `128` alone doesn't.
- `Decimal` is the exact value `digits × 10^exponent`, with no trailing zero in `digits` (`1.50` is `{ digits: 15, exponent: -1 }`); zero is `{ digits: 0, exponent: 0 }`. No float is ever stored: a decimal is exact.
- `Text` holds valid UTF-8. An f-string is stored as calls (section 2).

Names:
- `Local` is a use of a variable or parameter of this definition (`x` in `x + 1`). It holds the index of the node that binds it.
- `Global` is a use of a definition by its key: a function passed as a value (`shapes.map(area)`), a type (`Shape`), a generic (`List` in `List[Int]`), a contract.
- `SelfType` is `Self`: the type the enclosing contract or impl is for.
- `self` is a `Local` of the method's `self` parameter. Where no parameter declares it (a contract's own `ensures`, an impl's `ghost name = e`), it is `SelfValue`: the value the contract or impl is about.

Calls:
- `Call.target` is what the call runs, decided at edit time:
  - `Static` names the definition that runs: a function, an impl's method, or core's primitive for an operator on a built-in type. `written_as` is the contract method the source named, so `a + b` on two `s64` is `Static { definition: <core's s64 addition>, written_as: Some(<Add.add>) }`. The printer writes `+` from `written_as`. A `Static` whose `definition` is a contract's own method, not an impl's, calls the type's structural impl, which has no definition of its own: `==` on two records whose `Eq` is structural.
  - `Bound` is a method of a type parameter's bound. It is made static when the function is compiled for a type.
  - `Value` calls a function value.
- The printer writes a call of a method that takes `self` as `x.m(…)`, and an operator or index where `written_as` names one. Nothing records which form the source used: `a.add(b)` and `Add.add(a, b)` are one stored call, printed `a.add(b)`. A method may also be called as a function with its receiver first, `len(xs)` for `xs.len()`: the same call, printed `xs.len()`.
- `Call.arguments` holds the arguments given, in the order of the parameters. A parameter left out takes its default (section 7). A method's receiver is the first argument. The marks `mut` and `cap` at a call are not stored: they are the callee's parameter modes (section 6.9).

Values made of parts:
- `Construct` makes a value of a named type from its contents: `Circle { r: 1.0 }` is `Construct { named: <Circle>, value: RecordLiteral { … } }`, and `Some(x)` is `Construct { named: <Some>, value: x }`: a wrapper over one type holds the value itself.
- An atom is its type's one value, so a use of it is a `Global`: `None`, `true` and `false` are `Global { key: <None> }`, `Global { key: <True> }` and `Global { key: <False> }`.
- `RecordLiteral` holds the fields given, in the order the type declares them. Each field left out takes its value from `base` when there is one (`T { ...r, f: v }`), and otherwise its default. So a field added to a type later fills every stored literal with no rewrite. With no `Construct` around it, a `RecordLiteral` is a structural record (`{ x: 1, y: 2 }`). In a structural record type, and in a function type, a field or parameter is identified by its name: its key is `{ module: core, id: h }`, where `h` is the first 4 bytes of its name's hash (section 4.1's 16-byte hash, of the name as a text: its length, then its bytes, eight to a word; the next 4 bytes if those are 0), with the top bit set, the same in every module and never among a module's own drawn ids, so `{ x: f64 }` written in two modules is one type. Their names are in the module's `names` table under these ids, like every other name, so a node holds only the id. Two different names with the same derived id can't both be used in one module: `edit` refuses the second, naming both. Two types from different modules whose fields have equal keys are compared by their names too, read from each module's `names`, so a collision across modules never makes two fields one.
- `FieldAccess` names the field by key: the field of the record's type.
- Indexing has no node: `xs[i]` is a call of core's `Index` contract (section 12), `Static { …, written_as: Some(<Index's method>) }`, and the printer writes `xs[i]` from `written_as`. `xs[i] = v` and slices `xs[a..b]` are calls of the same contract. Any type gets `[ ]` by implementing `Index`.

Control and logic:
- `Return`, `Break` and `Continue` are expressions whose type is core's `Never`. `break` leaves the innermost loop; `break break` leaves two, and each further `break` one more (`Break.loops`). A `break` can't leave more loops than enclose it, nor a lambda's or a task's body. `return` inside a lambda returns from the lambda.
- `And`, `Or`, `Implies` and `Not` are nodes, not contract calls. `And`, `Or` and `Implies` evaluate their right side only when the left doesn't decide the result (`i < len(xs) && xs[i] > 0` never reads `xs[i]` out of range), and the prover uses the left side as a fact while proving the right.

Types:
- There are no variants. A sum is a sum of types: `SumType { members }`. Each member is a type declared elsewhere (`Global`), or a `Named` type or an `Atom` declared in the sum.
- `Named { id, type_ }` is a type with a name of its own, over a record (`Circle { r: f64 }`) a tuple of two or more elements, or one type (`Replace(T)`, a wrapper).
- `Atom { id }` is a type with a name and exactly one value, written by its name: `None`, `True`, `False`.
- `Never`, the type with no value, is core's empty sum.
- An open `RecordType` (`{ x: s64, .. }`) stands for any record with at least these fields (section 6.2).
- A record has named fields (`Field`, with ids). A tuple has unnamed elements, which are only types; `.0`, `.1` read them.
- A sum with shared fields (`| A { x: s64 } | B with { id: Id }`) is stored with each shared field in every member's record, under one id, and **first**, in the same order in every member: a read of a shared field finds it at one position whatever the member. Every member must then be a `Named` record. The printer writes `with` when every member starts with the same fields under the same ids.
- On a sum value, `T { ...d, f: v }` with `f` shared updates that field and keeps the member; `M { ...d, own: v }` makes member `M` from any member, copying the shared fields; `f(...d)` spreads the shared fields. Ref fields may have defaults.
- `TypeApplication` is a generic type with its arguments: `List[Int]`, `Result[Config, NotFound]`, `Patch[User]`, `Matrix[3, 4]`. It isn't a `Call`, because a call's arguments are by parameter id and a type parameter has none.
- `it` is its own node, `It`, never a `Local`: inside a `Refinement`'s predicate, the value refined (the nearest enclosing one); in an `ensures`, outside any refinement, the function's result; in a match arm's `where` with no pattern, the matched value. A `Local` refers to a node of the tree it is in: its definition's, or in a predicate of the module's list of types, the predicate's own (`[]u8 where it.len == size` lists `size` as what it reads, section 3.1).

The `type_` field:
- Every expression's `type_` is `Some(t)`, where `t` is an expression whose own type is `Type`.
- The one exception is the expression naming core's `Type` itself, whose `type_` is `None`. So the chain of types ends: the type of `s64` is `Type`, and `Type` stores no type.
- Nothing records whether a type was written. The printer leaves out every type that inference would give back exactly, and `view --types` writes them all, as `(e: T)` (section 2).

Unfinished code:
- A `Hole` is code still to write. `?body` is a `Hole` with no choices, named `body` in `local_names`. Its type is the type its place expects. A definition holding a hole checks, and `strata holes` lists it with its goal; `build`, `run` and `test` refuse a program that reaches one.
- A merge conflict inside a definition is a `Hole` whose choices are both sides' code, ours first, then the base's when it differs from both (`?conflict_1`). Filling the hole picks a choice or writes new code.

```strata
law one_form(n: LiteralNumber)
  holds n is Large ==> value_of(n) < -(2 ** 63) || value_of(n) >= 2 ** 63

law types_end(e: Expression)
  holds (e.type_ == None) == (e == Global { key: core.Type })
```

### 3.5 Statements, patterns, arms

```strata
type Statement =
  | Bind { pattern: Pattern, value: Expression }
  | Assign { place: Expression, value: Expression }
  | While {
      condition: Expression,
      invariants: List[Expression],
      decreases_: List[Expression],
      body: Expression,
    }
  | For {
      pattern: Pattern,
      iterable: Expression,
      invariants: List[Expression],
      decreases_: List[Expression],
      unrolled: Bool,
      body: Expression,
    }
  | Assert { condition: Expression }
  | Debug { value: Expression }
  | Evaluate { value: Expression }

type Pattern =
  | Wildcard
  | Binding { mutable: Bool }
  | LiteralPattern { value: Expression }
  | NamedPattern { named: Id, inner: Pattern }
  | RecordPattern { fields: List[FieldPattern], rest: Bool }
  | ListPattern { elements: List[Pattern], rest: Option[Pattern] }
  | TuplePattern { elements: List[Pattern] }
  | TypeTest { tested: Expression, binding: Option[Pattern] }
  | Alternatives { patterns: List[Pattern] }
with {
  type_: Option[TypeIndex],
}

type FieldPattern = { field: Id, pattern: Pattern }

type Arm = { pattern: Pattern, condition: Option[Expression], body: Expression, generator: Option[ArmGenerator] }

type ArmGenerator = { pattern: Pattern, iterable: Expression }
```

Examples:
- `x := f(y)` is `Bind { pattern: Binding { mutable: false }, value: … }`, the binding named `x` in `local_names`.
- `mut total: s64 = 0` is a `Bind` whose `Binding` is mutable and whose type is `s64`.
- `x = e` is `Assign`. `x += e` is `Assign { place: x, value: Add.add(x, e) }`.
- `loop { … }` is `While` with the condition `true`. `For.unrolled` is set by the compiler for a loop over a list known while compiling that it chooses to unroll.
- `Some(x)` as a pattern is `NamedPattern { named: <Some>, inner: Binding }`. `None` as a pattern is `LiteralPattern { value: Global { key: <None> } }`. `e: NotFound => …` is a `TypeTest`.

- A `Binding` binds a variable. Its type is the variable's.
- `Assert`'s proof (`assert … by …`) and the proof statements are section 8.9's.
- `Evaluate` is an expression used as a statement.

### 3.6 Parameters, fields, contracts

```strata
type Parameter = {
  id: Option[Id],
  type_: Expression,
  mode: ParameterMode,
  default: Option[Expression],
}
type ParameterMode = | Plain | Mutable | Capability

type TypeParameter = {
  type_: Expression,
  bounds: List[Expression],
  variance: Variance,
  default: Option[Expression],
}
type Variance = | Covariant | Contravariant | Invariant

type Field = {
  id: Id,
  public: Bool,
  type_: Expression,
  default: Option[Expression],
}

type Clause =
  | Requires { condition: Expression }
  | Ensures { condition: Expression }
  | Decreases { measures: List[Expression] }
with {
  assumed_: Bool,
}
```

- A parameter named `_x` is passed without its name (section 2). Its name keeps the `_`.
- A function type's parameters are `Parameter`s with ids, because names are part of a function type. A lambda's parameters are `Parameter`s too, but bind like locals (section 3.1): their `id` is `None`, and their names are in `local_names`. A lambda passed where a function type is expected takes that type's names. A function type's parameter's `id` is its name's hash, and its key's module is `core` (section 3.4).
- A `TypeParameter`'s `type_` is `Type` for a type parameter, or the value's type for a value parameter (`type Matrix[S: Scalar, rows: u64, columns: u64]`; section 6.7 lists the types allowed).
- `variance` is computed by elaborate (section 6) and is part of the type's interface.
- `it` is an `It` node (section 3.4).

### 3.7 Parsed trees and stored trees

`parse` and `desugar` give a **written tree**, a type of its own: it holds what the text says and the stored tree can't, the names not yet resolved, the argument names as written, puns, the marks `mut`, `cap` and `move` at calls, and a marker for each type left to infer. `elaborate` is the one function from a written tree to a stored tree: it resolves the names, fills the markers in and checks the marks.

- `Inferred` stands where a type was left out. Every expression whose type wasn't written gets `type_: Some(Inferred)` from `parse`.
- A constructor left out (`Some`, `Ok`, `Err`: section 6) has no marker, since `parse` can't tell where one is missing. `elaborate` puts in the `Construct` wherever the expected type asks for one, or reports where the types don't decide which. The printer leaves it out again where inference would put it back.
- A stored tree has no markers. A `Call`'s target and a node's type are known in every stored tree.

```strata
law stored_has_no_markers(d: Definition where stored(it))
  holds !any_node(d, n -> n is Inferred)
```

Section 2 states how `print`, `parse`, `desugar` and `elaborate` round-trip on stored trees.

### 3.8 Laws

Stated above: `children_first`, `bodies_last`, `binder_in_scope`, `map_identity`, `map_children_maps`, `children_smaller`, `every_id_named`, `every_binder_named`, `one_form`, `types_end`, `stored_has_no_markers`. Further laws, sketched, proven on the code that builds and checks trees:

```strata
// ids are unique in their module
law ids_unique(m: Module where !has_conflicts(it), a: Id, b: Id)
  requires declared_in(m, a) && declared_in(m, b) && a == b
  holds declaration_of(m, a) == declaration_of(m, b)

// node indices are 0 to n - 1, each once
law indices_dense(d: Definition)
  holds sorted(indices(d)) == [index for index in 0..node_count(d)]

// a call gives each parameter at most once, in parameter order
law arguments_in_order(c: Call)
  holds strictly_increasing(c.arguments.map(a -> parameter_position(c.target, a.parameter)))

// a record literal gives each field at most once, in declared order
law fields_in_order(r: RecordLiteral)
  holds strictly_increasing(r.fields.map(f -> field_position(r.type_, f.field)))

// a shared field has one id in every member of its sum
law shared_fields_one_id(s: SumType, f: Id)
  requires shared_field(s, f)
  holds s.members.all(m -> has_field(m, f))

// shared fields come first, at one position in every member
law shared_fields_first(s: SumType, f: Id)
  requires shared_field(s, f)
  holds s.members.all(m -> field_position(m, f) == shared_position(s, f))

// every stored tree is well typed: each node's type follows from its children's (section 6)
law stored_is_typed(d: Definition where stored(it) && !has_conflicts(it))
  holds well_typed(d)
```

## 4. Text and hashing

A module's source is its text file, `NAME.strata` (or a folder's `module.strata`), committed canonical as section 2.10 says. A package is a folder of module files and folders, with a `strata.toml` (section 5). Only the text is committed.

Every command reads each module from its text and elaborates it. What it keeps between runs is a cache derived from the text (section 4.5), never a source: deleting it changes no result.

### 4.1 Hashes

All hashes are 16 bytes: two lanes of xxHash64's round, each with its own primes, over a stream of 64-bit words, each lane given xxHash64's final mix at the end. The words go into the hash as the definition is walked, with no buffer between. `strata` shows a hash as the hex of its first 8 bytes. 16 bytes are far past any accidental collision; they don't stop someone forging a text, which nothing here tries to. The executable's hash in a certificate (section 8.8) is SHA-256.

The hashes are taken over a definition's **hashed form**: its interface and bodies as elaborated, nodes in postorder, each with its children's count, its tag, its fields and the hash of its type, each number one word. A type's hash is taken over its tag, its fields and its parts' hashes, a type parameter written by its position; a refinement's also over what it reads from around it and its predicate's hash, and a predicate's over its nodes as a definition's. So a type is hashed once for a module, and no place of the module's list is in a hash. A string is written as its length in bytes, then its UTF-8 bytes eight to a word, a large number likewise. A reference to something with an `Id` is written by name, never by its id: `0` and its **name path** for the definition's own module, or `1`, its `ModulePath` with each part as text, then its name path. A name path is the definition's name, then for a field, member, parameter, method or model the name of each scope down to it (`Point`, `x`); an impl, which has no name, is written as its contract's and its target type's name paths, an example as its target's name path and the hash of its call. So a definition's hashes don't depend on the rest of its module, on the order of its definitions, or on the ids of a run (user, 2026-12-12).

| hash | of | changes when |
|---|---|---|
| `interface_hash` | `public`, the variant's tag, and the hashed interface part | what other code relies on changes: types, signatures, contracts, visibility |
| `code_hash` | `interface_hash` and the hashed body part | anything the definition does changes |
| `text_hash`, computed when needed, not stored | `code_hash`, the names of the ids the definition declares (in node order), and its local names, docs and comments, each written out in full | anything a reader of this definition sees changes, names, docs and comments included |

- **Hashes, not ids, are a definition's identity outside one run** (user, 2026-12-12). Ids (section 3.1) are numbers for one run's tables and appear in nothing kept: no hash, cache entry, verdict key or symbol name holds one.
- A hash holds the names a definition refers to, not their hashes. So a change to a body changes that definition's `code_hash` alone; whether what depends on it is redone is the stamp's call (below), which changes only when the dependency's `interface_hash` does. A rename changes the hashes of the renamed definition and of each definition that names it, and nothing else. Compiled code names its symbols by module path and name path.
- A definition's `stamp`, computed when needed, is the hash of the hashes of what it relied on (its dependencies, sorted by key), one after another: a whole definition contributes its `interface_hash`; one whose body the check relied on (`unfold f`, an evaluation while compiling, an inlined call) its `code_hash`. The code hash and the stamp key what `verify` keeps between runs (the proof cache, section 8.7): a verdict is reused while both are unchanged.

### 4.2 Proofs outside the hashes

- Verdicts are kept in the package's proof cache, `strata.proofs`, and the proofs themselves only in a certificate, written on request (sections 8.7 and 8.8).
- Neither enters any hash. Adding, changing or deleting either never changes a definition's hashes. Section 8.8 gives what a certificate holds.

### 4.3 Merging

- git merges module files as text, line by line, as it merges any text. `strata setup-git` can set `strata merge-file` as the merge driver instead, which merges definition by definition, matched by name in scope, and writes the result canonically; it falls back to git's own merge for a definition changed on both sides in a way it can't join.
- A conflict is left as git leaves one, with its markers in the text:

```text
<<<<<<< ours
  total + tax
=======
  total + tax(rate)
>>>>>>> theirs
```

- The marker lines (`<<<<<<< `, `||||||| `, `=======`, `>>>>>>> ` at the start of a line) are read by the lexer as tokens of their own, and the sides between them become a `Hole` holding both (section 3.4), or a `Conflict` when they are whole definitions. A module holding them reads as far as names go: `check` and `holes` list each conflict with both sides, `build` and `run` refuse the program, and an edit choosing one side resolves it.
- Two definitions given the same name on the two sides are a conflict too, listed by `check` until one is renamed or removed.

### 4.4 Laws

Sketched, proven on the hashes:

```strata
// a rename changes only the hashes of the renamed definition and of those naming it
law rename_changes_its_users(m: Module, id: Id, name: Name, d: Definition)
  requires !declares(d, id) && !refers_to(d, id)
  holds code_hash(rename(m, id, name), d) == code_hash(m, d)

// hashes don't depend on the order of a module's definitions
law order_outside_hashes(m: Module, p: Permutation, d: Definition)
  holds code_hash(reorder(m, p), d) == code_hash(m, d)

// a change to a body leaves the interface hash as it was
law bodies_outside_interface(d: Definition, e: Definition)
  requires same_interface(d, e)
  holds interface_hash(d) == interface_hash(e)

// proofs are outside every hash
law proofs_outside_hashes(m: Module, proofs: Certificate)
  holds all_hashes(with_proofs(m, proofs)) == all_hashes(m)
```

### 4.5 The cache

Results are kept between runs in a cache derived from the text, so a command redoes only what changed. It holds no source: it can be deleted at any time and the next run computes everything again, with the same results.

- **One store per machine**, `~/.cache/strata/store/`, shared by every worktree: entries are files named by the hash of their key, so two worktrees that hold the same definition share its entries, and writing one twice writes the same bytes.
- **A file's header is a store entry too**, keyed by the hash of the file's bytes: for each definition in it, its name path, kind, visibility, byte range, the hash of its text, its `interface_hash`, `code_hash` and the names it refers to. Listing a module, finding what changed or building the dependency graph reads headers only, as the lab's module files did. A file whose bytes hash to a known header is not lexed again, in any worktree.
- **Nothing is kept per worktree but a stat table**, `.strata/files`: each module file's path, size, modification time and the hash of its bytes, so an unchanged file isn't even hashed again. It is the only part tied to a checkout; deleting it costs one hash of each file. So worktrees and branches share everything else with no links or hooks (user, 2026-12-12).
- Entries, binary in the format of section 4's encoding, keyed by:

| entry | key | holds |
|---|---|---|
| checked clean | the hash of its text, its module's imports, the `interface_hash` of each name it refers to, and the compiler's hash (section 8.8) | that its body checked with no problem, and its `interface_hash` and `code_hash` |
| verdicts | `code_hash`, stamp, statement hash, decider's version | kept in the package's `strata.proofs` (section 8.7), not in the store |
| test result | `code_hash`, stamp, the seed | passed or the failure |
| compiled code | `code_hash`, stamp, the compiler's hash, the build profile | the definition's LLVM text |

- The cache holds results, never trees: a definition found checked clean is not checked again; one whose body another step needs (inlining, evaluation while compiling) is elaborated from its text again. A result is reused only by the compiler that found it where the key says so; verdicts don't take the compiler's hash, as section 8.7 says.
- Nothing in the cache is committed, and nothing reads it as a source: `view`, `edit` and `check` read the text, and the cache only spares them work.

```strata
// the cache changes no result
law cache_transparent(p: Package, c: Cache)
  holds check(p, with: c) == check(p, with: Cache.empty)
```

## 5. Names and modules

This section says what a name written in the text refers to, and who may refer to what. `elaborate` resolves every name when a definition is stored, so the stored tree holds keys and binder indices (section 3) and no name is looked up again.

### 5.1 Packages and modules

```toml
[package]
name = "shop"

[dependencies]
money = { path = "../money" }
http = { git = "https://example.org/http.git", tag = "v1.2.0" }
```

- A **package** is a folder holding a `strata.toml`, with the folders below it. A folder below it that holds a `strata.toml` of its own is another package, not part of this one: its modules are used through `[dependencies]`, as any package's (`inner = { path = "inner" }`). `[package]` gives its `name`, an identifier in `snake_case` that is neither `core` nor `std`. `[dependencies]` names each package it uses, by a `path` to its folder or by a `git` URL with a `tag` or `rev`.
- `strata.lock`, beside `strata.toml`, records the commit of each git dependency. A build uses the commits it records, and only `strata update` changes them.
- A **module** is one file `NAME.strata` in the package's folder or below it. Its path is its folder names and file name from the package's folder, without `.strata`: `billing/invoice.strata` is the module `billing.invoice` of its package. Each part is a `snake_case` identifier. A module and a folder beside it can't share a name (`billing.strata` and `billing/`), so a path names one thing.
- **A folder's own module** is its file `module.strata`, whose path is the folder's: `core/mem/module.strata` is the module `core.mem`, beside `core.mem.arena` (`core/mem/arena.strata`) and `core.mem.owned`. It holds what belongs to the folder as a whole, such as the helpers its modules share. A folder without one is only a prefix of its modules' paths. `module` is never a part of a path: no module is named `module` but a folder's own.
- A definition of a folder's own module can't share a name with a module of that folder (`fn arena` in `core/mem/module.strata` beside `core/mem/arena.strata`), so `core.mem.arena` names one thing. `edit` refuses the second, naming both.
- A package's root folder may have a `module.strata` too: it is the module named by the package's name alone, what `use money` reaches.
- `[foreign]` names foreign libraries, which are dependencies too: a C library, a Rust crate, a Python module or a TypeScript package (section 11.2).
- `core` and `std` are packages every package has without declaring them.
- **`strata.toml`'s sections:** `[package]` (`name`, `code_generation = "O1"`, section 14.5, `checks = "unproven" | "none"`, section 7.6, and `core = "PATH"` and `std = "PATH"`, the folders of core and std the package is read against, relative to its folder: the compiler's own package sets `core = "../core"`; `--core` and `--std` on the command line come before them, and they come before `$STRATA_CORE`, `$STRATA_STD` and a release's own), `[dependencies]` (section 5.1), `[foreign]` (section 11.2; each library's C bindings in `c_bindings/NAME.strata`), `[native]` (`link` libraries, section 11.1; it compiles no sources), `[run]` (`task_stack`, section 9.10). No other section is read.
- A program starts at `fn main` in the module `main` (`main.strata`) of its package.

### 5.2 Imports

```text
import       = "use" module_path [ "as" identifier ]
             | "use" module_path "." "{" imported { "," imported } [ "," ] "}" ;
imported     = identifier [ "as" identifier ] ;
module_path  = identifier { "." identifier } ;
```

Examples: `use orders`, `use std.time as t`, `use money.{Money, Currency as Cur}`, `use std.time.Clock`, `use core.mem.{arena, owned}`.

- A `module_path` whose first part is the name of a module or folder of the package refers to a module of the package (`use orders`, `use billing.invoice`). One whose first part is a dependency's name, `core` or `std` names a module of that package (`use money.rates`, `use std.time`).
- A package may also name its own modules through its own name: inside std, `use std.json` is `use json`. The printer writes the short form.
- A dependency named like a top-level module or folder of the package is refused when `strata.toml` is read, naming both, so no `use` is ever ambiguous.
- `use m` puts the name of its last part (`time` for `use std.time`), or its alias, in scope as a module name. `m.x` then refers to the `pub` definition `x` of `m`, or to the module `x` below it: `use core.mem` gives `mem.alloc` and `mem.arena.Arena`. When `m` is a folder without a `module.strata`, `m.x` reaches only the modules below it.
- `use m.{x, y as z}` puts `x` and `z` in scope as the definitions `x` and `y` of `m`, which must be `pub`, or as the modules `m.x` and `m.y`: `use core.mem.{arena, owned}` is `use core.mem.arena` and `use core.mem.owned`. `use m.x`, whose last part is a definition rather than a module, is the same as `use m.{x}`.
- An import used nowhere is an error at edit, naming the import.

### 5.3 What a name refers to

A name written in a definition's text refers to the one thing in scope at that point with that name. In scope are:

1. the **locals** whose binder is in scope there (section 5.4);
2. the module's own **definitions**, including the types and atoms declared in its sums;
3. the **imports**: the names `use m.{…}` brings in, and the module names `use` brings in;
4. **core's names**: every module of core but `core.runtime` (section 12.1) is imported in every module, as if by `use core.task`, `use core.channel`, …, and every `pub` name of these modules is in scope bare (`Task`, `Sender`, `Option`). `core.runtime` is never bare, and only core and std may import it (section 12.12). std has no such import: its modules are always imported by `use`.

A module's own definition may take one of core's names. In that module the bare name is the module's own, and core's is written by its path (`core.task.Task`, or `task.Task`). `edit` warns when it adds such a definition, and `check` warns for each: "`Task` shadows core's `core.task.Task`; core's is now written by its path".

No two of the first three may have the same name at any point, except a local taking one of its module's definitions' names (below), and no rule picks between them:

- Two definitions of a module have different names. A type, a function, a contract and a type declared in a sum all share this one set of names.
- **No shadowing.** A binder may not take a name already in scope as a local, a parameter or an import. It may take the name of one of its module's own definitions, as it may take one of core's: within the binder's scope that definition is then written with its module's path (`shop.total`), and `edit` warns. So adding a definition to a module never breaks a local elsewhere in it. `x := x.trimmed()` is an error. A binder may take one of core's bare names (`count`, `text`): core gives way, as below, and in that binder's scope core's is written with its module (`iter.count`), and a local named like one of core's modules (`text`) hides the module too, which is then written `core.text`. Write a chain (`text.trimmed().lowercase()`) or a pipe (`text |> trimmed |> lowercase`), or give the new value its own name.
- An import may not bring in a name the module defines or another import brings in.
- **Core gives way.** A module may define or import a name that core also has, and a local may take one. There the bare name means the module's own or the local, and core's is written with its core module: `task.Task`, `channel.Sender`. A sum's member named like one of core's (`Some`) is the module's own in every pass. Core's names are keys like any other (section 3), so the two never mix.

An error says which two things have the name, and where each comes from.

A module's name is used only in a `use` and before a `.`: `channel()` calls core's function `channel`, while `channel.Sender` names the module's type. So a module and a definition may share a name (core's `channel` module and its `channel` function).

What follows a `.` is resolved by section 6 when it is a field or a method of a value (`order.total`, `xs.len()`). After a module name it is a definition of that module (`orders.ship`). After a type, a type parameter, a contract or `Self` it is a method of that type or contract (`Money.zero()`, `Add.add`), or a read of the type itself (`T.name`, `T.fields`, `T.members`, `T.kind`, `T.key`, `T.parameters`, section 6.7). A type's fields are reached only on its values, never after its name: there are no key paths (user, 2026-12-10), and a field is passed as a lambda (`todos.sort_by((t) -> t.title)`). A field's key is read on its `Field` value (`f.key`, section 6.7). A call `f(x, …)` where no `f` is in scope calls the method `f` of `x`'s type, `len(xs)` being `xs.len()`, which gives `u64 where it < 2 ** 62`.

```strata
law one_meaning(m: Module, d: Definition, at: NodeIndex, name: Name)
  holds count(in_scope_named(m, d, at, name)) <= 1
```

### 5.4 Scopes

`in_scope(d, binder, at)` (section 3.1) holds when the node `at` is inside the region its binder covers:

| binder | covers |
|---|---|
| a `TypeParameter` | the whole definition |
| a function's `Parameter` | its contracts, its body, and the defaults of the parameters after it |
| a `Lambda`'s `Parameter` | the lambda's body |
| a `Binding` in a `Bind` | the statements after the `Bind` in its block, and the block's result |
| a `Binding` in an `Arm`'s pattern | the arm's `where` condition and body |
| a `Binding` in a `For`'s pattern | the loop's invariants and body |
| a `Binding` in an `Is` pattern | what follows it in an `And` chain or an `Implies` it starts, and the `then` of an `If` (or the body of a `While`) whose condition is the `Is` or an `And` chain holding it: `if a && x is Some(v) { v }` binds `v` |
| `it` (an `It` node) | a refinement's predicate, an `ensures`, an arm's `where` with no pattern |
| `name` in `match e as name` | the match's arms, their conditions and bodies |

### 5.5 Visibility

- A definition marked `pub` can be used by any module that imports it. Any other definition can be used only in its own module.
- A field marked `pub` can be read, written and given in a record literal outside its module. Other fields can't. Outside its module, a record can be built only when all its fields are `pub`, and a `pub` type with no `pub` field is opaque: other modules hold and pass its values and use its functions.
- The types and atoms declared in a sum are as visible as the sum. A `pub` sum makes its atoms, records and wrappers `pub`: other modules build them and name them in matches.
- A `pub` definition's interface may name only `pub` types. That covers a `pub` function's signature, a `pub` contract's or capability's methods, the methods of an `impl` of a `pub` type, and a `pub` type's `pub` fields and its members. A private field may name a private type: other modules never see it. `check` reports any other type: "`X` is used by pub `f`; make `X` pub".
- A contract's methods are as visible as the contract. An impl's methods can be called wherever both its contract and its target type are visible (section 6 gives which impl a call takes).
- An extern function can't be `pub`. Its module wraps it in a function, whose contracts say what the foreign code promises. A handle type can be `pub`; its values are capabilities (section 11.2), held as section 6.9 allows. Core's functions over `core.runtime` are ordinary `pub` functions of core, so no extern is ever `pub`.
- **A sugar expands to code that is legal where it is written.** Every core type a sugar builds (ranges, iterators) has `pub` fields, so its expansion can build it in any module.
### 5.6 Naming conventions

`edit` refuses a name that doesn't follow these, and its message gives the name that would:

| what | form | examples |
|---|---|---|
| types, types declared in sums, atoms, contracts, type parameters (but value parameters) | `UpperCamel`: `[A-Z][A-Za-z0-9]*` | `Order`, `NotFound`, `T`, `R` |
| functions, methods, parameters, value parameters (`n: u64`), fields, locals, globals, tests, modules, packages | `snake_case`: `[a-z_][a-z0-9_]*` | `total`, `_x`, `unit_price` |
| constants (`let`) | `CAPITAL_SNAKE_CASE`: `[A-Z][A-Z0-9_]*`; an allocator's, `snake_case` | `PI`, `MAX_TABS`, `CRC_TABLE`, `arc` |

- Core's machine types (`s1` … `s128`, `u1` … `u128`, `usize`, `f16`, `f32`, `f64`, `bf16`) are the only types not in `UpperCamel`. Core declares them, and no other module can declare a type with a lowercase name.
- A leading `_` is allowed only on a function's or method's parameter, and makes it positional (section 2.6). `edit` refuses it on any other name: a field, a local, a definition, except an `extern c` function's name, which is its C symbol (`extern c fn __error() -> s64`, section 11.1).
- A trailing `_` escapes a keyword and means nothing else: a field, a parameter or a foreign name that would be `type` is `type_`. A parameter named `type_` is passed by name, `f(type_: t)`; only a leading `_` makes one positional.
- A test is named like a function, in `snake_case`; its sentence is its `///` doc (section 2.3). The lab's tests, named by sentences, are renamed by script.
- A foreign function keeps its foreign name as its symbol (section 11.2).

### 5.7 No cycles

- A module depends on another when it imports it or refers to one of its keys.
- **Within a folder, anything goes.** The modules whose files are in one folder (its `module.strata` included) may depend on each other in any way, as the definitions of one module may, recursion included. So `core/mem/arena.strata` and `core/mem/owned.strata` may call each other.
- **Folders form no cycles.** A folder depends on another when one of its files' modules depends on one of the other's. Folders, with these dependencies, form a graph without cycles: a module of `a/` and one of `a/b/` can't depend on each other both ways. Packages, with their dependencies, form one too.
- An import or reference that would close a cycle is an error at edit, naming the folders on the cycle and a module of each.
- **Nothing evaluated at compile time needs itself.** A constant, an expression evaluated while compiling, a type function's application or a derive can't depend through bodies (section 4.1) on what it is computing: `edit` refuses it, naming the chain.
- So checking and compile-time evaluation go folder by folder in dependency order, and the modules of one folder are checked together, as one module's definitions are. Stamps hash their dependencies' hashes, never their stamps (section 4.1), so a cycle within a folder needs nothing more.

### 5.8 Names when reading

- A reference stores a key (section 3). Its name is the one its owning module's `names` table gives now.
- A file also keeps, in its header's `refs` (section 4.3), the name each key had when the file was written. That name is used only when the owning module isn't being read with it, as when one file is shown alone. Writing the file again updates it.
- A key whose owning module has no such id any more is an error naming the old name: the definition was deleted or moved.
- `rename` changes one name in its module's tables and nothing else. `move` gives the definition a new key in its new module and rewrites every reference to it in the package.

### 5.9 Laws

Stated above: `one_meaning`. Further laws, sketched, proven on the resolver and printer:

```strata
// a name the printer writes resolves back to the key it was printed from
law printed_names_resolve(m: Module, d: Definition, at: NodeIndex, k: Id)
  requires refers_to(m, d, at, k)
  holds resolve(m, d, at, printed_name(m, d, at, k)) == Ok(k)

// a rename keeps every reference's meaning
law rename_keeps_meaning(p: Package, id: Id, name: Name, at: NodeKey)
  requires renamable(p, id, name)
  holds reference_at(rename(p, id, name), at) == reference_at(p, at)

// folders and packages form a graph without cycles
law no_cycles(p: Package, f: Folder)
  holds !reaches(folder_dependencies(p), f, f)

// a reference to another module's definition is to a pub one
law references_are_visible(m: Module, k: Id)
  requires refers_to_key(m, k) && k.module != path_of(m)
  holds is_public(k)

// every stored name follows its convention
law names_follow_conventions(m: Module, id: Id)
  requires m.names.contains(id)
  holds follows_convention(kind_of(m, id), m.names[id])
```

## 6. Types

Every type is an expression whose type is `Type` (section 3). `elaborate` checks each definition when it is stored and gives every node its type. A program the rules below don't type is refused at edit, with the reason at the node where it arises. Nothing is typed by a default that accepts anything.

### 6.1 The types

| type | written | values |
|---|---|---|
| core's built-in types | `Bool`, `String`, `s1` … `s128`, `u1` … `u128`, `usize`, `f16`, `f32`, `f64`, `bf16`, `Int`, `Natural`, `Real`, `List[T]`, `Dict[K, V]`, `Set[T]`, `Option[T]`, `Result[T, E]` | section 12 |
| a nominal record | `type Point = { x: f64, y: f64 }` | `Point { x: 1.0, y: 2.0 }` |
| a structural record | `{ x: f64, y: f64 }` | `{ x: 1.0, y: 2.0 }` |
| an open record | `{ x: f64, .. }` | any record with at least a field `x: f64` |
| a tuple | `(s64, String)`; `()` has one value, `()` | `(1, "a")` |
| a sum | `Circle { r: f64 } \| Square(f64) \| Empty`, `NotFound \| Denied` | a value of any member |
| a function type | `(item: T) -> U` | functions and lambdas |
| a refinement | `s64 where it > 0` | the base's values for which the predicate holds |
| a distinct type | `distinct type Meters = f64` | `Meters(3.0)` |
| a generic type applied | `List[s64]`, `Patch[User]`, `Matrix[3, 4]` | |
| an array | `[..]f32`, `[32]f32`, for an element type meant to be `Plain` (section 6.7) | elements packed at their own size (section 10.2). `Array[T]` is a fat pointer (data and length) to elements on the heap; `Array[T, n]` holds its `n` elements inline, in a field or on the stack. `Array[T, n]` is lent as an `Array[T]` without a copy. A part `a[i..j]` is never a type of its own and is never stored: `a[i..j] = v` writes over `a`'s elements where they are; `b := a[i..j]` binds a new array holding a copy; `f(a[i..j])` and `f(mut a[i..j])` lend the call a view of `a`'s elements, with no copy, so the callee reads `a` and its writes land in `a` (section 12.6). An element type's refinement holds of every element read |
| a contract used as a type | `Drawable` where `Drawable` is a contract | any value whose type implements it (section 6.6) |
| `Type` | `Type` | the types |
| `Never` | `Never` | none |

- A `type` definition whose body is a record, a sum, or a tuple written in place makes a new type with its own key: two nominal records with the same fields are different types. One whose body is a refinement (`type Positive = Int where it > 0`) names that refinement and makes no new type (R1c). A body that is just another existing type is R1c's error.
- A `distinct` type has none of its underlying type's impls but the structural ones (`Eq`, `Hash`, `Debug`, `Display`): `Meters + Meters` needs `impl Add for Meters`, written or derived (`derive Add for distinct type Meters = f64`). Its value is reached with `.value`.
- Two structural records with the same fields are one type whatever order the fields are written in; the printer writes them in name order.
- A type definition must add something (R1); each part is allowed as `distinct type`, which makes a new type with the same values, converted by its constructor (`Meters(3.0)`, or R3 in section 6.4) and its `.value`:
  - R1a. A sum whose members, flattened (a member sum counts as its members, but a sum core declares, `Option[s64]`, stays one member: user, 2026-12-12), all come from outside its module is an alias, and an error. The module's own members are the atoms, records and wrappers it declares, and generics applied to one of them (`List[CursedType]`, `Option[MyRecord]`).
  - R1b. Two sums of one package whose flattened members are the same set are an error. A subset is allowed.
  - R1c. A definition whose whole body is another type, a generic applied included (`type K = List[CursedType]`, `type M = Dict[String, s64]`, `type R = Result[T, E]`), with no `where`, hides what it is, and is an error. With a `where` it names a refinement, not a new type: `type Positive = Int where it > 0` is `Int where it > 0` wherever it is written (section 12.2).
  - R1d. A sum doesn't list another module's atom by itself (`None | Bar`: `None` is core's). It may list that module's whole sum or generic sum (`s64 | Option[s64] | MyAtom`, `std.io.IoError | ParseFailed`).
- R4. A member of a sum that is never used is a warning in `check` and in a build, and an error in `build --release`. A sum given as a type argument to a type function that makes members from it (`Flat[Term]`, whose `View[Term]` has a member per kind) has a member used where the made member of the same name is used (user, 2026-12-17).
- A sum is a sum of types, never of variants (section 3). `A | (B | C)` is `A | B | C`, and a member written twice is there once. `Never` is the empty sum.
- **A type parameter in a sum is wrapped**, in a `type` definition and in a sum written in a signature (`fn f[T](x: T | Missing)` is refused) alike, unless it is bounded by `Error`. `type Change[T] = T | Keep` is an error: `T` may overlap `Keep`, and the sum would then collapse for some `T`, so generic code would mean different things for different types. Write `Keep | Replace(T)`, or `Left(A) | Right(B)` for `A | B`. A parameter bounded by `Error` may stand bare, because error sums merge on purpose (section 6.8): `T ! E | TimedOut`. A sum a type function builds while compiling is checked on its actual member types.
- `T?` is `Option[T]`, `[]T` is `List[T]`, `[n]T` is `Array[T, n]` (an array whose length `n` is known when compiling), `[..]T` is `Array[T]` (its length known while running) and `A ! E` is `Result[A, E]`, written so in canonical text (section 2.4). They never change the tree.
- There are no implicit conversions between number types. Core's conversions are named by their target type (section 12).

### 6.2 Subtyping

`S <: T` (a value of `S` can stand where a `T` is expected) holds exactly when one of these rules gives it:

1. `T <: T`, and `S <: U` with `U <: T` gives `S <: T`.
2. A member of a sum is a subtype of the sum: `Circle <: Shape`, `NotFound <: NotFound | Denied`. A sum is a subtype of a sum holding all its members.
3. `T where p <: T`. `T where p <: T where q` when `p` implies `q` (section 8); until that is proven, the place where it is needed holds an obligation.
4. `Never <: T` for every `T`.
5. A record with the fields of an open record, with field types that are subtypes, is a subtype of it: `Point <: { x: f64, .. }`. Two closed records are subtypes only when equal.
6. `G[S1, …] <: G[T1, …]` when each argument pair agrees with that parameter's variance (section 6.3): `Si <: Ti` for covariant, `Ti <: Si` for contravariant, `Si == Ti` for invariant.
7. `(a: A1) -> R1 <: (b: A2) -> R2` when `A2 <: A1` and `R1 <: R2`. Parameter names don't count. A `mut` parameter's type must be equal on both sides.
8. A type implementing a contract used as a type is a subtype of it: `Circle <: Drawable` when `impl Drawable for Circle`. A value of a contract type is the value with its impl's method table: passing a `Circle` where a `Drawable` is expected pairs it with that table, and a `List[Circle]` passed as a `List[Drawable]` is converted element by element, a copy `--copies` reports.

A `distinct` type is a subtype of nothing but itself.

### 6.3 Variance

Each type parameter of a type definition gets a variance, computed when the type is stored, from the positions it appears in:

- A position in a field or a result is covariant. A position in a function type's parameter flips the variance around it. A `mut` parameter's position is invariant.
- A parameter used in covariant positions only is covariant, in contravariant positions only contravariant, in both or in none invariant.
- Through another generic type, a position composes with that type's own variance for the argument.
- Core states its built-ins' variances: `List`, `Dict` (both parameters), `Set`, `Option`, `Result`, `Task` and `Receiver` are covariant; `Sender` is contravariant.
- The variances are part of the type's interface. A change that allows fewer subtypes (covariant to invariant, for one) changes the `interface_hash` and is a breaking change.

### 6.4 Checking

- Checking is bidirectional. An expression is either checked against the type its place expects, or its type is inferred from its parts. Expected types flow down (into arguments, branches, elements, bodies), inferred types up.
- Signatures are written: every parameter's type, and every function's result type but `()`, which a function with no `->` returns (section 2.3). Inference only fills the types inside a definition, with unification. A type variable that would contain itself is an error (the occurs check). At the end, every node's type is known, or the definition is refused with "write the type here".
- **Literals.** An integer literal checked against a number type must fit it (`300` against `u8` is an error at edit). A decimal literal against `Real` is exact; against a float type it is the nearest float, ties to even. A literal takes the type its place expects. An operator's literal operand is expected to have the type that makes exactly one impl fit: in `3 * price`, only `impl Mul[Money, Money] for s64` takes a `Money` on the right, so `3` is an `s64`. When several impls fit, the literal's type is written: `(3: s64) * price`. A conversion's literal argument is checked by its value: `u8(5)` gives `5`, `u8(300)` is an error at edit. With no expected type at all, an integer literal is an `Int`, a decimal one a `Real`, a text one a `String`, always.
- **A binding's type is fixed where it is bound**: the written type, or else its value's type, with literals as above and no refinement. Later uses never change it. So after `mut x := 5`, `x = "hello"` is an error, and a variable meant to hold several types says so where it is bound: `mut x: Int | String = 5`. After `x := 5`, `total += x` with `total: s64` is an error too: write `x: s64 = 5`. And `u8(x)` gives a `Result`, while `u8(5)` and `x: u8 = 5` don't. Unification fills the types inside expressions (a lambda's parameters, a generic call's type arguments), never a binding's.
- **Constructors the types decide.** The stored tree holds every constructor. `view` leaves out those R2 and R3 would put back, wherever they were written, and `edit` puts back every one the text leaves out before storing. Both read the type each place expects and its value's type there.
  - R2. At a place whose expected type is a generic sum, a value that isn't one of the sum's values is wrapped in the member whose single field is a type parameter, when exactly one such member accepts it. Otherwise the constructor is written. No type is special: `Option[T]` is `Some(T) | None` and `Result[T, E]` is `Ok(T) | Err(E)`, so `f(3)` for an `Option[s64]` parameter is `f(Some(3))`, and in `div` returning `Result[s64, DivideByZero]`, `DivideByZero` and `a / b` are `Err(DivideByZero)` and `Ok(a / b)`. `p.patched(name: "Bob")` is `Replace("Bob")`. A `Result[String, String]` needs its constructor written.
  - R3. At a place whose expected type is `distinct D`, a value of one of `D`'s members, or of its underlying type, becomes a `D`. Two `distinct` types never convert into each other.
  - R2 and R3 apply at most once each at a place, R3 inside R2: `3` where `Option[KeyValue]` is expected is `Some(KeyValue(3))`.
  - The places are results and returns, arguments (a generic built-in's when the arguments before it settle its type), fields, typed bindings and assignments to them, list and tuple elements and lambda bodies, and each branch of an `if` or a `match` (and a block's last value) at one of them. A binding without a declared type (`x := Replace(5)`) is not a place: leaving its constructor out would change `x`'s type. A typed binding (`x: Change[s64] = 5`) is one.
- **Constructors as functions.** A member with fields, written as a value with no arguments, is its constructor function: `Get` is `(Reply[s64]) -> Get`, `Some` is `[T](T) -> Option[T]` with `T` inferred, and a record member's fields are its parameters' names (`Circle` is `(r: f64) -> Circle`). It is stored as the member's `Global` with that function type. An atom is a value already. The member's type is a subtype of its sum (section 6.2), so `counter.ask(Get)` passes where a `(Reply[s64]) -> Request` is expected.
- **No function that only builds a value.** A function whose body is just a record or a member of a sum built from its parameters, each passed once and as it is, is refused: it says nothing its literal doesn't, and suggests work that isn't done. `fn problem(path: ModulePath, position: Int, message: String) -> Problem { Problem { module: path, position, message } }` is refused, and each caller writes `Problem { module: path, position, message }`. A function stays when it does anything more: computes a field, converts from another type (a `distinct` type's constructor among them), checks something (a contract, a refined parameter, a bound on a type parameter), gives a parameter a default the type doesn't have, or builds for other modules a record with a field they can't write. A method of a contract's impl is exempt: its signature is the contract's. The message names the literal; `strata fix` writes it at each call in the package and takes the function out. Core has none: a range operator is its record literal (section 2.5).
- **Calls.** The callee is resolved first (section 6.6 for methods), then each argument is checked against its parameter's type. Arguments are named or unnamed as section 2 says. A function type's parameter names count for calls through it and for passing a named function where a function type is expected (its names must match, or a lambda wraps it), never for subtyping.

### 6.5 Narrowing and exhaustiveness

- In the part of the code an `is` test or a `match` arm covers (the table of section 5.4), the tested variable has the narrower type: in `if s is Circle { … }`, `s` is a `Circle`.
- After an `if` one of whose branches always leaves the block (`return`, `break`, `continue`, a panic), the variable keeps the type the other branch narrowed it to, for the rest of the block: after `if !(s is Circle) { return }`, `s` is a `Circle`.
- `!(x is V)` narrows the other way: in its true part, `x` has its type without `V`. A pattern that takes only some values of a member leaves the member in the type: after `if c is Some(Red) { return }`, `c` may still be a `Some`.
- Narrowing ends at the first assignment to the variable, wherever it is narrowed: in a branch or after an exit, it holds up to that assignment and not after.
- Every `match` covers every value of its subject's type: each member of a sum, each atom, each value of a refinement's base the patterns leave. A `match` that doesn't is an error listing what is missing. An arm's `where` condition is a refinement of what its pattern matches (`Some(x) where x > 0`, or `where 3 <= it <= 5` alone, on the subject `it`): a condition comparing `it`, its length or a bound name with constants is counted exactly, and any other is left to `verify`, which proves some arm matches or reports a value none does. An arm no value can reach is an error.

### 6.6 Contracts and impls

```strata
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
```

- A contract (user, 2026-12-06: named `contract` before) has type parameters, supercontracts, laws, ghost state, and methods. A method without a body is **required**: each impl gives it. A method with a body is **final**: every impl has that body, and no impl can replace it, so a call of it through a bound has one body for every type. Per-type variation is a required method the final ones call, or a method of another name. A contract has no associated types: what varies per impl is a type argument (`Mul[Int, Money]`). (`contract` names the declaration; a function's `requires` and `ensures` are its clauses.)
- `impl Tr for T` gives `T` every method of `Tr`. It defines each required method and only those, and must match each signature, parameter names included. It may add parameters with defaults; a call through a bound passes their defaults.
- `impl T { … }`, with no contract, gives `T` methods of its own. It is written only in `T`'s module.
- **One meaning per method call.** `x.m(…)` on a value of a known type `T` takes `T`'s own `m`, or `m` of the one contract `T` implements that has an `m` and is visible. A type can't have its own `m` and a contract's `m` both (an error where the second is declared). Two contracts giving `T` an `m` make `x.m(…)` an error naming both; `Tr.m(x, …)` says which. On a value whose type is a type parameter, `x.m(…)` takes `m` from the parameter's bounds (a `Bound` target).
- **Coherence.** For a contract with its arguments and a type, there is at most one impl in the program. Two impls that could apply to one type are an error, wherever they are.
- **The orphan rule.** An impl is written in the package of its contract, of its target type (for an applied generic, the generic's package), or of a type among the contract's arguments: `impl Mul[Money, Money] for s64`, giving `3 * price`, lives in `Money`'s package. A blanket impl, `impl[T: Bound] Tr for T`, is written in `Tr`'s package or in the package of a concrete type among `Tr`'s arguments (`impl[S: Scalar] Mul[S, Money] for S` in `Money`'s), and it is part of that package's interface.
- **Built-in impls** (user, 2026-12-06). Core's `Eq`, `Hash`, `Debug` and `Display` have a built-in impl for every type whose parts all have one. Functions, capabilities (foreign handles among them), and types holding a `Ref` or a `Weak` have no `Eq` or `Hash`; `same(a, b)` compares the last two by identity. No impl of `Eq`, `Hash`, `Debug` or `Ord` can be written: `==` always compares parts, and an equality or order of a type's own is a named function (`same_account(a, b)`, `xs.sort_by(o -> o.date)`). The checker refuses an `impl` of one of them outside core (user, 2026-12-14). `Display` alone may be written for a type, replacing its built-in one. `Ord` exists only for the numbers and `String`. The other operator contracts (`Add`, `Mul`, …) are implemented freely, mixed types included (`3 * price`); a comparison giving anything but `Bool` (an element-wise `<`) is a named method.
- **A contract is only a bound.** No value has a contract as its type: `db: Db` in a parameter is the shorthand for a type parameter `[D: Db]`, and a field, a list element or a result can't have a contract type. Values of different types in one place are a sum (`Postgres | MockDb`) or a record of functions. A foreign library is a contract's impl whose bodies call its bindings.

### 6.7 Generics

```strata
fn largest[T: Ord](items: List[T]) -> Option[T] { … }

type Change[T] = Keep | Replace(T)

type Patch[T: Record] = Record {
  fields: [Field { name: f.name, type_: Change[f.type_], public: f.public, default: Some(Keep) } for f in T.fields]
}
```

- A function or type has type parameters, each with bounds: contracts, a kind (`T: Record` or `T: Sum`, section 12), or a sum. A record type is never a bound, open or not: `edit` refuses `T: { x: f64, .. }`; a parameter of the open record type takes any record with that field. A value parameter is a type parameter that takes a value. Its type may be refined (`[T, n: usize where it < 1000]`; user, 2026-12-14: "its a type refinement so it should go on the type"): inside the definition the refinement is a fact about the value, and each use of the definition proves that the value it gives meets it, as an argument does. A `requires` can't say this: it must mention a parameter or the result.
- **Value parameters** (user, 2026-12-07). A type's arguments are known while compiling, always: a type never depends on a value known only while running.
  - A value parameter is named in `snake_case` and declared with its type, `n: usize`, so the case alone tells a value from a type: in `Array[T, n + m]`, `n + m` is arithmetic, never a bound. Type parameters stay `UpperCamel`.
  - Its type is a machine integer (`s8` … `u64`, `usize`), possibly refined (`n: u8 where it <= 128`), an atom sum (`type Layout = RowMajor | ColumnMajor`), or a tuple of machine integers. No `Bool`: an atom names what the value means, since arguments are written without their parameter names (`Matrix[f64, 3, 3, ColumnMajor]`, not `Matrix[f64, 3, 3, false]`). No `Int`, `String`, list, record or function: two applications are the same type when their arguments are equal, and that must be cheap and total.
  - **An optional value parameter** is written like an optional function parameter, `size: usize?`, with no `= None`: it may be left out, and the type's definition matches on it while compiling. Its type is an `Option` of an allowed type. `Array[T, size: usize?]` is one such type function: `Array[T]` and `Array[T, 32]` are two types with two representations (section 12.6).
  - A value parameter may have a default, written last: `type Matrix[S: MachineScalar, rows: usize, columns: usize, layout: Layout = RowMajor]`.
  - **Tuples of any length** as parameters: `Tuple[T, ..]`, `T` repeated any number of times, is allowed only as a value parameter's type, since each use fixes its length: `type Tensor[S: MachineScalar, shape: Tuple[usize, ..]]`, used as `Tensor[f32, (2, 3, 4)]`. Its length is `shape.len`, known while compiling, so the rank isn't a second parameter.
  - **`_` for a value argument** in a sum's member stands for every value the parameter's (refined) type allows: `Signed[_]` is the sum `Signed[1] | … | Signed[128]`, written short. It is spelling only, so a bound `T: Signed[_] | f64` still takes one member. `_` is refused for a type parameter.
  - **`where` on value parameters** of an impl or a generic function limits it to the values that satisfy it, checked while compiling: `impl[m: u8, n: u8] Conversion[Signed[m], Signed[n]] for Signed[n] where m <= n` and, beside it, `… Conversion[Signed[m], Result[Signed[n], OutOfRange]] … where m > n`. A generic function writes it inside its brackets, after the last value parameter it reads (user, 2026-12-09): `fn widen[m: u8, n: u8 where m <= n](x: Signed[m]) -> Signed[n]`; a call whose values don't satisfy it is refused. A refinement that reads `it` (`n: u8 where it <= 16`) stays the parameter's type; one that doesn't is a `where`. Two impls whose `where`s cannot both hold don't overlap (section 6.6).
  - In a generic signature, arithmetic over value parameters is written in the type: `fn concat[T, n: usize, m: usize](a: [n]T, b: [m]T) -> [n + m]T`. Each use has concrete values, so the arithmetic is computed there. A value argument computes with `+`, `-`, `*`, `/` and `%` over integers, value parameters and such values (2026-12-16): `Vector[rows * columns]`, `[(n - k) / s + 1]f32`. It is the operator's contract applied to its operands (`Mul[rows, columns]`), worked out to a number as soon as both are numbers, so `Vector[64 * 10]` is `Vector[640]`; a quotient or remainder by zero stays unworked and matches no number. Until linear arithmetic is normalized (next bullet), generic code compares computed arguments as written: `Vector[n + 1]` is `Vector[n + 1]`, not `Vector[1 + n]`.
  - A size known only while running is never a type argument: it is an `Array[T]`'s length, or a refinement (`[]T where it.len == n`). `xs.to_fixed_array()` gives `[n]T`, `n` from the type expected, and requires `xs.len() == n` (the one conversion, no `[n]T?` form; user, 2026-12-10). A list literal takes the array type expected: `x := [1, 2, 3]` is `[]Int`, `x: [..]Int = [1, 2, 3]` is `[..]Int` (its length known while compiling, so it may be stored as a `[3]Int`), `x: [3]Int = [1, 2, 3]` is `[3]Int`, and a literal of another length is refused (user, 2026-12-10). `[n]T.filled(element)` gives a `[n]T` of `n` copies of `element`, `n` from the type written before the call: `[4]s64.filled(element: 0)` (user, 2026-12-10); its result has length `n` and each element is `element` (the law `filled_elements`). In an expression, `[n]` touching a type is that type's prefix, not a list (`[n]T.name(…)` calls a method `[n]T` has that takes no `self`). `filled_array(element)` is the same array with `n` and `T` from the type expected, for where that type is written already: a field, a parameter, an annotated binding. `[..]T.filled(count, element)` gives a `[..]T` of `count` copies of `element`, `count` known only while running: its result has length `count` (`ensures it.len() == count`); `[..]T` touching a type is that type's prefix in an expression too. Arrays of both kinds are `Iterable`: `for x in array` goes through the elements in order, with no copy into a list.
- **`Plain`** (user, 2026-12-07) is a type refinement, not a contract and not a type application: `Plain` is the types `T` where `is_plain(T)` holds, a predicate on types evaluated while compiling (written with `Where[T]` and type functions). A plain type has a fixed size and holds nothing counted: the machine numbers, `Bool`, and records, tuples and sums made only of plain types (`Option` and other sums with a tagged layout, sized arrays nested). `String`, `List`, `Dict`, `Array[T]` without a size, closures and capabilities aren't plain. **Not yet enforced** (user, 2026-12-07): until the checker can verify it through `where` clauses, `Array` takes any element type and plainness is a convention; the bound `T: Plain` is added to `Array` when `Where[T]` lands. This definition is the target.
- **A sum as a bound** (user, 2026-12-06) means the parameter is **one of its members**, never the sum itself: `T: Scalar`, with core's `type Scalar = s64 | f64 | …`, takes `s64` or `f64`, and `Array[s64 | f64]` doesn't meet `S: Scalar`. A written bound is read one level deep: `T: A | (B | C)` takes `A` or the sum `B | C`; a named sum's members are its flattened ones. The body is checked for each member, `match T { s64 => …, f64 => … }` over them is exhaustive, and `impl[T: Scalar] Mul[T, Array[T]] for T` stands for one impl per member, expanded before coherence is checked (section 6.6); several such parameters expand to every combination.
- **Type and value arguments at a call** (user, 2026-12-16) may be written after a generic function's name, in the order of its parameters: `zeros[4]()`, `f[f32, 4]()`, `f[T, n + 1]()`, a value argument computing as in a type (above). Those left out, from the end, are inferred from the arguments and the expected type, and must all be known. A function's name followed by `[…]` and a call is this form, never an index.
- A generic function is checked once, for every type meeting its bounds: its body uses only the bounds' methods and fields. It is verified once the same way (section 8), and compiled once per type it is used with (section 10).
- In generic code, value arguments are compared after normalizing linear arithmetic (`r + 1`, `2 * c`). Anything else is an error asking for a simpler form.
- **Type functions.** A `type` definition with parameters whose value is an expression computes a type while compiling. It must be proven to terminate when it is stored (section 8). A type it makes is identified by the function's key and its arguments' keys: `Patch[User]` is the same type wherever it is written. In generic code a type function is applied to type parameters (`Patch[T]`, `T: Record`): the generic function is checked once with `Patch[T]` opaque, its fields unknown, and each instance makes `Patch[User]` for its own `T`, read while compiling as any type is (`Patch[T].fields`).
  - **Made members** (user, 2026-12-17). A type function makes a sum with members of its own, not only of types that exist: `Sum { members, made: [Member { name: "Leaf", kind: AtomKind }, Member { name: "Node", kind: RecordKind { fields } }] }`. A made member is a record member or an atom, named by `name`. The made type owns it, as it owns a made field: its key is made from the made type's key and the member's name. Its fields are made fields. The `made` members come after `members`, in order. In a `match` on a value of the made sum, an arm names a made member by its name (`Node { left, right } => …`), as it names a declared one. Each instance of a generic function makes its own members, so `View[A]` and `View[B]` don't share a member.
  - **Made members in generic code** (user, 2026-12-17). Generic code over a made sum reaches its members through two forms evaluated while compiling, as `ROA`'s `Index` reaches fields through `T { f: … for f in T.fields }`.
    - `k.make(row)`, with `k` a `Member` known while compiling, builds the made member `k` describes. `row` is a record value with `k`'s fields, read by name.
    - `k.row_of(value)` reads it back: the record `R` of the fields of `value`'s member, the one `k` describes.
    - `member_of(value)` gives the place, a `usize`, of a made sum value's member among the sum's members.
    - A `for k in members` loop over values known while compiling (a `[]Member`, a `[]Type`) is unrolled, one copy per value. A loop body that starts `if member_of(v) == place { … }`, `place` the loop's count, unrolls into one switch on the member's tag.
    - In a type function, a `Type` value bound by such a loop is a type argument: `ROA[[..]Row[T, k]]` for `for k in kinds`.
- **Evaluated while compiling** (user, 2026-12-06: no `comptime` keyword). What runs while compiling is known by what it is: a constant's value, a type function, a derive, and any expression over `Type`, `Field`, `Key` or `Impl` values, or over type parameters. A parameter of one of those types takes a value known while compiling, and the function is compiled once per value. A branch on a value known while compiling (`if OS == MacOs`, `match T { … }`) keeps only the branch taken. Nothing else is evaluated early by request: a value wanted folded is a constant.
  - **`Type`, `Field` and `Key` exist only while compiling** (user, 2026-12-09). They are read and folded by the evaluator, and code generation gives them no representation. The checker refuses one, or a value holding one, that would reach run time: stored in a variable or field of run-time code, passed to a function compiled for run time, or printed. What run-time code keeps of them is what they fold to: a `String`, a number, a `Bool`.
  - **A type is read after its name** (user, 2026-12-10). After a type name or a type parameter, `.` reads the type itself: `T.name`, `T.parameters`, `T.kind`, `T.fields`, `T.members` (a sum's, as `Type`s; a member read as a type has its `name` and, for a record member, its `fields`), `T.key`, and `T.doc`, its `///` lines joined by newlines (a member's own; `""` for a type core declares or a type function makes). A `Field` read from a type reads its doc the same way, `f.doc`; one a program builds has `""`. The same reads work on a value of type `Type` (`t: Type`, `t := Point`), and no `t := T` is needed. No field name is reserved: a record's fields are reached only on its values, so `Point.fields` reads `Point`'s fields even if `Point` has a field named `fields`. There are no key paths and no `KeyPath` (user, 2026-12-10): a field is passed as a lambda (`todos.sort_by((t) -> t.title)`), and a query filters with a `where` over values (`where it.done == false`, `it` the record). Core has no function over a type such as `fields(T)`.
- **`Where[T]`**, a predicate as a value: `where e` is a predicate over `it`, its one variable, whose type comes from the expected `Where[T]` (`mask: Where[Vec3] = where it.x > threshold`); with no expected type it is an error. It captures as a lambda does (section 6.12): values, read when it is made. It keeps its expression, so the checker and `verify` read it as they read a refinement, and `xs.filter(mask)` can give `List[Vec3 where it.x > threshold]`. A function that takes a predicate may take a `Where[T]` or a function. It is core's record `Where[T] = { pub predicate: (T) -> Bool, pub view: Predicate[T] }`, and `where e` is the record literal `Where { predicate: (it) -> e, view: … }`, printed back as `where e`; `mask.accepts(x)` tests a value.
  - **The view** (user, 2026-12-16) is `e` as a tree a library can read, at run time: a tensor library matches `where it > limit` and makes a comparison in a GPU kernel instead of calling `predicate` per element. `Predicate[T] = Compare { comparison: Comparison, left: Operand[T], right: Operand[T] } | Both { left, right } | Either { left, right } | Negated(Predicate[T]) | Opaque((T) -> Bool)`, `Comparison = Equal | NotEqual | Less | LessOrEqual | Greater | GreaterOrEqual`, `Operand[T] = It | Constant(T)`. When `T` is `Ord`, the compiler makes `&&` a `Both`, `||` an `Either`, `!` a `Negated`, and a comparison of `it` with a name or a literal (a negated one too) a `Compare`, the name's value read when the `where` is made (`it != c` is `Negated` of `Equal`); any other part, and the whole of `e` when `T` is not `Ord`, is `Opaque((it) -> part)`. `where it > limit && it <= 3.0` gives `Both { left: Compare { comparison: Greater, left: It, right: Constant(limit) }, right: Compare { comparison: LessOrEqual, left: It, right: Constant(3.0) } }`. Its invariant is `view.evaluate(x) == predicate(x)` for every `x` (`evaluate`, for `T: Ord`). **Not yet checked**: it needs `for_all` on the type, or `verify` checking obligations inside a lambda at each `where` (BUGS.md); the compiler's translation is the only source of views until then. A tree read while compiling is in IDEAS.md. After `return` a predicate is written in parentheses, `return (where it > 0)`, as `where` after a range or an iterable continues a comprehension.
- **Type functions** compute types with the full language evaluated while compiling, `where` predicates over a type's fields included, so `Patch[T]` and representation types (`simd.ROA[[..]Vec3]`: a type with a column per field, section 12.13) are type functions.
- **Keys while compiling**. There is no `key_of` (user, 2026-12-09): a key is read on a value known while compiling, as `name` and `fields` are: `T.key` after a type name or on a `Type` value (`Point.key`; a type or atom declared in a sum included), `f.key` on a `Field` read from a type. A `Field` a program builds (`Field { name, type_, public }` in a type function) has no key until its type is made: `.key` on it is refused where it is written.
  - A key refers to the same definition in the proof kernel (section 8) and in derived code, one to one. Like `Type`, a `Key` exists only while compiling (user, 2026-12-09): run-time code keeps what a key folds to (whether two keys are equal, a module's name), never the key.
  - `Key` is a core type with `Eq` and `Hash` (section 12), a sum (user, 2026-12-10): `Defined { module, id }` names a definition, field or member; `Made { function: Id, arguments: []Argument }` a type a type function made, with `Argument = TypeArgument(Id) | ValueArgument(Int)`, so `Patch[User].key` is `Made { function: Patch's key, arguments: [TypeArgument(User's key)] }`.
  - **Hashes are not offered to programs** (user, 2026-12-09). A definition's `interface_hash`, `code_hash` and `text_hash` (section 4.1) are the compiler's own: the proof cache, stamps, certificates and breaking-change detection read them; no program does.

### 6.8 Errors

- `Option[T]` and `Result[T, E]` are core's sums: `Some(T) | None` and `Ok(T) | Err(E)`.
- The error side is usually a sum of error types: `Result[Config, NotFound | Denied | BadToml]`, written `Config ! NotFound | Denied | BadToml`. Equal types merge: `NotFound | NotFound` is `NotFound`.
- `x!` gives `x`'s success value, or returns its error from the function; each of the error's types must be a member of the function's error type. `x?` does the same for `None` in a function returning an `Option`.
- `x except { b }`, `x except e { b }` and `x except { Pattern => … }` handle errors (section 2). Arms that cover some of the error's types leave the rest as errors: the result is then a `Result` of what remains.
- A pattern `e: NotFound` matches the member `NotFound` of an error sum and binds it narrowed.
- An error type implementing core's `Error` carries a trace: the places it was raised and passed through, each `!` adding one, readable as `e.trace`. The trace takes no part in `==` or `Hash`: two errors equal but for their traces are equal. This is the one exception to section 7.2's rule that equal values can't be told apart: a trace is read for debugging, never to decide what a program computes.
- A panic is not a value and has no type. Section 7 says what panics.

### 6.9 Capabilities

- A **capability** is a value whose type implements core's contract `Capability`, which has no methods: `contract Files: Capability { … }`.
- Capabilities come from four places only: the runtime gives them to `main`'s, a test's and an example's parameters; a capability's methods may return capabilities (`net.connect()` gives a `TcpStream`); a foreign library's calls return handles (section 11.2); a `mock` of a capability contract makes one, in tests only. No other code makes one. A capability may come inside an `Option` or a `Result`, held as the capability is.
- **State capabilities.** A `global mut` (section 2.3) is a capability whose value is the program's own state. Functions of its module read and change it by its name. A function of another module reaches it only through a `pub` function of its module whose signature names it, `cap session` with no type, and a call to that function writes `cap session`, as for any capability. A spawned task reaches one only as section 10.8 allows.
- A capability is held only in parameters and locals, and a state capability in its global. A named record can't hold one in a field. Several travel together only as a structural record holding nothing but capabilities: `cap io: { files: Files, net: Net }`.
- A lambda can't capture a capability. A lambda that needs one takes it as a `cap` parameter. So a function value reaches the outside world only through the capabilities its caller passes it, and a function type with no `cap` parameter reaches none (it may still `spawn` into an enclosing scope, section 9.1, and call `pure` externs).
- A lambda captures the values of the variables it uses when it is made. A `mut` variable it uses is read then, and the lambda can't assign it: changes go through a `mut` parameter.
- **Capabilities and tasks** (user, 2026-12-14). A capability (`Files`, `Console`, `Process`, …) is a permission, not a resource: it crosses to any number of tasks freely, each passed with its mark. In a program that starts tasks, the runtime makes the capabilities it gives `main` with `arc` at start, so each task's use is one more atomic holder; in a program with none, they stay plainly counted. A program's own capability that holds blocks is made with `arc` or holds them behind a `Mutex`; `check` refuses any other.
- **Resources are owned values.** What a capability opens (a `File`, a socket, a process handle) is a value of one task: it moves to exactly one task (section 9.6), or is shared through a `Mutex` or an actor. `console.print` writes one whole line in one write, so lines from several tasks never interleave within a line; output in an order across tasks goes through an actor that owns the writing (section 9.6).
  - A capability whose methods change no Strata state of its own (std's: their state is the operating system's or the runtime's, and each call is one request to it) may be given to several tasks at once.
  - A capability whose methods change state of its own (a program's own capability with fields it writes) is lent to one task at a time: while a task of the scope holds it, no other task and not the spawner may use it, until that task is awaited. `edit` checks it. A capability changes state of its own when one of its methods takes `mut self`, which its contract's signatures say, so a capability known only by its contract is judged the same way.
- **Capabilities inside a module** (user, 2026-12-06). A private function's capability parameters may be left unwritten: `elaborate` works them out from its body (the capabilities its calls need, to a fixed point over the module's private functions) and adds them, and a call from one function of the module to a private one passes the caller's capability of each type with no mark written. If the caller holds two capabilities of one type, the call names the one it passes. The stored tree has every parameter and argument; only the text leaves them out, and `view --types` shows them. A `pub` function's signature writes every capability it takes, and every call to a function of another module, or to a `pub` function, writes its marks as below. A package whose `strata.toml` sets `explicit_capabilities = true` writes them everywhere, and the printer writes them all.
- **Marks.** A capability parameter is declared `cap name: T`, and is passed in place, as a `mut` parameter is (`cap` implies `mut`). A call passing one writes `cap x`; a call passing a `mut` parameter writes `mut x`. The marks are not stored: they are the callee's parameter modes. The printer writes them wherever the rule above asks, and `edit` refuses text that leaves out one it asks for or writes a wrong one. This holds for every call, through a bound or a contract value too: `mut x.push(v)` where `x: T` and `T: Stack` asks the mark, since `Stack.push` takes `mut self`. A method called on a capability (`console.print(…)`) needs no mark on its receiver: the receiver's type says it is one.
- **Capability code** is the methods of an impl of a capability contract for a concrete type (std's `Console`, a binding's library): the one place a program meets the outside world, and the only place `assumed` may be written (section 8.1).
- **A capability passed must be used.** A function given a capability it never uses, itself or through a callee, is an error naming the parameter; `strata fix --dead` removes it. Each field of a record of capabilities counts on its own. A method of a contract's impl, and a lambda passed where a function type is expected, are exempt: their signature is fixed by the contract or the type.
- A function with no capability parameter, no call of an `extern` other than a `pure` one (section 11.1), no `spawn` and no channel operation (`send`, `recv`, `select`, `race`, `await`) is pure. Core's own calls into `core.runtime` for memory (allocation, counts) don't count: they change no result (section 10). Purity is worked out over the calls' stored targets (section 3.4), to a fixed point. `view` shows which functions are.
- Output needs a capability: `print` is a method of `Console`. Only `dbg` writes without one, and it is removed from every build but `strata run --debug`.

### 6.10 Mocks

- `mock T`, in a test, makes a value implementing the contract `T` whose methods do nothing: each returns `()`, `None`, `Ok(())` for a `Result[(), E]`, the `Err` of its error type's do-nothing member for any other `Result` (the one the type names, else the first whose fields all have zeros), or the zero of its result type (numbers 0, `false`, `""`, empty collections, records of their defaults and zeros). A method whose result has no zero (a sum outside `Err`, a contract, a type parameter, a function, a refinement the zero doesn't meet) is an error naming it. A method that returns `Never` can't return: called on the mock, it panics ("a mock's `exit` was called").
- A test's capability parameters get a do-nothing mock of their type, unless the type is a concrete capability the runtime gives tests (`Files` gets a temporary folder, `Clock` a `VirtualClock`, `Random` a `SeededRandom`: section 13.1; a folder).
- Each do-nothing method's contracts and the contract's laws are proven at the mock (section 8). One that fails is an error naming the method and the clause.

### 6.11 Mutability

- A binding is immutable unless declared `mut`. A `mut` parameter is passed in place: the callee's changes are made to the caller's variable. Its argument must be a place: a `mut` variable, a `mut` parameter, a field of one, or an element (`bump(mut xs[i])`).
- Two `mut` arguments of one call can't overlap, and a `mut` argument can't overlap another argument of the call: `f(mut xs[i], len(xs))` is an error; bind `n := len(xs)` first.
- No reference to a value can be stored or returned: a `mut` parameter is the only way to change something the caller holds.
- **Mutability belongs to the variable**. A `mut` variable reaches everything it holds: its fields, its elements, their fields. There is no `mut` inside a type (`List[mut T]`) or a comprehension. Fields that must never change are kept so by the type's API, not by a mark.
- `f(mut xs[i])` lends one element: it is taken out of the list when no other argument refers to the list, changed by the callee, and set back with `Index.set` after the call. The key is worked out once, before the call, and so are the keys and the value of an assignment inside an element (`xs[f()] += v`, `grid[r][c] = v`): nothing reads the list while the element is out of it.
- `Ref[T]` and `Weak[T]` are section 10's, and so is `Owned[T]` (section 10.7), whose moves are written `move x` and checked by the same path analysis as section 9.3's duty to close.

### 6.12 Laws

Sketched. Those about the checker are proven on its code. Those about running programs (marked *run*) are proven against section 7's model: they are what makes the checker's answers true.

```strata
// subtyping is a preorder
law subtype_reflexive(t: Type) holds subtype(t, t)
law subtype_transitive(a: Type, b: Type, c: Type)
  requires subtype(a, b) && subtype(b, c)
  holds subtype(a, c)

// at most one impl for a contract with its arguments and a type
law one_impl(p: Program, tr: TraitApplication, t: Type)
  holds count(impls_for(p, tr, t)) <= 1

// a method call resolves to exactly one target, or is refused
law one_target(p: Program, c: Call where stored(it))
  holds count(targets(p, c)) == 1

// every stored match covers its subject's type
law matches_exhaustive(m: Match where stored(it))
  holds covers(m.arms, m.subject.type_)

// each definition has its own key, and different definitions different keys
law ids_one_to_one(a: Definition, b: Definition)
  holds (a.key == b.key) == (a == b)

// a sum's members never overlap, except error types meant to merge
law sum_members_disjoint(s: SumType where stored(it), a: Type, b: Type, i: u32, j: u32)
  requires i != j && member(s, i) == a && member(s, j) == b && !(is_error(a) && is_error(b))
  holds disjoint(a, b)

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
```

## 7. Semantics

What a program does when it runs. Section 8 says which of the checks below are proven away; whatever isn't proven runs as written here.

### 7.1 Evaluation order

Evaluation is strict, and goes left to right in the order the text is written:

- A call evaluates its callee (the receiver of a method call first), then its arguments in parameter order, which is the order they are written (section 2.6), then defaults for the parameters left out, in parameter order, then calls.
- An operator evaluates its left operand, then its right. `&&`, `||` and `==>` evaluate their right side only when the left doesn't decide; `<=>` evaluates both.
- A chained comparison `a < b <= c` evaluates `a`, `b` and `c` once each, in that order, and stops at the first comparison that fails.
- A record literal evaluates its `...r` base first, then its fields in the order they are written, which is the order the type declares them (section 2.7). A list, tuple or dict literal evaluates its elements in order.
- A block runs its statements in order, then gives its last expression.
- `if` evaluates its condition, then one branch. `match` evaluates its subject once, then tries the arms from the first: the first whose pattern matches and whose `where` condition holds runs.
- A pipe is the nested calls it stands for (section 2.6), and evaluates as they do, arguments in parameter order: `a() |> f(b(), _)` runs `b()` before `a()`. Bind `a()` first to run it first. A spread `f(...r)` evaluates `r` once, before the arguments around it.

### 7.2 Values and bindings

- A value never changes. `ys := xs` gives `ys` the same value as `xs`, and nothing done later to `xs` changes `ys`. Whether the program copies or shares memory underneath (section 10) can't be observed.
- `x := e` binds `x` to `e`'s value for the rest of the block. A `mut` variable may be assigned again: `x = e` gives it `e`'s value from then on.
- A `mut` parameter is passed in place: when the call returns, the caller's place holds what the callee left in it. Since `mut` arguments never overlap anything else in the call (section 6.11), this is the same as copying the value in and back out.
- `==` on two values of a type with core's structural `Eq` compares them part by part. Values have no identity: two equal values can't be told apart.
- **Defaults** are evaluated at each call that leaves the parameter out, in the callee's scope, after the given arguments. A record field's default is evaluated at each literal that leaves the field out.

### 7.3 Numbers

- **Machine integers** are two generic types with a width: `Signed[n: u8 where 1 <= it && it <= 128]` and `Unsigned[n: u8 where 1 <= it && it <= 128]`, both `?primitive`. `sN` and `uN` (`s8`, `u37`, `s128`) are only spelling: the parser reads `s37` as `Signed[37]` and the printer writes `Signed[37]` as `s37`; a width outside 1 … 128 is an error at edit. Their operators, `Eq`, `Ord`, `Hash` and own methods are each written once, `impl[n: u8] Add for Signed[n]`, never per width. `usize` is `distinct type usize = Unsigned[64]` on a 64-bit target, with one-line impls that forward to `Unsigned[64]`'s.
- **Layout.** A value of width `n` is lowered to LLVM's `i<n>`. In a record's field and a list's item of fewer than 64 bits it takes `n` bits (section 10.2); in an array, and wider ones everywhere, it is rounded up for storage to a byte, then to a power of two up to 16 bytes (`s128` and `u65` take 16 bytes, aligned to 16). Arithmetic above 64 bits is LLVM's on `i<n>`; text and hashes of every width are written in Strata in core, with no runtime function per width.
- Machine integers hold their range exactly. `usize` is the target's word size, `u64` on a 64-bit target and `u32` on a 32-bit one, as a distinct type, for sizes, lengths and indexes. There is no signed word type: a difference of offsets is an `s64`. An arithmetic operation whose exact result is outside the range panics. Wrapping and saturating arithmetic are separate, named methods (section 12).
- **Bit operations** (`&`, `|`, `^`, `<<`, `>>`) never panic. A shift drops the bits shifted out; a shift by the width or more gives 0, or, for `>>` on a signed number, all sign bits. Rotations are named methods (`rotate_left`, `rotate_right`).
- **`Int`** is an integer of any size; `Natural` is its refinement `Int where it >= 0` (section 12.2), so `n - 1` with `n: Natural` is an `Int`, and giving it to a `Natural` is an obligation. **`Real`** holds exact rationals.
- **Division.** `/` and `%` on integers are Euclidean: `a == b * (a / b) + a % b` and `0 <= a % b < |b|`, so `-7 / 2 == -4` and `-7 % 2 == 1`. Division by zero panics.
- **Floats** (`f16`, `f32`, `f64`, `bf16`) hold finite values only. Each operation rounds to nearest, ties to even, as IEEE 754 does; one whose result would be NaN or infinite panics. So `==` is an equivalence and `<` a total order on floats. There is no negative zero: an operation whose IEEE result is `-0.0` gives `0.0`, so equal floats print and hash alike.
  - `f64`, `f32` and `f16` compute in their own format. `bf16` computes each operation in `f32` and rounds the result back to `bf16`.
  - Each format's limits (an exact result at or past the overflow threshold rounds to infinity, so it panics; section 8 makes these the obligations):

| format | largest | overflow threshold | relative error of one rounding | half the least subnormal |
|---|---|---|---|---|
| `f64` | 2^1024 − 2^971 | 2^1024 − 2^970 | 2^-53 | 2^-1075 |
| `f32` | 2^128 − 2^104 | 2^128 − 2^103 | 2^-24 | 2^-150 |
| `f16` | 65504 | 65520 | 2^-11 | 2^-25 |
| `bf16` | 2^128 − 2^120 | 2^128 − 2^119 | 2^-8 | 2^-134 |

  - A decimal literal rounds to its type's format; one that rounds to infinity is an error at edit.
  - A float is shown as the shortest decimal that reads back as the same value in its format.
  - Formats don't mix: `a + b` with an `f32` and an `f64` is an error; one is converted first.
- Converting between number types is done by core's functions named after the target type (section 12): one name per target (`s8` … `u64`, `f16`, `bf16`, `f32`, `f64`), taking any number type. **Whether a value fits is decided by the argument's type alone, refinement included**: a literal's, a refined parameter's or local's, `len`'s (`u64 where it < 2 ** 62`). The conversions are of three kinds:
  - a value that always fits converts totally: `s64(x)` for an `x: u8`; `Real(x)` for a float, which is its exact value;
  - a value that may not fit returns a `Result`, with `Err(OutOfRange)` when it doesn't: `u8(300)` is `Err(OutOfRange)`, `u8(200)` is `Ok(200)`; `truncated_s64(3.7)` is `Ok(3)` and `rounded_s64(3.7)` is `Ok(4)`; `f32(x)` of an `f64` beyond `f32`'s range is an error, since it would be infinite. An integer may instead keep its low bits: `wrap_u8(300) == 44`;
  - a value that only loses precision rounds to nearest, ties to even, and doesn't fail: `f64(x)` of a large `s64`, `f32(x)` of an `f64` in range, `f64(r)` of a `Real` in range. An integer within the target format's precision converts exactly.
- `u8(x) except e` and `u8(x) or d` compile to a test and a branch: no `Result` is built.

### 7.4 Strings

A `String` is always valid UTF-8. It is made from bytes only by a function that checks them and returns a `Result` (section 12). Positions in a string are byte offsets, and a string isn't indexed by `[ ]`: its parts are read by named functions (bytes, code points, graphemes).

### 7.5 Errors and panics

- An expected failure is a value: an `Option` or a `Result` (section 6.8), passed on with `!` and `?` and handled with `except` and `or`.
- A **panic** stops the task at once. In a task that isn't supervised it ends the program (section 9.2); under `strata test`, the test. It prints its message and the trace of calls that led to it. Nothing catches a panic but supervision.
- A program panics when:
  - an integer operation overflows, or divides by zero;
  - a float operation would give NaN or infinity;
  - an index is out of range;
  - an unproven `requires`, `ensures`, refinement or `assert` is false when checked (section 7.6);
  - `panic(message)` runs;
  - a `match` whose arms the checker couldn't show cover every value (a `where` arm left to `verify`, unproven) meets a value none matches;
  - a task's stack overflows, or memory runs out;
  - every task waits forever (a deadlock, section 9.7).
- `panic(message)` is core's `fn panic(_message: String) -> Never`, for a state the code holds impossible. Section 8 must prove it unreachable, as any other check; until it does, the call stays and is reported as unproven.

### 7.6 Checks

Every condition the program states or the language implies (section 8 lists them) is either proven, and then never runs, or checked when the program reaches it. Where each unproven one is checked:

- a `requires`, at the call, after the arguments are evaluated;
- an `ensures`, when the function returns, with each `old e` evaluated when the function was entered;
- a refinement, where a value is given the refined type: a call's argument, a return, a binding, a field, a conversion;
- an `assert`, where it is written; an unproven loop `invariant`, only in a build with `--check-invariants`, before the first pass and after each pass (by default an invariant serves the proofs of `ensures`, laws and termination, and never runs; once `verify` has proven it, it is never checked);
- an implicit check (overflow, division by zero, range, a float's finiteness), at the operation.

`assumed` contracts are never checked: they are trusted, and `verify` tests them (section 8).

**Builds with no checks** (user, 2026-12-14). `checks = "none"` in `[package]` of the program's strata.toml, or `build --unchecked` (`run --unchecked`), builds the program, and core and std for it, as if `verify` had proven every obligation (section 8.1). The default, `checks = "unproven"`, keeps the check of each obligation not proven. The rule: a check that exists only because its obligation is unproven is left out, whatever its kind; the program then runs as the proof would have let it, and where the obligation is in fact false:

- an integer operation on a machine integer type wraps (two's complement); `Int` and `Real` hold every value, so nothing changes for them;
- a division by zero, and the signed division of the least value by −1, have no defined result (LLVM's `sdiv`, `udiv`, `srem`, `urem`);
- an index out of range reads or writes outside the value: memory safety is lost there, as in C;
- a `requires` (a call goes to the callee's copy with no checks on entry), `ensures`, refinement or `where` (at a call, a return, a binding, a construction), a type's own invariant, an `assert` and a loop invariant are not noticed, and the code after runs on values that break them; a float that is not finite goes on as a NaN or an infinity;
- a SIMD lane's obligation and a chunk's (section 12.13) are not checked;
- `panic(message)`, a `match` or a binding's pattern that meets a value it does not take, and a `select` or `race` with no outcome are unreachable in the LLVM sense: reaching one has no defined behaviour.

What stays is what is no proof obligation: reference counts and the copies sharing makes, allocation and memory running out, a task's stack overflowing, a deadlock, I/O results (failures are values), a mock's method that was called, and a fixed arena's size (its obligation is not built yet, section 10). A build with no checks has no certificate (section 8.8): `--certify` refuses it.

### 7.7 Compile time and debugging

- Code evaluated while compiling runs with this section's meaning. It has no capability, so it can't reach the outside world, and it must end: a type function is proven to terminate (section 6.7), and other compile-time code that runs too long is an error where it is written.
- `dbg e` prints under `strata run --debug` and does nothing anywhere else (section 2.8).
- **The target's facts** (user, 2026-12-16). Compile-time code knows the target it builds for through core's `machine` constants, which the compiler gives for that target: `WORD_BITS` (64, or 32 on a 32-bit target), `WORD_BYTES` (`WORD_BITS / 8`: a word's bytes, and a pointer's, which lies on a word), `CACHE_LINE` (128 bytes on Apple's arm64 cores, 64 on most others) and `SYSTEM_PAGE_BYTES` (the operating system's page: 16384 on macOS arm64, 4096 on most others). They are `s64` constants, used like any (`atomic(0, align: CACHE_LINE)`, `type Shard = {…} align CACHE_LINE`), and code written with them in place of numbers is right on each target. Each is made by a function of core's `machine` whose value the evaluator takes from the build target (`stored.target`) rather than from its body, a default (arm64 macOS's) that a compiler which knows no target falls back to; the compiler builds for arm64 macOS only today, so they have its values. A pointer's alignment is not a constant of its own: it is `WORD_BYTES` on every target the compiler could build for.

### 7.8 Laws

Sketched, about running programs: proven against a model of this section, the reference the compiler, the prover and core's contracts are checked against.

```strata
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

// a check is left out of the compiled code only when it is proven, or the build leaves out every check
law checks_removed_only_when_proven(build: Build, d: Definition, check: NodeIndex)
  requires !compiled_check(build, d, check) && build.checks == Unproven
  holds proven(d, check)

// a mut argument holds what the callee left in it
law in_place(run: Run, c: Call, p: Parameter where it.mode == Mutable)
  holds after_call(run, c, place_of(c, p)) == at_return(run, c, p)
```

## 8. Verification

What `verify` proves, how, and what a verdict means. Every condition a program states or the language implies is an obligation. A proven obligation is never checked at run time; one that isn't proven runs as section 7.6 says. Proving never changes what a program computes.

### 8.1 Obligations

`verify` makes one obligation for each of these, keyed by its node (section 3.1):

- **Written conditions:**
  - a callee's `requires`, at each call;
  - a function's `ensures`, at each of its returns;
  - a refinement, wherever a value is given the refined type: an argument, a return, a binding, a field, a conversion, a subtype `T where p <: T where q` (section 6.2);
  - an `assert`, where it is written, and a loop's `invariant`, on entry and after each pass;
  - a law (section 8.4), and each contract law at each impl of the contract;
  - an example's `call == expected` (section 2.3), where its call reaches no capability and no task;
  - the contracts of a mock's do-nothing methods, and its contract's laws, at the mock (section 6.10).
- **Implicit conditions** (section 7):
  - an integer operation stays in its type's range, and a divisor isn't zero;
  - a float operation's exact result stays below its format's overflow threshold (section 7.3);
  - an index is in range (`Index.at`, `Index.set`, slices);
  - `panic(message)` is unreachable;
  - an extern's `requires`, and a `CString`'s refinement, at each call (section 11.1).
- **Termination:** a function whose body a proof sees through, and every type function (section 6.7), ends (section 8.3).
- **A law or an `assert` rests on its walk.** The walk takes each obligation it passes as a fact, so a law or an `assert` is proven only when every other obligation of its own definition is proven (vacuity checks and termination aside, which the verdicts above read). Otherwise it takes the verdict of the first one that is not: refuted when that one is refuted, else unknown, naming it. A law the kernel proves stays proven: the kernel reads the definitions, not the walk's facts (section 8.5).
- **Correctness is total.** A function's `ensures` proven means: it holds, and the function ends. A function whose termination isn't proven gets the verdict "proven if it ends", which `--require proven` doesn't accept.
- **Outside the logic** (`verify` makes no obligation): a capability's own effects, a non-`pure` extern's `ensures` (callers' proofs trust them, and each call checks them after it returns, section 11.1), and the conditions the checker decides at edit (types, exhaustiveness, the duty to close).

- **Verdicts and compiled checks.** A build compiles the check of each obligation not proven and leaves out the others (section 7.6). With `checks = "none"` (or `--unchecked`) it compiles none: verdicts still say what is proven, but an unproven obligation is then trusted as `assumed` is, unchecked.

`assumed` is written only in capability code, where a contract states what the outside world does. An `assumed` contract is trusted and never checked; `verify --assumed` lists every one.

- **Examples** (built late) are ground facts, so their obligation is closed by `compute` (section 8.4): proven once, never run, and refuted when the values differ. One that reaches a capability or a task, a `prints` example included, or that `compute` can't close, is run by `strata test` instead.

### 8.2 The ladder

Each obligation climbs until a rung proves or refutes it. A rung that can't decide passes it up.

| rung | what | decides |
|---|---|---|
| 1. static | one pass over the typed tree: integer ranges, values known nonzero, difference bounds `x - y <= c`, lengths, Booleans, the variants a value may be made by | deterministic, no search; its numbers are 128-bit words, and a query whose numbers could leave them passes up; the facts are closed once for the goal and its negation, each forced choice added to the closed bounds in the square of the variable count; proves or refutes, else passes up |
| 2. solver | Z3 under a budget of 2M resource units per query, on hash-consed terms | proves, refutes with a counterexample, or passes up when the budget is spent |
| 3. kernel | a written proof (section 8.4), checked by the kernel (section 8.5) | proves, or fails with the step and goal |
| fuzzing | random inputs meeting the `requires`, for what no rung decided | reported as fuzzed, never as proven |

- **The order for one obligation:**
  - a law or `assert` with a written proof goes to the kernel alone. A failed proof is reported with its step and its goal, and the solver is never asked;
  - `by auto` runs the kernel's own `auto` first, then the ladder from rung 1;
  - an obligation with no proof starts at rung 1.
  - a loop invariant of a function, on entry or after a pass, that rungs 1 and 2 leave unknown (or refute only) for want of what the encoder does not read (a lambda, a callee known by its contract alone, a loop in a callee) goes to the kernel last (2026-12-15). On entry, it states the invariant at the loop's first item and start state for every value of the parameters within their refinements and `requires`, on the way to the loop through the body: each variable equal to its value, each `if` taken, and in an outer loop's pass, its invariant at its item. After a pass, the loop's lemma (section 8.5) holds the proof. If the kernel fails too, the solver's verdict stays, with the kernel's answer added.
- **Quantifiers.** A quantifier the encoder adds (an `all` over a list, every key of a dict) is instantiated by the encoder at the positions the code reads, so the solver gets ground facts only. Where that doesn't prove it, the obligation is reported as needing a lemma (rung 3), never sent again with the quantifier. A quantifier a person writes (a law's parameters, `holds` over a generic) goes to the kernel.
- **Arithmetic** in the kernel is our own procedure for linear integer arithmetic, which produces kernel steps. Other theories (nonlinear arithmetic, bit vectors) reach Z3 as named oracles, recorded in the theorem's basis (section 8.6).
- **Verdicts.** Each obligation gets one: proven (by which rung), proven if it ends (section 8.1), refuted (with a counterexample), fuzzed, unknown, or a failed proof. Termination is part of an `ensures` only: a function meant to run forever (a server's loop) states no `ensures` about its end, and its other obligations are proven as usual. `verify` prints each with its rung (`[static]`, `[z3]`, `[kernel]`), and ends with the count per verdict. `--require proven` fails on any verdict but proven. `--rung static`, `--rung z3` or `--rung kernel` lets only that rung decide, and leaves the rest unknown.
- **Vacuity.** `verify` also reports a `requires` that no value meets, and an `ensures` that the types alone imply: both say nothing.

### 8.3 What the logic means

The solver and the kernel read a program through one translation of its stored tree. Its meanings:

- **Values.** Integers are mathematical integers, with each machine type's range as a fact. A float is the real number it holds exactly; each operation's result is the exact result rounded, its error bounded by its format's (section 7.3); `==` and `<` on floats compare those reals. A `String` is a sequence of bytes that is valid UTF-8.
- **Collections.** A `List[T]` is a sequence. A `Set[T]` is a membership predicate, `(T) -> Bool`, and two sets are equal when they have the same members. A `Dict[K, V]` is a function `(K) -> Option[V]`; its `items()` have no order in the logic. `xs[i]` out of range is an unknown value: the obligation that it is in range is separate.
- **Core's functions** (`len`, `map`, `filter`, `sorted`, …) are Strata code with their own names in the logic, never clashing with a module's own `all` or `contains`. Core's built-ins that are C have models in core, tied to the C by contracts that `verify` fuzzes (section 11.1).
- **Refinements** are facts wherever a value has the refined type. In a kernel proof they are hypotheses, assumed at the binder. A refinement the logic can't state (a regular expression, a length in graphemes) is left out: the obligation that needs it stays unknown and is checked at run time.
- **Calls.** A call is known by its callee's contracts. Its body is seen through only when the callee is non-recursive, or its termination is proven: a body is used in a proof only once it is known to end. Two calls of a pure function (section 6.9) with equal arguments give equal results, except across a write to a `Ref` (section 10.6). Calls that reach a capability, a non-`pure` extern or a channel are never assumed equal.
- **Loops.** A `for` loop that changes one variable is a fold over its elements, and gets an `ensures` over the elements visited. A loop that changes several variables is a fold over a tuple of them (to try in the lab). Any other loop is known by its invariants. An invariant is read Dafny's way (user, 2026-12-12): for `for i in a..b invariant P`, `P` holds with `i = a` before the first pass, each pass keeps it with `i` one higher, so it holds with `i = b` after the loop; a `while … decreases m invariant P` likewise holds `P` before the first pass, after each pass and after the loop. Invariants are hints for the proofs: they never run, but under `--check-invariants` (section 7). `verify` and `build` never search for invariants: `edit` and `fix` do, and write what they find.
- **Termination** is proven in order: structural recursion on a sum, then a measure inferred from the code, then a written `decreases`. A traversal of a tree through `children` (section 3.1) terminates by the law `children_smaller`.
- **Recursion.** A function that calls itself ends by one measure for all its calls. It is its written `decreases`, its measures compared in order: a call goes down when one of them goes down and those before it stay the same, an integer going down staying at least zero and any other value going down to one of its parts; else a tuple compared in order: the sizes of some of its parameters that have parts (records, sums, tuples, lists, strings) and are taken plainly, then its first integer parameter taken plainly. A parameter joins the tuple when no call still to be proven gives it other than itself or one of its parts, and some call gives it a part: those calls are proven, the tuple's earlier parameters being given unchanged. Each call left keeps every parameter of the tuple, and must make the integer go down, staying at least zero. In a group (below), this measure orders the calls of a function to itself that keep the group's measure.
- **Counts of nodes** (user, 2026-12-14) are bounded by where the nodes are stored: a definition's nodes are the items of one list (`nodes`, section 3.1), so a node's `size`, and an index into that list, are at most its length, below 2^63 (`size_within_store`). It is no limit on programs and no trusted claim: `size` states it as its result's refinement, and proofs that add counts of nodes (a node's start plus the size of a child) rest on it.
- **Recursion through resolved types** (user, 2026-12-14): the type checker's substitution has no cycles, an invariant of its state (`acyclic`) that binding a variable keeps by the occurs check (`binding_keeps_acyclic`). A function that recurses into the parts of `resolve(solver, t)` ends by `decreases resolved_depth(solver, t)`, the depth of `t` with every bound variable replaced by its type, which a part of a resolved type lowers (`resolved_parts_shallower`); `resolve` itself ends by `decreases binding_chain(solver, t)`, the number of bindings it follows, which a binding lowers (`binding_shortens_chain`).
- **Mutual recursion.** Functions that call each other in a cycle are a group, proven to end together by one measure: each function's is its written `decreases` (in a group, each with as many measures, compared in order), else the sum of the sizes of its parameters that have parts (records, sums, tuples, lists, strings) and are taken plainly, else its first integer parameter taken plainly; a group measures all by integers or all by sizes. A value's size counts its parts: a field, or an item of a list a loop goes through, is smaller than the value. Each call within the group must make the measure go down (an integer staying at least zero), or keep it and call a function lower in the group's order: the order counts the functions each reaches by calls that pass its measured parameters on unchanged.
- **Generics.** A generic function or law is proven once, for every type meeting its bounds, from the bounds' contracts and laws only (parametricity). The proof holds for types written later. A law over every record (the `Patch` laws) is proven once over the record's fields, in the kernel.
- **Keys.** Every constant in the logic is named by its definition's key (section 3.1): a rename changes no proof. Generated items take keys derived from their parent's (a recursor, a constructor, an equation lemma: parent, part, index), and a made type (`Patch[User]`) the key of its type function with its arguments' keys. Locals and lambdas need no names.

### 8.4 Laws and proofs

```strata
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
```

- **`law`** is the one form for a named, proven statement. Its parameters are what it holds for, its `requires` its hypotheses, and `holds` its statement: an expression, or a block ending in one (so a `mut` method can be stated without `old`). With no `by`, the ladder proves it.
- **Where a law sits says who proves it.**
  - At the top level, it is a theorem, proven once. A generic one must follow from its bounds' laws; if it doesn't, that is an error, never a new obligation on callers.
  - In a contract, it is an obligation each impl meets, written `law name by …` in the impl, or left out for the ladder. A contract that adds a requirement across contracts names the other as a supercontract (`contract Hash: Eq`).
  - A contract's invariant is a law over `Self`.
- **A proven law is a fact.** Callers use it by name (`by l(a, b)`, a line `l(a, b)`, `simplify by l`), and the ladder uses the laws of the types in an obligation.
- **Induction is recursion.** A proof splits a value with `match` and calls the law on a smaller value in a recursive arm, as `append_associative(rest, b, c)` above. The call is checked to terminate like any recursive call. A condition is split with `if`.

**Proof steps.**

```ebnf
proof      = step | proof_block ;
proof_block = "{" [ proof_line { newline proof_line } ] "}" ;
proof_line = step
           | "match" expression "{" { pattern "=>" proof "," } "}"
           | "if" expression proof "else" proof ;
step       = "simplify" [ "once" ] [ "by" expression { "," expression } ]
           | expression
           | "unfold" identifier { "," identifier }
           | "witness" expression
           | "assume" [ expression ]
           | "lemma" identifier ":" expression "by" proof
           | "calc" "{" { [ relation ] expression [ "by" proof ] newline } "}"
           | "arithmetic" | "nonlinear" | "bits" | "compute" | "auto" ;
relation   = "==" | "<" | "<=" | ">" | ">=" ;
```

| step | does |
|---|---|
| `simplify by l1, l2` | rewrites the goal with the named laws, and the definitions in scope, until nothing changes; `simplify once by l` rewrites once |
| `l(a, b)` | a law, or a named hypothesis, at those arguments: on a line, adds its statement as a fact; as the last line, or as `by l(a, b)`, closes the goal when its statement matches it. Each of its `requires` is met from the hypotheses: as one of them, by arithmetic, or by `simplify` (then arithmetic); one left unmet stays in the fact as its condition |
| `unfold f` | replaces calls of `f` by its body |
| `witness e` | gives the value for an `exists` |
| `assume p` | takes `p` as a hypothesis; the goal becomes `p ==> goal` |
| `assume` | closes the goal by trusting it: allowed only in capability code and c_bindings modules (section 11.2), and listed by `verify --assumed` |
| `lemma h: p by …` | proves `p` and names it `h` for the rest of the proof |
| `if c { … } else { … }` | splits on the `Bool` value `c`: in each branch `c` is `true` (`false`) in the goal and in every hypothesis that names it |
| `calc { a == b by … < c }` | a chain of equalities and inequalities, each step with its own proof |
| `arithmetic` | linear integer arithmetic, after simplifying the facts |
| `nonlinear`, `bits` | nonlinear arithmetic, bit vectors (Z3 as a named oracle) |
| `compute` | evaluates the goal |
| `auto` | the ladder |

- There is no `use` or `exact`: a law written as a call is the step. `use` is only the import keyword.
- There is no `intro`: hypotheses are named in `requires`, and the variables are the law's parameters. A `for all` or `==>` inside a goal is stated as a lemma with its own parameters and `requires`.
- `assert p by proof` in a function body proves `p` there, with the facts of that point.
- Proofs are erased from compiled code. A law and its proof are definitions like any other: stored in their module, hashed, merged.

### 8.5 The kernel

- The kernel checks written proofs. Its logic is a dependent type theory with inductive types and their recursors, chosen over higher-order logic in the lab: its trusted part is smaller, it proves a law once for every record where higher-order logic needed a proof per type.
- **The trusted part, `kernel_core`:** terms, type inference, reduction and conversion, inductive types and recursors, the built-in constants and axioms, and the three ways to add a constant (`define`, `declare`, `add_inductives`), each checking that its terms are closed and well typed. It has no name table: constants are numbered, and named only in messages.
- **Everything else is untrusted** and checked by it: the proof checker (names to constants), the translation from the stored tree, the proof steps, the arithmetic procedure. Each untrusted function states, as a proven contract, that its answer is `kernel_core`'s.
- **Datatypes** are made from the program's types by one function, `datatype_of(T: Type)`, over the same type values as section 6. `kernel_core` still checks each one it is given.
- **Axioms are definitions:** each is a function of the statements it is about, returning the theorem (`and_gives_left(p, q)`), built as kernel terms. A law's text never makes an axiom.
- A proof's term is cached by the law's keyed code hash (section 8.3), and a term read from the cache is checked again.
- **Containers inside their own type's group** (`List[T]` held in `T`'s group) are converted to and from the library's container. The conversions are made when a value of that field is first built or read. Their two lemmas, that each conversion undoes the other, are made only once the container is both built and read, since only then can a goal hold one conversion inside the other. A record literal's left-out field is its declared default.
- **Loops are read as library combinators**, with no new syntax and no loop-free rewrite of the program. The library has `LoopStep(state, value)` (`Continue(next state)` or `Stop(value)`), `fold_until(list, start, step)` and `repeat_until(rounds, start, step)`, defined by recursion on the list and on a natural number, with lemmas proven by `kernel_core`: the empty list (zero rounds) gives `Continue(start)`; `[x, ..rest]` (one more round) runs `step` once, then stops or goes on from the new state; and induction over the list (the rounds) for every start state, which is how a proof generalizes a loop's state. No combinator adds an axiom.
- **How a loop translates:** a `for` over a list (nested too) is `fold_until` over it; a `while … decreases m` is `repeat_until` with `m + 1` rounds, which its proven termination makes enough. The loop's state is the variables its body changes, together; each round gives `Continue` with their new values, a `return` gives `Stop` with the returned value, `break` gives `Stop` with the state, `continue` gives `Continue` with the state so far. After the loop the variables take the state it ended in, and a `Stop` from `return` returns from the function.
- **Loop lemmas** (user, 2026-12-12): the translation turns each range loop with invariants, `for i in a..b invariant P`, into a lemma for every value of its free variables: `a <= b` and `P` at `i = a` and the start state give `P` at `i = b` and the end state. It is proven through the library lemma `fold_until_range_invariant` (induction over the range's length, for every start state, checked by `kernel_core`), whose per-pass premise (`P` at `i` and a state give `P` at `i + 1` and the next state, for `a <= i < b`) is closed by `simplify` and `arithmetic`. `simplify`, when it unfolds a function, adds the lemma of each loop it meets as a hypothesis. A `while … decreases` with invariants gets the same over `repeat_until`.
- **Functions that call themselves at an integer** (user, 2026-12-14): `fn f(…, n: Int) decreases n` whose body is `if n <= 0 { A } else { B }`, every call of itself in `B` at `n - 1` and none in `A`, is the recursor of the natural number `Integer.to_natural(n)`, which carries all the parameters, `n` among them. The translation proves two equations, `f.zero` (`n <= 0` gives `f(…, n) == A`) and `f.step` (`1 <= n` gives `f(…, n) == B`, its calls of itself kept as calls), from the library lemmas `Integer.to_natural_at_most_zero` and `Integer.to_natural_step`. `simplify` rewrites with them as with loop lemmas, settling their premise by arithmetic, and never opens such a function's call into its recursor. With a law that calls itself at `n - 1` (integer induction), a property of `f` is proven by `if n <= 0 { simplify } else { law(n: n - 1); simplify }`.
- **A law sees only the members it names** (user, 2026-12-14): the kernel first proves a law with each sum (one with no type parameters) keeping only the members that the law and the definitions it reaches name, through any number of definitions, plus one more member, `T.other(rest)`, whose `rest` has a type `T.rest` declared with no constructors and no facts; a type then holds only those members' fields, so the mutual groups and their container conversions are made only for what the law takes apart. This adds no axiom: the real type is the restricted one at `T.rest` := its other members, a statement proven for every `T.rest` holds there, and every definition read names each member it builds or matches. When that translation fails (a member reached some other way), the law is proven again over the whole types.
- **A law is proven at most once per run** (2026-12-14): `verify` never proves a law again inside another law's proof. Before the kernel proves a law, it proves the laws its proof names, callees first, each against its own time limit; a proof that names a law proven earlier in the run uses that law's theorem as made then, at no cost to the caller.

### 8.6 What is trusted

A verdict "proven" rests on:

- `kernel_core`, for rung 3;
- Z3, for rung 2 and for the named oracles of a kernel proof. Checking Z3's proof objects in the kernel is a later option;
- core's structural `Eq`, for `==` used as a `Bool` value in a kernel proof on a type other than the integers: the named oracle `structural equality` says that `a == b` is `true` when `a` and `b` are the same value, and only then. It is taken only for a type whose `Eq` is the structural one in every part: a type with its own `Eq`, a float, or a type holding one is refused. A verdict that rests on it says so: `proven [kernel] on the word of structural equality`;
- the compiler's refinement checks, for a field refinement of a variable in a kernel proof: the named oracle `the compiler's refinement checks of T` says that a value already of the record type `T` meets the refinements of its fields. A refinement is checked where a value is newly built or assigned into its type (a literal, a part write, a conversion), so anything already of the type meets it. The kernel takes the oracle only for a variable of the goal (a parameter, or a name bound by a match or a step), never for a term built in the proof: `match` reduces a built value before it generalizes one;
- the ladder (rung 2, Z3), for a law with no written proof cited in a kernel proof: when the kernel's own `auto` does not prove it, the kernel takes its statement on the word of the named oracle `the ladder's proof of law L`, and only where the ladder proved every line of `L` with no other law's statement. A verdict that rests on it says so: `proven [kernel] on the word of the ladder's proof of law L`;
- the contracts of core's runtime externs (`core.runtime`), and of any extern a proof relies on;
- the `assumed` contracts of capability code (section 8.1);
- the compiler, for compiling what was proven;
- the store, for the kernel's base library (user, 2026-12-16): the library every kernel proof starts from (counting, division, places, natural counts, lists) is checked by `kernel_core` once per kernel hash and core hash and kept in `~/.cache/strata/store` as `kernel-library-KERNEL-CORE`. A later run with the same kernel and core reads it back without checking it again, so a verdict rests on the store's file being the one an earlier run of this kernel wrote. A rebuild starts from the proofs and checks kept in the store, so only lemmas whose proofs are missing are searched again. `STRATA_STORE=off` checks it each run.

Rung 1 is not trusted on its own word: it is Strata code whose laws (its ranges' join, the soundness of each operation on them) are proven by the kernel alone, `verify --rung kernel`, with written proofs. So its soundness rests on `kernel_core`, never on itself or on Z3. In the model its laws are stated over (user, 2026-12-12), a world reads the variable named `""`, the one that stands for zero, as 0 always (`value_in`, `agrees`), so no law needs a premise that a world gives it 0.

### 8.7 The proof cache

- A package keeps its verdicts in one file, `strata.proofs`, beside `strata.toml`. For each obligation it holds the definition's code hash and stamp, the obligation's node, the verdict, and the rung that gave it.
- A verdict is reused when the definition's code hash and stamp are the ones it was found with, the obligation is stated as it was, and the part of the prover that decided it is the same version (user, 2026-12-17). Each verdict records the hash of its obligation's statement (its facts' and goal's terms) and the version of its decider: the static rung (the hash of the code hashes, section 4.1, of `verification.static`), the solver (`verification.smt`, Z3's version and the budget), the kernel (`verification.kernel`), or for an unknown or a run on generated values the whole prover (`verification`). A change to one part reopens only the verdicts it gave and the unknowns; a change to the walker that states obligations (`verification` but those parts) keeps each verdict whose statement is unchanged. Formatting, comments and a change elsewhere in the compiler reopen none. The committed file may lag behind the code: `verify` fills in what is missing.
- Z3's answers are kept in the store, `~/.cache/strata/store/z3-VERSION`, under the SHA-256 of the query and Z3's arguments: the same query is not asked twice. `STRATA_STORE=off` turns it off.
- **`verify` works a little at a time** (user, 2026-12-14). It writes `strata.proofs` as soon as each function or law is decided, so a run stopped part way keeps every verdict found before it stopped. A rerun skips every obligation the file holds for the same hashes and deciders, and asks only the missing ones. A run stopped by a time limit (the solver's or the kernel's) is never kept as a verdict: it is asked again next time. So the file can be filled in small runs (one module at a time, at quiet moments), and a law proven once stays proven.
- A verdict of the kernel is reused as the others are, with the hashes of the definitions the kernel read: while none of them changed, the kernel is not run again.
- A stamp holds, for each callee a proof read, its interface hash and whether it is pure (a call of a pure function is one function of the logic): a callee that stops being pure changes its callers' stamps.
- When a stamp changes, the obligations of that definition are proven again; the others' verdicts stand. `verify` then costs about the work of what changed.
- With each Z3 verdict it also keeps the obligation's unsat core: the names of the few facts the solver used. After an edit that changes a stamp, `verify` asks the solver again with those facts and the facts of what changed, and falls back to the full query only if that fails. A core is a speed aid, not a proof: it is never checked as one.
- **The file is committed** (user, 2026-12-14), so `verify` on a fresh clone reuses every verdict found before it and proves only what changed. A change to proven code commits the refreshed file with it. The file holds no proofs: a verdict is trusted as the machine that found it was, and what a release ships for a reader to check is its certificate (section 8.8).
- The file can be deleted at any time: the next `verify` proves everything again. It is therefore never merged by hand: when two branches both change it, the merge takes either side's file and `verify` refreshes it, reusing every verdict whose keys still hold and proving the rest.
- Planned, once `strata.proofs` keeps kernel verdicts: a law whose kernel verdict is kept for the same code hash and prover hash is not proven again in a later run. A proof that names it gets a named trusted constant whose statement is the law's translated statement, marked "proven by the kernel in an earlier run; replayed by the certificate check" (section 8.8).

### 8.8 Certificates

- A certificate is a file holding the proofs themselves, so a reader can check a release's verdicts without trusting the machine that found them. It is made only on request: `strata build --release --certify` writes `NAME.certificate` beside the executable.
- For each obligation proven:
  - by rung 1: nothing more; the static step is deterministic and is run again to check;
  - by rung 2: the facts the solver used (its unsat core), each named by origin, stamp and a hash of its term, so the solver is asked again on those facts alone;
  - by rung 3: the kernel term, checked again by `kernel_core`.
- **Tying it to the executable.** The certificate records the executable's SHA-256, the compiler's version and hash, and the code hash of every definition compiled into it. A build is reproducible: its bytes depend only on the code and the compiler. So a reader rebuilds from the source, compares the hash, and checks the proofs. Signing a certificate is outside this specification.
- **`core.build.definitions_hash()`** gives a program the hash over the code hashes of its definitions, computed once per `build --release`. Any other build gives `"dev"` and computes no hash, so a development build pays nothing for it; `--certify` needs `--release`, so a certificate always names the real hash.
- `strata check-certificate NAME.certificate` does that check and reports each proof that doesn't replay.

### 8.9 Nodes

Section 3 gains:

```strata
type Definition =
  …
  | Law {
      type_parameters: List[TypeParameter],
      parameters: List[Parameter],
      requires_: Option[Expression],
      holds_: Expression,
      proof: Option[Expression],
    }

type LawProof = { law_: Id, proof: Option[Expression] }

type Statement =
  …
  | Simplify { laws: List[Expression], once_: Bool }
  | Fact { law_: Expression }
  | Unfold { functions: List[Id] }
  | Witness { value: Expression }
  | Assume { condition: Option[Expression] }
  | Lemma { condition: Expression, proof: Expression }
  | Calc { first: Expression, steps: List[CalcStep] }
  | Decide { procedure: Procedure }

type CalcStep = { relation: Id, value: Expression, proof: Option[Expression] }
type Procedure = | Arithmetic | Nonlinear | Bits | Compute | Auto
```

- An `Impl` gains `laws: List[LawProof]`, a field like its models. `Assert` gains `proof: Option[Expression]`.
- A `LawProof`'s proof is stored as a function: a `Lambda` over the law's parameters at the impl's type (`Self` and the contract's arguments substituted), whose body is the proof. It prints as `law name by proof`, without the function.
- A proof is an `Expression`: a `Block` of proof statements, or a `Match` or `If` whose arms are proofs. A single step `by s` is a block holding `s`.
- A `Lemma` binds its name in `local_names`; a lemma at the top level is a `law`. A bare `assume` is `Assume` with no condition. A `Law`'s body is its proof, numbered last as a body (section 3.1).
- Section 4's tags: `Law` is 7 among the definitions; the proof statements are 71 to 78 in the order above.

### 8.10 To measure in the lab

The rules of sections 8.7 and 8.8 bind; the lab measures how they perform:

- A loop that changes several variables as a fold over a tuple of them.
- `strata.proofs` keyed by code hash, stamp and the prover's hash, with the rung recorded; committed with the package.
- Certificates: written with `--certify`, checked by `check-certificate`, on a release of the compiler.
- Reproducible builds checked from a second machine.

### 8.11 Laws

Sketched. Those marked *checked* are proven on the compiler's code; the others are about running programs, proven against section 7's model.

```strata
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
```


## 9. Concurrency

Tasks are structured and have no colour: any function can start tasks and wait for them, and no function is marked `async`. A task lives inside the `scope` that started it. Tasks talk through channels. No value is shared mutably between tasks, and no object is counted by two threads.

### 9.1 Scopes and tasks

```strata
total := scope {
  a := spawn sum(left)
  b := spawn sum(right)
  await a + await b
}
```

- `scope { body }` runs its body, then waits until every task spawned in it has ended. Its value is the body's.
- `spawn e` starts a task that evaluates `e`, and gives its handle, a `Task[T]` where `T` is `e`'s type. A `spawn` must be written inside a `scope` block of the same function, a lambda's body included, so a task never outlives the call that started its scope. A helper that sets up a long-lived task (an actor, a pool) returns its parts, and its caller writes the `spawn` (section 9.6).
- A task has its own stack (section 9.10), of the program's size or the one a spawn asks for: `spawn(stack: mebibytes(64)) search(tree)` (section 2.6). Where it runs is the runtime's choice, or the one a spawn asks for with `on:` (section 9.9).
- `await h` waits for the task and gives its value. `await` on a tuple or a list of handles waits for all of them and gives a tuple or list of their values, in the same order.
- `await` lends the value: the task's record holds it until the scope ends. Core's `taken_value(h)` waits as `await` does and gives the value to the caller to keep and change in place; the record holds it no more, and an `await` or `taken_value` of `h` after it panics.
- A handle can't leave its scope: it can't be returned from it, stored in a value made outside it, or captured by another task. A task never awaited still runs to its end before its scope ends, and its value is dropped.
- `scope move a, b { body }` is a scope that hands the plain counted variables `a` and `b` to its tasks until its closing brace, read-only (section 9.6, "Moved into a scope").
- A spawned expression is a body of its own. `return`, `!` and `?` in it end the task with that value; `break` and `continue` can't leave it.
- A lambda whose body spawns into an enclosing scope can't leave that scope, as a handle can't: it can't be returned, stored outside it, or captured by a task. `edit` refuses it where the lambda is written or named. A callee given such a lambda as an argument and keeping it (storing or returning it) is not refused yet: a future version will refuse it at compile time. Until then, a `spawn` into a scope that has ended panics, naming the problem, with the trace of the call that spawned.
- A task captures the values it uses. Each crosses as section 9.6 says. A `mut` variable or `mut` parameter can't be captured by a task.

### 9.2 Panics and supervised tasks

- A panic in a task that isn't supervised ends the program: every task stops. Under `strata test`, it ends only the test that started the task.
- `supervised spawn e` starts a supervised task. `await h` on its handle gives `Result[T, Panic]`.
- When a supervised task panics, every task it started stops at its next cancellation point (section 9.5), and its copies of senders close (section 9.3). Its siblings and the task that started it go on, and `await` gives `Err(panic)`.
- A panic in a task started by a supervised task, not itself supervised, counts as the supervised task's panic.
- A stack overflow is a panic of the task that overflowed, like any other, caught by a guard page below its stack.
- **Unwinding.** A task that stops, on a panic or on cancellation (section 9.5), drops every value its live calls own before it ends: the innermost call first, and in each call the values it still holds at the point it stopped. A value the call already moved out (to a place, a kept parameter, a channel, its result) is not its own and is not dropped there. Then the tasks it started are cancelled and waited for, its ends close, a lock it held is poisoned (section 10.8), and its heap is given back. Dropping only lets go of holders, so a `Mutex` copy or an `arc` value held by a stopped call is released, while the lock it held is still poisoned. A panic that ends the program unwinds nothing. A stack overflow unwinds nothing yet: the frames it overflowed are not walked.
- Unwinding is built on the platform's unwinder: a call made while its caller holds counted values has a cleanup block that drops them. The path that doesn't panic runs no added instruction.

### 9.3 Channels

```strata
(tx, rx) := channel()
scope {
  for url in urls {
    spawn {
      tx.send(fetch(url)) except return
    }
  }
  tx.close()
  for page in rx { save(page) }
}
```

- `channel()` makes a channel and gives its two ends, `(Sender[T], Receiver[T])`. `T` is inferred from how the ends are used, or written on the binding. `channel()` has no buffer: a `send` waits until a `recv` takes the value. `channel(capacity: n)` has room for `n` values, `n > 0`.
- Any number of tasks may hold a copy of either end. A copy given to a task is that task's copy.
- `send(self, value: T) -> Result[(), NoReceiver]` waits until the value is taken, or there is room. It gives `Err(NoReceiver)` once every copy of the receiver is gone, and drops the value. `tx.send(v) except return` ends the task then (section 2 gives the form `except` + `break`, `continue` or `return`).
- `recv(self) -> Option[T]` waits for a value. It gives `None` once every copy of the sender is closed and nothing is left to take. `for v in rx` takes values until `None`.
- `close(self)` closes this holder's copy of the sender. The channel ends for its receivers when every copy is closed.
  - **The duty to close follows the sender.** A value whose type holds a `Sender` (a sender alone, or inside a record, tuple, list or sum) carries the duty to close it. `Sender` is one `Resource` (section 11.1): the same duty holds for every type implementing `Resource`, such as a file or a database connection. A block that holds such a value, other than a task's, must on every path out of it do one of these: close it (`tx.close()`, or a method of the record that closes its senders), return it, which hands the duty to its caller, or give it to a task. `edit` refuses a path that does none of them. A list or a record of senders carries the duty for all of them: its block closes each (`for tx in senders { tx.close() }`), returns it, or gives it to a task. Copies of a sender within one task are one holder: closing any closes the task's copy.
  - **Giving it to a task** ends the giver's duty when the `spawn`'s capture is the block's last use of it: the sender moves into the task. A capture inside a loop is not a last use, so in the example above each task gets a copy and the block still closes its own.
  - **Parameters are borrowed.** A function given a value with a duty doesn't take the duty: its caller keeps it. A function that closes what it is given takes it by `move` (section 10.7).
  - **Early exits.** A path that leaves the block by `!` or `?` closes what the block holds with a duty, as a task's end does. On every other path the close stays written.
  - A task's copies close when the task ends, on any path: its end, `return`, a panic, or cancellation. Inside a task, `tx.close()` only closes a copy sooner.
  - Every other `Resource` a task holds is closed the same way when it ends, on any path: a panic or a cancellation closes its files and connections as its end would.
  - Using a copy after its `close`, in the same task or block, is an error at edit.
  - So a program usually writes one `tx.close()`, in the block that made the channel or that holds the handle, as in the example above. A task writes one only to stop sending before it ends.
- A copy of the receiver lasts until the task or block holding it ends. Receivers have no `close`.
- **A message can't hold a `Sender`.** A `send` of a value whose type holds one is refused at edit: a sender in a message would be a copy the runtime doesn't count, whose duty nobody could meet.
- `Reply[T]` is the one exception: a sender for one answer, which carries no duty. Its `send(self, value: T)` takes the `Reply`, so a second `send` is a use after a move, an error at edit, and gives `()`: an answer to an asker that has gone is dropped; the asker keeps the receiver and has nothing to close. A `Reply` dropped unanswered closes its sender, so the asker's `ask` gives `None`, as it does when the server has ended. A request that needs an answer carries a `Reply[T]` (section 12).
- **Subscriptions** send a receiver back, never a sender. A task serving events (a chat room, std.web's live pages) makes a channel for each subscriber, keeps the sender, and answers with the receiver. Its senders are its duty, and close when it ends. A subscriber that stops reading drops its receiver, and the next `send` to it gives `Err(NoReceiver)`:

```strata
// the subscriber
events := hub.ask(Subscribe) or return
for event in events { show(event) }

// in the hub
Subscribe(reply) => {
  (tx, rx) := channel()
  mut subscribers.push(tx)
  reply.send(rx)
}
…
mut kept: List[Sender[Event]] = []
for s in subscribers {
  match s.send(event) {
    Ok(()) => mut kept.push(s),
    Err(NoReceiver) => s.close(),
  }
}
subscribers = kept
```

### 9.4 `select`

```strata
select {
  jobs.recv() as job => run(job),
  results.send(last) as sent => sent except return,
  clock.after(ms(100)) => flush(),
}
```

- `select` waits until at least one arm is ready, runs the operation of one ready arm, and then its body. The other arms' operations don't happen.
- A `recv` arm is ready when a value can be taken or the channel has ended. Its `as` binding is the `Option[T]`.
- A `send` arm is ready when the value can be taken, or when no receiver is left. Its `as` binding, which a send arm must have, is the `Result[(), NoReceiver]`.
- `clock.after(d)` is ready once `d` has passed on that clock since the `select` began. It binds nothing.
- When several arms are ready, which one runs is not promised. Under `strata test`, the seeded scheduler (section 9.7) chooses.

### 9.5 `race` and cancellation

```strata
race {
  fetch(primary) as page => page,
  supervised fetch(mirror) as attempt => attempt except panic { fallback(panic) },
  clock.after(seconds(5)) => timed_out(),
}
```

- `race` starts each arm's operation as a task. The first to end wins. Every other arm is cancelled, the `race` waits until each has stopped, then runs the winner's body with its `as` binding.
- A `supervised` arm's binding is a `Result[T, Panic]`, and its panic is its result: an arm that panics first wins the race.
- **Cancellation.** A cancelled task stops at its next cancellation point: any wait (`recv`, `send`, `await`, `select`, `race`, a sleep, the end of a `scope`, an I/O wait), the entry of every recursive function (section 9.7), and the back edge of every loop, so a deep recursion is cancelled too. It then unwinds as `return` would: what it holds is dropped, its copies of senders close, and the tasks it started are cancelled. Code between two cancellation points always runs to its end.
- **Deadlines.** A deadline is a `race` against `clock.after(d)`. Cancellation reaches every task below the cancelled one, so every call made inside a raced arm is under its deadline, with nothing passed down.

### 9.6 Values across tasks

- **No implicit sharing between tasks** (user, 2026-12-14). What a task is given (captured by `spawn` or sent on a channel) is one of:
  - **plain data**: a value holding no block (numbers, `Bool`, a record or tuple of them), copied with its words;
  - **a value whose blocks can cross**: a `Frozen[T]` or an `Arc[T]` (sections 10.4, 10.5), or an `Atomic`, a `Mutex` (section 10.8), a channel's end, a task handle or an actor's handle. Giving one makes one more holder and copies no block;
  - **an `Owned[T]` moved** (user, 2026-12-14): captured by a `spawn` or sent on a channel, written `move x`. Section 10.7's check proves it has one owner, and everything it reaches is owned too, so the whole value changes task with no other holder and no copy.
  - **a fresh argument of a spawned call** (user, 2026-12-14): in `spawn f(a, b)` and in a `race` arm `f(a, b)`, an argument written `x.copy()`, or a call given only values that cross, gives a value nothing else holds. The spawner evaluates it before the task starts and moves it in; the task holds it alone. Any other argument is read by the task, so it must cross. Law `spawned_argument_moves` (core.memory). Example: `spawn part_object(plan: shared_plan, object_path: path.copy())`.
  - **a variable moved into a scope** (user, 2026-12-16): see "Moved into a scope" below.
  - **a function value whose captures cross** (user, 2026-12-14): a named function always crosses; a lambda crosses when everything it captures crosses, which `check` decides where the lambda is made, refusing one that captures a value that can't, with the same fixes. Law `function_value_crosses` (core.memory).

  A plain counted value never crosses implicitly, not even at its last use. **A task's result is exempt** (user, 2026-12-14): `await` hands it over with the task's heap, or compacted (section 10.5), whatever its type, since the ended task holds nothing and the result has one holder. Anything else is refused by `check`, with an error naming the value, its type and the fixes: `.copy()`, `Frozen[T]` (section 10.4), `Arc[T]` (`arc { … }`), a `Mutex`, or an actor. A copy of a value holding blocks is never made implicitly: `x.copy()` is the one way. It is a deep copy in the running heap, each block once however often the value reaches it (core.memory's `copied`, for a type with no `copy` of its own; law `copy_is_same`), and `strata run --copies` reports each.
- **Moved into a scope** (user, 2026-12-16). `scope move a, b { … }` hands the plain counted variables `a` and `b` to the scope until its closing brace. Inside it they are read-only, for the body as for its tasks, and any number of `spawn`s in that scope may capture them. No freeze, no `arc`, no copy: each task reads the parent's blocks where they are.

```strata
scope move program, index {
  for part in parts(program) {
    spawn lower_part(program, index, part)   // read in place: no freeze, no arc, no count change
  }
}                                            // joined; program and index are the parent's again
```

  - **Nothing keeps a part.** `check` refuses a use that writes a moved variable (`mut x`, an assignment), and one that keeps it or anything holding one of its blocks: storing it in a value or a place that outlives the call it is given to, returning it, sending it, capturing it in a task or lambda beyond that call, `move` of it, or giving it to a call that keeps it (section 10.7's kept parameters, the same check; a call through a function value, a contract or a type parameter keeps each argument). A task that wants a piece to keep writes `.copy()`. The error names the variable, the use and the fix.
  - **No count changes.** Two threads must never change one plain count (section 10.1). A moved value's blocks are counted by no task in the scope: the scope's tasks call lent copies of the functions they give a moved value (section 10.1, "Lent copies"), and the task's own captures of moved variables get no count operation. A task or lent copy that would still count a moved value (it gives one to a call that keeps it, or holds one in a value it makes) is an error at build naming it.
  - **Release.** The variables are the parent's again at the closing brace, once every task of the scope has ended, unchanged. Laws `scope_moved_unchanged` and `scope_moved_counts_kept` (core.memory), stated over the run model: they are facts about every task of the scope at once, which `verify` can't see from one function, so the checks above are their proof, as for `owned_is_deep` (section 10.7).
  - Options weighed (user, 2026-12-16): a new `lend` keyword (rejected: `move` already names handing a value on); an explicit move-back binding at the brace, `program = scope move program { … }` (rejected: the value never changes, so release is implicit); refusing reads in the body (rejected: reads are as safe there as in the tasks). Writes by tasks to disjoint parts are "Split among a scope's tasks" below.
- **Split among a scope's tasks** (user, 2026-12-16; IDEAS.md "Proven disjoint writes across tasks"). Several `spawn`s of one `scope` may each take the same variable `mut` as a whole argument of the spawned call, when their footprints (section 2, "Footprints"), with the arguments put in, are proven apart. No copy is made and no lock is taken: each task is given the address of the variable where the spawner holds it, and writes its own part there.

```strata
scope {
  spawn settle_types(mut world)                                         // modifies world.types
  spawn settle_names(mut world)                                         // modifies world.names
}
count := world.modules.len()                                            // read before: the scope's tasks hold world
scope {
  for i in 0..count { spawn walk_module(mut world, i) }                 // modifies world.modules[i]
}
```

  - **The spawner is locked out.** `check` refuses any other use of the variable in the scope, before or after the spawns, by the body or by another task, until the closing brace.
  - **Reads stay in the footprint.** The callee's body may use its `mut` parameter only through places that extend those its `modifies` clauses name: a read of another part could meet another task's write. The fields are the same; an index is written alike, or proven to be the item named or inside the range named (`xs[at]` for `at in a..b`, `xs[n * i + offset]` for `offset in 0..n`). `verify` states this as an obligation of the spawn, "within its footprint", with the call's arguments, the callee's `requires` and the ranges of the `for`s around each use as facts; any other local of the body is unknown. The proof reads the callee's body, so a change of the body makes it anew. A range of a list written whole (`xs[a..b] = v`) is refused: it makes the list anew; a task writes the items one by one.
  - **Apart.** For every two tasks of the scope, and for two passes with different values of the variable of each `for` around a spawn inside the scope, `verify` states that each path of one footprint is apart from each path of the other (section 2: fields that part, items or ranges that share none), the loop's variable in its range. Disjointness is of memory: items and fields narrower than a byte share words.
  - **The build refuses an unproven split**, as it keeps a check it can't leave out: a spawn whose obligations `strata.proofs` doesn't hold as proven is an error at build, which suggests splitting at word boundaries for items narrower than a byte, a record type with `align N` (whose items each take their own line, so split at any index), or a `Mutex`.
  - **Counts.** No count of a block above the footprints changes: the tasks are given an address, counted by no one, and their callees stay within their footprints. The blocks above a footprint, down to the first list indexed, are made held once by the spawner before the task starts, and a function with a `modifies` clause writes the word that holds such a block only when it copies the block: a word several tasks read is never written. A task's write lets go of the block it replaces, whose count is its part's alone only when no other part reaches it: a write that lets go of a block reachable from outside its part is refused unless the block is proven held once. No count is made atomic for the split. Until that proof is built, a build with checks walks each part of a task's footprint at the task's start, a range item by item (its type's copy routine in `WALK_HELD_ONCE`, `core.pages`), and stops the program when a block the part holds, or one between the first index and the part, has another holder that counts it plainly; in the part, cells, atomically counted, static and frozen blocks are left as they are (user, 2026-12-17). A part of a type with no counted block is not walked. Measured on `examples/run/scope_split` (65 tasks, parts of up to 64 texts): 27.14 M instructions without the walk, 27.76 M with it.
  - **Heaps.** A split task allocates in its own heap, and a block it makes may stay in the variable after it ends: its heap's pages go to the spawner's heap when the scope ends (`strata_heap_adopt`), as an awaited task's do with its result. A block of the spawner's heap the task lets go of goes on its page's list of blocks freed by others.
  - **Growth.** A footprint through an index keeps the list's length (section 2), so no task moves a list another task writes into.
  - Options weighed (user, 2026-12-16): read footprints (`reads p.f`) declared beside `modifies` (set aside: inferred from the body, a task's reads can't widen unseen either, since the callee's footprint bounds them); a lock per part (kept for footprints that may meet: `[]Mutex[T]`); atomic counts for blocks shared by two parts (rejected: every write would pay).
- **Generic code** (user, 2026-12-14). A type parameter crosses only when it is bound by core's `Crosses`: `fn actor[S, R: Crosses](…)`. A channel made, a value sent, or a value captured by a task in generic code needs that bound on each type parameter it names. `Crosses` has no impls: at each instance the crossing check above decides whether the type argument meets it, and `check` refuses one that doesn't. This is why `std.actor`'s requests and replies are `Crosses`.
- No object but an `Atomic`'s or a `Mutex`'s cell is counted by two threads at once, so no other count is atomic: a block of a `Mutex`'s heap is counted by one thread at a time, the one holding its lock (section 10.8).
- Mutable state between tasks is an actor's, or a `Mutex[T]`'s or an `Atomic[T]`'s (section 10.8). An actor: one task owns the state and serves requests that arrive on a channel, one at a time, so no change is lost. Read-mostly state is published as frozen snapshots (section 10).
- Within one task, several places that must see each other's changes to one thing hold a `Ref[T]` (section 10.6, built late). It is about references, not concurrency: a `Ref` can't be sent or captured by `spawn`.
- std's `actor(initial, update)` makes an actor's two parts: a handle holding the sender (with `send`, and `ask` for requests carrying a `Reply`), and a server holding the receiver, the state and `update`. The caller starts the server:

```strata
scope {
  (counter, server) := actor(
    initial: 0,
    update: (count, request) -> match request {
      Add(n) => count + n,
      Get(reply) => {
        reply.send(count)
        count
      },
    },
  )
  spawn server.run()
  counter.send(Add(3)) except {}
  total := counter.ask(Get) or 0
  counter.close()
}
```

`server.run()` loops over the requests and ends when every copy of the handle is closed, giving back the final state. The handle's `send` gives `Result[(), NoReceiver]`, as a sender's does: `Err(NoReceiver)` once the server has ended. `ask` gives `Option[T]`: `None` once the server has ended, or when it drops the `Reply` unanswered. `counter.ask(Get)` passes the constructor `Get` as a function, `(Reply[s64]) -> Request` (section 6.4).

### 9.7 Scheduling and deadlocks

- Tasks are scheduled by the runtime (sections 9.8 to 9.14), not the operating system. The runtime runs one carrier thread per core. A task runs on one carrier for its whole life and never moves to another; which carrier is the runtime's choice. So no object is counted by two threads, and counts stay plain.
- **Time slices.** The back edge of every loop, and the entry of every recursive function (one that lies on a cycle of calls, a call through a function value counting as a call of any function whose value is taken), check whether the task has used up its time slice while other tasks on its carrier are ready; if so, it yields. Other function entries have no check. The check is a test of a thread-local flag. Code between two checks runs for a bounded time: a function body without its loops' back edges runs once through, and the functions with no check at their entry call each other without a cycle, so to a bounded depth. A program that starts no task (no `spawn` or `race` reachable from `main`, a function being reachable when reachable code calls it or takes its value) has no checks at all: its one task has nothing to yield to and nothing can cancel it (user, 2026-12-10). Preemption by signals, as Go does, may come later; it is not planned. Nothing about the order of tasks is promised beyond what channels, `await` and `scope` give.
- **Foreign calls.** A call of an `extern c` function runs in place, on the task's carrier, at the cost of a plain call. A C library that keeps state per thread keeps it, since a task's carrier never changes.
- A function declared `extern c blocking fn` may wait (I/O, a sleep, a lock). Its calls run on a helper thread while the task is parked, so the carrier's other tasks go on. Such a call costs microseconds, can't be cancelled midway (a cancelled task stops when it returns), copies a `String` result back, and may run on a different helper thread each time.
- A call that waits but isn't marked `blocking` holds its carrier: the carrier's other tasks wait until it returns.
- Core's own `extern c` declarations, the runtime's (section 11.1), are not `blocking`.
- A C library that both waits and keeps state per thread is served by a task spawned `on: OwnThread`, which has a thread to itself (section 9.9).
- Under `strata test`, tasks run on a scheduler seeded per test, whose time slice is a fixed number of checks (back edges and recursive functions' entries), not a time, so a busy task still yields and the order depends only on the seed. A failing order is reported with its seed, and the seed replays it.
- **A deadlock is a panic.** When every task is waiting and no wait can end on its own, the program stops and reports what each task waits on and where, with the number of sender copies each waited-on channel has left (and, in a test, the seed). A wait on a real timer, a socket, a file or a foreign call ends on its own; a wait on a channel, a task or a `VirtualClock` doesn't.
- Time comes from a `Clock` capability (section 6). With `VirtualClock`, sleeps and `after` arms end in deadline order, each once everything else is waiting, so a test of timers takes no real time.

### 9.8 Carriers and runs

The numbers in sections 9.8 to 9.13 (8 helper threads, a 10 ms ticker, 256 kept stacks, round-trip times) are the reference runtime's defaults and measurements, not rules.

The runtime is the part of a program that runs tasks and waits. It is C (`runtime/`), declared to Strata by `extern c` in core's `runtime` module (section 11.1).

- A **carrier** is an OS thread that runs tasks. The runtime starts one per core. Each carrier has a ready list, a run-next slot (a task woken by the running one goes next), a timer heap and a readiness poller (kqueue on macOS, epoll on Linux).
- A **run** is a program, or one test under `strata test`. It holds its tasks, scopes, waiters and, under a `VirtualClock`, its virtual time.
- A task stays on one carrier for its whole life (section 9.7). A thread's own state, the allocator's lists and a C library's per-thread state included, is therefore the task's for as long as it runs.
- A **ticker** thread looks at every carrier each 10 ms. It flags a carrier that has run one task since its last look while another is ready there, or that has a timer due. The flag is the thread-local word that the checks at loop back edges and recursive functions' entries read (section 9.7).

### 9.9 Where a task runs

```strata
scope {
  parts := chunks(items, count: carrier_count())
  tasks := [spawn(on: Carrier(i)) part.map(transform) for (i, part) in parts.enumerate()]
  await tasks
}
```

- `spawn(on: p) e` places the task by `p`, a `Placement` from core's `task` module:

```strata
type Placement =
  | Anywhere
  | Here
  | Carrier(Natural)
  | OwnThread
```

- `Anywhere`, the default: the carrier with the fewest tasks living on it (ready, running or parked) when the task starts, the spawner's own on a tie. A carrier not started yet has none.
- `Here`: the spawner's carrier. Tasks that mostly talk to each other ask for it: a round trip between two tasks on one carrier costs about 0.2 µs, between two carriers 9 to 13 µs on macOS under load (about 4 µs on a quiet machine, up to 160 µs in a Linux VM). A task that answers one request and ends, such as std.http's handler, is spawned `Here`.
- `Carrier(i)`: carrier `i` modulo `carrier_count()`, the number of carriers. `Carrier(0)` is the program's main thread. `map_parallel` cuts its list into `carrier_count()` parts and places part `i` on carrier `i`.
- `OwnThread`: a new OS thread that runs only this task. Every call the task makes runs in place on that thread, `blocking` ones included (section 9.13). It is for a C library that both waits and keeps state per thread, such as an embedded interpreter: an actor serving it is spawned `on: OwnThread`. Such a task costs a thread. A `Here` spawn from an `OwnThread` task is placed as `Anywhere`.
- The options combine (`spawn(on: Here, stack: mebibytes(1))`), and `supervised spawn(on: p) e` takes them too.
- Once placed, a task never moves. Under `strata test`, every task runs on the test's one carrier, so that the seed alone decides the order (section 9.7), except an `OwnThread` task, which keeps its thread: what it receives and sends crosses the carrier in the order the seed gives.

### 9.10 Stacks

- A task's stack is reserved with `mmap` and a guard page below it. Pages are committed only when touched, so an idle task costs one page (16 KB on Apple silicon) and about 1 KB of records.
- Its size is the program's (`task_stack` under `[run]` in `strata.toml`, in bytes or as `"8 MiB"`, 8 MiB by default; the environment variable `STRATA_TASK_STACK` overrides it) or the spawn's (`spawn(stack: mebibytes(64))`). It costs address space, and memory only as deep as the task goes. It never grows or moves: frames can't be moved while C may hold pointers into them.
- A touch of the guard page is a stack overflow: the signal is taken on the carrier's own signal stack and becomes a panic of the task (section 9.2).
- Up to 256 freed stacks are kept per carrier for reuse.
- Switching tasks saves and restores the registers a call must keep: a short assembly routine per architecture. On x86-64 it also saves MXCSR and the x87 control word, which the System V ABI makes callee-saved. It doesn't use `ucontext`. Only stacks of the program's size are kept for reuse.

### 9.11 Waiting

Every wait in a program is a **park**, and every wake is an **unpark** of one task. Core's `runtime` module declares the two, and nothing else in the runtime waits.

- `park(locks, deadline)` parks the running task. It lets the given locks go once the task is parked and takes them back before it returns. A waker takes the same lock, so no wake is lost between the check and the park.
- An unpark that arrives while the task still runs is kept, and the task's next park returns at once. Every wait looks again after it wakes.
- **Ways to unpark.** A channel operation, a task's end and a scope's end unpark their waiters. So do the runtime's own sources:
  - timers (a sleep, a `clock.after` arm);
  - descriptors, through the carrier's poller (sockets, pipes, standard input);
  - helper calls (section 9.13).

  A new kind of wait, such as a file watcher or a process's exit, is a new way to unpark, never a new way to wait.
- **Targeted wakes.** A channel keeps a queue of tasks waiting to receive and one of tasks waiting to send. It wakes one receiver per value; a receiver that leaves without the value wakes the next. A task keeps a queue of the tasks awaiting it. Nothing wakes every waiter.
- A `select` waits in each of its channels' queues at once and is woken once: the first wake marks it, and later ones pass it by. The mark is cleared at each park.

### 9.12 Locks and the order at a task's end

- There is no global lock. Three kinds of lock cover what tasks share:
  - each **carrier** has one for its ready list, run-next slot, timers and its tasks' states. Another thread takes it only to unpark one of those tasks;
  - each **channel** has one for its buffer, queues and counts;
  - each **run** has one for its tasks, scopes, waiters and virtual time.
- Locks are always taken in this order: channels (by address), then the run, then the carrier. A `select` takes its channels' locks in address order, then the run's.
- **Deadlocks.** A run counts its tasks that aren't in a counted wait (section 9.7: a wait on a channel, a task or a `VirtualClock`). The count changes only at a park and an unpark. A park that would take it to zero looks for a stuck run: it advances the virtual clock, or reports the deadlock (section 9.7), or parks after all. A task's end looks too. No wait walks the run's list of waiters.
- **The order at a task's end.** A task gives back its memory (its allocator lists and tallies) before it marks itself done under its run's lock. Marking it done is where any other task first sees its end. A helper thread marks its call done and unparks the task under the task's carrier's lock, so the task can't end before the wake. A task's records are freed only by its own carrier.

### 9.13 Helper threads and blocking calls

- Up to 8 helper threads run calls that wait in the operating system: file reads and writes, `getaddrinfo`, and every `extern c blocking fn` call. The task is parked meanwhile, and the carrier runs its other tasks.
- For a `blocking` call, the arguments are stored in a block in the caller's frame and the helper calls the function with them. A `String` or `CString` result is copied on the helper, because C may give a buffer its thread reuses. The helper's `errno` after the call is the caller's when it resumes (`__error()` reads it).
- A blocking call can't be cancelled midway: a cancelled task stops when the call returns.
- In an `OwnThread` task, a `blocking` call runs in place, since nothing else waits on that thread.
- **Stalls.** A call that waits without being marked `blocking` holds its carrier. `strata run --stalls` reports every call that held its carrier past a time slice, with its place and its time. A stall is a time-slice request still pending one look of the ticker later, measured from the request in 10 ms steps. Its place is the carrier's call stack when the stall is first seen, with the task's spawn site. A call that waits while nothing else waits on its carrier isn't a stall. A built program reports stalls under `STRATA_STALLS=1`.

### 9.14 Platforms

- macOS on arm64: kqueue, the arm64 switch routine, helper threads.
- Linux on arm64 and x86-64: an epoll poller woken through an eventfd, and the x86-64 switch routine.
- Nothing in this section changes with the platform except these two parts.

### 9.15 Nodes

Section 3 lists the nodes: `Scope`, `Spawn`, `Await`, `Select` and `Race` among the expressions, and `SelectArm` and `RaceArm`. Section 4 gives their tags.

### 9.16 Laws

Sketched. Those marked *checked* are proven on the checker's code; the others are about running programs, proven against section 7's model. The runtime's own laws (waking, lock order, the order at a task's end) are about C code: they are tested, by fuzzing and by the seeded scheduler's runs, until the runtime is written in Strata.

```strata
// checked: a task's handle never leaves its scope
law handles_stay_in_scope(d: Definition, h: NodeIndex)
  requires is_task_handle(d, h)
  holds !escapes_scope(d, h)

// checked: on every path out of a block holding a sender, the sender is closed, returned or given to a task
law close_duty_met(d: Definition, block: NodeIndex, path: Path)
  requires holds_sender(d, block) && exits(path, block)
  holds closes(path) || returns_it(path) || gives_to_task(path)

// between two checks of a task that may yield, it runs a bounded number of steps: no cycle of calls and no loop avoids a check
law checks_bound_slices(run: Run, t: TaskId, i: Int)
  requires starts_tasks(program_of(run))
  holds steps_to_next_check(run, t, i) <= unchecked_bound(program_of(run))

// a program that starts no task has one task, which never yields to another and is never cancelled
law lone_task_unchecked(run: Run)
  requires !starts_tasks(program_of(run))
  holds tasks_of_run(run).len() == 1

// a scope ends only after every task spawned in it has ended
law scope_waits(run: Run, s: ScopeId)
  requires ended(run, s)
  holds tasks_of(run, s).all(t -> ended_before(run, t, s))

// recv gives None exactly when every copy of the sender is closed and nothing is left
law recv_none(run: Run, c: Channel, at: Time)
  holds (recv_at(run, c, at) == None) == (open_senders(run, c, at) == 0 && buffered(run, c, at) == 0)

// send gives an error exactly when no copy of the receiver is left
law send_no_receiver(run: Run, c: Channel, at: Time)
  holds (send_at(run, c, at) is Err) == (receivers(run, c, at) == 0)

// checked: no message holds a Sender, Reply excepted
law no_sender_in_messages(d: Definition, send: NodeIndex)
  requires is_send(d, send)
  holds !holds_sender_type(sent_type(d, send)) || is_reply(sent_type(d, send))

// the values one sender sends are received in the order it sent them
law per_sender_order(run: Run, c: Channel, a: Message, b: Message)
  requires same_sender(a, b) && sent_before(run, a, b) && received(run, a) && received(run, b)
  holds received_before(run, a, b)

// a select carries out exactly one arm's operation
law select_one(run: Run, s: SelectId)
  requires ended(run, s)
  holds count(operations_done(run, s)) == 1

// a race runs its winner's body only after every loser has stopped
law race_waits(run: Run, r: RaceId)
  holds losers(run, r).all(l -> stopped_before(run, l, body_start(run, r)))

// a task runs on one carrier for its whole life
law task_stays(run: Run, t: TaskId, a: Time, b: Time)
  holds carrier_at(run, t, a) == carrier_at(run, t, b)

// no object is counted by two carriers
law one_counter(run: Run, o: Object, a: Time, b: Time)
  holds counting_carrier(run, o, a) == counting_carrier(run, o, b)

// a cancelled task does no work past its next cancellation point
law cancellation_prompt(run: Run, t: TaskId)
  requires cancelled(run, t)
  holds work_after(run, t, next_point(run, t)) == []

// when every task waits on something that can't end by itself, the program panics with the report
law deadlock_reported(run: Run, at: Time)
  requires all_wait_forever(run, at)
  holds panics_with_report(run, at)

// a test run with one seed gives one order of tasks
// for a test with no blocking call, no OwnThread task and no real I/O but its temporary folder
law seed_replays(test_case: Test where replayable(it), seed: u64)
  holds schedule(run_test(test_case, seed)) == schedule(run_test(test_case, seed))

// a task placed on a carrier runs there for its whole life
law placement_kept(run: Run, t: TaskId, c: u32, at: Time)
  requires placed(run, t) == Carrier(c)
  holds carrier_at(run, t, at) == c % carrier_count()

// an OwnThread task shares its thread with no other task
law own_thread_alone(run: Run, t: TaskId where placed(run, it) == OwnThread, u: TaskId, at: Time)
  requires u != t
  holds thread_at(run, u, at) != thread_at(run, t, at)

// no wake is lost: a task parked on an object that is then unparked runs again
law no_lost_wake(run: Run, t: TaskId, at: Time)
  requires parked(run, t, at) && unparked_after(run, t, at)
  holds runs_after(run, t, at)

// locks are taken in the one order: channels by address, then the run, then the carrier
law lock_order(run: Run, carrier_thread: Thread, a: Lock, b: Lock, at: Time)
  requires holds_lock(run, carrier_thread, a, at) && takes_lock(run, carrier_thread, b, at)
  holds lock_rank(a) < lock_rank(b)

// a task's memory is given back before any other task can see its end
law end_after_memory(run: Run, t: TaskId)
  requires ended(run, t)
  holds memory_returned_before(run, t, end_visible(run, t))

// a blocking call never holds its carrier
law blocking_frees_carrier(run: Run, call: CallId where is_blocking(it))
  requires placed(run, task_of(call)) != OwnThread
  holds during(run, call).all(at -> parked(run, task_of(call), at))
```

## 10. Memory

How values are held in memory. None of it changes what a program computes (section 7): values never change and have no identity, so whether memory is shared or copied can't be observed. It changes only how much memory and time a program takes.

### 10.1 Counting

- A value is held in place, at its own size (section 10.2). A value goes to a block on the heap only when it is of a recursive type, above a size limit, a `Ref` or `Shared` value, sent to another task, or captured by a closure that outlives its frame. Each block holds a count of the places holding it, and is freed when the count reaches zero.
- A block's header is one word (user, 2026-12-13). Its high 32 bits are the count, a signed 32-bit number, so -1 (never counted), -2 (freed), the cell mark and the counts of atomically counted blocks (below the cell mark, section 10.5) are counts below 0. Its low 32 bits hold the size in words (bits 0 to 15), the arena depth (bits 16 to 23) and the marks: held twice (bit 24), placed (bit 25), frozen (bit 26), surveyed (bit 27), bit 28 kept for blocks freed through an allocator's own free, and aligned (bit 29, section 10.2). A block of 65534 words or more has size field 65535 and its exact size in one more word before the header. A count does not spill: 32 bits leave room for every count a program holds, and a byte count with a spill word was rejected because a block cannot gain a word before itself once it is made. Copies take the exact size. An `Owned` block, which is known never to be counted where the program is compiled, will have no header: its page's kind says so. It is built once programs use `Owned` (user, 2026-12-10). Other blocks never counted (a frozen value, a block in an arena, a static block) keep their count word: they flow through generic code, whose every count operation reads it, so dropping it would cost a page lookup on every count operation. Counts move to a 1-byte side array only if measured to be faster (user, 2026-12-10).
- No block but a cell (an `Atomic`'s or a `Mutex`'s, section 10.8) is counted by two threads at once (section 9): every other count is plain, never atomic. A block of a `Mutex`'s heap is counted by whichever thread holds the lock, and the lock orders them (user, 2026-12-12). A cell's count word is a mark, `CELL`, and its holders are a word of its own, changed with atomic adds; the count operations' fast path never sees the mark (it is below 0), so other blocks pay nothing for it (user, 2026-12-12).
- A block whose type holds no counted word is freed by its release routine directly when its count is 1: the routine calls no other routine, so it keeps no depth of releases under way (2026-12-10).
- Memory is never zeroed in bulk (user, 2026-12-12): the allocator writes a block's header only, on allocation as on reuse, small or large, and nothing is written on free. A block's other words are stored before they are read: its builder stores every field before anything can read or drop it, and a type that needs words of a known value writes them itself (a hash table its empty slots, a cell its element count and room). `STRATA_POISON=1` writes a word that is no value in each new block's words, so a word read before it is stored shows.
- **Kept until exit** (user, 2026-12-15). core.memory's `kept_until_exit(x)` gives `x` one holder that is never let go of: `x` is never freed and the process gives its memory back when it exits. It is for a large value a program has done with just before it ends, whose release would only cost time (the compiler keeps its lowering state so).
- A parameter is borrowed by default: a function that only reads it doesn't change its count. The compiler infers which parameters a function keeps.
- **Lent copies** (user, 2026-12-16). A function a task of a `scope move` gives a value reached from a moved variable (section 9.6) gets a second copy, `F$lent`, which calls the lent copies of the functions it gives a value reached from such a parameter in turn. The copies are counted by the ordinary rule, and the build refuses a task or lent copy that counts a value reached from a moved variable or a parameter given one (`values_counting_moved`). Code without `scope move` has no copies and gives the same LLVM. A stricter rule was weighed: a parameter from which a function reaches a value it gives a holder of its own is kept. Everywhere it was measured at 35% more instructions for the compiler's own build (getters and builders of values from fields then keep their parameter); in the copies alone it refuses the same programs as the check, since a kept moved value is counted by the caller, so it is not built.
- A block held in one place only is changed in place by an update (`mut xs.push(x)`, `p.x = 1`), not copied. The compiler proves "held once" where it can, and tests the count where it can't.
- **A `mut` array parameter** (user, 2026-12-14). A function that writes elements through a `mut` parameter of type `[..]T` (or `[n]T` held in a block) and shares it with nothing makes it unshared once, on entry: core's `unshare_parameter`, a copy into a buffer of its own when the array or its buffer has another holder. Each `xs[i] = v` (and `xs.put(i, v)`, a key of any integer type) through it then is core's `put_in_place`, and each `xs[c] = v` of a chunk (section 12.13) core's `chunk_stored`: stores with no test of counts, where core's `put_at` and the chunk `set` test both counts before every store. Lowering works out, per function (`unshared_group`), a group: the `mut` array parameters and the variables moved from them. A member is shared with nothing when each use of it in the body and the contracts is one of: the receiver of one of core's array reads and writes (`at`, `set`, `len`, `element`, `put`); a `mut` argument of a function whose own group keeps that parameter (the callee's body is read, not trusted, so it shares it with nothing either and its writes after the call stay unchecked; a call that reaches the function being worked out again counts as sharing); a move `x = y` or `x := y` between two members after which `y` is written before it is read again (the next statement is `y = …`, or `y` is bound in the block and never read after: `spare := a; a = b; b = spare` qualifies). Any other use (an assignment of something else, a field, list or closure holding it, a return, an argument by value, `old xs`, a call through a function value or a contract) takes the member out of the group, and with it the members it moves to or from. A parameter is unshared on entry when it stays in the group and the routine writes through a member. Where the fact travels was decided among three options: (1) the caller unshares each `mut` array argument and the callee's parameter carries a flag saying so, which every call through a function value, a contract or a foreign caller would have to honour too, so the flag is a promise the callee cannot check; (2) a core write method that lowering picks at each write, with the unsharing in the caller, which has the same gap; (3) the unsharing in the callee's own entry, with the writes it covers chosen in the same function. Option 3 is built: the fact is made and used inside one routine, so it holds whoever calls it, and a function that never writes through the parameter never copies it. Example: `examples/run/mut_array_parameters`.
- **Sticky growth** (user, 2026-12-10; built 2026-12-13). A value grown in place (a list's `push`, a dict's `insert`, a `TextBuilder`'s `append`) gets its new block from the heap that owns its old block, found from the old block's page: a value made in a pool stays in the pool when it grows outside its block `p { … }`. This holds for a block held once, counted plainly, in one of the running task's heaps (its own, or a pool's). Any other growth (a block the running heap owns, a list with no block yet, an arena's block, a frozen or static block, which are copied rather than grown, a `Mutex`'s heap) allocates in the running heap as before, and an arena's destinations place it in the outer heap (section 10.3). A copy made because a block is held twice is a new value, in the running heap. Example: `examples/run/pool_growth`.
- **No cycles.** A value only ever holds values made before it, so no block reaches itself, and counting frees everything. `Ref[T]` keeps this at the writes that could break it: a `mutate` may store a strong `Ref` link only where it doesn't make a block reach itself, and a link that would close a loop must be a `Weak[T]` (section 10.6). A `Ref`'s block is freed like any other when its count reaches zero, and first cuts its `Weak` links.

### 10.2 Layout

- Machine integers and floats are held in registers, and in records and lists at their own size: a field of type `u3` takes 3 bits, packed with the fields next to it, a `[]u3` 3 bits an item and a `[]bf16` 2 bytes an item. A `Bool` is a `u1`: 1 bit in a record and in a list, a byte in an array; a field of type `bf16` takes 16 bits of a record word, packed as a narrow integer is. `Int` is a word when small, a block when large.
- A record's fields narrower than a word are packed into words (user, 2026-12-13): each, in the order the record declares them, goes into the first word of narrow fields before it with room for it, else starts a word; a field never straddles two words, so it is read with one load, a shift and a mask, and written with load, mask, or, store. Fields of a word or more take whole words. A field's place depends only on the fields before it, so a sum's shared fields sit alike in every member. This first fit takes the fewest words for most records (`{ a: u33, b: u33, c: u31, d: s31 }` takes two); exact bin packing could save a word on some orders, at the price of the prefix rule, and isn't done.
- Records, `Option`, tuples and `[n]T` are held in place, at their own size: in registers, in their frame, or inline in what holds them, with no block of their own (user, 2026-12-10). A recursive type is broken by a buffer: the recursive field is the one held in a block. An `Option` of a block is a pointer that may be null.
- In the dev profile (section 14.5) a generic body is shared by every type of the same shape, so a value it holds may be boxed where its exact layout isn't known. The release profile compiles one copy per exact layout, so values sit in place everywhere.
- In the dev profile today (user, 2026-12-11), an `Option` of one plain word that holds no counted value (an integer, a float, a one-word record of them) is held in place as two words, its tag and its value; `None` is its tag and a zero word. A list, and so a `Dict` or a `Set`, holds such an option as an item in place, at two words an item: a shared list body is shared per item width. A function takes and gives it in two words, a closure too. A tuple holds it in place among its elements, and a sum's member holds it in its block, as a payload or a field, so `Option[Option[s64]]` and `Result[s64?, E]` are one block, not two (user, 2026-12-13). Held by any other generic type or by C, that option is boxed in the whole program. An option of a block is a pointer that may be null; any other option is a block.
- **A `distinct` type is held as its underlying type** (user, 2026-12-17). A value of `distinct type D = U` has exactly `U`'s representation, in MIR, in LLVM and in native code: no tag and no block of its own, for every `U` (a scalar, a record, a sum, a list). `D(u)` and `d.value` are no-ops. Distinctness is the type checker's alone: `D` and `U` differ only in which impls and conversions the checker allows (section 6.4). The law: `D(u).value == u` for every `u`, and a `D` reads back the same words as its `U`. So a sum can't list a distinct type as a member (its values have no tag that tells them from `U`'s): `check` refuses it, and the sum writes a member that holds it, `OfMeters(Meters)`. Core's `usize`, which the number sums list, is the one exception (section 12).
- **When a record is held in place** in the dev profile today (user, 2026-12-13). A record is held in place, in its words, when all of these hold: it is a named record of the program (not core's, whose records the runtime reads as blocks) and not recursive; each field is a plain scalar, an option held in place, a record held in place (at most four records deep), or one word that may hold a counted block; its fields pack into at most 8 words (the packing above), of which at most one is counted: each copy of the record counts each counted word, where a block is counted once (limits of 1 to 4 measured on a cold build of the compiler: one ran the fewest instructions and made the fewest blocks). Such a record is in registers and frames, inline in a record that holds it, among a tuple's elements, and in the block of a sum's member as its payload or a field (`Option[R]`, `Result[R, E]`: one block, `R`'s words in it). It is held in place too as a list's item, in its words (user, 2026-12-17), and as a function value's parameter or result, in registers. It goes to a block of its own, in the whole program, when the program holds it as a whole sum member (`R` listed in a sum), as a contract value, as the value a task or an arena gives, or across C. Each of those is removed in a later step. Dicts, sets and closures hold it in its words.
- **When a sum is held in place** in the dev profile today (user, 2026-12-17). A value of such a sum is its tag, then its member's contents as the member's block would hold them, in as many words as its widest member needs; the words a member doesn't use are zero. A sum is held so when all of these hold: it is a named sum of the program, with no type parameter, not `distinct` and with no `align`, or a sum a type function makes whose members are all made (section 6.7), such as `flat.View`; each member is an atom or a member written in it, at least one with contents that need a block; in a sum the program declares, no member holds more than one counted word (a made sum's members may hold more: Flat's `View` must stay in place); no member holds a sum held in place, so not the sum itself either; and it takes at most 6 words, the tag included. It has no count of its own: one more or one fewer holder switches on the tag and counts that member's counted words. Lists, dicts, sets, the program's own generic types, closures and tasks' captures hold it in its words, and an `Option` of it is the same words, `None` a tag of its own. It goes to blocks, in the whole program, when the program holds it as a contract value, as the value a task or an arena gives, in a generic type of core other than those above, or across C.
- A value of a sum's member carries its member's tag, whatever type it is seen as: a `Circle` is a `Shape` with no conversion, so `List[Circle]` is a `List[Shape]` as it is. A sum with a member that has no tag of its own (`s64 | Missing`) stores a tag beside the value, so a `List[s64]` given as a `List[s64 | Missing]` is converted, a copy `--copies` shows. Only a contract used as a type pairs a value with a method table (section 6.2).
- **A list is one block** (user, 2026-12-13; trial): its block header word (section 10.1), then its length, its room, and its items. A list value is the block's address, one word in any profile, so a shared generic body holds it as it holds any block. The list of no items, `[]`, is no block: the null word. A list has one count and one length. A change (`push`, `pop`, `put`, `append`) writes where it is when the block is held once (section 10.1) and the running task owns it, growing it into a new block beside the old one when it is full; otherwise it first copies the whole block, every item getting one more holder, and the copy is the list's. So two lists never share a block's free end: `ys := xs; mut ys.push(x)` while `xs` lives copies `xs`'s block. Part of a list is a list (`slice`); an array is a block too (section 12.6).
- **How an option is held without a block** (user, 2026-12-16). `Some(x)` makes no block when `x` is of: a type whose values are always blocks (a text, a named record or tuple held in a block), held as `x`'s pointer; a sum of atoms only, or one atom, held in the option's word with its tag, the atom's tag as its contents; a named sum, generic or not, not an option, whose members are each written in it as a member or an atom (no union of another type), none of them `None`, held as `x`'s word itself; this is decided from the sum's definition alone, so `Some(Ok(1))` and `Some` of a `Result[s64, String]` are held alike. A member written as a type (`Some(Red)`, `Some(Ok(1))`) is held as its sum is. In each, `None` is its own atom's tag, which no value of `x` is: atom tags are unique in a program and below the tag limit, a member held in a word is odd and above it, and a block's address is above it. The law: `Some(x)` and `x` read back the same word, and `Some(x) != None` for every `x`. An option of an option, and an option a union holds beside other members, keeps its `Some` in a block.
- A `List` holds its elements one after another, each at its item width (user, 2026-12-13): a machine integer of `N` bits, `N` below 64, in `N` bits, item `i` from bit `i·N` of the items on, so a `[]u3` takes 3 bits an item and a `[]u8` a byte; an option held in place, two words; a record held in place, its words (at most 8), its counted words counted where the list's block is copied, walked or let go of; any other value, a word. Items of 8, 16 or 32 bits lie on bytes and are read and written with one load or store of their size. Any other narrow item is read with one load of the word it starts in, and a second of the word it ends in, the same word unless it straddles two, then a shift and a mask; it is written with load, mask, or, store into each of those words. Both are without branches. Nothing is rounded up: the shift and mask cost a few instructions an access (measured in the PR). Arrays (`[n]T`, `[..]T`) keep rounding up to 1, 2, 4, 8 or 16 bytes, since C reads them (section 11.1). A shared list body is shared per item width and signedness. A `String` holds its UTF-8 bytes, and a `[]u8` made from one, or a `String` from a `[]u8`, is one copy of the bytes.
- A task's stack is reserved with a guard page and committed only as deep as the task goes (section 9.10). Values on it are freed when their frame ends.
- A `Ref[T]` handle points to a block holding a state word, the value and a pointer to its link block. A `Weak[T]` points to the link block, two words holding the `Ref` block's address, made at the first `weak()`, so a `Ref` that never gives one out has none. A snapshot is a counted read; `mutate` moves the value out and back.
- **Alignment** (user, 2026-12-16). A block may be asked to lie on an alignment, a power of two from 1 to 256 bytes: its address (the word after its header) is a multiple of it. Two forms:
  - On one allocation, an `align:` argument: `atomic(0, align: 128)` gives an `Atomic` whose cell has its cache lines to itself (Apple's cores have 128-byte lines), and `raw_words(words: n, align: 64)` raw memory for an allocator. The default is 8, a word.
  - On a record type, `align N` after its definition: `type Shard = { task: s64, total: s64 } align CACHE_LINE`. `N` is an expression evaluated while compiling (section 7.7), a literal or a constant such as core's `CACHE_LINE`; one whose value is no power of two from 1 to 256 is an error at the definition. Each value of the type is then a block of its own (never held in place), lying on `N` bytes, its slot rounded up to a multiple of `N`: so the items of a `[]Shard` each start on a line of their own and no two share one.
  - On a `distinct` type that is no record, `align N` with `N` at most a word (8 bytes), user 2026-12-16: `distinct type Flag = Bool align 1`, `distinct type Slot = u3 align 1`. Its values are held in place as before, but each takes at least `N` bytes and starts on a multiple of them: in a list, an array and a record field, a machine integer or a `Bool` (1 bit) is held as an integer of `max(its own bits, 8·N)` bits, so a `[]Slot` takes a byte an item rather than 3 bits; any other value (a float, a sum of atoms) a whole word. In a record, such a field starts on a multiple of its held width (`pack_aligned_slots`), other fields packing around it as before. It costs memory and buys separate writes: tasks can each write their own items. A non-`distinct` type takes no `align` (it is another name for its type, whose layout is fixed), and `N` above a word is refused: wrap the value in a record with `align`, each value then a block of its own.
  - **What a task may write without sharing** (the granularity proven disjoint writes use): an item narrower than a byte, of a list or a record, is written by load, mask, or, store of its whole word, so two items are apart only in different words. An item of a type with `align N` (`N` at most 8), and any 8, 16, 32 or 64-bit item of a list or an array, is written by a store of its own bytes: any two indices are apart. A record's narrow fields are written by load, mask, or, store of their word, aligned or not, so two fields are apart only in different words. A value of a record with `align N` is a block of its own on `N` bytes: apart from every other value, and with `align CACHE_LINE` on a cache line of its own.
  - Where `align` is written: after a type's definition only, never on a list's or an array's element type (`[]u3 align 1`). The layout then belongs to a named type, alike in every function that sees it; an unnamed aligned type would need rules of its own for when two types are the same, and a `[]u3` and a `[]u3 align 1` would be two types written almost alike.

  How it is built (`core.pages`): a small page's first slot starts at word 31, so its block starts 256 bytes into the page, and a run's block at word 32. A block's slot (header included) rounded up to a multiple of the alignment's words gets a size class whose stride is a multiple of them too (`aligned_class`), so every block of a page of that class lies on the alignment (`slot_block_aligned`, proven); a run's block lies on 256 bytes (`run_block_aligned`, proven). Alignment costs no new lists or page kinds: it is a choice of size class, at most `N` bytes less one of padding a block, and 128 bytes a page. The block's header gets bit 29, so a deep copy (a value sent to another task, or frozen) takes a slot of its class rather than packing it after the last; any other copy keeps its size and so its class. Under an allocator with no heap of its own the block is that allocator's memory and lies where its `allocate` puts it.

  Options considered: an `align` field on every allocation call of the runtime (rejected: an argument on the hot path of every block for a rare need); a header word holding the padding before an over-allocated block (rejected: every routine that finds a slot from its block would read it); pages of their own for aligned blocks (rejected: a list per alignment and class in every heap); a marker contract (`impl Aligned for Shard`, rejected: a number is not a contract). Measured on `examples/measure/false_sharing` (four tasks, a million adds each to their own `Atomic`): 31 to 33 ms with the cells one after another, 16 to 17 ms with `align: 128`.
- The layout is never visible to a program.

### 10.3 Arenas

```strata
mut scratch := arena()
for req in requests {
  page := scratch (req, routes) {
    rows := parse(req.body)
    render(routes, rows)
  }
  respond(page)
}
mut scratch.close()

summary := arena(size: mebibytes(8)) (report) { summarize(report) }
```

An arena is an allocator value (user, 2026-12-14), as a pool is: `arena()` gives a `core.allocator.Arena`, and its block is the allocator block form below, `a (inputs) { body }`. `arena` is no keyword. An arena's block is sealed (user, 2026-12-04): it names what it reads, writes nothing outside, counts nothing inside, and gives back one value.

- `arena(size: Bytes = <unbounded>)` is the one constructor (user, 2026-12-14). `mut a := arena()` makes an arena that grows as it needs: a heap of its own, inside the running task's heap, or inside the arena whose block runs. `arena(size: mebibytes(8))` makes a fixed one: its whole size is reserved up front, in one run of the region's pages taken at once, and an allocation past it panics. When `verify` proves the body allocates at most its size, the check is to be left out (not built). `mut a.close()` gives its pages back in one step, a duty as for any allocator.
- `a (x, y, …) { body }` runs its body under the arena; its value is the body's. A block that reads no variable leaves the list out: `a { body }`. `Arena` implements `Allocator` (counting `Uncounted`), `OwnHeap` and `SealedHeap`, the contract that makes its block sealed.
- **Reset at each block's end** (user, 2026-12-14). The block's value is built outside the arena (destinations, or the copy out), so what is left inside is dead when the block ends: `arena_left` resets the arena's pages (`heap_reset`), and the next block on the same arena takes them again. Its peak is that of its largest block, not of their sum. `close` gives the pages back. The law `reset_arena_is_empty` (next to `Arena`) states it: after a reset, the arena's heap holds no block and has taken no words.
- **No heap switch** (user, 2026-12-14). Every allocation of the body, and of the routines it calls or names, calls `Arena.allocate` directly, in the copies of those routines made for the allocator's type (`name|given:…`), as under any allocator with a heap of its own. `allocate` hands out blocks of the arena's pages, never counted; `free` does nothing; `close` gives back all pages at once. The running heap stays the task's. An allocation in code that is not copied for the allocator, a call through a closure value, goes to the task's own heap: correct, without the saving. `strata advise` reports those sites beside the arena copies (`backend.mir.advice`).
- **In:** the body sees only the variables named in its parentheses, read-only, and constants, `global`s (never changed once set) and functions. A `global mut` is read only when named among the inputs. They aren't copied: the caller holds them for the whole body, and their blocks are taken out of counting until it ends (`arena_inputs_start`), so the arena's blocks point to them without counting them.
- **Nothing out but the result.** The body can't assign an outer variable or a `global mut`, change a `Ref`, lock a `Mutex` or change an `Atomic`, send on a channel, or `spawn` a task that outlives it; `return`, `break` and `continue` can't leave it. The checker refuses each, naming it. So nothing outside ever points into the arena.
- **Destinations: the value is built where it goes** (user, 2026-12-12; built 2026-12-13). A block that reaches the body's value is made from the start in the arena's outer heap (the task's, or the enclosing arena's), not in the arena: the backend's pass `backend.mir.destinations` finds the allocations whose block reaches the value, and each routine the body calls whose result reaches it gets a placed copy (`name|placed`) that does the same. A placed block is never counted while the block runs and is listed on the arena's placed list; `strata_allocate_result` finds the arena through its task heap's word `HEAP_ARENA`, which `arena_entered` sets for the block. When the block ends (`arena_left`), a walk over the value counts its placed blocks in place, and the list frees the placed blocks the value doesn't reach. A block the pass can't follow to the value is made in the arena and copied out when the block ends, as a value read from an input is. This copy is kept as the fallback; `strata advise` reports each site with its reason (`backend.mir.advice.arena_copies`): a block read from an input, the result of a call through a value, or a block made by a routine the pass doesn't place.
- **No counting inside.** Blocks made in an arena are never copied as counts or released: the body has no `Dup` or `Drop`. The arena's memory goes in one step when it closes.
- **A copy goes to the arena** (user, 2026-12-15). `x.copy()` in an arena's block copies into the running allocator, the arena: the copy belongs to the arena and goes when it closes, like any value made inside. If it reaches the block's value, it is copied out at the end, as any block the destinations pass can't place.
- **Updates in place** go by a bit per block: a block of an arena (its header's depth not 0) or one an arena placed is held once, read from its header alone (`pages.held_once_word`, never copied for an allocator, so it is compiled once and fast); an inner arena's input walk marks the blocks of outer arenas it reads held twice for its block's time (`arena_input_block`), so it never changes them in place. Such a block is held once until a second place takes it, which sets the held-twice bit (24). Such a block is changed in place, any other is copied first. So a list built by `push` in a loop grows in place. (A later version proves held-once statically, as outside arenas.)
- **An arena belongs to one task.** Arenas nest: an arena made inside another's block has that arena as its outer heap, so its value is built there. A `scope` whose tasks are all awaited inside the block is allowed in it, and each task may run an arena of its own. A value awaited or received inside the block lives in the task's heap.
- **Memory.** An arena's pages, of 64 KiB, are taken from the shared page pools as it grows and given back to them in one step when it closes, or when its task ends. Its blocks come from the same size classes as a task's, so making a block costs what it costs on a task's heap: an arena saves the counting and the freeing one by one, not the allocations. An arena used for several blocks keeps its pages between them, emptied at each block's end.
- **When to use one.** An arena pays for a unit of work that reads its inputs, makes many short-lived values, and gives back one result: one request, one definition compiled, one frame. It isn't for a long-lived task, whose memory would grow until the arena closes. std's request handlers run each request's handler in an arena. Arenas are never added implicitly.

#### Allocators

```strata
mut p := pool()
index := p { build_index(documents) }
answer := search(index, query)
mut p.close()
```

An allocator is a value whose type implements core's `Allocator` contract (`core.allocator`): where blocks are made and how they are counted. Anyone may implement it, with their own `allocate` and `free`. `pool()` gives a `Pool`, counted, with pages of its own, so the blocks of one structure stay together among everything else a program makes. `arena()` gives an `Arena`, which counts nothing (above).

- `a { body }` runs its body under the allocator `a`: every block the body makes, in the routines it calls or names too, is made by `a`'s `allocate`. `a` is a variable, a global or a field read whose last name is lowercase (`pool { … }`, `server.pool { … }`, `tensor.device { … }`). A global allocator is used from any module that can read it. A name with a capital, `Pool { … }`, or braces holding fields (`m { f: v }`, `m { a, b }`, `m { ...r }`, `m {}`) build a record instead.
- **A call as the head** (user, 2026-12-14). `arena() (x) { body }`, `arena(size: …) { body }`: the head may be a call of a lowercase function giving an allocator, apart from the `(` of the inputs or the `{`. The allocator lives for the block alone: nothing else can reach it, so it has no close duty and is closed when the block ends, as `mut a := arena(); r := a (x) { body }; mut a.close()` would. An allocator whose value stays in it (it implements `OwnHeap` but not `SealedHeap`, as `Pool` does) can't be made in the head, since closing it would take the value with it: `check` refuses `pool() { … }`.
- **Inputs** (user, 2026-12-13). `a (x, y) { body }` names what the body reads, as an arena's list does: the body sees only those variables, read-only, and constants, `global`s and functions, and changes nothing outside. Without a list, a block under an allocator with a heap of its own reads and writes the variables around it; one under an allocator with none reads them and writes nothing outside. The `(` is apart from the allocator's name: `a(x) { … }` is a call.
- **One path, no dynamic dispatch.** `a`'s type is known where the block is compiled, so each allocation calls that type's `allocate` directly: the backend (`backend.mir.under`) changes each allocation between the block's markers into that call, and each routine the body reaches into a copy of it that does the same (`name|under:…`, as destinations make placed copies). A copy made because a block is held twice is made by `allocate` too. `allocator_entered` makes `a` the running allocator for the block (a word of the running heap) and `allocator_left` gives the one before back. An arena's block adds `arena_entered` and `arena_left` around this (above).
- **An allocator with a heap of its own** (its type implements `OwnHeap`, as `Pool` does) gives counted blocks of that heap. Its `allocate` takes the running allocator's word as its `mut self`. A block of it is freed through its page, which names the heap that owns it, wherever its last holder lets go, so the body's value may hold its blocks and stays in it. Measured on `examples/measure/pool_world pool` (300,000 inserts into a tree in a pool among churn): 10.68 G instructions when the block switched the running heap to the pool's, 10.94 G (+2.4%) with each allocation calling `Pool.allocate`; lookups take the same time. The difference is not yet profiled.
- **An allocator with no heap of its own** gives raw memory. Its blocks are counted and marked with header bit 28, with no links, so a block held once grows in place. In the copies of routines made for the allocator's type, and in the copies of release routines and of the text drop, the last holder gives a block back through the allocator's `free`, called directly. `free_under[A]` and `drop_under[A]` check the mark, so a block of the task's heap goes to `strata_free`. Code outside those copies does not check the mark: nothing there meets a marked block. The blocks that reach the block's value are placed in the task's heap by the destinations pass, as an arena's are in its outer heap: allocations are made by `strata_allocate_result`, and calls whose result reaches the value go to placed copies (`name|placed|given:…`), whose other blocks stay on the allocator. The pass knows which parameters of a routine may reach its result (`result_flows`), so a call's temporary arguments are not placed. Two kinds of block stay off the allocator: closures, since the runtime's `strata_drop_closure` frees them, and temporaries the routine lets go of after the block ends. A marked block still held when the block ends belongs to the allocator, and `close` checks for it (`live() == 0`). Example: `examples/run/bump_block`. Measured in a dev build (instructions), where the allocator's routines are inlined into the copies under it (`Routine.shared`): `examples/measure/bump_cost`, 1.79 G on the task's heap and 1.85 G under a bump allocator; `examples/measure/bump_value`, which builds a list of 10,000 texts 200 times, 7.07 G on the heap and 7.41 G under bump. There the list and its texts are placed, nothing is copied, and the 4,000,200 temporaries come from the bump allocator.
- **Hidden parameter.** The copy for a direct call inside an allocator's block (`name|given:…`) takes the address of the running allocator's word as one more parameter, last, and passes it to the allocator's `allocate` and to the calls it makes. A copy called through its address (`name|under:…`, a `Unique` copier or a release routine) reads that address from the running heap once, on entry.
- **The body doesn't wait nor leave**, as a `lock` body (section 10.8), but under an arena: it can't `await`, `spawn`, `select`, `race`, open an arena or another allocator's block, call a function that may wait on another task, nor jump out (`return`, `?`, `!`, `break`, `continue`): the allocator is the running one until the block ends. A routine it calls may open a block of its own, under which that block's allocator runs.
- **What a block may hold.** A block under a counted allocator holds what a task's heap holds. One under an allocator that counts nothing, the arena, holds no `Atomic` and no `Mutex`, whose holder would never be let go of (section 10.8). An allocator's block other than an arena's can't run inside an arena: the arena writes nothing outside it and counts nothing, so it can't make or let go of a counted allocator's blocks, and a pool's value can't end up held, uncounted, by the arena's.
- **An allocator stays in its task.** A task can't capture an allocator: its memory is its task's.
- **Closing is a duty** (section 9.3). A value whose type implements `Allocator` carries the duty to close it, as a `Resource` does: a block that holds one closes it (`mut p.close()`) or returns it on every path out, and `check` refuses a path that does neither. `close` requires `live() == 0`: nothing made in it may still be held when it closes. A path out by `!` or `?` does not close it; a pool's pages are given back when its task's heap ends (the task heap keeps a list of its open pools), or go with that heap when an awaiting task adopts it.

### 10.4 Frozen values

```strata
mut region := frozen()
routes := region { load_routes(config) }
index := region.freeze(index)
scope {
  for connection in connections { spawn serve(connection, routes, index) }
}
mut region.close()
```

- **`frozen` is an allocator** (user, 2026-12-14), as `arena` (section 10.3) and `arc` (section 10.5) are: `frozen()` gives a `core.allocator.Frozen` region whose blocks are never counted and never changed. Its block is the allocator block form, `region { body }` or `region (inputs) { body }`. `frozen` is no keyword. Closing is a duty, as for any allocator.
- **When to use one.** Many tasks read one large value that doesn't change: a server's routes and settings, a search index queried by several workers, a game's static map. Small values, values one task uses, and data that changes (an actor's) don't need it.
- **`Frozen[T]`** (user, 2026-12-14). A frozen value has the type `Frozen[T]`, core's wrapper `{ value: T }`, held in place in one word as any one-field record. It reads through: a `Frozen[T]` is lent where a `T` is expected, as an `Owned[T]` is (section 10.7), and a field read or method call on it reaches the `T`. So the type says what may cross tasks: the check of section 9.6 goes by type, generic code included (`items: Frozen[[]T]`). The allocator's type is `core.allocator.FrozenRegion`.
- **Two ways in.** `region { body }`, whose body gives a `T`, gives a `Frozen[T]`, built in the frozen region: every block the body makes is made there, counted plainly while the body runs, and the result is frozen at the body's end with no copy. `region.freeze(x)`, `x` a `T`, gives a `Frozen[T]`, frozen in place when every holder of each block it reaches is within it (`frozen_in_place`, core.memory): its blocks are marked frozen and stop being counted. A value that fails that test is copied into the region instead (user, 2026-12-15), and `strata run --copies` (and `strata advise --frozen`) names why: the first block held from outside the value, its type, its path from the value (the type and word of each block on the way), how often it is held within the value and outside it, and the holders outside found in the task's heaps (a closure, or a block of so many words); a block counted atomically, a cell, or an arena's block is named as such.
- Blocks of a frozen region are never counted. Any task may read a frozen value: a `spawn` captures it, and a channel sends it, without a copy (section 9.6).
- **Lifetime.** A frozen value lives as long as its region: it can't be used after `mut region.close()`, returned from the function holding the region, or stored in a value that outlives it, and `check` refuses each. The region gives its pages back when it closes; blocks frozen in place get their counts back then. Since nothing uses them after `close`, the region's values are let go of before it (user, 2026-12-15): the code before a `close` ends there, so each value not used after it is released first, and the counts given back are whole (law `region_values_dropped_before_close`, core.memory). The other options were to count each read of a frozen block when the region thaws, or never to thaw; both cost on every read or keep memory to the task's end.
- **Parts are borrowed** (user, 2026-12-15). What is read through a `Frozen[T]` (a field, an item, a method's result that reaches the value) is the region's, as the value is: a dup of a frozen block counts nothing, so a part kept past `close` would be held by a holder no count knows. `check` tracks it by statement: a statement that reads a region's value, or a part of one, makes each variable it binds, and each variable it assigns or gives as `mut`, a holder of the region's parts (a statement that gives the region itself as `mut`, to a function that builds in it, reads it), unless its type holds no block (numbers, `Bool`, tuples of them) or the statement binds a `.copy()`. A read of such a variable after `close` is refused, with the fix `.copy()`; so is returning it past the region, since the region closes on every path out, and awaiting after `close` a task that was given a part, or closing the region inside the `scope` such a task runs in. Example: `examples/fail/frozen_part_kept` is refused; `examples/run/frozen_part_copied` keeps a `.copy()`. Law `frozen_parts_borrowed` (core.memory). Options considered: a dup of a frozen block that may outlive the region copies it (a cost on each such dup, and the runtime can't tell which outlive it); counting frozen blocks again (what freezing exists to avoid).
- A value holding a channel end, a task handle, a `Ref`, an `Atomic` or a `Mutex` can't be frozen. A `global` or `global mut` may be: its value at that moment.
- A frozen region's blocks reach only frozen and static blocks; freezing a value that holds an `arc` block copies that block in (`.copy()` is implied by `frozen` here only, and `--copies` reports it).

### 10.5 Values between tasks

- What crosses between tasks is section 9.6's: plain data, a value whose blocks can cross, or an `Owned[T]` moved. No block of one task's heap is ever counted by another task, and nothing is shared implicitly (user, 2026-12-14).
- **An `Owned[T]` moved** (`spawn`, `send`, each `move x`). Its one owner gives it away, and everything it reaches is owned (section 10.7), so its blocks leave with it, handed to the receiving task, which counts them from then on.
- **A task's result given with its heap.** A task's result of any type crosses (section 9.6): the ended task holds nothing, so the result has one holder. When a task ends, its value is moved with no copy: what the task's heap still holds is the value, since a task's captures are plain data, values whose blocks can cross, or `Owned` values it took over. The task's heap memory goes to the awaiting task's heap, which owns and counts its blocks from there, so it may change them in place. When the words of the task heap's pages are more than eight times its live words (`heap_worth_compacting`), the value is instead moved, once, into memory of its own with no free block between its blocks, and the task's heap is given back when it ends: the awaiter keeps no free memory of a task that ended. Inside an arena's block the value goes to the task's heap as anywhere (section 10.3).
- **Values counted atomically** (`arc`, user, 2026-12-13). `arc { body }`, whose body gives a `T`, gives an `Arc[T]`: the body's value counted atomically, in core's wrapper `{ value: T }`, which reads through as `Frozen[T]` does (section 10.4). `arc` is `core.allocator`'s constant of type `ArcAllocator`, an allocator with `counting` `Atomic` and a heap for each thread (`AtomicHeap`). As under any allocator with a heap of its own (section 10.3), every allocation of the body and of the routines it reaches calls `ArcAllocator.allocate` directly, in the running thread's `arc` heap, counted plainly while the body runs. At the body's end one walk over the value (`arc_sealed`) counts each block it reaches atomically where it is, its holders kept: the body's own blocks, and the blocks of the task's heap it holds (the runtime's, and outer values), with no copy. A block counted so already is not gone into; a static block is left; only a frozen block is copied, into the `arc` heap, since its region ends when it closes (`strata run --copies` reports it). From then on a `spawn` capturing the value, a `send` of it and a task's result holding it copy none of its blocks: each is one more holder. A block counted atomically reaches only blocks of its kind, static ones and cells.
  - **How it is counted.** A block's count is the 32-bit high half of its header; an atomically counted block's is below the cell mark (`ARC_ZERO`, -2^31, plus its holders), so the count operations compiled in line, which test for a count above 0, never see one: they call the runtime, which adds and takes with atomic instructions. A plain block's count operations are the same instructions as without `arc`. The release that takes it to `ARC_ZERO` frees it, from any thread: onto its page's list of blocks freed by others. The heap that owns the page takes that list in when it next fills the page, and when it ends or the program ends (`strata_remote_frees_taken`), so its tallies (`STRATA_MEMORY`) leave such a block out.
  - **A heap holding one** is marked (`HEAP_HOLDS_ARC`): when it ends, its pages go to the running thread's `arc` heap instead of the pools, so its blocks counted atomically outlive it. A heap handed to an awaiter hands the mark on.
  - **Never changed in place.** Its count is never 1, so a change to it copies first, as for a shared block.
  - **Frozen.** Freezing a value that holds an `arc` block copies that block into the frozen region, so the region holds no `arc` block and lets go of none.
  - **Made for a task** (user, 2026-12-15). A variable bound to an `arc { … }` whose value never reaches a task is refused by `check`: a plain value does the same with plain counts, and `Frozen[T]` (section 10.4) shares one read-only. Its value reaches a task when, in the function that binds it, a `spawn` or a `race` reads it or a name given it, or a call keeps it (section 10.7: it stores, sends, returns or moves it, or gives it to a task), or the function returns, moves or stores it outside its body. Anything else, reading it and giving it to calls that only read it, is refused, with an error naming the variable and the two fixes. An `arc { … }` not bound to a variable is checked where it is written:
    - given as an argument to a function known by its key, it reaches a task when that function keeps the parameter or gives it to a task; a call through a function value is taken to keep it, but for its receiver;
    - a field, an element or a payload of a record, tuple, list or sum literal bound to a variable reaches a task when that variable's value does, as above;
    - given to a `spawn` or a `race`, sent, returned, or stored outside the function, it reaches one;
    - its value thrown away (`_ := arc { … }`, or a statement of its own) is refused.

    ```strata
    fn main(cap console: Console) {
      words := arc { [f"word {index}" for index in 0..1000] }  // refused: `words` reaches no task
      console.print(words.held()[999])
      console.print(f"{count(arc { [1, 2] })}")                // refused if `count` neither keeps its parameter nor gives it to a task
    }
    ```

  - Measured in `examples/measure/arc_shared` (a list of 1,000,000 texts read by four tasks): sent to each, 4.20 G instructions and 194 MB copied; frozen in place, 2.99 G and 149 MB peak; built in `arc` and sent, 3.03 G, 0 bytes copied and 82 MB peak. The 1.3% over frozen is the lookup of the thread's `arc` heap at each allocation and the atomic count operations.
- A task's own captures are freed when the task ends; a finished task, when its handle is dropped.
- `strata run --copies` reports each explicit copy (`.copy()`) and each `send`'s move into the receiver's heap, with its type, size and place.

### 10.6 `Ref[T]` and `Weak[T]` (built late)

`Ref` was named `Shared` until 2026-12-06 (user): it shares one value between places of one task, not between tasks.


- `Ref[T]` is the one type with identity: several places in one task that must see each other's changes to one thing hold copies of one handle, made by `ref(v)`. `s.snapshot()` gives its value; `mut s.mutate(mut x -> body)` changes it in place, and its value is `body`'s. A `mutate` body can't jump out, and a `snapshot` or `mutate` of a `Ref` during its own `mutate` panics.
- `s.weak()` gives a `Weak[T]`, which doesn't keep the value alive; `w.ref()` gives `Option[Ref[T]]`, `None` once the value is gone.
- Both are invariant in `T`. A type holding a `Ref` or a `Weak` has no `==` and no hash; `same(a, b)` says whether two handles share one value.
- A type holding a `Ref` or a `Weak` can't cross tasks: it can't be captured by a `spawn`, sent, or be a task's result. The check goes by type. State changed by several tasks is an actor's, a `Mutex`'s or an `Atomic`'s (section 10.8); read-only state is `frozen`.
- **Forward and back links** aren't told apart by type: a tree's `Node { children: List[Ref[Node]], parent: Option[Weak[Node]] }` is allowed, though `Node` reaches `Node` through a strong link. What matters is each write. A `mutate` that stores a strong link from block `a` to block `b` holds the obligation that `b` doesn't reach `a`, so a link down a tree is fine and a link back up must be the `Weak` one. `verify` proves it where it can (a fresh child reaches nothing); elsewhere the write checks it, walking from `b`, and panics on a cycle, naming the link to make `Weak`.
- **What verification knows.** A snapshot is a valid value of `T`, refinement included, and the same until the next write. A write is a `mutate`, or a call that may reach one: "may write a `Ref[T]`" is inferred from bodies, since a handle copies and a `mut` mark on it doesn't cover every write. `mutate` must put back a valid `T`.

### 10.7 `Owned[T]`

Counting stays the default. `Owned[T]` is ownership asked for on the few values that need it, as C++'s `unique_ptr` or Rust's `Box`: a borrow check on those values only.

```strata
buf: Owned[[..]u8] = Owned(read_file(path)!)
alias := buf                  // error: `buf` is `Owned`: write `move buf`
total := checksum(buf)        // lent to a `[..]u8` parameter: buf is still yours
compress(mut buf)             // changed in place
tx.send(move buf)             // the receiving task owns it now, with no copy
console.print(f"{buf.len()}")  // error: `buf` was moved to `tx.send` on line 5
```

- An `Owned[T]` has one owner and no count word. It is never copied, only moved, and it is freed at its owner's last use: there is no `free` to write.
- **How it is built.** An `Owned[T]` is never counted: the counting pass gives it no second holder (no `Dup`), so its block is held once for its whole life and the count word it still carries stays 1 (law `owned_never_counted`). `move x` takes the value out of `x`'s slot, which holds nothing after it: the value is handed on with no count operation, and `x` is not let go of again. A value no `move` gave away is freed at the end of the last block of its owner that can still read it, on each path apart: an `Owned` moved on one branch and kept on the other is freed on the other branch, with no flag at run time. So on every path it is freed exactly once, or given away once (law `owned_freed_once`).
- **Lent where a `T` is expected.** An `Owned[T]` is passed to a parameter of type `T` with no mark and nothing about `Owned` in the callee's signature: the callee borrows the value, and the caller still owns it.
- **A callee that keeps its parameter is given the value with `move`.** A function keeps a parameter when, on some path, it stores it (in a value it builds, a `mut` parameter or a place outside its body), sends it, returns it, moves it, captures it in a task, or gives it to a call that keeps it; a name given the parameter's value with `:=` counts as the parameter. Lending an `Owned` variable to a kept parameter is an error at edit that names the callee and the parameter, and the fix is `move` at the call, which gives the value away: a use after it is the error of a use after a move. Which parameters are kept is worked out over the bodies of the package and its dependencies. A call through a contract, a type parameter or a function value has no body to read: it counts as keeping each argument but its receiver, and the error says so.

```strata
fn shown(numbers: []Int) -> String { copy := numbers; f"{copy.len()}" }   // keeps nothing
fn remembered(numbers: []Int, mut seen: [][]Int) { mut seen.push(numbers) }  // keeps `numbers`

held := owned(read_numbers())
console.print(shown(held))         // lent: `held` is still yours
remembered(held, mut seen)         // error: `remembered` keeps its parameter `numbers`: write `move held`
remembered(move held, mut seen)    // given away; `held` is not used after
```

- **No `move` parameter mode.** Whether a callee keeps its parameter is read from its body, never written in its signature.
- **An `Owned` put into a value is moved:** `Some(x)`, `[x]`, `(x, y)`, `T { f: x }` and `return x` with an `Owned` variable `x` are errors at edit ("`x` is `Owned`: write `move x` to give it away"), as `y := x` is.
- **What can be moved:** a variable the body made with `:=`, and a parameter of type `Owned[T]`: moving a parameter makes the function keep it, so its callers give it with `move`. A name a pattern or a lambda binds is borrowed: its owner is elsewhere, so `move` of one is an error at edit. A `move` inside a loop of a variable made outside that loop is an error too: the next round would use it after its move.
- **Every move is written** `move x`: `y := move x`, `return move x`, `T { f: move x }`, `y = move x`, `tx.send(move x)`. `y := x` is an error at edit ("`x` is `Owned`: write `move x` to give it to `y`"). A use after a move is an error naming the line of the move. So the marks at a use are one family: plain borrows, `mut x` changes in place, `cap x` passes a capability, `move x` gives the value away.
- "Moved, then used" is checked by the same path analysis as section 9.3's duty to close. Freeing in a set order stays `Resource`'s; there is no unchecked `free`.
- **Between tasks:** an `Owned` value is the one value that moves into a task: `spawn` capture, `send` and `await`, each `move x`, change its owner with no copy and no `frozen`, and no two threads ever count it (section 9.6). The `Owned` block itself is copied into the message (two words). Every block the value holds has one holder (Owned is deep), so the send takes them from the sender (user, 2026-12-15): a block of more than 16 KiB, a run of whole pages, leaves the sender's heap for the message's with no copy (core.pages' `run_moved`); a smaller one shares its page with other blocks, so it is copied and given back at once, which costs less than splitting pages. The sender's `Owned` is left holding nothing. `strata run --copies` reports the words moved with no copy. A send, a `spawn`'s captures and a task's end take an `Owned` so; a `.copy()`, a freeze or a `Mutex` copy it.
- **Foreign memory:** C and GPU buffers, mapped files and handles can be `Owned`, with no count (section 11).
- **Owned is deep** (user, 2026-12-14). Everything an `Owned[T]` reaches is owned too: an `Owned` value is held only by its owner, and each block inside it only by the block above it, so moving it hands over the whole value with no other holder. An `Owned[T]` may be a field of any type, and the value holding it is then owned in the same way. `check` enforces it where an `Owned` is made, `owned(v)`: what `v` holds is plain, crosses tasks (section 9.6), or is `Owned` itself, but for the one block of a `String`, a list or an array whose items are so. And `v` has one holder (user, 2026-12-14): it is a fresh value (a call's result, a literal, `x.copy()`), or a variable that nothing else took a holder of. `check` refuses `owned(xs)` when `xs` is a parameter (its caller holds it), when a second variable was given its value (`ys := xs`), when a lambda or a task captures it, when a value is built from it, or when a call that keeps it was given it, naming the other holder and suggesting `owned(xs.copy())`. `xs` is given up at `owned(xs)`: a later use is refused, as after a `move`. Law `owned_is_deep` (core.memory): a block an `Owned` block reaches has one holder, within the value. It is stated over the run model, not proven by `verify`: one holder is a fact about every other variable of the program at once, which the run model cannot see from one function, so the type check above is its proof, with no step at run time.

### 10.8 `Atomic[T]` and `Mutex[T]` (user, 2026-12-06; built 2026-12-12)

The two types that let several tasks change one value. Each is a handle with identity: copies of it, and tasks that capture it, reach one value.

```strata
global mut requests: Atomic[u64] = atomic(0)
global mut session: Mutex[Session]

fn serve(connection: Connection, cap session, cap requests) -> Unit ! ServeError {
  requests.add(1)
  page := session.lock(mut s -> s.go(connection.tab, connection.url))
  ...
}
```

- `Atomic[T]` holds one machine word: `T` meets the contract `AtomicWord`, which `Bool`, every machine integer and `usize` meet, and a distinct type over one may. `atomic(v)` makes one. `a.load()`, `a.store(v)`, `a.swap(v)` (giving the value before) and `a.compare_swap(expected:, replacement:)` (giving whether it wrote) are each one indivisible instruction; none waits. `a.add(n)`, for a machine integer, gives the value before and wraps at the type's width: one instruction for a 64-bit type, a compare-and-swap loop for a narrower one, so the word always holds a value of `T` and `compare_swap` compares at `T`'s width.
- **One ordering.** Every operation is sequentially consistent: all tasks see all `Atomic` operations in one order. No ordering is exposed: it is the one that is simple to reason about and to verify, and on arm64 it costs little beside acquire and release (an `ldar`/`stlr` either way). A weaker ordering is added only if a measured program needs it.
- `Mutex[T]` holds any `T` a task can send, `Ref`s included. `mutex(v)` makes one. `m.lock(mut x -> body)` waits until no other task holds it, runs `body` on the value, and gives `body`'s value; other tasks see the value only as it was before or after a whole body.
- **Where the value lives.** A `Mutex`'s value lives in a heap of its own, which no task owns, as a cell lives in the cell heap (user, 2026-12-12). While a task holds the lock, its running heap is the `Mutex`'s (a generic switch of the running heap, `heap_switched`, which the lock uses): what the body makes, and what it stores into the value, is allocated there, so a `lock` copies neither the value in nor out. What the body captures is copied in once, as a message is, and the body's value is copied once into the locking task's heap; a block of the task's heap the body lets go of goes back to it the way any task's block freed by another does. Which heap is chosen while compiling, by the site that makes the `Mutex` (user, 2026-12-13; measured in `examples/measure/mutex_heaps`):
  - **A site that may run without bound** keeps the `Mutex`es it makes in one heap shared by that site's `Mutex`es: a heap is a page or more, so a heap each costs a page each. A site may run without bound when its `mutex(...)` call is in a `while`, or in a `for` or a comprehension over anything but a small literal; or its function is recursive, is called through a function value that is neither a spawned body nor a lambda given with a small literal, or is called from a site of either kind. A small literal is a list literal of at most 64 items, or a range whose ends are integer literals at most 64 apart: `for i in 0..4` and `[mutex(i) for i in 0..4]` are bounded, `0..n` is not. A spawned body runs once per `spawn`, so it is bounded when the `spawn` is.
  - **Any other site** (reached a bounded number of times from `main`: at the top level, once per task, or in a loop over a small literal) gives each `Mutex` a heap of its own, so tasks updating different `Mutex`es never meet in an allocator.
  - The backend makes the choice (`place_mutexes`, after the other passes): it changes the call to `mutex(v)` at a site of the first kind into one naming the site's heap. Lowering notes, for each routine, the routines it calls inside a loop that may run without bound, and for each bounded lambda the routine it runs within. No count is kept while running.
  - A site's shared heap is a heap for each thread that locks one of its `Mutex`es, found in the site's table by the thread once per `lock` (`site_heap`). A task holding a lock never yields, so one thread at a time allocates in each, with no lock: allocation and free are the plain ones, and two `Mutex`es of one site are locked in parallel. A block freed by another thread goes on its page's list of blocks freed by others. Counts stay plain: a block belongs to one `Mutex`'s value, changed only by the task holding it. The heaps are never ended, and a body may let go of the last copy of another `Mutex` of its site. Measured: many `Mutex`es from a loop went from 1164 M instructions and 787 MB with a heap each to 216 M and 8.2 MB; a few `Mutex`es cost the same.
- **How a `Mutex` waits.** The lock is a word of the cell: taking a free lock is one compare-and-swap, letting go of it one more. A task that finds it held tries again a few times (a body is short), then waits parked on a channel of capacity 1 whose two ends the cell holds: counted among the waiting tasks, its carrier running other tasks, cancellable, and seen by the deadlock report (section 9.7). Letting go of the lock with tasks waiting wakes one (one at a time, so the channel never holds more than one message), which tries again: a task that never waited may take the lock first. While a task holds the lock it neither yields nor stops at a poll.
- **A panic in a body poisons the `Mutex`.** A task that ends holding a lock (its running heap is a `Mutex`'s) marks that `Mutex`'s lock poisoned, never the heap: a `Mutex` with a heap of its own names its cell in its heap, and the task holding a `Mutex` of a site's shared heaps names its cell in the task's own heap. It also closes the waking channel's sender, so every task waiting on the `Mutex`, and every `lock` after, panics instead of waiting forever. Only a supervised task's panic leaves tasks to see this (user's rule: a panic doesn't deadlock waiters, 2026-12-12).
- **No deadlocks.** A `lock` body can't `await`, receive, `select`, `spawn`, lock a `Mutex` (another or its own), call anything that may, open an arena (its heap would take the `Mutex`'s place), or jump out (`return`, `break`, `continue`, `?`). "May lock" is worked out from bodies, as "may write a `Ref`" is (section 10.6). So a task holds at most one lock and never waits while holding it. Two values that must change together are one `Mutex` of a record, or an actor's.
- **`Ref`s inside a `Mutex`.** `T` may hold `Ref`s (a graph): they live in the `Mutex`'s heap, and a `Mutex` holding one crosses tasks as any `Mutex` does. No `Ref`, and no value holding one, leaves a `lock` body: the checker refuses a body whose value's type holds one, and a body that stores one outside. Their counts are then only changed by the task holding the lock, and the lock orders their writes between tasks.
- **Crossing tasks.** An `Atomic` or a `Mutex` may be captured by a `spawn`, sent, and given back by `await`: its cell is counted atomically, so each is one more holder (section 9.6). A `global mut` whose type is neither is reached only by the task running `main` (or frozen, section 10.4).
- **Verification.** A `lock` body must give back a valid `T`, refinement included, as `mutate` must. A `load` is a value of `T`, with nothing known of it after the instruction.
- Neither has `==` or a hash; `same(a, b)` compares handles (`same` takes any `Handle`: `Ref`, `Atomic`, `Mutex`).
- **How they are held.** A handle points to a cell: a block of the region's cell heap, a heap of no task, so a cell outlives the task that made it and any task's heap may end while others hold it. Making a cell takes the cell heap's lock; any task frees one onto its page's list of blocks freed by others. A cell's count word is the mark `CELL`: its holders are counted in a word of the cell with atomic adds, by whichever thread holds it, and it is freed by the release that takes them to 0. A cell is never copied: a copy of a value for another task (`spawn`, `send`, `await`) holds the same cell once more, a capture the scope shares holds it through the scope, and a task's heap handed to its awaiter leaves its cells where they are. `strata run`'s memory report counts live cells with the task heaps' blocks.
- **Not frozen, not made in an arena.** A value holding an `Atomic` or a `Mutex` can't be frozen, and an arena body can't make one: neither region is counted, so the cell's holder would never be let go of. The checker refuses freezing a value whose type holds one, an arena input or value whose type holds one, and an arena body that calls `atomic` or `mutex` itself (one made through another function is not seen).

### 10.9 Laws

Sketched, about running programs, proven against section 7's model with this section's memory.

```strata
// at most one thread at a time counts a block that is no cell (an Atomic's or a Mutex's):
// a block of a Mutex's heap only the thread holding its lock, any other one thread
law blocks_one_counter(run: Run, b: Block, at: Time, later: Time)
  requires !is_cell(run, b)
  holds if mutex_of(run, b) == 0 {
    counting_thread(run, b, at) == counting_thread(run, b, later)
  } else {
    holds_lock(run, counting_thread(run, b, at), MutexLock(mutex_of(run, b)), at)
  }

// a block in use is never freed
law no_dangling(run: Run, b: Block, at: Time)
  requires reachable(run, b, at)
  holds !freed(run, b, at)

// no block reaches itself
law no_block_cycles(run: Run, b: Block, at: Time)
  holds !reaches(run, b, b, at)

// nothing outside an arena points into it
law arenas_closed(run: Run, a: ArenaId, b: Block, at: Time)
  requires !inside(run, b, a)
  holds !points_into(run, b, a, at)

// frozen blocks reach only frozen and static blocks
law frozen_closed(run: Run, b: Block where is_frozen(it), c: Block, at: Time)
  requires points_to(run, b, c, at)
  holds is_frozen(c) || is_static(c)

// an arena's body writes no place outside it
law arena_sealed(run: Run, a: ArenaId, p: Place, at: Time)
  requires during(run, a, at) && !inside_place(run, p, a)
  holds unchanged(run, p, at)

// no block made in an arena is counted
law arena_counts_nothing(run: Run, a: ArenaId, b: Block, at: Time)
  requires inside(run, b, a)
  holds count_operations(run, b, at) == 0

// a Weak never keeps a value alive: its link reads 0 once the Ref's block is freed
law weak_never_keeps(run: Run, w: WeakLink, at: Time)
  requires freed(run, target(w), at)
  holds address(run, w, at) == 0

// freezing keeps the value, and its size
law freezing_keeps_values(v: Value)
  holds freeze(v) == v && size(freeze(v)) == size(v)

// memory never changes a result
law memory_invisible(p: Program, input: Input)
  holds result(run_counted(p, input)) == result(run_model(p, input))
```


### 10.10 `noalloc`

```strata
noalloc fn clamp(x: s64, low: s64, high: s64) -> s64 { … }
noalloc fn sum(xs: [..]s64) -> s64 { … }
noalloc fn first_or[T](xs: []T, default: T) -> T { … }
```

- `noalloc` before `fn` marks a function that makes no block on any heap: no call of core's allocation routines (`strata_allocate` and its kin, a list's growth or copy, a text's join), no boxed value, no copy of a block held more than once (a `Unique` that copies), no arena, no closure that outlives its frame. Reading, counting and freeing blocks it was given is allowed: a drop may free (freeing is no allocation). A `noalloc` function may panic; a panic's message is made by the runtime, outside the function.
- **Checked, not promised.** The compiler checks it on the counted MIR of each compiled instance, after counting and before bodies are shared: the routine has no allocating instruction and every routine it calls makes no block. A call through an address (a closure, a contract value) is refused, since the callee isn't known; so is a call of a foreign function other than core's runtime routines that make no block. A failure names the function, the instruction that allocates, and the chain of calls that reaches it. The check needs no solver and costs nothing at run time. On an `extern c` it stays the C author's promise (section 11.1).
- **Inferred everywhere, written where it is a promise.** The compiler works out `noalloc` for every routine over the call graph (a routine makes no block when its own instructions make none and its callees make none; recursion: the greatest set that holds) and uses it. A caller relies on what is inferred with no mark of its own. Writing `noalloc` makes it part of the signature: a change to the body that breaks it is an error at the function, not at a caller far away.
- **Types.** There is no `NoAlloc` contract or bound: only functions are marked. A type is noalloc by itself when no value of it holds a block: the machine integers, `Bool`, a record or sum all of whose fields are, a fixed array of such, and a narrowed refinement of such. `Int`, lists, texts, `Dict`, `Set`, closures and everything holding them are not: a value of them may hold a block.
- **Generic functions are checked per instance.** `noalloc` on a generic function is checked for each instance the program compiles. An instance whose type arguments are all noalloc types holds no counted value, so its check is the body's own calls and instructions and nothing more. An instance with a type argument that may hold a block is checked in detail: a copy (`Unique`) of such a value, a boxing, or a call that makes a block for it fails; reading, passing, counting and dropping it does not. A failing instance is an error naming the instance. The same generic function stays usable where `noalloc` isn't asked for: only the instances of a marked function are checked, and an unmarked one is inferred per instance.
- **What allocates today** (dev profile): every list made or grown (the list of no items is a static block, and makes none), a `Dict` or `Set`, text `+` and f-strings, a boxed record or sum member (section 10.2's rules), `Some` of a payload section 10.2 holds in a block, a closure that is captured, a copy of a block held more than once. So `noalloc` covers arithmetic, comparisons, reads of lists, records and texts, loops over them, matches, and changes in place of what is held once. Each representation change that removes a block makes more functions `noalloc` with no change to their source.

## 11. Foreign code

Foreign code is reached through `extern c`. A single C function can be declared by hand: core does so for the runtime's C (`runtime/`, in core's `runtime` module), and a module may do so for a function of the C library. Everything else, a C library, a Rust crate, a Python module or a TypeScript package, is a dependency: the compiler reads its declarations from the library itself.

A new language lacks libraries. Strata answers with two things: a large std (files, networking, terminals and user interfaces), and calls into code that already exists, so that a program can use a library today and replace it with Strata code later, one part at a time.

### 11.1 `extern c`

```strata
extern c pure fn cbrt(_x: f64) -> f64

extern c fn edit_distance(a: String, a_length: usize, b: String, b_length: usize) -> s32
  requires a_length == a.byte_len() && b_length == b.byte_len()
  where it >= 0

extern c blocking fn sqlite3_step(statement: Statement) -> s32
```

- An `extern c` declaration declares a C function by its symbol, with a signature and contracts and no body. Its name is the symbol, a leading `_` included (`__error`), unless a string after the language gives the symbol: `extern c "zlibVersion" fn zlib_version() -> Option[CString]`, as a binding writes a foreign name that isn't a Strata function's name (section 11.2). Section 5.5's rule holds: it isn't `pub`, and its module, or a binding (section 11.2), wraps it.
- **Values that cross:**

| Strata | C |
|---|---|
| `s8` … `s64`, `u8` … `u64` | `int8_t` … `uint64_t` |
| `f16`, `bf16`, `f32`, `f64` | `_Float16`, `__bf16`, `float`, `double` |
| `Bool` | `bool` |
| `()` (as a result) | `void` |
| a handle type, `distinct type Statement = Ptr` | a pointer C made |
| `Option[H]` of a handle | a pointer that may be `NULL` |
| `String` (a parameter) | `const uint8_t *`, its first byte; its length is a parameter of its own, as an array's is (`requires length == text.byte_len()`) |
| `mut x: String` (a parameter, in a binding's c_bindings module) | two parameters, `const uint8_t **` and `size_t *`, through which C gives text by its pointer and length: copied after the call; bytes that aren't UTF-8 give `Err(NotUtf8)` and `NULL` gives `Err(NullString)`, the function's result being `T ! ForeignError` |
| `String` (a result, in a binding's c_bindings module) | `const uint8_t *`, its length written by C through a last parameter `size_t *` the declaration leaves out: copied, with the same errors |
| `CString` (a parameter) | `const char *`, NUL-terminated |
| `CString` (a result) | `const char *`, copied at once; `NULL` or bytes that aren't UTF-8 give `Err` (`NullString`, `NotUtf8`) when the extern returns a `Result`, and are a panic otherwise; a string that may be absent is an `Option[CString]`, `None` for `NULL` |
| `mut x: T` | a pointer to `T`, copied in and back out |
| `[..]T` or `Array[T, n]` (a parameter), `T` a number, `Bool` or a handle | a pointer to its first element; its length is another parameter, of the type C gives it (`size_t`, `int`, …), tied to it by a `requires` (`requires count == a.len()`) proven at each call. Bindings generated from a header never guess which parameter is a length: they write a `const char *` as a `CString`, any other pointer as a `Ptr`, and a length as a plain integer the caller fills; an extern written by hand, or in a c_bindings module (section 11.2), declares `[..]T` or `String` with the `requires` (user, 2026-12-10). Only here is an array a bare pointer: inside Strata an array always knows its length, and every index is checked or proven against it |
| `mut a: [..]T` (a parameter) | a pointer to its first element, which C writes in place, the array is first copied into a block of its own when something else holds it |
| `Result[T, ForeignError]` (a result) | `T`, with C++'s exceptions caught by a wrapper the compiler generates and given as `Err` |

- `Int` doesn't cross: its size isn't fixed. A record whose fields all cross crosses as a C `struct`, laid out as C lays it out, by value or, as a `mut` parameter, by pointer; this is how section 11.2 reads a C `struct`. Lists, other records and sums don't cross, except in core's own runtime declarations, which pass values as compiled code holds them. A float a foreign call returns that isn't finite gives `Err` when the extern returns a `Result`, and is a panic of the calling task otherwise (section 7.3).
- A `String` or array argument is the value's own bytes, borrowed for the call: no copy. C must not keep the pointer. A string's or an array's length is a parameter of its own, of the C type the header gives it: a `size_t`, or an `int` (as `sqlite3_bind_text` takes), tied to it by the `requires`. A function pointer doesn't cross: a binding lists a function taking one among those it left out.
- A `CString` argument is the string copied with a NUL added. `CString` is core's `String where !it.contains("\0")`: the refinement holds at each call, proven by `verify` or else checked at run time. A wrapper that tests for a NUL and returns an error, as std's do, makes it provable.
- **Text by pointer and length.** A C function giving text as a pointer and a length gives a `String`: the C side keeps its buffer, and Strata copies the bytes and checks they are UTF-8. Its declaration in a binding's c_bindings module (section 11.2) says which pointer and length form the pair, by writing `String` where C has them: a `mut` parameter `mut name: String` for C's adjacent `const char **name, size_t *name_length`, or a `String` result for C's `const char *` result with its length written through the last parameter, a `size_t *`, which the c_bindings module leaves out (`extern c fn fgetln(_stream: Stream) -> String` for C's `char *fgetln(FILE *, size_t *)`). The binding writes the extern as C declares it, its pointers and lengths as `Ptr` and `mut usize`, with `_foreign` after its name, and a function of the c_bindings module's signature that calls it and copies the text with core's `text_at`; that function's result is the c_bindings module's with `! ForeignError`. A header alone never makes text C gives: it doesn't say whether the bytes are UTF-8.
- **Foreign memory as `Owned`** (section 10.7): a C or GPU buffer or a mapped file may be an `Owned[T]`, freed at its owner's last use with no count.
- **Handles and `Resource`.** A handle is opaque: Strata passes it back and never frees it. A handle type may have methods and operators of its own, given in its module. A handle that must be freed implements core's `Resource` contract (module `core.resource`, in the prelude), whose one method is `close(self)`: it takes the value, so nothing can use it after. It is called on a value the block owns (a local, or one returned to it), never on a borrowed parameter: a helper that closes what it is given takes it by `move` (section 10.7), and until that is built, returns it for its caller to close. std.net's streams close the same way. Section 9.3's duty to close then applies to it: a block holding one must close it, return it or give it to a task on every path, and `edit` checks this. `Sender` is a `Resource` too.
- **Marks.** `blocking` sends the calls to a helper thread (section 9.13). `pure` promises the function has no effect outside its result: no I/O, no global state, the same result for the same arguments. A function calling only `pure` externs can be pure (section 6.9). Neither mark is checked: each is the C author's promise, as `noalloc` on an extern is (on a Strata function it is checked, section 10.10). `pure` is a flag of the extern.
- **Contracts.** An extern's `requires` are proven at each call, as any function's. Its `ensures` are trusted, and are listed by `strata verify --assumed`. `verify` fuzzes the `ensures` of `pure` externs only, each as a target of its own built with the package's `[native]` C, against random arguments meeting the `requires`. It never runs any other extern, since it can't know what the C writes or deletes. A non-`pure` extern's `ensures` are checked after each call instead, except core's runtime declarations (`core.runtime`), whose `ensures` are trusted and never checked: they are part of the trusted base (section 8.6).
- The C side is linked from the package's `[native]` `link` libraries (`link = ["name", …]`, each given to the linker as `-lname`). `[native]` compiles no sources: a package's own C or Objective-C is built beforehand into a library it links, by a Makefile or the like. Core's runtime is linked into every program.
- A call through a wrapping Strata function costs nothing over the direct call: the wrapper is inlined.

### 11.2 Foreign libraries

```toml
[foreign]
sqlite = { c = "sqlite3.h", link = "sqlite3" }
regex = { rust = "regex@1" }
numpy = { python = "numpy" }
zod = { ts = "zod" }
```

```strata
use numpy.Numpy

fn spread(cap np: Numpy, xs: List[f64]) -> Result[f64, PythonError] {
  np.std(xs)
}
```

- `[foreign]` in `strata.toml` names foreign libraries as dependencies. `use` imports one by its name, as any dependency (section 5.2).
- **Bindings.** The compiler reads the library's own declarations and writes a **binding**: a package of Strata declarations, with the library's own docs (header comments, rustdoc, docstrings, TSDoc) as their `///` docs. It is cached, stamped by the library's version and its c_bindings module (below). Nothing in it is written by hand.
- **A binding is read like any package.** `strata view sqlite -k fn` lists every function sqlite3 offers, with its signature and doc; `strata view sqlite -k type` its types; `strata view numpy.linalg` one module. What `view` shows is exactly what a program can call.
- Names follow section 5.6 in the binding (`sqlite3_stmt` is the type `Sqlite3Stmt`), and each keeps its foreign name as the symbol. A foreign name that is a Strata keyword takes a trailing `_` (`np.where_`, a parameter `in_`), never a leading one, which would make a parameter positional; the symbol called is unchanged. A simple `#define` is a function of no arguments. A binding's doc is the first paragraph of the library's.
- The capability is named after the library; when that name is one of the library's own types (the crate `regex` and its `Regex`), it is followed by `Library`: `RegexLibrary`.
- **A foreign library is a capability.** Its binding defines a capability type named after it (`Numpy`), and its functions are that type's methods. `main` and tests ask for it like any capability, and a test can mock it. Its `pure` functions are plain functions of the binding and need no capability. A library's submodules are reached through it, `sk.linear_model`, and a class is a type with its constructor, `sk.linear_model.LinearRegression()`.
- **How each language is read and called:**

| | read from | runs | values |
|---|---|---|---|
| C | the headers, by clang | in the program | as section 11.1; `struct` → record, `enum` → sum, simple `#define` → constant, a pointer to an opaque struct → handle |
| Rust | the crate's public API | in the program, through glue the compiler generates and cargo builds | `struct` → record, `enum` → sum, `Option`, `Result`, `Vec`, `String`, `&str`, `&[T]` → their Strata forms, borrowed where Rust borrows; any other type (generic, with lifetimes, a contract object) → a handle |
| Python | signatures, type hints, `.pyi` stubs | embedded, the interpreter served by an actor `on: OwnThread` | `int`, `float`, `str`, `bytes`, `list`, `dict`, `tuple`, `None`, dataclasses → their Strata forms; an `Array` argument is lent to Python as a buffer, without a copy; anything else, a NumPy array among them, → a Python object handle |
| TypeScript | the `.d.ts` files | in a Node worker process | data as JSON; class instances → handles |

  - A Python `int` crosses as `Int`: both are unbounded.
  - A call that raises an exception, or a result that isn't of its declared type, gives `Err` of the library's error type.
  - Typed Python results need type hints or `.pyi` stubs: NumPy's functions carry no hints at run time, so without its stubs every result is a `PyObject`. An attribute that appears only after a call (`coef_` after `fit`) is read from the class's documented attributes.
- `isolated = true` in a Python dependency's entry runs it in a worker process instead, with values as JSON: a crash in a Python extension then ends the worker, not the program.
- **C bindings.** A library's declarations don't say which calls block, which are pure, which function frees a handle, or what a function promises. The binding's defaults are the safe ones: not `pure` (never fuzzed), not `blocking` (in place, reported by `--stalls`), handles never freed. A package states what the library doesn't in its module `c_bindings.NAME` (`c_bindings/sqlite.strata`), a module of the package compiled into the library's binding, and only there, in Strata:

```strata
//! What sqlite3's header doesn't say.

extern c blocking fn sqlite3_open(filename: CString, mut db: Option[Sqlite3]) -> s32

extern c blocking fn sqlite3_step(statement: Sqlite3Stmt) -> s32

extern c pure fn sqlite3_libversion() -> CString

extern c pure fn sqlite3_libversion_number() -> s32 where it >= 3000000

impl Resource for Sqlite3 {
  fn close(self) {
    _ := sqlite3_close_v2(self)
  }
}

/// The version as text and as a number agree.
law versions_agree()
  holds version_number(sqlite3_libversion()) == sqlite3_libversion_number()
  by assume
```

  - An `extern` written there replaces the generated declaration of the same name. `edit` checks that it agrees with the library: the same number of parameters, and each, and the result, of the same C form (a number of the same width, or a pointer: a `String`, a `CString` where the header has `char *`, a handle or an `Option` of one).
  - For C, a c_bindings module may also add an `extern` for a function the binding left out (one whose parameter doesn't cross, such as `sqlite3_prepare_v2`'s `const char **`), since `extern c` may be written anywhere.
  - A function a c_bindings module names as a handle's `close` leaves the capability: only the `Resource` calls it, so no handle is freed twice.
  - An `impl` there may implement a contract for the binding's types, as if written in the binding.
  - A `law` there states what the library promises, `by assume`. `verify --assumed` lists it. One about `pure` functions only is fuzzed like their `ensures`.
- **C libraries from their headers** (user, 2026-12-06). A C library in `[foreign]` is read from its headers into a bindings module of `extern c` declarations, so no program writes them by hand. Only the functions a program calls are linked: libraries are linked statically by default with unused functions left out (dead stripping, LTO where the library has bitcode), and system libraries such as libc dynamically. Rust, Python and TypeScript bindings are not part of the language for now (IDEAS.md); a Rust crate is reached through its C ABI.
- Each importer is to try in the lab, C first.

#### Foreign values and foreign objects

What crosses from a foreign library is one of two kinds.

- **Foreign values** are data the binding can convert: numbers, strings, lists, dicts, tuples, dataclasses, C structs, Rust structs and enums it can mirror. They are copied into Strata values, with no identity, and are used like any value.
- **Foreign objects** are everything else: a NumPy array, a scikit-learn model, a Rust `regex::Regex`, a C pointer to a struct the program doesn't own. Each is held by a **handle**.

```strata
fn fitted_slopes(cap sk: Sklearn, x: List[List[f64]], y: List[f64]) -> Result[List[f64], PythonError] {
  regression := sk.linear_model.LinearRegression()!
  regression.fit(x, y)!
  regression.coef_()
}
```

- **A handle is a capability** (section 6.9). For C, a handle is any `distinct type H = Ptr`; `Ptr` itself is not one. It is passed with `cap` to an extern as to any function (`fclose(cap file)`), and a `mut` handle parameter is a `mut` capability. A record that crosses to C holds a handle as a `Ptr` field, which the program wraps back into its handle type where it uses it. The library's capability, or another handle's method, gives one: `sk.linear_model.LinearRegression()`. It follows every rule of section 6.9: it is held only in parameters and locals, or in a structural record of capabilities, never in a named record's field or a list; it is passed with `cap`; a lambda can't capture it; a test can mock it. A function that touches a foreign object says so in its signature.
- **Methods** come from the library's declarations (a class's stubs, a Rust `impl`, nothing for C) and are called as Strata methods.
  - A Python method can always raise, so it gives `Result[T, PythonError]`. A TypeScript method gives `Result[T, TsError]`.
  - A Rust method gives what Rust gives. A Rust panic is caught at the boundary: it gives `Err` of the binding's error type when the method returns a `Result`, and is a panic of the calling task otherwise.
  - A Rust struct that only borrows (fields with lifetimes, such as `regex::Match`) is read as a record of its getters' values, copied, so no lifetime crosses into Strata (to try on a second crate).
- **Fields and attributes.**
  - A Rust `pub` field, and a field of a C struct reached through a handle, are read with field syntax, `matcher.pattern`: reading one runs no code.
  - A Python attribute is read with a method call, `regression.coef_()`, and gives a `Result`: reading it can run code (a `@property`) and raise. Setting one is `mut regression.set_coef_(v)`.
- **Operators and protocols** map onto core's contracts:
  - Python's `__add__` … `__pow__`, `__eq__`, `__lt__`, `__getitem__`, `__setitem__`, `__iter__`, `__len__` and `__str__` become `Add` … `Pow`, `Eq`, `Ord`, `Index`, iteration, `len` and `Display`. `a + b` adds two NumPy arrays. An operator gives its contract's type, never a `Result`, so an exception raised in one (two arrays of different shapes) is a panic, as integer overflow is; the named method (`a.add(b)`) gives a `Result` instead.
  - Rust's `std::ops` contracts, `PartialEq`, `PartialOrd`, `Display` and `Iterator` map the same way.
- **Lifetime.** A Python or Rust handle is counted like any Strata block (section 10.1). When the last reference goes, the binding releases the Python reference, or runs the Rust `Drop`. No `close` is written. A C handle is never freed by Strata: it is a `Resource` when a c_bindings module names its `close` (section 11.1), since a header doesn't say who frees what.
- **Across tasks.**
  - Every Python object lives in the interpreter, on its `OwnThread` actor. A call on a handle, from any task, is a request to that actor, and the calling task parks until the answer comes. Any task may hold a Python handle. A handle given to another task is a new handle on the same object (the actor takes one more Python reference), counted and released by that task alone, so no count is shared between threads.
  - A Rust handle may be given to another task only if its type is `Send`, which rustdoc states. Otherwise it stays in the task that made it.
  - A C handle may be given to another task unless a c_bindings module says otherwise.
  - TypeScript objects live in the worker, and calls are requests to it, as for Python.
- **Without types.** A Python or TypeScript object with no declared type is a handle of type `PyObject` or `TsObject`. It is reached by name: `obj.call("fit", args)`, `obj.get("coef_")`. Each gives a `Result` holding a converted value or another handle.
- **No identity in Strata's sense.** A handle has no `==` or hash of its own, only the foreign `__eq__` or `PartialEq` mapped to `Eq` where the library has one. `same(a, b)` says whether two handles hold the same object.

### 11.3 To try in the lab


- The TypeScript importer, on zod.
- Python results typed from `.pyi` stubs.
- `Send` on a crate where it decides something, and borrowing structs read as records of their getters.
- Tuples and lists of tensors across C, which TorchScript models need.
- c_bindings modules: an extern replaced, an `impl` for a binding's type, a law `by assume`.
- Foreign objects as capabilities: methods, Rust and C fields read with field syntax, Python attributes as methods, operators and protocols mapped onto core's contracts, counted handles released on the last reference (Python's reference, Rust's `Drop`), Python calls as requests to the interpreter's actor, `Send` deciding which Rust handles cross tasks, `PyObject` and `TsObject` for untyped objects. Measured on NumPy arrays and a scikit-learn model, and on `regex::Regex`.

### 11.4 Laws

Sketched. Those marked *checked* are proven on the compiler's code.

```strata
// checked: a Resource is closed, returned or given to a task on every path out of a block holding it
law resource_duty_met(d: Definition, block: NodeIndex, path: Path)
  requires holds_resource(d, block) && exits(path, block)
  holds closes(path) || returns_it(path) || gives_to_task(path)

// checked: an extern of a c_bindings module agrees with the library's declaration it replaces
law c_bindings_agree(written: Definition, library: Library)
  requires replaces(written, library)
  holds foreign_signature(written) == declared_signature(library, symbol(written))

// checked: verify runs no extern that isn't pure
law fuzz_only_pure(f: Definition where is_extern(it), run: VerifyRun)
  requires runs(run, f)
  holds is_pure_extern(f)

// checked: a foreign object's handle is held only where a capability may be
law handles_are_capabilities(d: Definition, n: NodeIndex)
  requires is_foreign_handle(type_of(d, n))
  holds holds_capability_only(d, n)

// a Python or Rust object is released exactly once, when its last handle goes
law released_once(run: Run, o: ForeignObject)
  requires ended(run)
  holds count(releases(run, o)) == 1 && released_after_last_handle(run, o)

// a non-Send Rust handle never reaches another task
law send_respected(run: Run, h: Handle where !is_send(rust_type(it)))
  holds len(tasks_holding(run, h)) <= 1

// checked: a CString argument holds no NUL
law cstrings_hold_no_nul(d: Definition, call: NodeIndex, i: u32)
  requires passes_cstring(d, call, i)
  holds argument(d, call, i) |> no_nul |> proven(d, _)
```

## 12. The core library

`core` is the package every program has, below std. Its modules are imported in every module and their `pub` names are bare (section 5.3), except `core.runtime`. Core is Strata wherever it can be; what must be C is declared in `core.runtime` with contracts (section 11.1).

### 12.1 Modules

| module | holds |
|---|---|
| `types` | `Bool`, `Option`, `Result`, `Type`, `Never`, the refinements of section 12.2 |
| `numbers` | the integer and float types, `Int`, `Real`, conversions, `OutOfRange`, the named arithmetic of section 12.4 |
| `ops` | the operator contracts, `Eq`, `Ord`, `Hash` (section 12.3) |
| `text` | `String`, `Display`, `Debug`, `concat`, the string functions (section 12.5) |
| `collections` | `List`, `Dict`, `Set`, the ranges, `dict`, `set` (section 12.6) |
| `iter` | `Iterator`, `FiniteIterator`, `Iterable` (section 12.7) |
| `errors` | `Error`, `panic` |
| `task` | `Task`, `Panic`, `Placement`, `carriers` (section 12.8) |
| `channel` | `channel`, `Sender`, `Receiver`, `NoReceiver`, `Reply` |
| `resource` | `Resource`, `Capability` |
| `memory` | `Ref`, `Weak`, `Owned`, `Atomic`, `Mutex`, `same` (section 12.9) |
| `keys` | `Key` (`Defined`, `Made`), `Argument`, `ModulePath`, `Id` (section 12.10) |
| `foreign` | `Ptr`, `CString`, `Machine`, `ForeignError` (section 12.11) |
| `simd` | `Vector`, `width`, `Chunk`, `chunks`, `Lanes`, `ROA`, and the functions across lanes (section 12.13) |
| `runtime` | the C runtime's declarations (section 12.12); never bare |

### 12.2 Types

- **Numbers:** `Int` (any size), `Real` (exact rationals), the machine integers `s1` … `s128` and `u1` … `u128`, the floats `f16`, `f32`, `f64`, `bf16` (section 7.3).
- **Refinements of `Int`**, each a plain refinement, so a value outside one is an obligation like any other (section 8.1):

| type | is | so |
|---|---|---|
| `Natural` | `Int where it >= 0` | 0, 1, 2, … (ℕ with 0) |
| `Positive` | `Int where it > 0` | 1, 2, 3, … (strictly) |
| `Negative` | `Int where it < 0` | −1, −2, … (strictly) |
| `NonZero` | `Int where it != 0` | |

  Each name means the same in every language: `Positive` never includes 0. `NonEmpty[T]` is `List[T] where len(it) > 0`, and `NonEmptyString` is `String where byte_len(it) > 0`.
- `Bool` is the sum of the atoms `True` and `False`, written `true` and `false`. `()` is the empty tuple.
- `Option[T]` is `Some(T) | None`, `Result[T, E]` is `Ok(T) | Err(E)`, `Never` is the empty sum, and `Type` the type of types (section 6.1).
- **Types as values.** A `Type` value reads `name`, `parameters`, `kind` and `fields` (core's `TypeView`). Its kind is one of (user, 2026-12-12): `BuiltinKind` for every type core declares (numbers, `String`, `Bool`, `List`, `Dict`, `Set`, `Option`, `Result`, …), which generic code never takes apart or builds from parts but reaches through its own impls; else `RecordKind` with its `fields` or `SumKind` with its `members`; and, for a member a sum declares, `AtomKind` (`Empty`) or `WrapperKind` (`Square(f64)`), a record member being `RecordKind`. `Kind` is `MemberKind | SumKind { members }`: `MemberKind` holds every kind but `SumKind`, and is the type of `m.kind` for a member `m` known while compiling (user, 2026-12-12). `fields` are a record's fields, none for another kind. A field is `{ name: String, type_: Type, public: Bool, default: Option[Expression] }`, as section 3.6's `Field` is; `default` waits for core's `Expression` type (user, 2026-12-09). These are values only while compiling (section 6.7). Type functions (`Patch[T]`, section 6.7) read these while compiling. `T: Record` bounds a type parameter by kind: `T` is a record type; `T: Sum` likewise takes a sum type, the whole sum, never one of its members. A field's `default` there is code, not a value: an expression written in its place (`Keep` in `Patch`) is taken as that code, unevaluated. This `Field` describes a type's field as a value; section 3.6's `Field` is the stored node.
- **Logic only.** `for_all((x: T) -> p)` and `exists((x: T) -> p)` state quantified facts in contracts and laws (section 8.4, `witness`). They have no run-time meaning, and code outside contracts and laws can't call them.

### 12.3 Operator contracts, equality and order

```strata
contract Add[Right = Self, Output = Self] {
  fn add(self, other: Right) -> Output
}

contract Index[K, V] {
  fn at(self, key: K) -> V
  fn set(mut self, key: K, value: V)
}

contract Eq {
  fn eq(self, other: Self) -> Bool
  law reflexive(a: Self) holds a == a
  law symmetric(a, b: Self) holds (a == b) == (b == a)
  law transitive(a, b, c: Self)
    requires a == b && b == c
    holds a == c
}

contract Ord: Eq {
  fn lt(self, other: Self) -> Bool
  fn le(self, other: Self) -> Bool {
    self < other || self == other
  }
  law irreflexive(a: Self) holds !(a < a)
  law transitive(a, b, c: Self)
    requires a < b && b < c
    holds a < c
  law total(a, b: Self) holds a < b || a == b || b < a
}

contract Hash: Eq {
  fn hash(self) -> u64
  law agrees_with_eq(a, b: Self)
    requires a == b
    holds a.hash() == b.hash()
}
```

- **The operators:** `Add`, `Sub`, `Mul`, `Div`, `Rem`, `Pow`, `Neg`, `BitAnd`, `BitOr`, `BitXor`, `Shl`, `Shr`, written as section 2.5's table says. A binary one is declared `contract Add[Right = Self, Output = Self]`, so its `Right` and `Output` are `Self` unless an impl names them: `impl Mul[s64, Money] for Money` is `Money * s64` giving `Money`. A type has at most one impl of an operator contract per `Right`: `Output` is decided by `Self` and `Right`, so `x + 1` always has one meaning. `Neg` has one method, `neg(self) -> Self`.
- `Index` is `[ ]` (section 2.5). A `List`, a `String`'s parts and an `Array` implement it for every integer type, so `xs[0]` and `xs[i]` with `i: u32` both work, each requiring the key in range. Its key may be any type: an integer, a string, a range, or a tuple of them, which several indices give (`m[i, j]`, `a[0, 1..3]`); a type implements `Index` once per key type it takes. A `List`'s `at` requires `0 <= key < len(self)`; a `Dict`'s requires `self.contains(key)`, and its `set` inserts or replaces. Both have `get(key) -> Option[V]`, which never fails. A slice is `at` with a range; an array's slice given to a call is a view (section 12.6).
- `Ord`'s `gt` and `ge` are written from `lt` and `le` the same way. `Eq`, `Hash`, `Debug` and `Display` have a built-in impl for every type (section 6.6); `Ord` is core's, for the numbers and `String`, and has no other impl.
- A float's `Eq` and `Ord` are IEEE's, which with finite values only are an equivalence and a total order (section 7.3).

### 12.4 Numbers

- **Conversions** between machine integers are one generic family: for each pair of signedness, two impls over the widths, guarded by `where` (section 6.7): total when every source value fits the target (`m <= n` between two of the same signedness, `m < n` from unsigned to signed), a `Result` otherwise.
- **Conversions** are core's one overload: `elaborate` picks the one for the argument's type, refinement included, as it picks an operator's impl, and the result type comes with it. They are named by the target type: `s8(x)` … `u64(x)`, `f16(x)`, `bf16(x)`, `f32(x)`, `f64(x)`, `Int(x)`, `Real(x)`. Each gives a plain value when every value of the argument's type fits (its refinement included), and `Result[_, OutOfRange]` otherwise (section 7.3).
- Floats to integers: `truncated_s64(x)`, `rounded_s64(x)`, `floor_s64(x)`, `ceiling_s64(x)` and the same for every integer target, each a `Result[_, OutOfRange]`.
- **Named arithmetic** on machine integers, for when overflow is wanted: `wrapping_add`, `wrapping_sub`, `wrapping_mul`, `saturating_add`, `saturating_sub`, `saturating_mul`, `checked_add`, … (giving `Option`), `rotate_left`, `rotate_right`, and `wrap_u8(x)` … to keep an integer's low bits.
- On floats: `sqrt`, `abs`, `min`, `max`, `floor` and `ceiling`, each with the obligation that its result is finite. There is no `exp`, `ln`, `sin`, `cos` or other transcendental function in core.
- **Powers.** The exponent of `**` is an integer. On an integer type, `a ** n` needs `n >= 0`. On a float, `x ** n` (`n: Int`) is repeated multiplication by squaring, with each product rounded to the type; a negative `n` gives `1.0 / x ** -n`. A real or float exponent does not exist.
- `/` and `%` on integers are Euclidean (section 7.3). `min(_a, _b)` and `max(_a, _b)` work on any `Ord`.

### 12.5 Text

- A `String` is valid UTF-8, read by byte offsets (section 7.4). `byte_len(s)`, and its parts as iterators: `s.bytes()`, `s.code_points()`, `s.graphemes()`. `s.slice(a, b)` requires `a` and `b` to be on code point boundaries. `code_points()` gives `CodePoint`s, `u32 where it <= 0x10FFFF && !(0xD800 <= it <= 0xDFFF)`; `graphemes()` gives `String`s.
- Bytes are `[..]u8`, with no name of their own (user, 2026-12-07: a plain alias is refused by R1c, section 6.1). `String.from_utf8(b: [..]u8) -> Result[String, InvalidUtf8]` is the one way from bytes to text, where `InvalidUtf8 = { at: Natural }` gives the first bad byte's offset. `s.to_bytes()` goes back.
- `Display.text(x)` is what a user reads; `Debug.debug(x)` what a programmer reads (`dbg` writes it). An f-string is `concat` of its parts' `text` (section 2.7).
- `trimmed`, `lowercase`, `uppercase`, `split`, `join`, `starts_with`, `ends_with`, `contains`, `replace`, `parse_int`, `parse_float`, each total or giving a `Result`.

### 12.6 Collections

- **`List[T]`:** `len`, `push`, `pop`, `insert`, `remove`, `map`, `filter`, `flat_map`, `fold`, `all`, `any`, `find`, `sorted`, `reversed`, `take`, `drop`, `slice`, `contains`, `enumerate`, `zip`, and `+` to concatenate. An update is in place when the list is held once (section 10.1).
- **`Dict[K: Hash, V]`:** `d[k]`, `get`, `contains`, `insert`, `inserted` (a copy with one entry set), `remove`, `keys`, `values`, `items`, `len`. `mut d.entry(key, or: value)` lends the key's value, as `mut d[key]` does (section 6.11), adding it with `value` first when the dict lacks it: `mut groups.entry(word, or: []).push(x)`, `bump(mut counts.entry(word, or: 0))`. It is written only before a call that changes it, or as a `mut` argument. Its items come in an order that depends on its contents alone, so two equal dicts give the same order (section 7.2); which order isn't promised. A `Set` likewise.
- **`Array[T, size: usize?]`** (user, 2026-12-07), the one array type, a type function matching on `size` while compiling. `Array[T]`, written `[..]T`, has its length at run time: a fat pointer (data and length) to elements packed on the heap. `Array[T, n]`, written `[n]T`, holds exactly `n` elements inline, in a field or on the stack, with no pointer, and is lent as an `Array[T]` without a copy. Both index against a length always known (checked or proven) (section 6.1). `List` is the general sequence; an array is for plain data laid out flat. `xs.to_fixed_array()` converts a list, requiring its length to be `n` (section 6.7). **An array is one block** (user, 2026-12-14), as a list is: its block header word, then the count of elements written, the length, and the elements packed at their own size. The array value is the block's address; the array of no elements is the null word. There is no record: a read of the length or an element is one load from the block. **A part is a view for a call** (user, 2026-12-14): a part `a[i..j]` is never a type you can store. `a[i..j] = v` writes into `a` in place (sugar for `Index.set`); `b := a[i..j]` binds a new array holding a copy; `f(a[i..j])` lends `f` a view, a pointer to `a`'s element `i` and the length `j - i`, with no copy, for the call: its reads see `a`, and when `f` takes it `mut` its writes land in `a`. A function that keeps the parameter (stores it, returns it, binds it to another name, captures it, or passes it where a view can't go) takes a block, and the call copies the part there. Lowering: a `[..]T` parameter that each use in its function's body and contracts only reads or writes through (its length, its elements, or as an argument a view can be in turn) is a view, two words, the address its elements are read from and the length; a whole array passes as its own address and length, which costs nothing to build, and a `mut` one is first made unshared where it is. A call through a function value or a contract passes the block. A change writes where it is when the block is held once, else copies the whole block first. `[n]T`'s length is always `n` (an invariant of the type) and its `len` the type's `n`, read while compiling. Inline storage (2026-12-10): a `[n]T` of one-word plain elements (machine integers up to 64 bits, floats, sums of atoms), `n` from 2 to 8, is held in place, one word per element, on the stack and inside records; any other `[n]T`, and one a generic type, tuple, function or sum holds, stays the record in a block.
- **SIMD** is the `simd` module (section 12.13): `Vector`, `ROA`, chunks.
- **`Set[T: Hash]`:** `contains`, `insert`, `remove`, `union`, `intersection`, `difference`, `len`.
- **Ranges:** `Range[T]` is `{ start: T, end: T }`, written `a..b`; `RangeInclusive[T]` is `{ start: T, last: T }`, written `a..=b`; `RangeTo[T]` is `{ end: T }`, written `..b`; `RangeFrom[T]` is `{ start: T }`, written `a..`. Each operator is the record literal, and core has no function that builds one. A range is a value: iterable, and a slice when indexed with.
- `dict(pairs)` and `set(items)` build what `Dict { … }` and `Set { … }` write (section 2.7).
- **Laws** sit next to the functions they are about, so the ladder finds them by the types in an obligation (section 8.3): `slice_step`, `slice_all`, `map_append`, `set_push`, and the like. std's `lemmas` module moves here.

### 12.7 Iteration

- `Iterator[T]` has `next(mut self) -> Option[T]`. `FiniteIterator[T]` is one proven to end, which `for` loops in a proof need. `Iterable[T]` has `iter(self)`, and `for x in e` takes any `Iterable`.
- `map`, `filter`, `take`, `drop`, `enumerate` on an iterator are lazy: they build adapters, and nothing runs until a value is asked for.
- A `Receiver[T]` is an `Iterator[T]` (section 9.3).

### 12.8 Tasks and channels

- `Task[T]`, the handle `spawn` gives (section 9.1); `Panic`, what a supervised task's `await` gives on a panic, with its message and trace.
- `Placement` and `carrier_count()` (section 9.9).
- `channel()` and `channel(capacity: n)`, `Sender[T]` with `send` and `close`, `Receiver[T]` with `recv`, `NoReceiver`, and `Reply[T]` (section 9.3).
- A `select`'s `clock.after(d)` arm gives a core `Deadline = { at: s64 }`, a time on its clock in nanoseconds, which the runtime waits on; so core never names std's `Clock`.

### 12.9 Resources and memory

- `Resource` has `close(self)`; `Sender` implements it (section 9.3). `Capability` has no methods (section 6.9). Core declares no capability: std does (section 13).
- `Ref[T]` and `Weak[T]` (section 10.6), built late; `Owned[T]` (section 10.7); `Atomic[T]` and `Mutex[T]` (section 10.8), to build. `same(a, b)` says whether two handles share one value.

### 12.10 Keys and compile time

- `Key` (section 3.1) has `Eq` and `Hash`, and exists only while compiling. A type reads its key as `T.key` (or `t.key` on a `Type` value), a `Field` read from a type as `f.key` (section 6.7). Hashes are the compiler's own, not offered to programs.
- There is no `KeyPath` (user, 2026-12-10): `R.field` is no expression; a field is passed as a lambda (`(r) -> r.field`), and a field picked while compiling is read with `f.get(value)`.

### 12.11 Foreign values

- `Ptr`, a pointer C made; a handle type is `distinct type H = Ptr` (section 11.1).
- `CString` is `String where !it.contains("\0")`.
- **Number sums** (user, 2026-12-07), bounds read as one member each (section 6.7): `MachineInteger` is `Signed[_] | Unsigned[_] | usize`, `MachineScalar` is `MachineInteger | f16 | f32 | f64 | bf16`; `Scalar` is `MachineScalar | Int | Real`; `Machine` is `MachineScalar | Bool`, C's scalar types; array elements are meant to be `Plain` (section 6.7).
- `ForeignError = NotFinite | NullString | NotUtf8 { at: usize } | Thrown { code: s32, message: String }`, the error of an extern that returns `Result[T, ForeignError]` (user, 2026-12-08).

### 12.12 The runtime module

- `core.runtime` holds the `extern c` declarations of the C runtime: allocation and counts, park and unpark, timers, descriptors, helper calls, stacks (section 9).
- Only core and std may import it. A program never does: it waits through channels and capabilities, never by parking a task itself.
- Its contracts are part of the trusted base (section 8.6), and `verify` fuzzes those of its `pure` declarations.
- Three things write without a capability, through the runtime directly: a panic's message and trace, `dbg`, and the deadlock report.

### 12.13 SIMD (user, 2026-12-07)

SIMD happens only where a program uses the `simd` module: no syntax is given to it, and the compiler never vectorises on its own (section 14.5). The vector operators are core's contracts implemented for these types.

```strata
use simd.{ROA, Lanes}

type Vec3 = { x, y, z: f32 }

/// Rotates every point by `angle` radians about the z axis.
fn rotate_z(mut points: ROA[[..]Vec3], angle: f32) {
  cosine := cos(angle)
  sine := sin(angle)
  for c in simd.chunks(points.len) {
    p := points[c]
    points[c] = Lanes[Vec3] { x: p.x * cosine - p.y * sine, y: p.x * sine + p.y * cosine, z: p.z }
  }
}

/// Adds `offsets` to `points`, row by row.
fn translate_each(mut points: ROA[[..]Vec3], offsets: ROA[[..]Vec3])
  requires points.len == offsets.len
{
  for c in simd.chunks(points.len) {
    points.x[c] += offsets.x[c]
    points.y[c] += offsets.y[c]
    points.z[c] += offsets.z[c]
  }
}

/// The sum of every point's length.
fn total_length(points: ROA[[..]Vec3]) -> f32 {
  simd.sum(points.lanes().fold(simd.splat(0.0), (total, p) -> total + sqrt(p.x * p.x + p.y * p.y + p.z * p.z)))
}
```

- **`Vector[S: MachineScalar, lanes: usize?]`**: SIMD lanes of a machine number, lowered to LLVM's `<lanes x S>`. With `lanes` left out it is the target's width for `S` (section 14.5, `--cpu`). Arithmetic, comparisons, `sqrt`, `abs`, `min` and `max` work **lane by lane**, between two vectors and between a vector and one `S` (`v * c`). Only the functions across lanes mix them: `simd.sum`, `simd.min_of`, `simd.max_of`, `simd.select(mask, a, b)` and the shuffles.
- **`simd.width(S) -> usize`**: the target's lane count for `S`, evaluated while compiling (its argument is a type). `simd.splat(x: S) -> Vector[S]` repeats one value; `Vector(xs)` converts a slice of exactly that many elements.
- **Chunks.** `simd.chunks(len)` gives the `Chunk`s that cover `0..len`, each `width` consecutive indices with a mask; every one is full but perhaps the last, whose mask turns off the lanes past `len`. So one loop covers every element, with no second loop for the rest.
  - `xs[c]` on an array of `S` is a `Vector[S]` reading only the lanes on (the others read 0), and `xs[c] = v` writes only those. `xs[c] += v` is `xs[c] = xs[c] + v`.
  - `c + offset` is the chunk moved by `offset`, mask kept, to reach another row of a flat matrix (`out[c + i * n] += b[c + k * n] * a[i * n + k]`).
  - A chunk of `chunks(len)` is in bounds for any array of length `len`; a loop over several arrays `requires` their lengths, and the static rung proves each access.
  - **Verifying chunks** (2026-12-14). The logic holds a `Chunk` as its word, an integer: `word_of` and `value_of` between a chunk and an integer are that integer, so `chunk(start, count)` is `start * 256 + count`, and `c.start()` and `c.count()` are its quotient and remainder by 256 (linear: division by a constant). `xs[c]` and `xs[c] = v` require `c.start() + c.count() <= xs.len()`, an obligation at each call like any `requires`; proven, the call takes the function without the check (section 8.11). A `for c in chunks` loop gives each `c` the facts of `Chunks.next`'s `ensures` (`chunks_inside`): `c = s * 256 + k` with `0 <= k < 256` and `s + k <= length`, where `length` is the iterator's; so `for c in xs.chunks() { xs[c] … }` needs no invariant, and a loop over several arrays only their lengths. Options weighed: `Chunk` as a record `{ start, count }` (a block, or two words, where it is one word now); `start` and `count` as functions known by contracts only (each fact restated at every call; nothing ties `chunk`'s result to them without inlining); the word as an integer was taken: no new sort, and the encoding is the code's.
  - **Lanes in the logic** (2026-12-14). Each vector the walk meets has a lane law: what its lane `k` is, from lane `k` of what it is made of. `xs[c]` with `c` a variable: an element on the lanes below `c.count()` (known by its lane type's range) and 0 above; `splat(x)`: `x`; `a + b`, `-`, `*`, `/`: the operator on the two lanes (a scalar operand is its splat); `min`, `max`: the lesser, the greater; `select_(m, a, b)`: `m`'s lane `k` ? `a`'s : `b`'s; the wrapping operations, `abs` and `sqrt`: any value of the type. A mask's lane `k` is the comparison of the two lanes, `k < count` for `lanes_below`, and `&`, `|`, `inverted` of masks' lanes. A vector carries the counts of the chunks whose lanes it has on, as lowering does: those of all its operands. `a + b`, `-`, `*` and `/` on integer lanes state one obligation, **lanes on hold**: at one fresh lane `k`, with `0 <= k < lanes` and `k` below each count on, the result is in the lane type's range, and a divisor is not 0 nor, on signed lanes, -1 under the least value. Proven at an arbitrary lane, it holds at every one; no quantifier reaches the solver, and a lane's range is a fact only of the lanes the claim reads. Proven, lowering calls the operation without its lane check (`add_proven`, …; a division with lanes off fills them with 1 first, `div_proven_on`). Options weighed: an SMT array (or a lambda) for each vector, with the lane laws as quantified axioms, and `n` scalars per vector; the lane laws worked out at the one lane were taken: the terms grow with the expression, not with the lane count, and nothing is quantified. Float lanes (`f32`, `f64`, `sqrt`) are not in the logic: their obligations are not stated, and their checks stay.
  - An obligation of an operation on vectors (a float's result finite, section 12.4) is about the lanes on only. The compiler knows the lanes on statically, with nothing kept at run time but the chunk's own mask: `xs[c]` has `c`'s lanes on, a variable bound once to a value has its lanes, an operation has the lanes on in all its operands, and a parameter, a `splat` or a value from a call has every lane on. Each operation fills the lanes off right before it with what it needs, so a lane off never fails and never changes a result: 0 in a dividend, in `+`, `-`, `*`, in `sqrt` and in `sum`; a lane on in a divisor; the greatest lane for `min_of`, the least for `max_of`.
- **`Lanes[T]`**, for a record `T` of machine numbers: the same record with each field a `Vector`, one chunk of rows (`Lanes[Vec3]` is `{ x, y, z: Vector[f32] }`). The width is the one of `T`'s widest field.
- **`ROA[A]`** (a record of arrays), for `A` an array of records `T` (`[n]T`, `[..]T`, or `[]T` to grow): a type function giving a record with one column per field of `T`, each the same kind of array of that field's type. All columns have the same length, an invariant of the type: a column is changed element by element, and its length only through `push` and `pop` of whole rows.
  - `rows.x` is a column, an ordinary field. `rows[i]` is the row `i`, a `T`; `rows[i].x = v` is `rows.x[i] = v` (a place, section 2.8). `rows[c]` with a chunk is a `Lanes[T]`, and `rows[c] = l` writes it back.
  - `rows.lanes()` iterates over `rows[c]` for each chunk, to read: with `fold` and `map` it gives sums and new columns.
  - Columns of a fixed-size `ROA` start apart by a size that isn't a multiple of 4 KiB, so they don't share cache sets; a heap one is allocated the same way. This is layout, not a change to the program.
- `simd.update(mut rows, f: (Lanes[T]) -> Lanes[T])`, `simd.map` and `simd.fold` are written in Strata over `chunks` and `lanes`, for the common one-input cases. Several inputs use a `chunks` loop.
- **`Flat[T, Kept = Never]`** (a tree as tables; user, 2026-12-17) is a core type, made by type functions, for a recursive type `T`. It holds a tree of `T` values in a few lists, with no box per node. A node is named by its id, a `u32` index into the tree.
  - **One tree for the family.** The nodes are the values of `T` and of every type in its family: each record or sum that `T` reaches through fields, members, list elements and options and whose values may nest without bound, because it is recursive or reaches a recursive type (user, 2026-12-17). All of them share one id space. A type need not lead back to `T`: the family of the compiler's `Definition` holds `TypeParameter`, `Clause`, `Expression`, `Pattern`, `Statement`, `Parameter`, `Arm`, …, so no expression inside a definition is boxed. A type that reaches no recursive type (`Id`, `ParameterMode`) is a plain value of the row that holds it. Each member of a family sum (`Sort(usize)`, whose one field is `value`; an atom, which has none), and each family record, is one **node kind**, with one exception: a family record whose one family field is a sum that no other family type names (`Expression = { type_, form: ExpressionForm, place }`) **wraps** it. The record and its member are one node, of the member's kind, whose fields are the record's other fields followed by the member's (`Call { type_, place, target, arguments }`). So an expression is one node. The kinds with a field come first, those with none last.
  - **Two words a node** (2026-12-17). `nodes` holds two words for each node. The first, its head, is the node's kind (bits 0 to 15), how many words its fields take in `words` (bits 16 to 19), and where its fields are (bits 61 to 63). The second is the fields themselves when they are plain and take at most one word, so such a node is read with nothing more. Otherwise it is where they start: in `words: []s64`, for a kind of several plain words, packed as a record's fields are (section 10.2), or in `kept: []View[T]`, for a kind with a field that holds a counted value (a `String`, an `Int`, a list). Pushing, reading and rewriting have no code per kind, so they cost the same for 4 kinds and for 107. Tables of rows per kind were built first: a push then had a branch and its slots for each kind, and a table of 107 lists was changed at each push. Children lists are ranges of one list, `children: []u32`. A field is stored so:
    - for a family type, an id;
    - for `F?` of a family type, an id plus 1, with 0 for none;
    - for `[]F` of a family type, a range of `children`;
    - for any other type, the value as it is.
  - **Kept types.** A member of `Kept`, a sum of the kept types (`Never` for none), is not part of the family, even where it names the family: its fields are stored as values, not as children. So in `Flat[Expression, Type]` a type is never a node of the tree.
  - **Building.** `tree.push(node)` appends a node and gives its id. Its children are ids already given, so children come before their parent (section 3.1's postorder) without sorting.
  - **Reading.** `tree[i]` reads node `i` as a `View[T]`. `View[T]` is a sum with made members (section 6.7), one per node kind, with the kind's name and fields, each family field an id. So `match tree[i] { Call { target, arguments } => … }` is written as for `T`, and `arguments` holds ids. A view is held in place, up to 12 words with its tag, and is lent by the tree: a read builds no box, counts nothing, and loads only the fields its arm uses. A family with a kind of more words has its views in blocks, all in `kept`.
  - **Changing.** `tree[i] = view` rewrites node `i`, and every id stays. The fields of a node in `kept` are rewritten where they are; those of several plain words are added at the end of `words`, and the former ones are left unused.
  - **Storing.** When no node is in `kept`, `tree.columns()` gives `nodes`, `words` and `children`, lists of plain words that can be written to a file, and `flat.of_columns` makes the tree of them again after one pass over the nodes, a `Result`: it refuses a node whose kind is none of the tree's, whose head marks another layout than its kind's, whose words reach past `words`, whose list range reaches past `children`, or that refers to a node not before it, so no read of the tree it gives goes past its lists; a list mapped from a file kept as it is when its block has room for 6 more nodes or 11 more words: a read may load a few words past a node's last.
  - It replaces the compiler's hand-written flat forms (`syntax.flat`, its payload columns, its builder and `unflattened`) once elaboration, settling and type places build and read `Flat[Expression, Type]`.

### 12.14 Laws

The laws of core's contracts are those above (`Eq`'s, `Ord`'s, `Hash`'s), obligations of every impl. Further laws, sketched, proven on core:

```strata
// sorting keeps every element, and only those
law sorted_permutes[T: Ord](xs: List[T])
  holds len(xs.sorted()) == len(xs) && xs.all(x -> xs.sorted().count(x) == xs.count(x))

// concatenation keeps lengths
law append_len[T](a, b: List[T])
  holds len(a + b) == len(a) + len(b)

// mapping distributes over concatenation
law map_append[T, U](a, b: List[T], f: (T) -> U)
  holds (a + b).map(f) == a.map(f) + b.map(f)

// a dict holds what was inserted, and nothing else changed
law insert_then_get[K: Hash, V](d: Dict[K, V], k, other: K, v: V)
  holds d.inserted(k, v).get(other) == (if other == k { Some(v) } else { d.get(other) })

// a range has as many elements as its bounds say
law range_len(a, b: Int)
  requires a <= b
  holds (a..b).len() == b - a
```

## 13. The standard library

std is the package above core that programs import by `use std.…`. It is written in Strata, and reaches the outside world only through capabilities. This section gives its outline; each module's own documentation gives the rest.

### 13.1 Capabilities

| capability | gives | in tests |
|---|---|---|
| `Console` | standard input, output and error; `print` (section 6.9) | a do-nothing mock |
| `Files` | files and folders | a temporary folder |
| `Net` | TCP connections and listeners | a mock |
| `Clock` | the time, sleeps, `after` | `VirtualClock` (section 9.7) |
| `Random` (built late) | random bytes and numbers | `SeededRandom`, seeded per test like the scheduler, a concrete test capability (section 6.10) |
| `Process` | programs run, exit code | a mock |
| `Terminal` | raw mode, size, keys | a mock |

- The runtime gives them to `main`'s parameters by their full paths, through the entry point the compiler generates for the program. A test asks for them as parameters (section 6.10).
- A capability's own code is the only place `assumed` is written in std (section 8.1).

### 13.2 Modules

- **Data:** `json`, `toml`, `regex`, `unicode`, `utf8`, `typing`, `code`.
- **Programs:** `cli` (`derive CommandLine`), `term`, `process`, `fs`, `io`, `time`.
- **`derive CommandLine`** reads a command line into a record of options or a sum of commands. A record's field is, by its type, a flag (`Bool`, `--name`), an option (`T?`, `--name VALUE`), a required argument (`T`, in field order) or the arguments left (`[]T`); its doc is its help, and may start with `-x` (a short name), `--name` (its flag; a `[]T` with one is an option given any number of times), `[NAME]` (a `T?` read as an optional argument) or `--` (a `[]T` read after `--`). Names are written in kebab case. A sum's members are commands, each a record or an atom: `--help` after one prints its usage, otherwise the list of commands; a mistake prints the message and that usage on standard error. `parsed[T](program, words)` gives `T ! Refusal`; `main`'s options parameter is read by `command_line[T]`, which ends the program with 0 after `--help` and 2 after a mistake.
- **Networks:** `net`, `http` (a client, and a server with a `Router`; handlers run in a task of their own, each request's work in an `arena`, section 10.3), `web` (pages as values, live pages through `serve_app`).
- **Concurrency:** `actor(initial, update)`, with `ask` over a `Reply` (section 9.6); subscriptions send back a receiver (section 9.3).
- **Numbers:** `array`, N-dimensional arrays over `Array`, with BLAS for products.
- **Storage:** `sqlite`, `orm` (the mapping between records and tables; every operation on the `Database` capability).
- **Agents:** `agent`, an LLM loop with tools.
- Calls into Python, Rust and TypeScript are bindings (section 11.2), not std modules: `std.python`, `std.rust` and `std.ts` give way to them.

### 13.3 Built late

- `Random` and `SeededRandom` (std has no random source: session ids are the clock and a counter today).
- Streaming HTTP responses: a response's body is `[..]u8 | Stream(Receiver[[..]u8])`.
- std's `lemmas` moves to core, next to the functions (section 12.6).

## 14. Commands

The `strata` command reads, changes, checks, proves, builds and runs code. This section says what each command does, and how it looks to a person at a terminal and to a program or an agent reading its output.

The rebuild builds `check`, `build`, `run`, `test`, `verify`, `view`, `edit` and profiling first; the other commands of this section come after L7 (REBUILD.md, "After L7: tools").

### 14.1 At a terminal, and elsewhere

Every command behaves in one of two ways, decided when it starts:

- **At a terminal**: standard output is a terminal (and, for pickers and the editor, standard input too). Output is coloured and highlighted, long output goes through the pager, and a command missing its target opens a picker.
- **Elsewhere**: a pipe, a redirect, an agent's shell. Output is plain text, never paged, and a missing target is an error saying what to give. Everything a command does at a terminal it also does elsewhere, with the same result: only the presentation differs.
- `--json` on every command writes its result as JSON instead, for editors and agents: one object per result, one per line for the commands that stream (`check`, `verify`, `test`, `build`, `run`), with the same fields the text shows (place, verdict, message, code as text). The fields are part of the command's interface: one is never renamed or removed without a new version.

**Colour and highlighting.**
- Code is syntax-highlighted wherever it is shown: `view`, `find`, `doc`, a counterexample's input, a hole's goal and context, a failed assertion, a diff. Capabilities, and the contracts they implement, have a colour of their own.
- Verdicts are coloured: proven green, refuted and failed red, fuzzed or unknown orange, a counterexample's input amber. Hashes are dim, holes yellow, removals in a diff red and additions green.
- Colour is on at a terminal when `NO_COLOR` is unset and `TERM` isn't `dumb`. `FORCE_COLOR` turns it on anywhere.

**The pager.**
- Output meant for reading (`view`, `find`, `refs`, `doc`, `history`, `diff`, `holes`, the help) goes through the pager when it is taller than the terminal: taller than the terminal's whole height, not the space left below the prompt. Shorter output is printed as it is.
- The pager is `$STRATA_PAGER`, else `$PAGER`, else `less -FRX`, which keeps colours. `--no-pager`, or `STRATA_PAGER=cat`, turns it off.
- `check`, `verify`, `test`, `build` and `run` stream their results as they come and never page. `edit` never pages.

**Pickers.**
- `view`, `edit`, `find`, `refs`, `doc`, `history` and `tour`, given no target at a terminal, open a fuzzy picker over what they could act on. Typing narrows the list; Enter runs the command on the choice; Escape gives up (exit 130).
- The picker is `fzf` with a preview pane when it is on the `PATH`, else a numbered list narrowed by typing. `STRATA_PICKER=off` turns pickers off, `=list` forces the list.
- Each line holds what is matched: a name, its kind, its signature with its contracts, and its doc's first line, so typing any of them finds it.
- The preview is the command's own output for that line, made by `strata pick-preview`, so any front end (fzf, an editor, the viewer) shows the same thing. Keys switch the preview where a command has several (below).
- The pager starts after the pick, never before.

**Exit codes.** 0 when there is nothing to report; 1 for findings (an error, a refuted or unproven obligation under `--require proven`, a failing test, a certificate that doesn't replay); 2 for a mistake in the command itself; 130 when a picker or the editor is given up.

**Settings** live in `~/.config/strata/settings.toml`, never in a package, and cover only presentation at a terminal: colours and the pager. How code is written is never a setting (section 2.10).

### 14.2 Reading code

**`view [SELECTOR]`** prints code as section 2.10 says.
- The selector is a package (nothing), a module (`shop`), a definition (`shop.total`), a member or method (`Shape.Circle`, `Money.add`), or a binding (`sqlite`, section 11.2).
- `-l`, `--level`: 0 a map of names and kinds, 1 interfaces (signatures, contracts, docs, laws' statements), 2 everything (the default for one definition). `-k`, `--kind`: `fn`, `type`, `contract`, `impl`, `law`, `test`, `extern`, comma-separated (`view shop -k law -l 1` lists a module's laws).
- `--types`, `--core`, `--proofs` (loop clauses, `assert … by` and proofs, hidden otherwise) and `--examples` (each definition's examples, after it; hidden otherwise), as section 2.10 says.
- With no selector at a terminal, the picker lists every definition. Its preview is the definition, then what it calls and what calls it; `ctrl-r` shows its uses, each inside the definition that makes it; `ctrl-t` the tests and laws that name it; `ctrl-v` the definition again. Enter prints the choice, through the pager.

**`find [TEXT]`** finds names: definitions, members, fields and methods, in the package and its dependencies, bindings included. Each result is one line: name, kind, signature, doc's first line, and its place. With no text at a terminal it opens the picker over every name; the preview is the place shown as code with six lines around it.

**`refs [NAME]`** lists every use of what `NAME` refers to, each shown inside the definition that makes it. `--used-by` lists the definitions instead. With no name at a terminal, a picker over every name, whose preview is its uses. At a terminal its results open in a picker too, one line per use, whose preview is the definition around that use, highlighted, with the use marked; Enter shows it through the pager.

**`doc [SELECTOR]`** shows docs as a reader of the API wants them: a module's doc and its `pub` definitions' signatures and docs, then one definition's with its laws and examples. An editor's hover shows the same. With no selector at a terminal, the picker lists every documented name; the preview is its doc.

**`history [NAME]`** lists a definition's changes from git, newest first: an uncommitted change first, then each commit that changed it, with its hash, date, author, subject and structural diff. A commit that only re-encoded the file is skipped. `-n N` shows the last N; `--no-patch` one line per change, saying what changed in words (`body changed`, `doc changed`, `added`). With no name at a terminal, a picker over the definitions, then a second over that definition's changes, whose preview is the change's diff.

**`diff [FROM] [TO]`** shows structural changes, definition by definition: what was added, removed, renamed, and each body's change as code. Renames are shown as renames, since ids say what they are.

**`tour [FILE]`** walks through a change (the branch's, by default) page by page, in reading order, each page a definition's change with its context and verdicts. With no file at a terminal, a picker over the pages.

### 14.3 Changing code

**`edit [SELECTOR]`** writes code after checking it. A module file may also be changed by any editor or tool: the next read checks it as written, and `fmt` reprints it (section 2.10), and `edit` is the way that checks before anything is written.
- **Text piped in** (`strata edit shop < definitions.txt`): the definitions given replace those of the same names in the module, or are added, names matched in their own scopes (section 3.1). An import line given replaces that import.
- **At a terminal, with nothing piped in**: the selected definitions open in `$VISUAL`, else `$EDITOR`, as their canonical text. What is saved is the edit.
  - With no selector, a picker lists the package, each module and each definition (preview: its text); Enter opens the editor on the choice.
  - If the saved text doesn't check, the editor opens again on that text with the errors at the top as comments, each with its line. Saving the text unchanged, or quitting the editor without saving, gives up: nothing is written (exit 130).
  - The editor's text is the whole of what was opened: a definition removed from it is removed, and `edit` lists each and asks before writing. Piped text only adds or replaces; `--rm` removes. Examples the text didn't show (without `--examples`) are kept. Removing a definition removes its examples, listed with it.
- Elsewhere with nothing piped in, `edit` is an error saying to pipe the definitions in, or to pass `--editor`.
- **Writing.** `edit` parses, desugars and elaborates the whole change in memory, checks it with the module and everything that depends on it, and writes only if it checks. A change to several files is written through a journal (`.strata/edit.journal`): each new file is written beside its old one, then all are renamed into place, and a command started after a crash finishes or undoes the journal first. One `edit` runs at a time per package; a second waits on the package's lock. Every command that changes code goes through this path.
- **What it says.** Each warning shows the text as stored where `edit` stored something other than what was written: a `requires` made a refinement (section 2.3), a constructor left out, a reordered field refused with the order to write. Each definition, field or member removed is listed.
- `--rm NAME` removes a definition, and `--rm 'use m'` an import; piped text never removes one otherwise.

**`rename OLD NEW`**, given a definition, rewrites its name and every use of it in the package's text, and keeps its id within the run (section 3.1); the next run draws a new one, so the definition and what depends on it are proven again. `rename` refuses a name taken in the scope, and a name that breaks section 5.6's conventions.

**Modules.** `new NAME` inside a package makes a module (an empty file; `new core.mem`, naming a folder, makes its `module.strata`), `rename` given a module renames its file and rewrites every `use` of it in the package (keys hold the module's path, so a module's rename changes the hashes of the definitions that refer into it, unlike a definition's rename), and `edit --rm MODULE` deletes an empty one; a module with definitions is emptied by `move` or `--rm` first.

**`move NAME MODULE`** gives a definition a new key in another module and rewrites every reference to it in the package.

**`fmt [--check]`** reprints each module file that is not canonical (section 2.10) and names it; with `--check` it names them, writes nothing and exits with 1 when there is one. Before writing it reads the package again from the printer's text, and refuses when that does not check (a printer bug, against `files_canonical`).

**`fix`** writes what the tools can find (and `edit` writes the loop invariants it finds, listing each among its warnings): loop invariants (section 8.3), contracts made refinements, unused capabilities removed (`--dead`), functions that only build a value written as their literal at each call (section 6.4), each shown as a diff and written through `edit`'s path.

**`fix --generalize`** compares siblings (a `match`'s arms, a module's definitions) with names and literals left out. Once two siblings share a shape, it proposes, in this order:

1. a generic over a bound, when the shape is the same over different types;
2. a derive, when the holes depend on each member's or field's type (`map_statement` becomes `derive Children for Statement`);
3. data and a loop, when the holes are arbitrary constants.

A rewrite is offered only when expanding the generic or compile-time code gives back the current tree exactly, exceptions included, so behaviour can't change and no proof is needed. It is shown as a diff, never applied on its own, and `check` may suggest it. It uses the derive hook, type values and loops evaluated while compiling (section 6.7), nothing more. *Open:* how much of each sibling a shared shape must cover, and whether siblings are compared only within a module or across modules.

**`new NAME`** outside a package makes a package: its `strata.toml`, a `main` module, and a `.gitignore` holding `.strata/` (`strata.proofs` is committed, section 8.7).

**`revert NAME [COMMIT]`** puts one definition back as it was before a commit changed it, through `edit`'s path, and shows the diff.

### 14.4 Checking and proving

**`check`** checks the package, or a selector, as its text is written: names, types, mutability, capabilities, the duty to close. It reports each error with its place, the code around it highlighted, and what to write instead where there is one.

**`verify [SELECTOR]`** proves obligations (section 8), reusing the verdicts of the package's committed `strata.proofs` (section 8.7) and writing it back, and streams one line per obligation as it is decided: its place, the condition, the verdict in its colour with the rung that gave it, and for a refuted one its counterexample as code. A law's line shows its `///` doc. It ends with the count per verdict.
- `--rung static|z3|kernel`, `--require proven`, `--assumed` (lists every trusted contract), `--no-cache`, `--jobs N`.

**`test [NAME]`** runs tests, each with its capabilities mocked (section 6.10) and its tasks on a seeded scheduler. It also runs each example the proof cache hasn't proven (section 8.1), the same way. It streams one line per test and example with its `///` doc. A failing example shows what its call gave and what was expected. A failure shows the assertion, the values in it, the trace, and the seed; `--seed N` replays a failing order.

**`holes`** lists the holes left in the package, each with its goal, the types in scope, and its place.

### 14.5 Building and running

**`build`** compiles the program to an executable, through LLVM. It runs the static rung and the kernel on what changed, which are fast, and leaves out every check they or a cached `verify` proved; every other check stays in the program, run while it runs, but a loop's `invariant`: by default it serves the proofs only, and `--check-invariants` (for development builds) checks each one not proven at run time (user, 2026-12-07). Z3 runs only under `verify` and `build --release` (section 8). Goal (user, 2026-12-06): the compiler built cold without Z3 in under 1 s at the least, 100 ms as the target, 10 ms ideally. `--release` adds Z3, link-time optimisation and dead stripping; `--certify` writes the certificate beside it (section 8.8).

**Profiles** (user, 2026-12-10). `build` makes the dev profile, `build --release` the release profile. A program means the same in both: only its speed and memory differ, and its tests run in both.
- Dev: one generic body shared by every instantiation of the same shape.
- Release: one compiled copy of each generic per exact layout, so values sit in place everywhere (section 10.2); larger binaries.

**Optimisations are suggested, not applied** (user, 2026-12-07). The compiler turns the code written into machine code and leaves its algorithm as written, so the binary shipped is the code read.
- The passes come from the profile, with no other `-O` setting. Dev: `opt`'s normal passes and `llc -O0 -fast-isel`, or `llc -O1 -fast-isel` for a package whose `[package]` says `code_generation = "O1"` (the compiler's own, which runs 7–10% faster for it); `core.pages` keeps its own `-O2` part. Release: `-O2` and more inlining, then `llc -O1` with SelectionDAG for instruction selection (14.5% fewer instructions on a scalar Levenshtein than FastISel, 3% on its SIMD form). Instruction selection is a code-generation setting, how LLVM turns its code into machine instructions, not an optimisation applied to the program: dev keeps FastISel for build speed, release uses SelectionDAG. In both, inlining of compiler-made functions (`Dup`, `Drop`, wrappers), non-`mut` values marked constant, and no code at all for a proven check.
- Suggested instead: moving loop-invariant code out of loops, constant branches and dead code, specialising for particular values, unrolling, vectorising (as `Vector` code), inlining larger functions.
- A suggestion is a typed rewrite of the tree, with the definition's key, the edit, and the facts that make it valid. It is made only when the static rung or the kernel proves those facts (the expression is pure, from capabilities; it can't fail, or the loop runs at least once, from proven preconditions), never Z3; otherwise it names the fact missing ("this moves out if `xs` is non-empty").
- `build` prints how many suggestions there are, on one line. `strata optimise` lists them, ranked by measured time under `--profile`; `strata fix --optimise` applies those chosen.
- **The target CPU** (user, 2026-12-07): `build` targets a baseline CPU of its platform (SSE2 on x86-64, NEON on ARM), so a binary runs on any machine of it. `--cpu native` or `--cpu NAME` (`x86-64-v3`, `x86-64-v4`, `apple-m1`) widens every `Vector[S]` without a `lanes`, with no change to the source. A binary never picks among several widths by itself: a program that wants to writes the `match` on the CPU's features.

**`run [NAME] [ARGUMENTS]`** builds what is needed and runs `main`, or a function given its arguments as code, checked against its parameters' types. `--trace` shows each call and result. `--debug` turns `dbg` on (section 2.8). `--copies`, `--stalls` and `--memory` report copies made between tasks (section 9.6), calls that held a carrier (section 9.13), and memory per place.

**`main`** is `fn main(…)`, taking the capabilities it needs (section 13.1) as `cap` parameters, and, if it wants its arguments, one parameter of a type deriving `CommandLine` (parsed before `main` runs by std's `cli.command_line`: `--help` prints the usage and exits with 0, bad arguments print the message and the usage on standard error and exit with 2; a `[]String` field takes them all), or it calls `Process.arguments()`; the environment is std's `global environment: Dict[String, String]`, read without a capability, and returning `()` or `Result[(), E]` with `E` an `Error`. The program exits with 0 when `main` returns, 1 when it returns an `Err` (its message and trace on standard error), and 3 on a panic or a deadlock (the report on standard error), so a program's exit codes never meet `strata`'s own usage error, 2. `strata run` exits with its program's code; when the program can't be built, it exits 4 and says why.

### 14.6 Packages and git

- Module files are text, so git, GitHub and any tool show, diff and review them as they are.
- **`setup-git`** adds a pre-commit hook running `strata fmt --check` and `strata check` on the packages of the changed modules (canonical, and checked), and can set **`merge-file`** as the merge driver (section 4.3).
- **`update`** moves git dependencies to their newest allowed commits and writes `strata.lock`; nothing else changes it (section 5.1).
- **`check-certificate FILE`** rebuilds the program from its source, compares the executable's hash, and replays each proof (section 8.8), reporting each that doesn't.

### 14.7 Laws

Sketched, proven on the command's code.

```strata
// a command gives the same result at a terminal and elsewhere: only colour, paging and pickers differ
law presentation_only(command: Command, input: Input)
  holds strip_presentation(run_at_terminal(command, input)) == run_elsewhere(command, input)

// edit writes only code that checks, and writes all of a change or none of it
law edit_all_or_nothing(before: Package, text: String)
  holds edit(before, text) is Err ==> files_after(before, text) == files(before)

// within one run, a rename changes one name and no hash but the renamed
// definition's text hash: ids are those of the package as read in that run
law rename_one_entry(p: Package, from_name, to_name: Name, d: Definition)
  holds code_hash(rename_in_run(p, from_name, to_name), d) == code_hash(p, d)

// a picker, given up, changes nothing
law picker_given_up(command: Command, p: Package)
  requires picker_cancelled(command)
  holds files_after_command(command, p) == files(p)
```
