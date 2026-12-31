-- Compatibility text codecs. Native snapshots use runtime/values.
return function(env)
	local util = env.require("runtime/util")
	local paths = env.require("runtime/instance_paths")
	local M = { resolve = paths.resolve, pathOf = paths.pathOf }
	-- Values -----------------------------------------------------------------

	-- Roblox value -> compact text a model can read and, importantly, feed back in.
	function M.show(value)
		local kind = typeof(value)
		if value == nil then return "nil" end
		if kind == "Vector3" then
			return string.format("%.2f, %.2f, %.2f", value.X, value.Y, value.Z)
		end
		if kind == "Vector2" then
			return string.format("%.2f, %.2f", value.X, value.Y)
		end
		if kind == "CFrame" then
			local p = value.Position
			return string.format("%.2f, %.2f, %.2f", p.X, p.Y, p.Z)
		end
		if kind == "Color3" then
			return string.format("%d, %d, %d",
				math.floor(value.R * 255 + 0.5), math.floor(value.G * 255 + 0.5), math.floor(value.B * 255 + 0.5))
		end
		if kind == "UDim2" then
			return string.format("%.3g, %d, %.3g, %d", value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset)
		end
		if kind == "UDim" then
			return string.format("%.3g, %d", value.Scale, value.Offset)
		end
		if kind == "NumberRange" then
			return string.format("%.3g..%.3g", value.Min, value.Max)
		end
		if kind == "EnumItem" then
			return "Enum." .. tostring(value.EnumType) .. "." .. tostring(value.Name)
		end
		if kind == "Instance" then
			return M.pathOf(value) .. " [" .. tostring(value.ClassName) .. "]"
		end
		if kind == "BrickColor" then return tostring(value.Name) end
		if kind == "number" then
			if value == math.floor(value) and math.abs(value) < 1e12 then return string.format("%d", value) end
			-- %g switches to an exponent from 10,000 up, and 1.235e+04 cannot be written
			-- back as the 12345.678 it stood for.
			local size = math.abs(value)
			if size < 1 or size >= 1e12 or value ~= value then return string.format("%.4g", value) end
			return (string.format("%.4f", value):gsub("0+$", ""):gsub("%.$", ""))
		end
		if kind == "boolean" then return value and "true" or "false" end
		if kind == "string" then return value end
		if kind == "table" then return "{table}" end
		return tostring(value)
	end

	local function numbers(text, count, maximum)
		local out = {}
		-- Parse whole numeric tokens so exponents and leading decimal points do
		-- not silently turn into extra coordinates. The range separator is '..'.
		local body = tostring(text):gsub("%.%.", ","):gsub("[%(%)]", " ")
		for piece in body:gmatch("[^,%s]+") do
			local value = tonumber(piece)
			if not value or value ~= value or value == math.huge or value == -math.huge then return nil end
			out[#out + 1] = value
		end
		if #out < count or #out > (maximum or count) then return nil end
		return out
	end

	-- A new position with the old facing. CFrame.new(position) alone turns the
	-- object to face north, which nobody asked for.
	function M.moved(current, position)
		local ok, result = pcall(function() return current - current.Position + position end)
		if ok and typeof(result) == "CFrame" then return result end
		return CFrame.new(position)
	end

	-- Text (or a JSON object) -> a Roblox value of the same type as `current`.
	--
	-- Typing off the existing value is what makes one set_property tool work for
	-- both a Part's Vector3 Size and a Frame's UDim2 Size without the model having
	-- to know which it is looking at.
	function M.coerce(input, current)
		local wanted = typeof(current)
		if wanted == "string" then return tostring(input) end

		if type(input) == "table" and wanted ~= "table" then
			-- A plain list means the same as its numbers written out: [0, 10, 0].
			if #input > 0 and util.isArray(input) then
				for _, item in ipairs(input) do
					if type(item) ~= "number" then return nil, "expected a list of numbers" end
				end
				return M.coerce(table.concat(input, ", "), current)
			end
			-- JSON object form: { x = 1, y = 2, z = 3 } or { r = 255, ... }. A part that is
			-- missing or unreadable is refused: read as 0 it would move or black out the object.
			local function parts(...)
				local out = {}
				for index, key in ipairs({ ... }) do
					local value = tonumber(input[key] or input[key:upper()])
					if not value or value ~= value or math.abs(value) == math.huge then return nil end
					out[index] = value
				end
				return out
			end
			if wanted == "Vector3" or wanted == "CFrame" then
				local p = parts("x", "y", "z")
				if not p then return nil, "expected x, y and z as numbers" end
				local position = Vector3.new(p[1], p[2], p[3])
				return wanted == "CFrame" and M.moved(current, position) or position
			end
			if wanted == "Vector2" then
				local p = parts("x", "y")
				if not p then return nil, "expected x and y as numbers" end
				return Vector2.new(p[1], p[2])
			end
			if wanted == "Color3" then
				local p = parts("r", "g", "b")
				if not p then return nil, "expected r, g and b as numbers" end
				if p[1] <= 1 and p[2] <= 1 and p[3] <= 1 then return Color3.new(p[1], p[2], p[3]) end
				return Color3.fromRGB(p[1], p[2], p[3])
			end
			if wanted == "UDim2" then
				-- Scale or offset alone is the usual way to write one; the other is 0.
				local out, given = {}, false
				for index, names in ipairs({ { "xScale", "sx" }, { "xOffset", "ox" }, { "yScale", "sy" }, { "yOffset", "oy" } }) do
					local raw = input[names[1]]; if raw == nil then raw = input[names[2]] end
					out[index] = raw == nil and 0 or tonumber(raw)
					if not out[index] then return nil, names[1] .. " must be a number" end
					given = given or raw ~= nil
				end
				if not given then return nil, "expected xScale, xOffset, yScale or yOffset" end
				return UDim2.new(out[1], out[2], out[3], out[4])
			end
			return nil, "cannot build a " .. tostring(wanted) .. " from an object"
		end

		local text = util.trim(input)

		if wanted == "number" then
			local value = tonumber(text)
			if not value or value ~= value or value == math.huge or value == -math.huge then
				return nil, "expected a finite number"
			end
			return value
		end
		if wanted == "boolean" then
			local lowered = text:lower()
			if lowered == "true" or lowered == "1" or lowered == "yes" then return true end
			if lowered == "false" or lowered == "0" or lowered == "no" then return false end
			return nil, "expected true or false"
		end
		if wanted == "Vector3" then
			local list = numbers(text, 3)
			if not list then return nil, "expected three numbers, e.g. '0, 10, 0'" end
			return Vector3.new(list[1], list[2], list[3])
		end
		if wanted == "Vector2" then
			local list = numbers(text, 2)
			if not list then return nil, "expected two numbers" end
			return Vector2.new(list[1], list[2])
		end
		if wanted == "CFrame" then
			local list = numbers(text, 3)
			if not list then return nil, "expected three numbers for a position" end
			return M.moved(current, Vector3.new(list[1], list[2], list[3]))
		end
		if wanted == "Color3" then
			local hex = text:match("^#?(%x%x%x%x%x%x)$")
			if hex then return Color3.fromHex(hex) end
			local list = numbers(text, 3)
			if not list then return nil, "expected 'r, g, b' or a hex colour" end
			if list[1] <= 1 and list[2] <= 1 and list[3] <= 1 then
				return Color3.new(list[1], list[2], list[3])
			end
			return Color3.fromRGB(list[1], list[2], list[3])
		end
		if wanted == "UDim2" then
			local list = numbers(text, 4)
			if not list then return nil, "expected four numbers: xScale, xOffset, yScale, yOffset" end
			return UDim2.new(list[1], list[2], list[3], list[4])
		end
		if wanted == "UDim" then
			local list = numbers(text, 2)
			if not list then return nil, "expected two numbers: scale, offset" end
			return UDim.new(list[1], list[2])
		end
		if wanted == "NumberRange" then
			local list = numbers(text, 1, 2)
			if not list then return nil, "expected one or two numbers" end
			return NumberRange.new(list[1], list[2] or list[1])
		end
		if wanted == "NumberSequence" then
			local list = numbers(text, 1, 2)
			if not list then return nil, "expected one number, or two for the start and the end" end
			return NumberSequence.new(list[1], list[2] or list[1])
		end
		if wanted == "ColorSequence" then
			-- '#ff0000, #0000ff' or '255, 0, 0; 0, 0, 255'. One colour fills the sequence.
			local colours = {}
			local pattern = text:find("#", 1, true) and "[^,;%s]+" or "[^;]+"
			for piece in text:gmatch(pattern) do
				local colour = M.coerce(piece, Color3.new(0, 0, 0))
				if not colour then colours = {}; break end
				colours[#colours + 1] = colour
			end
			if #colours < 1 or #colours > 2 then return nil, "expected one colour, or two as '#ff0000, #0000ff' or '255, 0, 0; 0, 0, 255'" end
			return ColorSequence.new(colours[1], colours[2] or colours[1])
		end
		if wanted == "Rect" then
			local list = numbers(text, 4)
			if not list then return nil, "expected four numbers: left, top, right, bottom" end
			return Rect.new(list[1], list[2], list[3], list[4])
		end
		if wanted == "EnumItem" then
			local enumType = tostring(current.EnumType)
			local wantedName = text:match("([%w_]+)$") or text
			local ok, items = pcall(function() return Enum[enumType]:GetEnumItems() end)
			if ok and type(items) == "table" then
				for _, item in ipairs(items) do
					if tostring(item.Name):lower() == wantedName:lower() then return item end
				end
				local names = {}
				for _, item in ipairs(items) do names[#names + 1] = item.Name end
				return nil, "expected one of: " .. table.concat(names, ", ")
			end
			return nil, "unknown enum " .. enumType
		end
		if wanted == "Instance" or current == nil then
			local instance, err = M.resolve(text)
			if instance then return instance end
			if current == nil then return text end
			return nil, err
		end
		if wanted == "BrickColor" then
			-- BrickColor.new never fails: a name it does not know becomes grey.
			local code = tonumber(text)
			local ok, colour = pcall(function() return BrickColor.new(code or text) end)
			if ok and (code and colour.Number == code or not code and tostring(colour.Name):lower() == text:lower()) then return colour end
			return nil, "unknown BrickColor '" .. text .. "'; names are case-sensitive, e.g. 'Bright red'"
		end
		return nil, "setting a " .. tostring(wanted) .. " is not supported"
	end

	return M
end
