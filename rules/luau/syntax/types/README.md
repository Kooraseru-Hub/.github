# Explicit Luau types

The validator reports every explicit type assertion (`value :: Type`) as an error, including structural, generic, qualified, singleton, repeated and chained assertions. Use inference first, then a checked binding, parameter, or return annotation (`: Type`), or runtime validation and narrowing. Do not use a cast to bypass an inference limitation.

Unqualified `any` type references remain errors and every explicitly written `unknown` type reference remains a warning, including annotations, nested types, aliases and assertions. Comments, strings, runtime identifiers and qualified type names are not themselves violations of the type-reference check. Luau labels and type annotations are not assertions.

See [Luau type guidance](guidance.md) and the [fixture matrix](tests/TEST_MATRIX.md).
