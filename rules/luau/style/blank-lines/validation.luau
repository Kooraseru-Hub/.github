-- rules/luau/style/blank-lines/validation.luau
--!strict

const Diagnostic = require("@ruleLinter/diagnostic")
const Parser = require("@std/syntax/parser")
const PhaseLayout = require("@ruleLinter/phaseLayout")
const Rule = require("@ruleLinter/rule")
const Syntax = require("@std/syntax")
const Visitor = require("@std/syntax/visitor")

--- Identify named function declarations for layout analysis.
local function isNamedFunction(statement: Syntax.CstStat): boolean
	return statement.tag == "function" or statement.tag == "localfunction"
end

--- Identify a simple conditional return guard that does not form a separate phase.
local function isReturnGuard(statement: Syntax.CstStat): boolean
	if statement.tag ~= "conditional" or #statement.elseifs > 0 or statement.elseBlock then
		return false
	end
	local body = statement.thenBlock.statements
	return #body == 1 and body[1].tag == "return"
end

return Rule.new(function(context: Rule.Context): { Diagnostic.Finding }
	local parsed, block = pcall(Parser.parseBlock, context.source)
	if not parsed then
		return {}
	end

	local findings: { Diagnostic.Finding } = {}
	local visitor = Visitor.create()
	visitor.visitStatBlock = function(scope: Syntax.CstStatBlock): boolean
		local pending: { { span: Syntax.Span, standalone: boolean } } = {}
		local guardBoundaries: { [number]: boolean } = {}
		local firstGuard = 1
		-- Measure consecutive guard statements before enforcing phase separation.
		for index = 1, #scope.statements + 1 do
			local statement = scope.statements[index]
			if not statement or not isReturnGuard(statement) then
				if index - firstGuard >= 3 then
					for boundary = firstGuard + 1, index - 1 do
						guardBoundaries[boundary] = true
					end
					if statement and statement.tag == "return" then
						guardBoundaries[index] = true
					end
				end
				firstGuard = index + 1
			end
		end

		local function finishRun()
			for _, boundary in pending do
				if #pending >= 2 or boundary.standalone then
					local span = boundary.span
					findings[#findings + 1] = {
						line = span.beginLine,
						column = span.beginColumn,
						endLine = span.endLine,
						endColumn = span.endColumn,
						severity = "warning",
						message = "Separate this statement from the preceding block with a blank line.",
					}
				end
			end
			table.clear(pending)
		end

		for index = 2, #scope.statements do
			local before, after = scope.statements[index - 1], scope.statements[index]
			local previous, current = before.location, after.location
			if current.beginLine > previous.endLine + 1 then
				finishRun()
				continue
			end
			local moduleBoundary = scope == block and (
				(previous.beginLine < previous.endLine and current.beginLine < current.endLine)
				or (isNamedFunction(before) and isNamedFunction(after))
			)
			local beforeBlock, afterBlock = PhaseLayout.IsStructured(before), PhaseLayout.IsStructured(after)
			local phaseBoundary = not PhaseLayout.IsShortExit(after) and (beforeBlock or afterBlock)
			if moduleBoundary or phaseBoundary or guardBoundaries[index] then
				pending[#pending + 1] = {
					span = current,
					standalone = moduleBoundary or (beforeBlock and afterBlock) or guardBoundaries[index] == true,
				}
			end
		end
		-- Flush any guard run that reaches the end of the enclosing scope.
		finishRun()
		return true
	end
	Visitor.visitBlock(block, visitor)
	return findings
end)
