--!strict

type Result = number

local function read(value: Result): Result
	return value
end

return table.freeze({
	read = if true then read else read,
})
