-- rules/luau/files/file-system/validation.luau
--!strict

const Comments = require("@ruleLinter/comments")
const Diagnostic = require("@ruleLinter/diagnostic")
const Rule = require("@ruleLinter/rule")
const Syntax = require("@std/syntax")
const Json = require("@formats/json")

type Marker = { name: string, span: Syntax.Span }

--- Validate the configured section-marker policy and build its lookup sets.
local function loadMarkerPolicy(settings: Json.Value): ({ [string]: boolean }, { [string]: boolean })
	if type(settings) ~= "table" then
		error("File-system rule settings must be an object", 0)
	end
	local sectionMarkers = Json.record(settings).sectionMarkers
	if type(sectionMarkers) ~= "table" then
		error("File-system rule settings must define sectionMarkers", 0)
	end
	local policy = Json.record(sectionMarkers)

	local function readNames(field: string): { [string]: boolean }
		local value = policy[field]
		if type(value) ~= "table" then
			error(`File-system sectionMarkers.{field} must be an array`, 0)
		end
		local names: { [string]: boolean } = {}
		for _, name in value do
			if type(name) ~= "string" or name == "" or name:match("^%s*$") then
				error(`File-system sectionMarkers.{field} must contain nonempty names`, 0)
			end
			if names[name] then
				error(`Duplicate section marker '{name}' in sectionMarkers.{field}`, 0)
			end
			names[name] = true
		end
		return names
	end

	local allowed = readNames("allowed")
	local disallowed = readNames("disallowed")

	-- A marker cannot belong to both sides of the policy.
	for name in allowed do
		if disallowed[name] then
			error(`Section marker '{name}' cannot be both allowed and disallowed`, 0)
		end
	end
	return allowed, disallowed
end

--- Construct the filesystem rule using the supplied marker policy.
local function create(settings: Json.Value): Rule.Rule
	local allowedMarkers, disallowedMarkers = loadMarkerPolicy(settings)

	return Rule.new(function(context: Rule.Context): { Diagnostic.Finding }
		local path = context.path:gsub("\\", "/")
		if not path:match("%.luau$") then
			return {}
		end

		-- Do not apply production file conventions to fixtures and generated sources.
		for segment in path:gmatch("[^/]+") do
			if segment == "generated" or segment == "vendor" or segment == "examples" or segment == "tests" then
				return {}
			end
		end

		-- Accept the strict directive either directly or immediately after a path header.
		local first, second = context.source:match("^([^\r\n]*)\r?\n?([^\r\n]*)")
		local findings: { Diagnostic.Finding } = {}
		local hasPathHeader = first and first:match("^%-%- .+%.luau$")

		-- Report a missing strict directive at the appropriate header line.
		if first ~= "--!strict" and not (hasPathHeader and second == "--!strict") then
			local line = if hasPathHeader then 2 else 1
			local header = if line == 2 then second else first
			local width = if header and header:match("^%-%-!") then #header else 0
			findings[#findings + 1] = {
				line = line, column = 1, endLine = line, endColumn = width + 1,
				severity = "warning", message = "Declare --!strict at the top of hand-written Luau source.",
			}
		end

		-- Collect approved markers while reporting disallowed section names.
		local lines = context.source:split("\n")
		local approved: { Marker } = {}
		Comments.VisitLineComments(context.source, function(comment, span)
			local header = comment:match("^%-%-#%s*(.-)%s*$")
			if not header or not lines[span.beginLine]:sub(1, span.beginColumn - 1):match("^%s*$") then
				return
			end
			if allowedMarkers[header] then
				approved[#approved + 1] = { name = header, span = span }
				return
			end
			local message = if disallowedMarkers[header]
				then `Section marker '--# {header}' is explicitly disallowed. Remove it or update the section-marker policy.`
				else `Section marker '--# {header}' is not approved. Add it to the allowed list or remove it.`
			findings[#findings + 1] = {
				line = span.beginLine, column = span.beginColumn,
				endLine = span.endLine, endColumn = span.endColumn,
				severity = "warning", message = message,
			}
		end)
		table.sort(approved, function(left: Marker, right: Marker)
			return left.span.beginLine < right.span.beginLine
		end)

		-- Detect adjacent duplicate section markers without conflating nested sections.
		for index = 2, #approved do
			local previous, current = approved[index - 1], approved[index]
			if previous.name ~= current.name or previous.span.beginColumn ~= current.span.beginColumn then
				continue
			end
			local onlyWhitespace = true

			for line = previous.span.endLine + 1, current.span.beginLine - 1 do
				if not lines[line]:match("^%s*$") then
					onlyWhitespace = false
					break
				end
			end

			if onlyWhitespace then
				local span = current.span
				findings[#findings + 1] = {
					line = span.beginLine, column = span.beginColumn,
					endLine = span.endLine, endColumn = span.endColumn,
					severity = "warning", message = "Remove the repeated section marker with no code between it and the previous one.",
				}
			end
		end
		return findings
	end)
end

return { Create = create }
