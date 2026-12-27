# Luau instance construction

Declare populated instance fields separately before attaching a metatable. The validator flags a nonempty table of named fields, including quoted bracket keys passed directly to the global setmetatable with a locally owned table as the metatable. It highlights the field table.

Empty tables used for staged construction, dynamic metatables, and mixed table entries fall outside this check. See the [fixture matrix](tests/TEST_MATRIX.md).

A colon declaration warns when its receiver is a locally declared table used as an instance metatable. A dot declaration on the same kind of table warns on a first parameter named `self` without a type annotation. Reassigned bindings, colon calls, and methods on externally owned tables stay outside the receiver check.

The validator also warns on an explicit __index link between two distinct local classes. Both tables must be demonstrably used as instance metatables. A plain lookup table's default values and an instance's link to its own class do not meet that condition.


## Inheritance

Avoid inheritance by default. Prefer composition or an explicit structural interface. The check allows other named fields in the metatable and leaves duplicate or computed keys for review because they can replace the explicit link.

## Object guidance

This document applies to project-owned, metatable-backed objects with independently constructed instances.

It does not apply to return-function modules, plain table modules, ECS components, ECS systems, data modules, entry points, or objects owned by external APIs.

Use OOP when the file needs to preserve instance identity: a session owns a resource, a controller owns callbacks, or a runtime object needs a clear teardown path. Do not use it just to group functions under a nice name.

## Constructor Strategy

Constructor shape is a decision, not ceremony.

Use fields-first construction when all required fields are known before the instance needs to exist:

```luau
type Resource = {
	Close: (self: Resource) -> (),
}

const Session = {}
Session.__index = Session

type SessionFields = {
	resource: Resource,
}

export type Session = setmetatable<SessionFields, typeof(Session)>

--- Construct a session owning the supplied resource.
function Session.new(resource: Resource): Session
	const fields: SessionFields = {
		resource = resource,
	}

	return setmetatable(fields, Session)
end
```

When setup is staged, prepare the required fields in execution order before attaching the metatable. Keep the final field record checked against the instance's field type:

```luau
type Resource = {
	Close: (self: Resource) -> (),
}

const Session = {}
Session.__index = Session

type SessionFields = {
	resource: Resource,
	hooks: { () -> () },
}

export type Session = setmetatable<SessionFields, typeof(Session)>

--- Prepare the hooks and acquire the resource before exposing the session.
function Session.new(factory: () -> Resource): Session
	const hooks: { () -> () } = {}
	const resource = factory()
	const fields: SessionFields = {
		resource = resource,
		hooks = hooks,
	}

	return setmetatable(fields, Session)
end
```

Do not use a constructor-boundary type assertion. The [explicit type rule](../../syntax/types/README.md) prohibits all type assertions, including those used during instance construction.

If a helper or callback needs the instance during setup, construct a valid instance first, then perform that setup. If incomplete initialization is genuinely part of the object's lifecycle, represent that state explicitly with checked types and narrow it before use. Do not pass a partially initialized table as a fully initialized instance.

Prefer fields-first construction. Empty-table construction is acceptable only when the empty state is valid for the declared type or inference can establish the final shape without assertions.

Do not inline a populated field table inside `setmetatable`. Use a separate field binding.

## Method Declarations

Declare project-owned receiver methods with dot syntax and explicit `self`:

```luau
--- Close the resource owned by this session.
function Session.Close(self: Session): ()
	self.resource:Close()
end
```

Call concrete receiver methods with colon syntax:

```luau
session:Close()
```

This keeps receiver typing explicit while preserving normal call ergonomics.

External APIs keep their documented call conventions even when they differ from project-owned methods.

Do not use a metatable-derived concrete instance type as a shared cross-implementation interface. Shared abstractions should use an explicit structural contract.

See the [object design guidance](guidance.md), [structural interfaces](interfaces.md), and the [fields-first](examples/SimpleObject.luau) and [staged](examples/StagedObject.luau) examples.

See the [copyable script starters](../script-layout/examples/) for section order and example purpose comments.
