-- The standalone suites run from the repository root. LuaJIT uses cmd.exe
-- on Windows, where the PowerShell aliases for Unix commands do not exist.
local windows = package.config:sub(1, 1) == "\\"
local function collect(paths, directory)
	assert(directory:match("^[%w_/-]+$"), "invalid source directory")
	local command = windows and ('dir /b /s /a:-d "' .. directory:gsub("/", "\\") .. '\\*.lua"')
		or ('find "' .. directory .. '" -type f -name "*.lua"')
	local pipe = assert(io.popen(command))
	local before = #paths
	local suffix = "^.*/(" .. directory:gsub("%-", "%%-") .. "/.+%.lua)$"
	for line in pipe:lines() do
		local path = line:gsub("\\", "/")
		if windows then path = path:match(suffix) end
		if path then paths[#paths + 1] = path end
	end
	pipe:close()
	assert(#paths > before, "no Lua files found in " .. directory)
end

return function(...)
	local paths = {}
	for _, directory in ipairs({ ... }) do collect(paths, directory) end
	table.sort(paths)
	return paths
end
