; Scopes, definitions and references, for editors that highlight a name
; by where it is defined.

[
  (function_definition)
  (lambda_expression)
  (block)
  (match_arm)
  (for_statement)
  (list_comprehension)
  (law_definition)
  (test_definition)
] @local.scope

(parameter name: (identifier) @local.definition)
(lambda_parameter (identifier) @local.definition)
(lambda_expression parameters: (identifier) @local.definition)
(binding pattern: (identifier) @local.definition)
(typed_binding name: (identifier) @local.definition)
(mutable_pattern (identifier) @local.definition)
(tuple_pattern (identifier) @local.definition)
(list_pattern (identifier) @local.definition)
(rest_pattern (identifier) @local.definition)
(field_pattern (identifier) @local.definition)
(constructor_pattern (identifier) @local.definition)
(for_statement pattern: (identifier) @local.definition)
(for_clause (identifier) @local.definition)

(identifier) @local.reference
