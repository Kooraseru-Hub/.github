-- rules/luau/design/script-layout/validation.luau
--!strict

const Fs = require("@std/fs")
const Json = require("@formats/json")
const Comments = require("@ruleLinter/comments")
const Diagnostic = require("@ruleLinter/diagnostic")
const Rule = require("@ruleLinter/rule")
const Parser = require("@std/syntax/parser")
const Syntax = require("@std/syntax")

type Roles = { [string]: { string } }
type Member = { owner: Syntax.CstLocal, name: string?, func: Syntax.CstExprFunction, method: boolean }
type Declaration = { span: Syntax.Span, role: string?, member: Member?, binding: Syntax.CstLocal?, constructor: boolean? }
type Marker = { name: string, span: Syntax.Span }

--- Load and validate role ordering and path classifications from the declarative policy.
local function loadPolicy(): (Roles, { [string]: string })
	const policy = Json.record(Json.decode(Fs.readFileToString("rules/luau/design/script-layout/layouts.json")))
	const layouts: Roles = {}
	const pathKinds: { [string]: string } = {}
	-- Each shape must declare a sequence of named roles.
	for shape, value in Json.record(policy.layouts) do
		if type(value) ~= "table" then error("Invalid script layout roles for " .. shape, 0) end
		const roles: { string } = {}

		-- Require numeric indices and named roles in each ordered layout.
		for index, role in value do
			if type(index) ~= "number" or type(role) ~= "string" then
				error("Invalid script layout role for " .. shape, 0)
			end
			roles[index] = role
		end

		-- Publish the role list only after every element has been validated.
		layouts[shape] = roles
	end
	-- Configured path fields must refer to a known shape.
	for field, shape in Json.record(policy.pathKinds) do
		if type(shape) ~= "string" or not layouts[shape] then
			error("Invalid script layout path kind " .. field, 0)
		end
		pathKinds[field] = shape
	end
	return layouts, pathKinds
end

const layouts, pathKinds = loadPolicy()

--- Identifies a callable member through its local receiver binding, even if another scope uses the same name.
local function memberOf(target: Syntax.CstExpr, func: Syntax.CstExprFunction): Member?
	if target.tag ~= "indexname" and target.tag ~= "index" then
		return nil
	end
	local receiver = target.expression
	if receiver.tag ~= "local" then
		return nil
	end
	return {
		owner = receiver["local"],
		name = if target.tag == "indexname" then target.index.text else nil,
		func = func,
		method = func.self ~= nil or (func.parameters[1] ~= nil and func.parameters[1].name.text == "self"),
	}
end

--- Recognizes a constructor that returns an instance using the exported module as its metatable.
local function constructsInstance(member: Member): boolean
	if member.name ~= "new" then
		return false
	end
	-- Only returns of an instance using the same lexical owner establish a constructor.
	for _, statement in member.func.body.statements do
		if statement.tag ~= "return" then
			continue
		end
		local result = statement.expressions[1]
		if result and result.tag == "call" then
			local callee = result.func
			if callee.tag ~= "global" or callee.name.text ~= "setmetatable" then
				continue
			end
			local metatable = result.arguments[2]
			if metatable and metatable.tag == "local" and metatable["local"] == member.owner then
				return true
			end
		end
	end
	return false
end

--- Unwrap parentheses and the standard table.freeze wrapper without assuming arbitrary calls are transparent.
local function unwrap(expression: Syntax.CstExpr): Syntax.CstExpr
	while expression.tag == "group" do
		expression = expression.expression
	end
	if expression.tag == "call" and #expression.arguments == 1 then
		local callee = expression.func
		if callee.tag == "indexname" and callee.index.text == "freeze" then
			local receiver = callee.expression
			-- Only the standard table.freeze wrapper preserves the original expression.
			if receiver.tag == "global" and receiver.name.text == "table" then
				return unwrap(expression.arguments[1])
			end
		end
	end
	return expression
end

--- Recognize callable exports, including known local functions selected by a conditional.
local function hasCallable(expression: Syntax.CstExpr, callables: { [Syntax.CstLocal]: boolean }): boolean
	local value = unwrap(expression)
	if value.tag == "function" then
		return true
	elseif value.tag == "local" then
		return callables[value["local"]] == true
	elseif value.tag == "conditional" then
		if hasCallable(value.thenExpr, callables) or hasCallable(value.elseExpr, callables) then
			return true
		end
		for _, branch in value.elseifs do
			if hasCallable(branch.thenExpr, callables) then
				return true
			end
		end
	end
	return false
end

--- Records top-level roles and infers module shape from a single returned value.
local function inspect(statements: { Syntax.CstStat }): (string?, { Declaration })
	local tables: { [Syntax.CstLocal]: boolean } = {}
	local callables: { [Syntax.CstLocal]: boolean } = {}
	local members: { [Syntax.CstLocal]: boolean } = {}
	local constructors: { [Syntax.CstLocal]: boolean } = {}
	local declarations: { Declaration } = {}
	local exported: Syntax.CstExpr? = nil

	-- Classify each top-level statement using its lexical binding and initializer.
	for _, statement in statements do
		local declaration: Declaration = { span = statement.location }
		if statement.tag == "local" or statement.tag == "const" then
			for index, binding in statement.variables do
				local initial = statement.values[index]
				local value = if initial then unwrap(initial) else nil
				if value and value.tag == "table" then
					tables[binding] = true
					for _, item in value.entries do
						if hasCallable(item.value, callables) then
							members[binding] = true
						end
					end
				elseif value and value.tag == "function" then
					callables[binding] = true
				end
			end

			local value = statement.values[1]

			if #statement.variables == 1 and value then
				if value.tag == "call" and value.func.tag == "global" and value.func.name.text == "require" then
					declaration.role = "Modules"
				elseif value.tag == "function" then
					declaration.binding = statement.variables[1]
					declaration.role = "Helpers"
				elseif statement.tag == "const" and (value.tag == "string" or value.tag == "number" or value.tag == "boolean") then
					declaration.role = "Constants"
				end
			end
		elseif statement.tag == "localfunction" then
			callables[statement.name] = true
			declaration.binding = statement.name
			declaration.role = "Helpers"
		elseif statement.tag == "function" then
			declaration.member = memberOf(statement.name, statement.func)
			declaration.role = "Functions"
		elseif statement.tag == "assign" then
			for index, target in statement.variables do
				local value = statement.values[index]
				if target.tag == "local" then
					tables[target["local"]] = nil
					callables[target["local"]] = nil
				elseif value and value.tag == "function" and #statement.variables == 1 then
					declaration.member = memberOf(target, value)
					declaration.role = "Functions"
				end
			end
		elseif statement.tag == "typealias" or statement.tag == "typefunction" then
			declaration.role = "Types"
		elseif statement.tag == "return" then
			if #statement.expressions == 1 then
				exported = unwrap(statement.expressions[1])
				if exported.tag == "function" then
					declaration.role = "Functions"
				end
			end
		end

		local member = declaration.member

		if member then
			members[member.owner] = true
			declaration.constructor = constructsInstance(member)
			if declaration.constructor then
				constructors[member.owner] = true
			end
		end

		table.insert(declarations, declaration)
	end

	-- Infer the module kind from the value actually returned by the module.
	local shape: string? = nil
	-- Classify the exported binding according to its table or callable identity.
	if exported and exported.tag == "local" then
		local binding = exported["local"]
		if tables[binding] and constructors[binding] then
			shape = "object"
		elseif callables[binding] then
			shape = "function-module"
		elseif tables[binding] and members[binding] then
			shape = "table-module"
		end

		for _, declaration in declarations do
			local member = declaration.member
			if declaration.binding == binding and shape == "function-module" then
				declaration.role = "Functions"
			elseif member and member.owner == binding and shape == "object" then
				declaration.role = if declaration.constructor then "Constructor" elseif member.method then "Methods" else "Functions"
			end
		end
	elseif exported and exported.tag == "function" then
		shape = "function-module"
	elseif exported and exported.tag == "table" then
		for _, entry in exported.entries do
			if hasCallable(entry.value, callables) then
				shape = "table-module"
				break
			end
		end
	end
	return shape, declarations
end

--- Builds the workspace path lookup once for each rule configuration.
local function create(settings: Json.Value): Rule.Rule
	local declared: { [string]: string } = {}
	if type(settings) == "table" then
		for field, shape in pathKinds do
			const paths = Json.record(settings)[field]
			if type(paths) == "table" then
				for _, path in paths do
					if type(path) == "string" then
						if declared[path] then
							error(`Script layout path is declared more than once: {path}`, 0)
						end
						declared[path] = shape
					end
				end
			end
		end
	end

	-- Use the resolved declarations for every source checked by this configured rule.
	return Rule.new(function(context: Rule.Context): { Diagnostic.Finding }
		local parsed, file = pcall(Parser.parse, context.source)
		if not parsed then
			return {}
		end
		local inferred, declarations = inspect(file.root.statements)
		local shape = declared[context.path:gsub("\\", "/")] or inferred
		if not shape then
			return {}
		end

		local markers: { Marker } = {}
		Comments.VisitComments(file, function(comment, span, block)
			local name = if not block and span.beginColumn == 1 then comment:match("^%-%-#%s+([%w ]-)%s*$") else nil
			if name then
				table.insert(markers, { name = name, span = span })
			end
		end)
		table.sort(markers, function(a: Marker, b: Marker)
			return a.span.beginLine < b.span.beginLine
		end)

		local topLevelMarkers: { Marker } = {}
		local statementIndex = 1
		-- Ignore markers that belong to nested statements rather than the module body.
		for _, marker in markers do
			while declarations[statementIndex] and declarations[statementIndex].span.endLine < marker.span.beginLine do
				statementIndex += 1
			end
			local statement = declarations[statementIndex]
			if not statement or marker.span.beginLine < statement.span.beginLine then
				table.insert(topLevelMarkers, marker)
			end
		end

		-- Accumulate violations against the inferred or configured section ordering.
		local findings: { Diagnostic.Finding } = {}
		local function report(span: Syntax.Span, message: string)
			findings[#findings + 1] = {
				line = span.beginLine, column = span.beginColumn,
				endLine = span.endLine, endColumn = span.endColumn,
				severity = "warning", message = message,
			}
		end

		local order: { [string]: number } = {}
		for index, name in layouts[shape] do
			order[name] = index
		end
		-- Section markers are optional, but confidently classified declarations still
		-- follow the shape's order. Leave unclassified statements alone.
		if #topLevelMarkers == 0 then
			local latest = 0
			local previousRole = ""
			for _, declaration in declarations do
				local role = declaration.role
				if not role then
					continue
				end
				local position = order[role]
				if not position then
					report(declaration.span, `Declaration in {role} does not belong in a {shape}.`)
				elseif position < latest then
					report(declaration.span, `Move this {role} declaration before {previousRole} in a {shape}.`)
				else
					latest = position
					previousRole = role
				end
			end
			return findings
		end

		-- Track explicit section ordering independently of unmarked declarations.
		local seen: { [string]: boolean } = {}
		local latest = 0
		local cursor = 1

		-- Validate markers and the declarations between consecutive markers.
		for index, marker in topLevelMarkers do
			local position = order[marker.name]

			if not position then
				report(marker.span, `Section {marker.name} does not belong in a {shape}.`)
			elseif seen[marker.name] then
				report(marker.span, `Section {marker.name} appears more than once.`)
			elseif position < latest then
				report(marker.span, `Section {marker.name} is out of order for a {shape}.`)
			end

			seen[marker.name] = true
			latest = math.max(latest, position or 0)
			local nextMarker = topLevelMarkers[index + 1]

			while cursor <= #declarations do
				local declaration = declarations[cursor]
				if nextMarker and declaration.span.beginLine >= nextMarker.span.beginLine then
					break
				end
				if position and declaration.span.beginLine > marker.span.beginLine and declaration.role
					and declaration.role ~= marker.name then
					report(declaration.span, `Move this declaration from {marker.name} to {declaration.role}.`)
				end
				cursor += 1
			end
		end
		return findings
	end)
end

return { Create = create }
