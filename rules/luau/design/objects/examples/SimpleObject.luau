-- rules/luau/design/objects/examples/SimpleObject.luau
--!strict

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

--- Close the resource owned by this session.
function Session.Close(self: Session): ()
	self.resource:Close()
end

return Session
