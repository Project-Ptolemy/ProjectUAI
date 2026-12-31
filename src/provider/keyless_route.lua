-- A free model over an open API: no key, account or desktop bridge.
--
-- OpenCode serves its free Chat models only to OpenCode, so a refusal there needs
-- somewhere else to go. Kilo Code's gateway accepts anonymous requests from any client.
return function(env)
	local util = env.require("runtime/util")
	local registry = env.require("provider/registry")
	local M = { preset = "kilo", label = "Kilo Code", model = "kilo-auto/free" }

	local function free(record)
		local model = util.trim(record.model):lower()
		return model:find("[:/%-]free$") ~= nil or env.require("provider/models").kiloFree(record, model)
	end

	-- The saved connection to the official gateway, if there is one. A copy pointed at
	-- another address or socket is the user's own setup and is left alone.
	function M.existing()
		local base = registry.normaliseBaseUrl(registry.blank(M.preset).baseUrl)
		for _, record in ipairs(registry.list()) do
			if (record.api or "openai") == "openai" and util.trim(record.wsUrl) == ""
				and registry.normaliseBaseUrl(record.baseUrl) == base then return record end
		end
		return nil
	end

	-- Adds the connection when it is missing and makes it the active provider.
	function M.use()
		local record = M.existing()
		if not record then
			record = registry.blank(M.preset)
			record.model, record.models = M.model, { M.model }
			local ok, problems = registry.save(record)
			if not ok then return false, type(problems) == "table" and table.concat(problems, "; ") or tostring(problems) end
		else
			if record.enabled == false then
				record.enabled = true
				local ok, problems = registry.save(record, { force = true })
				if not ok then
					record.enabled = false
					return false, type(problems) == "table" and table.concat(problems, "; ") or tostring(problems)
				end
			end
			-- Without a key only the free models answer. A keyed connection keeps its own.
			if util.trim(record.apiKey) == "" and not free(record) then
				local ok, why = registry.setModel(record.id, M.model)
				if not ok then return false, why end
			end
		end
		local ok, why = registry.setActive(record.id)
		if not ok then return false, why end
		return true, record
	end

	return M
end
