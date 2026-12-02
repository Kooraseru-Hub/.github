--!strict

local function read(value: number): number
	return value
end

type Result = number

return table.freeze({
	read = if true then read else read,
})
