-- global-rules/languages/luau/language/types/tests/valid/explicit-types.luau
--!strict

type Input = { value: string }
local _note = "a type named any should not trigger this rule"
-- nor should comments mention unknown.
local function read(input: Input): string
	return input.value
end

return read
