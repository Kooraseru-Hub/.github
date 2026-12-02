# Luau type-reference acceptance matrix

Template checks these fixtures through the Repository rules stage. Expected violations appear as Rule fixture diagnostics.

| Case | Expected | Fixture |
| --- | --- | --- |
| Explicit structural annotations | Valid | [explicit-types](valid/explicit-types.luau) |
| Runtime identifier named `any` and unrelated text | Valid | [runtime-name](valid/runtime-name.luau) |
| Top-level `any` annotations | Violation | [any-annotations](invalid/any-annotations.luau) |
| Nested `any` annotations | Violation | [nested-any](invalid/nested-any.luau) |
| Repeated assertion through parentheses | Violation | [repeated-assertion](invalid/repeated-assertion.luau) |
| Repeated module-qualified assertion | Violation | [repeated-qualified-assertion](invalid/repeated-qualified-assertion.luau) |
| Matching name from different modules | Review | [different-qualified-assertions](review/different-qualified-assertions.luau) |
| Explicit unknown at a validated boundary | Warning | [validated-boundary](invalid/validated-boundary.luau) |
| Different assertions through unknown | Warning | [boundary-conversion](invalid/boundary-conversion.luau) |
| Explicit unknown in nested, parameter, and return annotations | Warning | [unknown-annotations](invalid/unknown-annotations.luau) |

Review [qualified-reference](review/qualified-reference.luau) checks that a resolvable imported type produces no repository finding.

- [Repeated structural assertions](invalid/repeated-structural-assertion.luau) reports matching generic and table annotations.
- [Different structural assertions](review/different-structural-assertions.luau) leaves a changed generic argument for review.
