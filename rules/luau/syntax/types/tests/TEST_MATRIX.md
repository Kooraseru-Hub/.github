# Luau type-reference acceptance matrix

Template checks these fixtures through the Repository rules stage. Expected violations appear as Rule fixture diagnostics.

| Case | Expected | Fixture |
| --- | --- | --- |
| Single assertion | Violation | [single-assertion](invalid/single-assertion.luau) |
| Checked annotation and comment/string containing `::` | Valid | [checked-annotation](valid/checked-annotation.luau) |
| Explicit structural annotations | Valid | [explicit-types](valid/explicit-types.luau) |
| Runtime identifier named `any` and unrelated text | Valid | [runtime-name](valid/runtime-name.luau) |
| Top-level `any` annotations | Violation | [any-annotations](invalid/any-annotations.luau) |
| Nested `any` annotations | Violation | [nested-any](invalid/nested-any.luau) |
| Repeated assertion through parentheses (both assertions) | Violation | [repeated-assertion](invalid/repeated-assertion.luau) |
| Repeated module-qualified assertion (both assertions) | Violation | [repeated-qualified-assertion](invalid/repeated-qualified-assertion.luau) |
| Matching name from different modules | Violation | [different-qualified-assertions](invalid/different-qualified-assertions.luau) |
| Explicit unknown and cast at a validated boundary | Error + warning | [validated-boundary](invalid/validated-boundary.luau) |
| Different assertions through unknown | Error + warning | [boundary-conversion](invalid/boundary-conversion.luau) |
| Explicit unknown in nested, parameter, and return annotations | Warning | [unknown-annotations](invalid/unknown-annotations.luau) |

Review [qualified-reference](review/qualified-reference.luau) checks that a resolvable imported type produces no repository finding.

- [Repeated structural assertions](invalid/repeated-structural-assertion.luau) reports each generic and table assertion.
- [Different structural assertions](invalid/different-structural-assertions.luau) reports each assertion regardless of generic arguments.
