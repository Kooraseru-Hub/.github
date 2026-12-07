# Luau Files

This document owns Luau file shape, role headers, module-head shape, comments, and style variation by module kind.

The user's Luau style is global, but it is not one rigid skeleton. Different module kinds may intentionally use rotated versions of the style. Treat that as contextual style, not automatic inconsistency.

## File Shape

Use the path label and `--!strict` at the top of hand-written Luau source. See the [strict-directive validator](README.md).

See [section-marker guidance](README.md) for role headers.

Preferred phase order:

1. path label/directives
2. module identity
3. dependencies
4. types/constants/variables
5. helpers
6. public surface
7. initialization
8. return

## Module Trees

Do not create `init.luau` just because a folder exists. Use it when the folder is the runtime, tool, app, or subsystem head.

A good `init.luau` owns at least one of these:

- the public contract for the runtime, tool, app, or subsystem
- validation or normalization at the boundary
- lifecycle and setup/teardown
- coordination between private child modules
- a stable facade used by callers or by a higher subsystem head

It should not be a mystery table of child exports. If callers still need to know and require every child module under it, the folder head probably is not doing real work.

Prefer this shape for a subsystem:

```text
Render/
  init.luau      # owns RenderText/MeasureText/CreateAtlas for the runtime head
  Text.luau      # private implementation detail
  Layout.luau    # private implementation detail
  Raster.luau    # private implementation detail
```

Avoid placeholder folder heads:

```text
Serialize/
  init.luau      # bad if it only returns child modules or empty structure
```

Use a direct module until the concept earns a folder:

```text
Serialize.luau
```

## Require Aliases

Use native string requires with a literal path so analyzers and editors can resolve the import. Keep relative paths for nearby modules and use a named alias for repeated imports across a package boundary within the source tree.

Define Roblox aliases in a package-scoped `.config` ModuleScript under `luau.aliases`. Use targets relative to that configuration so the entire model can be moved or renamed. Published packages should carry their own private alias definitions. Use `@game` only for dependencies that intentionally belong to the host DataModel.

Prefer a single checked-in alias configuration that both filesystem tooling and model packaging can consume. If a tool needs a different format, derive it from the same definition. Verify editor completion, type inference and static analysis with the supported tools, and exercise runtime resolution from the built model in Studio and any applicable Open Cloud fixture. Include a relocated-installation test when a published package uses private aliases.

[Roblox require-by-string aliases](https://devforum.roblox.com/t/5022154)

## Basic Module Template

```luau
-- source/app/Render/Text.luau
--!strict

--# Modules

local Settings = require("../Settings")

--# Types

export type RenderTextOptions = {
	Text: string,
}

--# Constants

const DEFAULT_TEXT = ""

--# Helpers

local function normalizeText(text: string?): string
	return text or DEFAULT_TEXT
end

--# Functions

local Text = {}

function Text.Render(options: RenderTextOptions)
	local text = normalizeText(options.Text)
	-- render behavior
end

return Text
```


## Headers


Private behavior should usually be local helpers, not table-private methods.

## Comments

Comments should explain ownership, pressure points, non-obvious behavior, validation boundaries, lifecycle assumptions, runtime cost, nil cases, and caller obligations.

Do not write hollow comments that restate the function name.

Do not block-document obvious constructors or one-line methods. Add docs when there is ownership, lifetime, side effect, nil behavior, ordering, allocation, networking, or caller responsibility that is not obvious from the signature.

For external data files, keep schema and field documentation close to their authoritative source, without commenting on every obvious value.
