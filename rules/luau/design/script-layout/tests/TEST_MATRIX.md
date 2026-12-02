# Script layout fixtures

- The method in Constants belongs in Methods once the constructor identifies the object.
- Marker lookalikes in strings, block comments, and nested bodies are ignored.
- A return with multiple values remains unclassified.
- Run `lute run rules/luau/design/script-layout/tests/run.luau` to verify all starters, declared paths, section order, and comment rules.

- Unmarked frozen callable modules still report a helper placed before Types (see `invalid/unmarked-frozen-order.luau`).
- Unmarked frozen callable modules in proper order are valid (`valid/unmarked-frozen-order.luau`).
- Frozen data-only modules remain unclassified (`valid/frozen-data-only.luau`).
