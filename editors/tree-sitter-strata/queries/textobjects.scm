(function_definition body: (_) @function.inside) @function.around
(law_definition statement: (_) @function.inside) @function.around
(lambda_expression body: (_) @function.inside) @function.around

(type_definition) @class.around
(contract_definition body: (_) @class.inside) @class.around
(impl_definition body: (_) @class.inside) @class.around

(parameters (parameter) @parameter.inside)
(lambda_parameters (lambda_parameter) @parameter.inside)
(arguments (_) @parameter.inside)

(comment) @comment.inside
(comment)+ @comment.around
(doc_comment)+ @comment.around

(test_definition body: (_) @test.inside) @test.around
(example_definition) @test.around
