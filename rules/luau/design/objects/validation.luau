-- rules/luau/design/objects/validation.luau
--!strict

const Diagnostic = require("@ruleLinter/diagnostic")
const Parser = require("@std/syntax/parser")
const Query = require("@std/syntax/query")
const Syntax = require("@std/syntax")
const Rule = require("@ruleLinter/rule")
const Utils = require("@std/syntax/utils")

--- Find an unambiguous explicit __index entry in a record-only table.
local function explicitIndex(entries: { Syntax.CstTableExprItem }): Syntax.CstTableExprItem?
	local selected: Syntax.CstTableExprItem? = nil
	for _, entry in entries do
		if entry.kind ~= "record" then
			return nil
		end
		if entry.key.text == "__index" then
			if selected then
				return nil
			end
			selected = entry
		end
	end
	return selected
end

return Rule.new(function(context: Rule.Context): { Diagnostic.Finding }
	local parsed, block = pcall(Parser.parseBlock, context.source)
	if not parsed then
		return {}
	end
	local findings: { Diagnostic.Finding } = {}
	local ownedTables: { [Syntax.CstLocal]: boolean } = {}
	local instanceMetatables: { [Syntax.CstLocal]: boolean } = {}

	-- Inspect immutable declarations for an explicit metatable index.
	for _, declaration in Query.findAllFromRoot(block, Utils.isStatConst).nodes do
		for index, binding in declaration.variables do
			local initializer = declaration.values[index]
			if initializer and initializer.tag == "table" then
				ownedTables[binding] = true
			end
		end
	end

	-- Mutable declarations may also establish a metatable index.
	for _, declaration in Query.findAllFromRoot(block, Utils.isStatLocal).nodes do
		for index, binding in declaration.variables do
			local initializer = declaration.values[index]
			if initializer and initializer.tag == "table" then
				ownedTables[binding] = true
			end
		end
	end

	-- Invalidate table identities after lexical reassignment.
	for _, assignment in Query.findAllFromRoot(block, Utils.isStatAssign).nodes do
		for _, target in assignment.variables do
			if target.tag == "local" then
				ownedTables[target["local"]] = nil
			end
		end
	end

	-- Inspect calls only after resolving stable table identities.
	local calls = Query.findAllFromRoot(block, Utils.isExprCall).nodes

	-- Inspect instance construction separately from metatable inheritance.
	for _, call in calls do
		local callee = call.func
		if callee.tag ~= "global" or callee.name.text ~= "setmetatable" or #call.arguments ~= 2 then
			continue
		end
		local fields = call.arguments[1]
		local metatable = call.arguments[2]
		if metatable.tag ~= "local" or not ownedTables[metatable["local"]] then
			continue
		end
		instanceMetatables[metatable["local"]] = true
		if fields.tag ~= "table" or #fields.entries == 0 then
			continue
		end
		local namedFields = true

		for _, field in fields.entries do
			local literalKey = field.kind == "general" and field.key.tag == "string"
				and (field.key.quoteStyle == "single" or field.key.quoteStyle == "double")
			if field.kind ~= "record" and not literalKey then
				namedFields = false
				break
			end
		end

		if not namedFields then
			continue
		end
		local span = fields.location
		findings[#findings + 1] = {
			line = span.beginLine, column = span.beginColumn,
			endLine = span.endLine, endColumn = span.endColumn,
			severity = "warning", message = "Declare instance fields before passing them to setmetatable.",
		}
	end

	-- Check inherited metatables only after inspecting instance construction.
	for _, call in calls do
		local callee = call.func
		if callee.tag ~= "global" or callee.name.text ~= "setmetatable" or #call.arguments ~= 2 then
			continue
		end
		local derived = call.arguments[1]
		local metadata = call.arguments[2]
		if derived.tag ~= "local" or not instanceMetatables[derived["local"]] or metadata.tag ~= "table" then
			continue
		end
		local indexEntry = explicitIndex(metadata.entries)
		if not indexEntry then
			continue
		end
		local base = indexEntry.value
		if base.tag ~= "local" or base["local"] == derived["local"] or not instanceMetatables[base["local"]] then
			continue
		end
		local span = indexEntry.location
		findings[#findings + 1] = {
			line = span.beginLine, column = span.beginColumn,
			endLine = span.endLine, endColumn = span.endColumn,
			severity = "warning", message = "This class inherits from another local class. Prefer composition unless inheritance is needed.",
		}
	end

	-- Check method syntax only for receivers already identified as instance metatables.
	for _, declaration in Query.findAllFromRoot(block, Utils.isStatFunction).nodes do
		local name = declaration.name
		if name.tag ~= "indexname" then
			continue
		end
		local receiver = name.expression
		if receiver.tag ~= "local" or not instanceMetatables[receiver["local"]] then
			continue
		end
		local first = declaration.func.parameters[1]
		local implicit = name.accessor.text == ":"
		if not implicit and (not first or first.name.text ~= "self" or first.annotation) then
			continue
		end
		local span = if implicit then name.location else first.name.location
		findings[#findings + 1] = {
			line = span.beginLine, column = span.beginColumn,
			endLine = span.endLine, endColumn = span.endColumn,
			severity = "warning", message = "Declare project-owned instance methods with dot syntax and an explicitly typed self parameter.",
		}
	end
	return findings
end)
