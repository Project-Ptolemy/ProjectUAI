-- Starting one script mod by itself when the client opens. It is off until the user turns
-- it on for a saved mod, and it is bound to that exact source: a changed, disabled or
-- deleted mod no longer matches and stays off until it is chosen again.
return function(env)
	local config = env.require("runtime/config")
	local mods = env.require("runtime/ui_mods")
	local document = env.require("runtime/ui_mod_document")
	local log = env.require("runtime/log")
	local M = { changed = env.require("runtime/signal").new("ui_mod_autostart") }
	local KEY = "ui.modAutostart"
	local function choice()
		local value = config.get(KEY)
		if type(value) ~= "table" or not document.validId(value.id) or type(value.print) ~= "string" or value.print == "" then return nil end
		return value
	end
	local function contents(record)
		local json = document.format(record.spec)
		return json and document.fingerprint(json) or nil
	end
	local function store(value) config.set(KEY, value); M.changed:fire() end
	-- Whether this saved mod, exactly as it is now, starts with the client.
	function M.enabled(record)
		local value = choice()
		if not value or type(record) ~= "table" or value.id ~= (record.id or record.spec and record.spec.id) then return false end
		-- Listings leave the definition out, so the saved one is looked up.
		local full = type(record.spec) == "table" and record or mods.read(value.id)
		return full ~= nil and value.print == contents(full)
	end
	function M.chosen() local value = choice(); return value and value.id or nil end
	function M.set(id, on)
		if on ~= true then store({ id = "", print = "", starting = false }); return true end
		local record, why = mods.read(id)
		if not record then return nil, why end
		if record.spec.kind ~= "script" then return nil, "A visual mod already comes back by itself once applied" end
		store({ id = id, print = contents(record), starting = false })
		return true
	end
	-- Runs once after the client is ready. A start that never finished is not repeated:
	-- the mark is saved first and cleared only after the mod is up.
	function M.start()
		local value = choice()
		if not value or env.context and env.context.safeMode then return false end
		local record = mods.read(value.id)
		if not record or not M.enabled(record) then
			store({ id = "", print = "", starting = false })
			return false, "The mod chosen to start automatically has changed or is gone. Apply it again to choose the new version."
		end
		-- Disabling a mod is the later word, so only the one still selected comes back.
		if not record.selected then return false end
		if value.starting then
			store({ id = "", print = "", starting = false })
			return false, "'" .. record.spec.name .. "' did not finish starting last time, so it no longer starts by itself. Apply it from UI mods when you are ready."
		end
		store({ id = value.id, print = value.print, starting = true })
		config.saveNow()
		local result = env.require("agent/ui_mod_activation").apply({ id = value.id, expected_revision = record.revision })
		if not result.ok then
			store({ id = "", print = "", starting = false })
			log.warn("mods", "automatic start failed", result.text)
			return false, "'" .. record.spec.name .. "' could not start: " .. tostring(result.text)
		end
		store({ id = value.id, print = value.print, starting = false })
		return true, record.spec.name
	end
	env.require("runtime/dispose").add(function() M.changed:clear() end, "UI mod autostart")
	return M
end
