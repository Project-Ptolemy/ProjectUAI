-- Measure long lines in bounded UTF-8 chunks and reuse their prefix widths.
return function(env)
	local text = env.require("runtime/code_text")
	local P = env.require("ui/primitives")
	local M = {}
	-- Native calibration is optional; hosts may refuse extra inputs or their
	-- metric properties. The existing text measurement remains the fallback.
	function M.probe(parent, name, value, role)
		local node
		local ok = pcall(function()
			node = Instance.new("TextBox", parent)
			node.Name, node.Text, node.TextTransparency, node.BackgroundTransparency = name, value, 1, 1
			node.Active, node.Selectable, node.TextEditable = false, false, false
			node.BorderSizePixel, node.ClearTextOnFocus = 0, false
			node.MultiLine, node.TextWrapped, node.RichText = true, false, false
			node.Font, node.TextSize, node.LineHeight = role.font, role.size, role.line
			if role.face then pcall(function() node.FontFace = role.face end) end
			node.Position, node.Size = UDim2.fromOffset(-2000, 0), UDim2.fromOffset(1000, 2000)
		end)
		if ok then return node end
		if node then pcall(function() node:Destroy() end) end
	end
	function M.nativeAdvance(single, multiple, size)
		if not single or not multiple then return nil end
		local ok, advance = pcall(function() return (multiple.TextBounds.Y - single.TextBounds.Y) / 32 end)
		if ok and type(advance) == "number" and advance >= size * 0.5 and advance <= size * 4 then return advance end
	end
	function M.watchProbe(node, callback)
		if not node then return nil end
		local ok, connection = pcall(function() return node:GetPropertyChangedSignal("TextBounds"):Connect(callback) end)
		return ok and connection or nil
	end
	function M.line(value)
		local metric = { width = 0, chunks = {} }
		local at = 1
		while at <= #value do
			local after = text.clamp(value, at + 2048)
			local width = P.measureText(value:sub(at, after - 1), { role = "mono" }).X
			metric.chunks[#metric.chunks + 1] = { first = at, after = after, x = metric.width, width = width }
			metric.width, at = metric.width + width, after
		end
		return metric
	end
	-- The widest line of a source without measuring all of them. Code fonts are
	-- monospaced, so only the longest ASCII line matters. How wide the host draws a
	-- tab is unknown, so the longest line is taken for several tab widths. Other
	-- scripts may use fallback glyphs and are measured whenever they could be wider.
	-- `cells` keeps each line's facts between edits.
	local tabWidths = { 1, 2, 4, 8 }
	function M.widest(lines, cells, measure)
		local longest, picked, wide = { 0, 0, 0, 0 }, {}, {}
		for index, line in ipairs(lines) do
			local cell = cells and cells[index] or {}
			if cell.tabs == nil then
				cell.tabs = line:find("\t", 1, true) and select(2, line:gsub("\t", "")) or 0
				cell.wide = line:find("[\128-\255]") ~= nil
			end
			if cell.wide then wide[#wide + 1] = line end
			for slot, tab in ipairs(tabWidths) do
				local columns = #line + cell.tabs * (tab - 1)
				if columns > longest[slot] then longest[slot], picked[slot] = columns, line end
			end
		end
		local width = 0
		for slot = 1, #tabWidths do if picked[slot] then width = math.max(width, measure(picked[slot]).width) end end
		for _, line in ipairs(wide) do if #line >= longest[1] * 0.4 then width = math.max(width, measure(line).width) end end
		return width
	end
	function M.at(metric, value, offset)
		value = type(value) == "string" and value or ""
		offset = text.clamp(value, tonumber(offset) or 1)
		if type(metric) ~= "table" or type(metric.chunks) ~= "table" or #metric.chunks == 0 then
			return P.measureText(value:sub(1, math.max(0, offset - 1)), { role = "mono" }).X
		end
		local low, high = 1, #metric.chunks
		while low < high do local mid = math.ceil((low + high) / 2); if metric.chunks[mid].first <= offset then low = mid else high = mid - 1 end end
		local chunk = metric.chunks[low]
		if not chunk then return 0 end
		if offset >= chunk.after then return chunk.x + chunk.width end
		return chunk.x + P.measureText(value:sub(chunk.first, offset - 1), { role = "mono" }).X
	end
	function M.window(metric, value, left, width)
		value = type(value) == "string" and value or ""
		if #value <= 2048 or type(metric) ~= "table" or type(metric.chunks) ~= "table" or #metric.chunks == 0 then
			return 0, 1, #value + 1
		end
		local low, high = 1, #metric.chunks
		while low < high do local mid = math.ceil((low + high) / 2); if metric.chunks[mid].x <= left then low = mid else high = mid - 1 end end
		local first = metric.chunks[low]
		local after = first.after
		for i = low + 1, math.min(#metric.chunks, low + 3) do
			local chunk = metric.chunks[i]
			if chunk.x > left + width then break end
			after = chunk.after
		end
		return first.x, first.first, after
	end
	return M
end
