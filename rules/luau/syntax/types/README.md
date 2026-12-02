# Explicit Luau types

The validator reports unqualified `any` type references as errors and every explicitly written `unknown` type reference as a warning, including parameter and return annotations, nested types, aliases, and casts. Prefer inference or a concrete structural type. Genuine external boundaries remain advisory; do not introduce `unknown` as a default. Comments, strings, runtime identifiers, and qualified references are outside this check.

Repeated assertions to the same non-generic type name, including the same module qualifier when present, are flagged on the outer assertion. Identical written structural and generic annotations are also flagged. Different type text is left for review, even when the types might be equivalent. Do not use or export unqualified any. Use a validated boundary or sharpen the type contract instead.

See [Luau type guidance](guidance.md) and the [fixture matrix](tests/TEST_MATRIX.md).
