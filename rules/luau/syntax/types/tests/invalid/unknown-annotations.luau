--!strict

type Input = { value: unknown }
type Optional = unknown?

local function read(input: Input, fallback: unknown): unknown
	return input.value or fallback
end

return read
