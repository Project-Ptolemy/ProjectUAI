-- OpenAI's model list names every product it sells. This keeps the ones that can
-- hold a conversation.
return function()
	local M = {}

	local OTHER = { "embedding", "tts", "whisper", "dall", "image", "audio", "realtime", "live", "voice", "transcribe",
		"translate", "moderation", "sora", "babbage", "davinci", "turbo%-instruct", "search", "research" }

	function M.isChat(model)
		local id = tostring(model or ""):lower()
		-- A fine-tune's name ends in whatever its owner called it.
		if id:sub(1, 3) == "ft:" then return true end
		for _, word in ipairs(OTHER) do
			if id:find("%f[%w]" .. word .. "%f[^%w]") then return false end
		end
		return true
	end

	return M
end
