-- rules/luau/design/objects/examples/StagedObject.luau
--!strict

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

--- Run the registered hooks before closing the owned resource.
function Session.Close(self: Session): ()
	for _, hook in self.hooks do
		hook()
	end

	self.resource:Close()
end

return Session
