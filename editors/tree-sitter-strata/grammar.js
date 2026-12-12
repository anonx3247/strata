/**
 * @file Strata grammar for tree-sitter
 * @license MIT
 *
 * It follows SPEC.md sections 1, 2 and 8.4. Newlines are read as space; the
 * layout rules that tell one statement from the next are the external
 * scanner's (`src/scanner.c`): a call's `(`, an index's `[`, a postfix `!`
 * or `?` touch what they follow, and a binary `-` is on its line.
 */

/// <reference types="tree-sitter-cli/dsl" />
// @ts-check

const PREC = {
  lambda: -1,
  iff: 1,
  implies: 2,
  or: 3,
  and: 4,
  compare: 5,
  pipe: 6,
  range: 7,
  bit_or: 8,
  bit_xor: 9,
  bit_and: 10,
  shift: 11,
  additive: 12,
  multiplicative: 13,
  prefix: 14,
  power: 15,
  postfix: 16,
};

/** @param {RuleOrLiteral} rule */
const commaSep = (rule) => optional(seq(rule, repeat(seq(',', rule)), optional(',')));

/** @param {RuleOrLiteral} rule */
const commaSep1 = (rule) => seq(rule, repeat(seq(',', rule)), optional(','));

/**
 * @param {RuleOrLiteral} rule
 * @param {RuleOrLiteral} separator
 */
const sep1 = (rule, separator) => seq(rule, repeat(seq(separator, rule)));

module.exports = grammar({
  name: 'strata',

  word: ($) => $.identifier,

  extras: ($) => [/\s/, $.comment, $.doc_comment, $.module_doc],

  externals: ($) => [
    $._call_lparen,
    $._index_lbracket,
    $._try_bang,
    $._try_question,
    $._binary_minus,
    $._error_sentinel,
  ],

  supertypes: ($) => [$._definition, $._expression, $._type],

  conflicts: ($) => [
    [$.path_pattern, $.constructor_pattern],
    [$.path_pattern],
    [$.path_pattern, $.record_pattern],
    [$.simplify_step],
    [$._type_name, $.handler_expression, $._primary],
    [$._type_name, $.handler_expression],
    [$.touching_named_type, $.array_type_expression],
    [$._element_type, $.refined_type],
    [$.function_type_parameter, $.typed_pattern],
    [$.function_type_parameter, $.lambda_parameter, $.typed_pattern],
    [$.function_type_parameter, $.lambda_parameter, $._primary, $.typed_pattern],
    [$.refined_type, $.typed_pattern],
    [$.lambda_parameter, $.typed_pattern],
    [$._pattern_one, $.typed_pattern],
    [$.lambda_parameter, $._primary, $.typed_pattern],
    [$.array_type_expression, $.rest_pattern],
    [$._type_name, $.mutable_pattern],
    [$._type_name, $._pattern_one],
    [$._type_name, $.path_pattern, $.constructor_pattern, $.record_pattern],
    [$._type_name, $._primary, $.mutable_pattern],
    [$._type_name, $.lambda_parameter, $._primary, $.mutable_pattern],
    [$._type_name, $.lambda_parameter, $._primary, $._pattern_one],
    [$._type_name, $._primary, $._pattern_one],
    [$._type_name, $.lambda_parameter],
    [$._pattern_one, $.path_pattern, $.constructor_pattern, $.record_pattern],
    [$._type_name, $.lambda_parameter, $._primary],
    [$._type_name, $.record_pattern],
    [$._type_name, $._primary, $.record_pattern],
    [$._type_name, $._primary, $.path_pattern, $.constructor_pattern, $.record_pattern],
    [$._type_name, $._primary, $.set_expression],
    [$._type_name, $._primary, $.dict_expression],
    [$._type_name, $.set_expression],
    [$._type_name, $.dict_expression],
    [$._type_name, $._primary],
    [$.tuple_type, $.tuple_pattern],
    [$.range_expression],
    [$._primary, $.if_expression],
    [$.field_declaration, $.typed_binding],
    [$.record_type, $.record_pattern],
    [$.named_result, $.function_type_parameter],
    [$.block, $.proof_block],
    [$.loop_clause],
    [$.tuple_type, $.tuple_expression, $.tuple_pattern],
    [$.record_type, $.block, $.record_pattern],
    [$.function_type_parameter, $.lambda_parameter],
    [$._function_signature],
    [$.contract_clause],
    [$._pattern_one, $.constructor_pattern],
    [$._pattern_one, $.record_pattern],
    [$._primary, $.rest_pattern],
    [$.lambda_parameter, $._primary, $.mutable_pattern],
    [$._primary, $.mutable_pattern],
    [$.law_definition, $._primary],
    [$.function_type_parameter, $.lambda_parameter, $._primary],
    [$.function_type, $.lambda_parameters],
    [$.tuple_type, $.tuple_expression],
    [$.record_type, $.block],
    [$.lambda_parameter, $._primary, $.spawn_option],
    [$._literal, $.negative_number],
    [$.lambda_parameter, $._primary, $._pattern_one],
    [$._pattern_one, $.mutable_pattern],
    [$._primary, $._pattern_one, $.mutable_pattern],
    [$._primary, $.field_initializer, $.field_pattern],
    [$.field_initializer, $.field_pattern],
    [$.block, $.record_pattern],
    [$.type_parameter, $._primary],
    [$.parenthesized_type, $.function_type_parameter],
    [$.tuple_type, $.function_type_parameter],
    [$._primary, $.field_initializer],
    [$._primary, $._pattern_one],
    [$._primary, $.constructor_pattern],
    [$.tuple_expression, $.tuple_pattern],
    [$.list_expression, $.list_pattern],
    [$.lambda_parameter, $._primary],
    [$.spawn_expression],
  ],

  rules: {
    source_file: ($) => seq(repeat($.import), repeat($._definition)),

    // Modules (2.2)

    import: ($) =>
      seq(
        'use',
        field('path', $.identifier),
        repeat(seq('.', field('path', $.identifier))),
        optional(
          choice(
            seq('as', field('alias', $.identifier)),
            seq('.', '{', commaSep1($.imported_name), '}'),
          ),
        ),
      ),

    imported_name: ($) => seq($.identifier, optional(seq('as', field('alias', $.identifier)))),

    module_path: ($) => prec.right(sep1($.identifier, '.')),

    // Definitions (2.3)

    _definition: ($) =>
      choice(
        $.function_definition,
        $.type_definition,
        $.contract_definition,
        $.impl_definition,
        $.test_definition,
        $.example_definition,
        $.extern_definition,
        $.law_definition,
        $.constant_definition,
        $.global_definition,
        $.derive_definition,
      ),

    visibility: (_) => 'pub',

    derive_clause: ($) => seq('derive', commaSep1($._bound), 'for'),

    derive_definition: ($) =>
      seq(
        optional($.visibility),
        $.derive_clause,
        choice($.type_definition, seq(field('type', $._type), optional($.derive_arms))),
      ),

    derive_arms: ($) => seq('{', commaSep($.match_arm), '}'),

    constant_definition: ($) =>
      seq(
        optional($.visibility),
        'let',
        field('name', $.identifier),
        ':',
        field('type', $._type),
        '=',
        field('value', $._expression),
      ),

    global_definition: ($) =>
      seq(
        optional($.visibility),
        'global',
        optional('mut'),
        field('name', $.identifier),
        ':',
        field('type', $._type),
        optional(seq('=', field('value', $._expression))),
      ),

    function_definition: ($) =>
      seq(optional($.visibility), $._function_signature, field('body', $.block)),

    method_declaration: ($) => seq(optional($.visibility), $._function_signature),

    _function_signature: ($) =>
      seq(
        'fn',
        field('name', $.identifier),
        optional($.type_parameters),
        $.parameters,
        optional(seq('->', field('result', choice($._type, $.named_results)))),
        repeat($.contract_clause),
      ),

    named_results: ($) =>
      seq('(', $.named_result, repeat1(seq(',', $.named_result)), optional(','), ')'),

    named_result: ($) => seq(field('name', $.identifier), ':', field('type', $._type)),

    contract_clause: ($) =>
      choice(
        seq(optional('assumed'), choice('requires', 'ensures'), $._expression),
        seq('decreases', commaSep1($._expression)),
      ),

    type_parameters: ($) => seq(choice('[', $._index_lbracket), commaSep1($.type_parameter), ']'),

    type_parameter: ($) =>
      seq(
        field('name', $.identifier),
        optional(seq(':', sep1($._type, '+'))),
        optional(seq('=', field('default', $._type))),
      ),

    _bound: ($) => prec.left(sep1(choice($.named_type, seq('(', $._type, ')')), '|')),

    parameters: ($) => seq('(', commaSep($.parameter), ')'),

    parameter: ($) =>
      choice(
        seq(optional('mut'), $.self),
        seq(
          optional(choice('mut', 'cap')),
          sep1(field('name', $.identifier), ','),
          ':',
          field('type', $._type),
          optional(seq('=', field('default', $._expression))),
        ),
      ),

    self: (_) => 'self',

    type_definition: ($) =>
      seq(
        optional($.visibility),
        optional('distinct'),
        'type',
        field('name', $.identifier),
        optional($.type_parameters),
        '=',
        field('value', choice($.sum_definition, prec.dynamic(1, $._type), $._expression)),
      ),

    sum_definition: ($) =>
      prec.right(
        seq(repeat1($.member), optional(seq('with', field('shared', $.record_type)))),
      ),

    member: ($) =>
      prec.right(
        seq(
          '|',
          field('name', $.identifier),
          optional(choice(seq($._call_lparen, commaSep($._type), ')'), seq('(', commaSep($._type), ')'), $.record_type)),
        ),
      ),

    contract_definition: ($) =>
      seq(
        optional($.visibility),
        'contract',
        field('name', $.identifier),
        optional($.type_parameters),
        optional(seq(':', sep1($._bound, '+'))),
        field('body', $.contract_body),
      ),

    contract_body: ($) =>
      seq(
        '{',
        repeat(
          choice(
            $.function_definition,
            $.method_declaration,
            $.ghost_declaration,
            $.contract_ensures,
            $.law_definition,
          ),
        ),
        '}',
      ),

    ghost_declaration: ($) =>
      seq('ghost', field('name', $.identifier), ':', field('type', $._type)),

    contract_ensures: ($) => seq(optional('assumed'), 'ensures', $._expression),

    impl_definition: ($) =>
      prec.right(
        seq(
          optional($.visibility),
          optional('derived'),
          'impl',
          optional($.type_parameters),
          optional(seq(field('contract', $._type), 'for')),
          field('type', $._type),
          optional(field('body', $.impl_body)),
        ),
      ),

    impl_body: ($) =>
      seq(
        '{',
        repeat(choice($.function_definition, $.method_declaration, $.ghost_definition, $.law_proof)),
        '}',
      ),

    ghost_definition: ($) =>
      seq('ghost', field('name', $.identifier), '=', field('value', $._expression)),

    law_proof: ($) => seq('law', field('name', $.identifier), 'by', $.proof),

    law_definition: ($) =>
      seq(
        optional($.visibility),
        'law',
        field('name', $.identifier),
        optional($.type_parameters),
        $.parameters,
        optional(seq('requires', $._expression)),
        'holds',
        field('statement', choice(prec(1, $.block), $._expression)),
        optional(seq('by', $.proof)),
      ),

    test_definition: ($) =>
      seq(optional('integration'), 'test', field('name', $.identifier), optional($.parameters), field('body', $.block)),

    example_definition: ($) =>
      seq(
        'example',
        optional(seq('for', field('target', $.module_path), ':')),
        optional(seq('with', choice('(', $._call_lparen), commaSep($.parameter), ')')),
        field('call', $._expression),
        '=>',
        optional('prints'),
        field('result', $._expression),
      ),

    extern_definition: ($) =>
      seq(
        optional($.visibility),
        'extern',
        $.identifier,
        optional($.string),
        optional('blocking'),
        optional('pure'),
        'fn',
        field('name', $.identifier),
        $.parameters,
        optional(seq('->', field('result', $._type))),
        repeat($.contract_clause),
      ),

    // Types (2.4)

    _type: ($) =>
      choice(
        $.error_type,
        $.sum_type,
        $.list_type,
        $.array_type,
        $.option_type,
        $.named_type,
        $.tuple_type,
        $.record_type,
        $.function_type,
        $.refined_type,
        $.parenthesized_type,
      ),

    error_type: ($) => prec.right(1, seq($._type, '!', $._type)),

    sum_type: ($) => prec.left(2, seq($._type, '|', $._type)),

    list_type: ($) => prec(3, seq(choice('[', $._index_lbracket), ']', $._element_type)),

    _element_type: ($) => choice($._type, alias($.touching_named_type, $.named_type)),

    touching_named_type: ($) =>
      prec.right(
        seq(
          alias($._touching_word, $.identifier),
          repeat(seq('.', $._type_name)),
          optional($.type_arguments),
        ),
      ),

    array_type: ($) => prec(3, seq(choice('[', $._index_lbracket), choice('..', $._expression), ']', $._element_type)),

    option_type: ($) => prec(4, seq($._type, choice(token.immediate('?'), $._try_question))),

    refined_type: ($) => prec.right(0, seq($._type, 'where', $._expression)),

    named_type: ($) =>
      prec.right(
        seq(
          sep1($._type_name, '.'),
          optional($.type_arguments),
        ),
      ),

    _type_name: ($) => choice($.identifier, alias(choice('Dict', 'Set'), $.identifier)),

    type_arguments: ($) =>
      seq(choice($._index_lbracket, token.immediate('[')), commaSep1(choice($._type, $._expression)), ']'),

    tuple_type: ($) => choice(seq('(', ')'), seq('(', $._type, repeat1(seq(',', $._type)), optional(','), ')')),

    parenthesized_type: ($) => seq('(', $._type, ')'),

    record_type: ($) =>
      seq('{', commaSep(choice($.field_declaration, '..')), '}'),

    field_declaration: ($) =>
      seq(
        optional($.visibility),
        field('name', $.identifier),
        ':',
        field('type', $._type),
        optional(seq('=', field('default', $._expression))),
      ),

    function_type: ($) =>
      prec.right(
        seq('(', commaSep($.function_type_parameter), ')', '->', field('result', $._type)),
      ),

    function_type_parameter: ($) =>
      seq(optional(choice('mut', 'cap')), optional(seq($.identifier, ':')), $._type),

    // Statements (2.8)

    block: ($) => seq('{', repeat($._statement), '}'),

    _statement: ($) =>
      choice(
        $.binding,
        $.typed_binding,
        $.assignment,
        $.while_statement,
        $.for_statement,
        $.loop_statement,
        $.defer_statement,
        $.assert_statement,
        $.debug_statement,
        $.proof_step,
        $._expression,
      ),

    binding: ($) =>
      seq(optional('mut'), field('pattern', $._pattern), ':=', field('value', $._expression)),

    typed_binding: ($) =>
      seq(
        optional('mut'),
        field('name', $.identifier),
        ':',
        field('type', $._type),
        '=',
        field('value', $._expression),
      ),

    assignment: ($) =>
      prec.right(
        seq(
          field('place', $._expression),
          choice('=', '+=', '-=', '*=', '/=', '%='),
          field('value', $._expression),
        ),
      ),

    loop_clause: ($) =>
      choice(
        seq(optional('assumed'), 'invariant', $._expression),
        seq('decreases', commaSep1($._expression)),
      ),

    while_statement: ($) =>
      seq('while', field('condition', $._expression), repeat($.loop_clause), field('body', $.block)),

    for_statement: ($) =>
      seq(
        'for',
        field('pattern', $._pattern),
        'in',
        field('iterable', $._expression),
        repeat($.loop_clause),
        field('body', $.block),
      ),

    loop_statement: ($) => seq('loop', field('body', $.block)),

    defer_statement: ($) => seq('defer', $._expression),

    assert_statement: ($) =>
      prec.right(seq('assert', $._expression, optional(seq('by', $.proof)))),

    debug_statement: ($) => seq('dbg', $._expression),

    // Proofs (8.4)

    proof: ($) => prec.right(choice($.proof_block, $.proof_step, $._expression)),

    proof_block: ($) => prec(1, seq('{', repeat(choice($._statement, $.proof_if)), '}')),

    proof_if: ($) =>
      prec.right(seq('if', $._expression, $.proof, 'else', $.proof)),

    proof_step: ($) =>
      prec.right(
        choice(
          $.simplify_step,
          seq('unfold', sep1(seq($.identifier, repeat(seq('.', $.identifier))), ',')),
          seq('witness', $._expression),
          seq('assume', optional($._expression)),
          seq('lemma', field('name', $.identifier), ':', $._expression, 'by', $.proof),
          seq('calc', '{', repeat($.calc_step), '}'),
          'arithmetic',
          'nonlinear',
          'bits',
          'compute',
          'auto',
        ),
      ),

    simplify_step: ($) =>
      seq('simplify', optional('once'), optional(seq('by', sep1($._expression, ',')))),

    calc_step: ($) =>
      prec.right(
        seq(
          optional(choice('==', '<', '<=', '>', '>=')),
          $._expression,
          optional(seq('by', $.proof)),
        ),
      ),

    // Expressions (2.5)

    _expression: ($) =>
      choice(
        $.binary_expression,
        $.comparison_expression,
        $.range_expression,
        $.prefix_expression,
        $.lambda_expression,
        $.is_expression,
        $._postfix,
      ),

    _postfix: ($) =>
      choice(
        $.call_expression,
        $.index_expression,
        $.field_expression,
        $.try_expression,
        $.handler_expression,
        $._primary,
      ),

    binary_expression: ($) => {
      /** @type {[number, RuleOrLiteral, (r: RuleOrLiteral) => RuleOrLiteral][]} */
      const table = [
        [PREC.iff, '<=>', prec.left],
        [PREC.implies, '==>', prec.right],
        [PREC.or, '||', prec.left],
        [PREC.and, '&&', prec.left],
        [PREC.pipe, '|>', prec.left],
        [PREC.bit_or, '|', prec.left],
        [PREC.bit_xor, '^', prec.left],
        [PREC.bit_and, '&', prec.left],
        [PREC.shift, choice('<<', '>>'), prec.left],
        [PREC.additive, choice('+', $._binary_minus), prec.left],
        [PREC.multiplicative, choice('*', '/', '%'), prec.left],
        [PREC.power, '**', prec.right],
      ];
      return choice(
        ...table.map(([precedence, operator, associate]) =>
          // @ts-ignore
          associate(
            precedence,
            seq(
              field('left', $._expression),
              field('operator', operator),
              field('right', $._expression),
            ),
          ),
        ),
      );
    },

    comparison_expression: ($) =>
      prec.left(
        PREC.compare,
        seq(
          field('left', $._expression),
          field('operator', choice('==', '!=', '<', '<=', '>', '>=')),
          field('right', $._expression),
        ),
      ),

    is_expression: ($) =>
      prec.left(PREC.compare, seq($._expression, 'is', $._pattern)),

    range_expression: ($) =>
      choice(
        prec.left(PREC.range, seq($._expression, choice('..', '..='), $._expression)),
        prec.left(PREC.range, seq(choice('..', '..='), $._expression)),
        prec.left(PREC.range - 1, seq($._expression, '..')),
      ),

    prefix_expression: ($) =>
      prec(PREC.prefix, seq(choice('-', '!', 'mut', 'move'), $._expression)),

    lambda_expression: ($) =>
      prec.right(
        PREC.lambda,
        seq(
          field('parameters', choice($.identifier, $.lambda_parameters)),
          '->',
          field('body', $._expression),
        ),
      ),

    lambda_parameters: ($) => seq('(', commaSep($.lambda_parameter), ')'),

    lambda_parameter: ($) =>
      seq(optional(choice('mut', 'cap')), $.identifier, optional(seq(':', $._type))),

    call_expression: ($) =>
      prec(PREC.postfix, seq(field('function', $._postfix), $.arguments)),

    arguments: ($) => seq($._call_lparen, commaSep($.argument), ')'),

    argument: ($) =>
      choice(
        seq(
          optional(seq(field('name', $.identifier), ':')),
          optional(choice('mut', 'cap', 'move')),
          $._expression,
        ),
        seq('...', $._expression),
      ),

    index_expression: ($) =>
      prec(
        PREC.postfix,
        seq($._postfix, $._index_lbracket, commaSep1(choice($._expression, $.list_type, $.array_type, $.option_type)), ']'),
      ),

    field_expression: ($) =>
      prec(
        PREC.postfix,
        seq(field('value', $._postfix), '.', field('field', choice($.identifier, $.integer))),
      ),

    try_expression: ($) =>
      prec(PREC.postfix, seq($._postfix, choice($._try_bang, $._try_question))),

    handler_expression: ($) =>
      prec.right(
        PREC.postfix,
        seq(
          field('value', $._postfix),
          choice('except', 'or'),
          field(
            'handler',
            choice(
              $.block,
              $.handler_arms,
              prec.dynamic(1, prec(0, seq(field('binding', $.identifier), $.block))),
              $._postfix,
              seq('-', $._number),
              'break',
              'continue',
              'return',
            ),
          ),
        ),
      ),

    handler_arms: ($) => prec(2, seq('{', commaSep1($.handler_arm), '}')),

    handler_arm: ($) => seq($._pattern, '=>', $._expression),

    _primary: ($) =>
      choice(
        $._literal,
        $.identifier,
        $.self,
        $.self_type,
        $.it,
        $.hole,
        $.wildcard,
        $.parenthesized_expression,
        $.typed_expression,
        $.tuple_expression,
        $.list_expression,
        $.list_comprehension,
        $.record_expression,
        $.dict_expression,
        $.set_expression,
        $.block,
        $.if_expression,
        $.match_expression,
        $.return_expression,
        $.break_expression,
        'continue',
        $.old_expression,
        $.await_expression,
        $.where_expression,
        $.spawn_expression,
        $.scope_expression,
        $.select_expression,
        $.race_expression,
        $.arena_expression,
        $.frozen_expression,
        $.mock_expression,
        $.array_type_expression,
        alias(choice('Dict', 'Set'), $.identifier),
      ),

    array_type_expression: ($) =>
      seq(
        '[',
        optional(choice('..', $._expression)),
        ']',
        alias($._touching_word, $.identifier),
      ),

    _touching_word: (_) => token.immediate(/[A-Za-z_][A-Za-z0-9_]*/),

    self_type: (_) => 'Self',
    it: (_) => 'it',
    wildcard: (_) => '_',

    _literal: ($) => choice($._number, $.string, $.raw_string, $.f_string, $.boolean),

    _number: ($) => choice($.integer, $.decimal),

    parenthesized_expression: ($) => seq('(', $._expression, ')'),

    typed_expression: ($) => seq('(', $._expression, ':', $._type, ')'),

    tuple_expression: ($) =>
      choice(seq('(', ')'), seq('(', $._expression, repeat1(seq(',', $._expression)), optional(','), ')')),

    list_expression: ($) => seq('[', commaSep($._expression), ']'),

    list_comprehension: ($) =>
      seq('[', $._expression, repeat1($.for_clause), optional(seq('where', $._expression)), ']'),

    for_clause: ($) => seq('for', $._pattern, 'in', $._expression),

    record_expression: ($) =>
      choice(
        seq(field('type', $.named_type), '{', commaSep($.field_initializer), '}'),
        seq('{', $.field_initializer, repeat(seq(',', $.field_initializer)), optional(','), '}'),
      ),

    field_initializer: ($) =>
      choice(
        seq(field('name', $.identifier), optional(seq(':', field('value', $._expression)))),
        seq('...', $._expression),
      ),

    dict_expression: ($) =>
      seq(
        'Dict',
        '{',
        choice(
          commaSep($.entry),
          seq($.entry, repeat1($.for_clause), optional(seq('where', $._expression))),
        ),
        '}',
      ),

    entry: ($) => seq(field('key', $._expression), ':', field('value', $._expression)),

    set_expression: ($) => seq('Set', '{', commaSep($._expression), '}'),

    if_expression: ($) =>
      prec.right(
        seq(
          'if',
          field('condition', $._expression),
          field('consequence', $.block),
          optional(seq('else', field('alternative', choice($.block, $.if_expression)))),
        ),
      ),

    match_expression: ($) =>
      seq(
        'match',
        field('value', $._expression),
        optional(seq('as', field('alias', $.identifier))),
        '{',
        commaSep($.match_arm),
        '}',
      ),

    match_arm: ($) =>
      seq(
        choice(
          seq(field('pattern', $._pattern), optional(seq('where', field('condition', $._expression)))),
          seq('where', field('condition', $._expression)),
        ),
        '=>',
        field('body', choice($._expression, $.proof_step)),
        optional(seq('for', $._pattern, 'in', $._expression)),
      ),

    return_expression: ($) => prec.right(seq('return', optional($._expression))),

    break_expression: (_) => prec.right(repeat1('break')),

    old_expression: ($) => prec(PREC.prefix, seq('old', $._expression)),

    await_expression: ($) => prec(PREC.prefix, seq('await', $._postfix)),

    where_expression: ($) => prec.right(seq('where', $._expression)),

    spawn_expression: ($) =>
      prec.right(
        seq(
          optional('supervised'),
          'spawn',
          optional(seq(choice('(', $._call_lparen), commaSep1($.spawn_option), ')')),
          $._expression,
        ),
      ),

    spawn_option: ($) => seq($.identifier, ':', $._expression),

    scope_expression: ($) => seq('scope', $.block),

    select_expression: ($) => seq('select', '{', commaSep($.select_arm), '}'),

    race_expression: ($) => seq('race', '{', commaSep($.select_arm), '}'),

    select_arm: ($) =>
      seq(
        optional('supervised'),
        $._expression,
        optional(seq('as', $._pattern)),
        '=>',
        $._expression,
      ),

    arena_expression: ($) =>
      seq(
        'arena',
        optional(seq(choice('(', $._call_lparen), commaSep($.identifier), ')')),
        optional(seq(field('size', $.identifier), $._postfix)),
        $.block,
      ),

    frozen_expression: ($) =>
      seq('frozen', optional(seq(choice('(', $._call_lparen), commaSep($.identifier), ')')), $.block),

    mock_expression: ($) => prec.right(seq('mock', $._type)),

    // Patterns (2.5)

    _pattern: ($) => choice($.or_pattern, $._pattern_one),

    or_pattern: ($) => prec.left(20, seq($._pattern, '|', $._pattern)),

    _pattern_one: ($) =>
      choice(
        $.wildcard,
        $.identifier,
        $.mutable_pattern,
        $._literal,
        $.negative_number,
        $.typed_pattern,
        $.path_pattern,
        $.constructor_pattern,
        $.record_pattern,
        $.tuple_pattern,
        $.list_pattern,
        $.self,
        $.it,
      ),

    mutable_pattern: ($) => seq('mut', $.identifier),

    negative_number: ($) => seq('-', $._number),

    path_pattern: ($) => seq($.identifier, repeat1(seq('.', $.identifier))),

    typed_pattern: ($) => seq($.identifier, ':', $._type),

    constructor_pattern: ($) =>
      seq(
        sep1($.identifier, '.'),
        $._call_lparen,
        commaSep($._pattern),
        ')',
      ),

    record_pattern: ($) =>
      seq(optional(sep1($.identifier, '.')), '{', commaSep(choice($.field_pattern, '..')), '}'),

    field_pattern: ($) => seq($.identifier, optional(seq(':', $._pattern))),

    tuple_pattern: ($) => seq('(', commaSep($._pattern), ')'),

    list_pattern: ($) =>
      seq('[', commaSep(choice($._pattern, $.rest_pattern)), ']'),

    rest_pattern: ($) => seq('..', optional($.identifier)),

    // Tokens (1)

    identifier: (_) => /[A-Za-z_][A-Za-z0-9_]*/,

    hole: (_) => /\?[A-Za-z_][A-Za-z0-9_]*/,

    integer: (_) => token(choice(/0x[0-9a-fA-F][0-9a-fA-F_]*/, /0b[01][01_]*/, /[0-9][0-9_]*/)),

    decimal: (_) =>
      token(
        choice(
          /[0-9][0-9_]*\.[0-9][0-9_]*([eE][+-]?[0-9]+)?/,
          /[0-9][0-9_]*[eE][+-]?[0-9]+/,
        ),
      ),

    boolean: (_) => choice('true', 'false'),

    string: ($) =>
      seq('"', repeat(choice($.string_content, $.escape_sequence)), token.immediate('"')),

    string_content: (_) => token.immediate(prec(5, /[^"\\]+/)),

    escape_sequence: (_) => token.immediate(prec(5, /\\(u\{[0-9a-fA-F]+\}|.)/)),

    raw_string: (_) => token(seq('r"', /[^"\n]*/, '"')),

    f_string: ($) =>
      seq(
        'f"',
        repeat(choice($._f_string_content, $.escape_sequence, $.interpolation)),
        token.immediate('"'),
      ),

    _f_string_content: (_) => token.immediate(prec(5, /[^"\\{}]+/)),

    interpolation: ($) => seq(token.immediate('{'), $._expression, '}'),

    comment: (_) => token(seq('//', /[^\n]*/)),

    doc_comment: (_) => token(prec(1, seq('///', /[^\n]*/))),

    module_doc: (_) => token(prec(2, seq('//!', /[^\n]*/))),
  },
});
