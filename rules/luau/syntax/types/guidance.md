# Luau Types

This document owns type-safety constraints and allowed uncertainty boundaries.

## Main Rule

Explicit type assertions (`:: Type`) are prohibited. Prefer inference or a checked annotation (`: Type`) on a binding, parameter, or return. A type annotation establishes a contract for the solver to verify; it is not a cast.

When a type error appears, resolve it in this order:

1. Improve inference.
2. Improve the API or helper type.
3. Improve the typed lookup surface.
4. Improve the caller's type.
5. Add an explicit structural contract.
6. Validate and narrow at the actual boundary.

If the solver cannot express a contract, retain an honest boundary or redesign the typed surface rather than asserting an unsupported type. This also applies to constructor, raw input, and engine/API boundaries.

Every explicitly written `unknown` is a reviewable warning, including annotations, aliases, nested types, and assertions. Prefer inference or precise structural contracts. Genuine untyped external boundaries may require it, but must remain visible for review.

## Lookup Types

Prefer typed lookup surfaces for owned child sets:

```luau
local Settings = {
	Render = require("./Settings/Render"),
	Import = require("./Settings/Import"),
}

export type SettingGroup = keyof<typeof(Settings)>
export type SettingsMap = typeof(Settings)

return Settings
```

If a manifest is unavoidable, preserve exact table shape before extracting ids. Do not widen first:

```luau
local Actions: { [string]: ActionDefinition } = { ... }
```

That destroys the literal key union.

## Values Utility

For a known table shape, a value union is:

```luau
type Values<T> = index<T, keyof<T>>
```

For metatable-sensitive cases, consider `rawkeyof` and `rawget` when inherited `__index` keys should not count.


See [explicit types](README.md) for the active checks.
