-- rules/luau/syntax/types/validation.luau
--!strict

const Rule = require("@ruleLinter/rule")
const Diagnostic = require("@ruleLinter/diagnostic")
const Parser = require("@std/syntax/parser")
const Query = require("@std/syntax/query")
const Utils = require("@std/syntax/utils")

return Rule.new(function(context: Rule.Context): { Diagnostic.Finding }
	local parsed, ast = pcall(Parser.parseBlock, context.source)
	if not parsed then
		return {}
	end
	local findings: { Diagnostic.Finding } = {}

	-- Inspect type references for overly broad annotations before checking assertions.
	for _, reference in Query.findAllFromRoot(ast, Utils.isTypeReference).nodes do
		local name = reference.name.text
		if reference.prefix ~= nil or (name ~= "any" and name ~= "unknown") then
			continue
		end
		local span = reference.name.location
		findings[#findings + 1] = {
			line = span.beginLine, column = span.beginColumn,
			endLine = span.endLine, endColumn = span.endColumn,
			severity = if name == "any" then "error" else "warning",
			message = if name == "unknown" then "Avoid explicit unknown; preserve inference or describe the actual type. Review unavoidable untyped boundaries." else "Use an explicit structural type or inference instead of any.",
		}
	end

	-- Reject explicit assertions regardless of the written type or operand.
	for _, assertion in Query.findAllFromRoot(ast, Utils.isExprTypeAssertion).nodes do
		local start = assertion.operator.location
		local finish = assertion.annotation.location
		findings[#findings + 1] = {
			line = start.beginLine, column = start.beginColumn,
			endLine = finish.endLine, endColumn = finish.endColumn,
			severity = "error", message = "Do not use Luau type assertions (::). Use inference, a checked annotation, or runtime narrowing instead.",
		}
	end
	return findings
end)
