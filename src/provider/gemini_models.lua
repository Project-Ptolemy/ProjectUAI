-- Facts about Google's model IDs that change how a request must be built.
-- Reasoning scales and limits stay in provider/traits and the reviewed catalog.
return function()
	local M = {
		-- Google's documented stand-in for history that another model wrote. The API
		-- skips validation for that call instead of refusing the conversation.
		SKIP_SIGNATURE = "skip_thought_signature_validator",
	}

	local function clean(model)
		return (tostring(model or ""):lower():gsub("^models/", ""):gsub("^google/", ""))
	end

	-- Gemini 3 and later refuse a function call that comes back without its thought
	-- signature, and take a thinking level instead of a token budget. Names without
	-- a number (gemini-helium, gemini-flash-latest) are newer than that split.
	function M.current(model)
		local id = clean(model)
		return id:match("^gemini%-") ~= nil and id:match("^gemini%-[12]%.") == nil and id ~= "gemini-pro" and id ~= "gemini-pro-vision"
			and id:match("^gemini%-exp") == nil
	end
	M.needsSignature = M.current

	-- The model list also names speech, picture, embedding and live-socket models.
	-- Most claim generateContent, and none of them can hold an agent conversation.
	local OTHER = { "embedding", "tts", "image", "nano%-banana", "live", "transcribe", "decision", "omni",
		"robotics", "native%-audio", "computer%-use", "translate" }
	local OTHER_FAMILIES = { "^imagen", "^veo", "^lyria", "^aqa", "^learnlm", "^chirp" }
	function M.isChat(model)
		local id = clean(model)
		for _, pattern in ipairs(OTHER_FAMILIES) do if id:find(pattern) then return false end end
		if not id:match("^gemini") then return true end
		for _, word in ipairs(OTHER) do
			if id:find("%-" .. word .. "%f[^%w]") or id:find("%-" .. word .. "$") then return false end
		end
		return true
	end

	return M
end
