-- rules/luau/design/declarative-data/validation.luau
--!strict

const Rule = require("@ruleLinter/rule")
const Diagnostic = require("@ruleLinter/diagnostic")
const Parser = require("@std/syntax/parser")
const Query = require("@std/syntax/query")
const Syntax = require("@std/syntax")
const Utils = require("@std/syntax/utils")

type LintViolation = {
	lintname: string,
	location: Syntax.Span,
	message: string,
	severity: "warning",
	sourcepath: string?,
	related: { Syntax.Span }?,
}

type Candidate = {
	binding: Syntax.CstLocal,
	declaration: Syntax.CstStatLocal | Syntax.CstStatConst,
	initial: Syntax.CstExprTable,
}

const RULE_NAME = "declarative_data"
const MESSAGE = "This table contains static declarative data; move it to a data file or document the runtime constraint."

--- Identify scalar values that can be represented as declarative data.
local function isScalarLiteral(value: Syntax.CstExpr): boolean
	return value.tag == "boolean" or value.tag == "string" or value.tag == "number"
		or value.tag == "integer" or value.tag == "nil"
end

--- Recognize serializable literal values recursively without relying on identifier spelling.
local function isStatic(value: Syntax.CstExpr): boolean
	if isScalarLiteral(value) then
		return true
	end

	-- Interpolated strings are static only when every embedded expression is static.
	if value.tag == "interpolatedstring" then
		for _, expression in value.expressions do
			if not isScalarLiteral(expression) then
				return false
			end
		end
		return true
	end

	-- Unary negation preserves static numeric literals.
	if value.tag == "unary" then
		return value.operator.text == "-" and isStatic(value.operand)
	end

	if value.tag == "group" then
		return isStatic(value.expression)
	end

	if value.tag ~= "table" then
		return false
	end

	-- Every table entry must be static, including computed keys.
	for _, entry in value.entries do
		if entry.kind == "general" and not isStatic(entry.key) then
			return false
		end
		if not isStatic(entry.value) then
			return false
		end
	end
	return true
end

--- Recover the original local binding even through member accesses and shadowing.
local function bindingOf(expression: Syntax.CstExpr): Syntax.CstLocal?
	if expression.tag == "local" then
		return expression["local"]
	end
	if expression.tag == "index" or expression.tag == "indexname" then
		return bindingOf(expression.expression)
	end
	return nil
end

--- Follow known aliases until a terminal binding or cycle is encountered.
local function resolveAlias(binding: Syntax.CstLocal, aliases: { [Syntax.CstLocal]: Syntax.CstLocal }): Syntax.CstLocal
	local current = binding
	local visited: { [Syntax.CstLocal]: boolean } = {}
	while aliases[current] and not visited[current] do
		visited[current] = true
		current = aliases[current]
	end
	return current
end

--- Determine whether a source span lies entirely inside another span.
local function isInside(outer: Syntax.Span, inner: Syntax.Span): boolean
	local startsAfter = inner.beginLine > outer.beginLine or (inner.beginLine == outer.beginLine and inner.beginColumn >= outer.beginColumn)
	local endsBefore = inner.endLine < outer.endLine or (inner.endLine == outer.endLine and inner.endColumn <= outer.endColumn)
	return startsAfter and endsBefore
end

--- Determine whether a location belongs to a runtime function or loop scope.
local function inRuntimeScope(location: Syntax.Span, scopes: { Syntax.Span }): boolean
	for _, scope in scopes do
		if isInside(scope, location) then
			return true
		end
	end
	return false
end

--- Recognize either kind of local binding declaration.
local function findDeclaration(node: Syntax.CstNode): (Syntax.CstStatLocal | Syntax.CstStatConst)?
	local declaration = Utils.isStatLocal(node)
	if declaration then
		return declaration
	end
	return Utils.isStatConst(node)
end

--- Recognize numeric, generic, while and repeat loop nodes.
local function findLoop(node: Syntax.CstNode): (Syntax.CstStatFor | Syntax.CstStatForIn | Syntax.CstStatWhile | Syntax.CstStatRepeat)?
	local numeric = Utils.isStatFor(node)
	if numeric then
		return numeric
	end
	local generic = Utils.isStatForIn(node)
	if generic then
		return generic
	end
	local loop = Utils.isStatWhile(node)
	if loop then
		return loop
	end
	return Utils.isStatRepeat(node)
end

--- Find static table declarations and staged data while excluding runtime mutation and behavior.
local function lint(ast: Syntax.CstStatBlock, sourcepath: string?): { LintViolation }
	local candidates: { Candidate } = {}
	local scopes: { Syntax.Span } = {}
	local hasBehavior: { [Syntax.CstLocal]: boolean } = {}
	local mutatedAtRuntime: { [Syntax.CstLocal]: boolean } = {}
	local stagedStatic: { [Syntax.CstLocal]: { Syntax.Span } } = {}
	local uncertain: { [Syntax.CstLocal]: boolean } = {}
	local aliases: { [Syntax.CstLocal]: Syntax.CstLocal } = {}
	local reassigned: { [Syntax.CstLocal]: boolean } = {}
	local knownFunctions: { [Syntax.CstLocal]: boolean } = {}
	local violations: { LintViolation } = {}

	-- Reject alias propagation across a reassignment; the table identity could have changed.
	for _, statement in Query.findAllFromRoot(ast, Utils.isStatAssign).nodes do
		for _, target in statement.variables do
			if target.tag == "local" then
				reassigned[target["local"]] = true
			end
		end
	end

	-- `const` and `local` are equivalent for this rule; neither makes a table data or behavior.
	for _, declaration in Query.findAllFromRoot(ast, findDeclaration).nodes do
		if #declaration.variables == 1 and #declaration.values == 1 then
			local binding = declaration.variables[1]
			local initial = declaration.values[1]
			if initial.tag == "table" then
				table.insert(candidates, { binding = binding, declaration = declaration, initial = initial })
			elseif initial.tag == "local" and not reassigned[binding] then
				aliases[binding] = initial["local"]
			elseif initial.tag == "function" then
				knownFunctions[binding] = true
			end
		end
	end

	-- Distinguish mutations during execution from one-time module initialization.
	for _, statement in Query.findAllFromRoot(ast, Utils.isStatFunction).nodes do
		table.insert(scopes, statement.func.body.location)
		if statement.name.tag == "index" or statement.name.tag == "indexname" then
			local binding = bindingOf(statement.name)
			if binding then
				hasBehavior[resolveAlias(binding, aliases)] = true
			end
		end
	end
	-- Include nested local function bodies in the runtime mutation analysis.
	for _, statement in Query.findAllFromRoot(ast, Utils.isStatLocalFunction).nodes do
		table.insert(scopes, statement.func.body.location)
		knownFunctions[statement.name] = true
	end
	for _, statement in Query.findAllFromRoot(ast, findLoop).nodes do
		table.insert(scopes, statement.body.location)
	end

	-- Assignments to members can install methods, modify runtime state, or merely stage static data.
	for _, statement in Query.findAllFromRoot(ast, Utils.isStatAssign).nodes do
		for index, target in statement.variables do
			if target.tag ~= "index" and target.tag ~= "indexname" then
				continue
			end
			local original = bindingOf(target)
			if not original then
				continue
			end
			local binding = resolveAlias(original, aliases)
			local value = statement.values[index]
			if value and value.tag == "function" then
				hasBehavior[binding] = true
			elseif inRuntimeScope(statement.location, scopes) then
				mutatedAtRuntime[binding] = true
			elseif value and isStatic(value) and (target.tag == "indexname" or isStatic(target.index)) then
				local assignments = stagedStatic[binding] or {}
				table.insert(assignments, statement.location)
				stagedStatic[binding] = assignments
			else
				uncertain[binding] = true
			end
		end
	end

	-- Compound assignments can mutate an otherwise static table binding.
	for _, statement in Query.findAllFromRoot(ast, Utils.isStatCompoundAssign).nodes do
		local original = bindingOf(statement.variable)
		if original then
			mutatedAtRuntime[resolveAlias(original, aliases)] = true
		end
	end

	-- Track standard collection operations and opaque calls that may mutate an escaped table.
	for _, call in Query.findAllFromRoot(ast, Utils.isExprCall).nodes do
		local collectionMethod = call.func.tag == "indexname"
			and call.func.expression.tag == "global"
			and call.func.expression.name.text == "table"
			and (call.func.index.text == "insert" or call.func.index.text == "remove" or call.func.index.text == "clear" or call.func.index.text == "sort")
		if collectionMethod then
			local first = call.arguments[1]
			local original = first and bindingOf(first)
			if original then
				local binding = resolveAlias(original, aliases)
				if inRuntimeScope(call.location, scopes) then
					mutatedAtRuntime[binding] = true
				else
					uncertain[binding] = true
				end
			end
			continue
		end

		local opaqueCall = (call.func.tag == "local" and not knownFunctions[call.func["local"]])
			or (call.func.tag == "indexname" and call.func.expression.tag == "local")
		if opaqueCall then
			for _, argument in call.arguments do
				local original = bindingOf(argument)
				if original then
					uncertain[resolveAlias(original, aliases)] = true
				end
			end
		end
	end

	-- Reject candidates whose lexical binding is mutated, uncertain or behavioral.
	for _, candidate in candidates do
		local binding = candidate.binding
		local initial = candidate.initial
		if hasBehavior[binding] or mutatedAtRuntime[binding] or uncertain[binding] or not isStatic(initial) then
			continue
		end
		if #initial.entries == 0 and not stagedStatic[binding] then
			continue
		end
		violations[#violations + 1] = {
			lintname = RULE_NAME,
			location = candidate.declaration.location,
			related = stagedStatic[binding],
			message = MESSAGE,
			severity = "warning",
			sourcepath = sourcepath,
		}
	end

	-- A bare static module return has no binding declaration to visit above.
	for _, statement in ast.statements do
		if statement.tag == "return" then
			for _, expression in statement.expressions do
				if expression.tag == "table" and #expression.entries > 0 and isStatic(expression) then
					violations[#violations + 1] = {
						lintname = RULE_NAME,
						location = expression.location,
						message = MESSAGE,
						severity = "warning",
						sourcepath = sourcepath,
					}
				end
			end
		end
	end

	return violations
end

return Rule.new(function(context: Rule.Context): { Diagnostic.Finding }
	local path = context.path:gsub("\\", "/")

	-- Luau and Roblox load native alias declarations from this exact filename.
	if path:match("[^/]+$") == ".config.luau" then
		return {}
	end

	-- Fixture and generated directories are not authored production modules.
	for segment in path:gmatch("[^/]+") do
		if segment == "tests" or segment == "examples" or segment == "vendor" or segment == "generated" or segment == "build" or segment == "node_modules" then
			return {}
		end
	end

	-- A failed parse is reported by the syntax checker rather than this rule.
	local parsed, ast = pcall(Parser.parseBlock, context.source)
	if not parsed then
		-- Lute reports Syntax errors separately.
		return {}
	end
	local findings: { Diagnostic.Finding } = {}

	-- Translate lint violations and related spans into editor diagnostics.
	for _, violation in lint(ast, path) do
		local span = violation.location
		local related: { Diagnostic.Span } = {}

		for _, assignment in violation.related or {} do
			table.insert(related, {
				line = assignment.beginLine, column = assignment.beginColumn,
				endLine = assignment.endLine, endColumn = assignment.endColumn,
			})
		end

		findings[#findings + 1] = {
			line = span.beginLine,
			column = span.beginColumn,
			endLine = span.endLine,
			endColumn = span.endColumn,
			severity = "error", related = related,
			message = violation.message,
		}
	end
	return findings
end)
