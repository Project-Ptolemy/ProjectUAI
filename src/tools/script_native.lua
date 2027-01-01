return function(env)
	local refs = env.require("runtime/instance_refs")
	local sources = env.require("runtime/script_sources")
	local explorer = env.require("runtime/explorer")
	local H = env.require("tools/helpers")
	local N = env.require("tools/native_helpers").forGroup("script")
	local M = {}
	function M.extend(tool)
		if tool.name == "script_list" then
			tool.run = function(args, ctx)
				local root, why = H.resolve(args.root or "game"); if not root then return N.fail(why) end
				local result, err = explorer.query({ rootId = refs.id(root), class = args.kind and args.kind ~= "any" and args.kind or "LuaSourceContainer", limit = math.min(args.limit or 25, 100), cursor = args.cursor, name = args.name }, ctx)
				return N.result(N.page(result), err or "Script source references")
			end
			tool.parameters.properties.cursor = { type = "string" }
			tool.parameters.properties.name = { type = "string", maxLength = 200, description = "Optional case-insensitive name substring to find relevant scripts before reading source." }
			tool.description = "Find script instances by root, kind and optional name substring. Returns source references and a stable continuation cursor. Default 25, maximum 100 per page; bounded tree scans disclose incomplete coverage. Read only relevant sources."
		elseif tool.name == "script_source" then
			tool.parameters.properties.instance_id, tool.parameters.properties.source_id = { type = "string" }, { type = "string" }
			tool.parameters.required = {}
			tool.parameters.properties.start, tool.parameters.properties.count = H.LINES.start, H.LINES.count
			tool.parameters.properties.decompile, tool.parameters.properties.refresh = { type = "boolean" }, { type = "boolean" }
			tool.run = function(args, ctx)
				if args.source_id and (args.instance_id or args.path) then return N.fail("Choose exactly one source_id, instance_id, or path") end
				local item, why, detail
				if args.source_id then item, why, detail = sources.get(args.source_id)
				else local object, err = refs.select(args); if not object then return N.fail(err) end; item, why, detail = sources.inspect(refs.id(object), ctx, { decompile = args.decompile, refresh = args.refresh }) end
				if not item then local result = N.fail(why); result.data = detail; return result end
				return H.sourcePage(item.name, item.source, args, { sourceId = item.id, provenance = item.provenance, path = item.path, source = sources.describe(item) })
			end
		end
	end
	return M
end
