-- Separates what someone typed from the files that travelled with it. The model
-- receives both as one text; a reader wants the question and a list of files.
return function(env)
	local util = env.require("runtime/util")
	local M = {}
	local FILLER = "Please read the attached input."

	-- Returns the question, its files, and the exact text that carried them.
	function M.parse(value)
		local source = tostring(value or "")
		local text, files = source, {}
		while true do
			local inline = text:match('^<attached name="([^\n]-)">\n')
			local file, size = text:match("^%[Attached file: ([^\n]-) %((%d+) bytes, %d+ lines%)%]\n")
			if inline then
				local _, last = text:find("\n</attached>", 1, true)
				files[#files + 1] = { name = inline }
				-- A shortened transcript entry can end inside its attachment.
				text = last and text:sub(last + 1) or ""
			elseif file then
				local _, last = text:find("The complete input is in this file.", 1, true)
				files[#files + 1] = { name = file, bytes = tonumber(size) }
				text = last and text:sub(last + 1) or ""
			else break end
			text = text:gsub("^\n+", "")
		end
		local carried = source:sub(1, #source - #text)
		if #files > 0 and util.trim(text) == FILLER then text = "" end
		return text, files, carried
	end
	-- Puts an edited question back behind the files it was sent with.
	function M.join(carried, text)
		if carried == "" then return text end
		return util.trim(carried) .. "\n\n" .. (util.trim(text) ~= "" and text or FILLER)
	end

	-- One line that names a prompt: its question, or its files without one.
	function M.title(value)
		local text, files = M.parse(value)
		if util.trim(text) ~= "" or #files == 0 then return text end
		local names = {}
		for index, file in ipairs(files) do names[index] = file.name end
		return "Attached " .. table.concat(names, ", ")
	end
	return M
end
