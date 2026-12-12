; Strata highlights. Capture names follow Helix's scopes (an editor that
; lacks one falls back to the part before its last dot). The last pattern
; that matches a node wins, as in Helix, Neovim and `tree-sitter highlight`:
; plain names first, the specific ones after.

(identifier) @variable

; By SPEC.md 5.6 types, members and atoms are capitalised, constants are
; CAPITAL_SNAKE_CASE.
((identifier) @type
  (#match? @type "^[A-Z]"))

((identifier) @constant
  (#match? @constant "^[A-Z][A-Z0-9_]+$"))

; ---------- names ----------

(self) @variable.builtin
(self_type) @type.builtin
(it) @variable.builtin
(wildcard) @variable.builtin

(named_type (identifier) @type)

((identifier) @type.builtin
  (#any-of? @type.builtin
    "Int" "Natural" "Real" "Bool" "String" "List" "Dict" "Set" "Option" "Result"
    "Array" "Tuple" "usize" "f16" "f32" "f64" "bf16"))

((identifier) @type.builtin
  (#match? @type.builtin "^[su]([1-9]|[1-9][0-9]|1[01][0-9]|12[0-8])$"))

(field_expression field: (identifier) @variable.other.member)
(field_declaration name: (identifier) @variable.other.member)
(field_initializer name: (identifier) @variable.other.member)
(field_pattern . (identifier) @variable.other.member)
(argument name: (identifier) @variable.parameter)

(parameter name: (identifier) @variable.parameter)
(lambda_parameter (identifier) @variable.parameter)
(lambda_expression parameters: (identifier) @variable.parameter)
(type_parameter name: (identifier) @type.parameter)

(import path: (identifier) @namespace)

; ---------- definitions and calls ----------

(function_definition name: (identifier) @function)
(method_declaration name: (identifier) @function)
(extern_definition name: (identifier) @function)
(law_definition name: (identifier) @function)
(law_proof name: (identifier) @function)
(test_definition name: (identifier) @function)
(type_definition name: (identifier) @type)
(contract_definition name: (identifier) @type)
(constant_definition name: (identifier) @constant)
(global_definition name: (identifier) @variable)
(ghost_declaration name: (identifier) @variable.other.member)
(ghost_definition name: (identifier) @variable.other.member)

(call_expression function: (identifier) @function)
(call_expression
  function: (field_expression field: (identifier) @function.method))

; constructors: `Some(x)`, `Point { … }`, and in patterns
((call_expression function: (identifier) @constructor)
  (#match? @constructor "^[A-Z]"))
(record_expression type: (named_type (identifier) @constructor))
(constructor_pattern (identifier) @constructor)
(record_pattern (identifier) @constructor)
(member name: (identifier) @constructor)

; ---------- literals ----------

(integer) @constant.numeric.integer
(decimal) @constant.numeric.float
(boolean) @constant.builtin.boolean

(string) @string
(raw_string) @string
(f_string) @string
(escape_sequence) @constant.character.escape
(interpolation
  "{" @punctuation.special
  "}" @punctuation.special)

(hole) @special

(comment) @comment.line
(doc_comment) @comment.line.documentation
(module_doc) @comment.block.documentation

; ---------- keywords ----------

"use" @keyword.control.import
(import "as" @keyword.control.import)
(imported_name "as" @keyword.control.import)

[
  "fn"
] @keyword.function

[
  "type"
  "distinct"
  "contract"
  "impl"
  "derive"
  "derived"
  "ghost"
  "extern"
] @keyword.storage.type

[
  "mut"
  "cap"
  "move"
  "blocking"
  "pure"
  "integration"
] @keyword.storage.modifier

(visibility) @keyword.storage.modifier

[
  "let"
  "global"
  "test"
  "example"
  "prints"
  "law"
  "lemma"
  "with"
  "mock"
] @keyword

[
  "if"
  "else"
  "match"
] @keyword.control.conditional

[
  "while"
  "for"
  "in"
  "loop"
] @keyword.control.repeat

[
  "return"
  "break"
  "continue"
  "except"
  "or"
  "defer"
] @keyword.control.return

[
  "spawn"
  "supervised"
  "scope"
  "await"
  "select"
  "race"
  "arena"
  "frozen"
] @keyword.control

[
  "requires"
  "ensures"
  "holds"
  "invariant"
  "decreases"
  "where"
  "assumed"
  "by"
  "assert"
  "dbg"
  "old"
] @keyword.special

[
  "assume"
  "calc"
  "simplify"
  "once"
  "unfold"
  "witness"
  "arithmetic"
  "nonlinear"
  "bits"
  "compute"
  "auto"
] @keyword.special

[
  "is"
  "as"
] @keyword.operator

; ---------- operators and punctuation ----------

[
  "+" "-" "*" "/" "%" "**"
  "==" "!=" "<" "<=" ">" ">="
  "&&" "||" "!" "==>" "<=>"
  "&" "|" "^" "<<" ">>"
  "=" ":=" "+=" "-=" "*=" "/=" "%="
  "|>" ".." "..=" "..." "->" "=>" "?"
] @operator

(try_expression) @operator

[ "(" ")" "[" "]" "{" "}" ] @punctuation.bracket
[ "," "." ":" ] @punctuation.delimiter
