-- A running record of short lines. It follows the newest line until the player
-- scrolls up, joins repeats into a count, and drops the oldest past its limit.
return function(env)
	local C = env.require("core")
	local M = {}
	local tones = { Info = "Secondary", Success = "Success", Warning = "Warning", Danger = "Danger" }
	function M.Log(section, options)
		local limit = math.floor(C.number(options.MaxLines, 200, 1, 500))
		assert(options.Time == nil or type(options.Time) == "boolean", "Log Time must be a boolean")
		local self = env.require("controls").base(section, "Log", options, "stack")
		local window, timed = self._window, options.Time ~= false
		self.Persist, self.MaxLines = false, limit
		local lines, filter, queued, follow, total = {}, nil, false, true, 0
		local scroll = C.scroll(self, self._slot, "LogViewport")
		C.bind(self, scroll, { BackgroundColor3 = "Input" }); scroll.BackgroundTransparency = 0
		C.corner(scroll)
		C.bind(self, C.stroke(self, scroll, "Edge"), { Transparency = function() return window.Contrast == "High" and 0 or 1 end })
		-- The rows place themselves, so the canvas height is known as soon as a line is.
		scroll.AutomaticCanvasSize = Enum.AutomaticSize.None
		local empty = C.text(self, scroll, tostring(options.EmptyText or "Nothing yet"), "Caption", "Muted", { Name = "EmptyLog", Position = UDim2.fromOffset(8, 6) })
		local pool, width = {}, 1
		local function row()
			local free = table.remove(pool)
			if free then return free end
			local item = {}
			item.time = C.text(self, scroll, "", "Small", "Muted", { Name = "Time", TextWrapped = false, TextYAlignment = Enum.TextYAlignment.Top, Font = Enum.Font.Code })
			item.text = C.text(self, scroll, "", "Caption", function(theme) return theme[tones[item.kind] or "Secondary"] end, { Name = "Line", TextYAlignment = Enum.TextYAlignment.Top })
			return item
		end
		local function caption(line) return line.Count > 1 and line.Text .. "  ×" .. line.Count or line.Text end
		local function free(line)
			local item = line.row
			if not item then return end
			line.row = nil
			item.time.Visible, item.text.Visible = false, false
			pool[#pool + 1] = item
		end
		local function place()
			if not self.Alive then return end
			local scale = window.TextScale
			local left = timed and math.ceil(C.width("00:00:00", 11 * scale, Enum.Font.Code)) + 18 or 8
			local top = 6
			for _, line in ipairs(lines) do
				if filter and line.Kind ~= filter then free(line)
				else
					if not line.row then line.row = row() end
					local item, text = line.row, caption(line)
					item.kind = line.Kind
					if item.text.Text ~= text then item.text.Text = text end
					item.text.TextColor3 = window.Theme[tones[line.Kind]]
					item.time.Text = line.Time
					-- Only a new line, a new count, width or text size needs measuring.
					local key = text .. "|" .. width .. "|" .. scale .. "|" .. window.Typography
					if line.key ~= key then line.key, line.height = key, C.measure(text, 12 * scale, width - left - 12, item.text.Font) end
					item.time.Visible, item.text.Visible = timed, true
					item.time.Position, item.time.Size = UDim2.fromOffset(8, top + 1), UDim2.fromOffset(left - 10, math.ceil(14 * scale))
					item.text.Position, item.text.Size = UDim2.fromOffset(left, top), UDim2.fromOffset(math.max(1, width - left - 12), line.height)
					top = top + line.height + 2
				end
			end
			total = top + 4
			empty.Visible = top == 6
			empty.Size = UDim2.new(1, -16, 0, math.ceil(18 * scale))
			scroll.CanvasSize = UDim2.fromOffset(0, total)
			if follow then scroll.CanvasPosition = Vector2.new(0, math.max(0, total - scroll.Size.Y.Offset)) end
		end
		local function refresh()
			if queued then return end
			queued = true
			task.defer(function()
				queued = false
				C.reclaim(); place()
			end)
		end
		self._scope:Connect(scroll:GetPropertyChangedSignal("CanvasPosition"), function()
			follow = scroll.CanvasPosition.Y >= total - scroll.Size.Y.Offset - 12
		end)
		self._slotHeight = function() return math.floor(window.Target * C.number(options.Lines, 5, 2, 12)) end
		self._afterLayout = function(available, height)
			width = available
			scroll.Size = UDim2.fromOffset(available, height)
			place()
		end
		self._render = place
		self._value = nil
		function self:Write(text, kind)
			assert(self.Alive, "Control is destroyed")
			kind = kind or "Info"
			assert(tones[kind], "Log Kind must be Info, Success, Warning, or Danger")
			text = C.truncate(C.display(text), 1024)
			local last, now = lines[#lines], os.date("%H:%M:%S")
			if last and last.Text == text and last.Kind == kind then last.Count, last.Time = last.Count + 1, now
			else
				lines[#lines + 1] = { Text = text, Kind = kind, Time = now, Count = 1 }
				if #lines > limit then free(table.remove(lines, 1)) end
			end
			refresh()
			return self
		end
		function self:Get()
			local result = {}
			for index, line in ipairs(lines) do result[index] = { Text = line.Text, Kind = line.Kind, Time = line.Time, Count = line.Count } end
			return result
		end
		function self:Set() error("Log lines are added with Write", 2) end
		function self:Reset() return self:Clear() end
		function self:GetText()
			local result = {}
			for index, line in ipairs(lines) do result[index] = (timed and line.Time .. "  " or "") .. caption(line) end
			return table.concat(result, "\n")
		end
		function self:Copy()
			assert(self.Alive, "Control is destroyed")
			return env.require("textview").copy(self:GetText())
		end
		function self:Clear()
			assert(self.Alive, "Control is destroyed")
			for _, line in ipairs(lines) do free(line) end
			lines, follow = {}, true
			refresh()
			return self
		end
		-- Shows one kind of line; nil shows everything again. Nothing is removed.
		function self:SetFilter(kind)
			assert(self.Alive, "Control is destroyed")
			assert(kind == nil or tones[kind], "Log Kind must be Info, Success, Warning, or Danger")
			filter, follow = kind, true
			refresh()
			return self
		end
		function self:ScrollToEnd()
			assert(self.Alive, "Control is destroyed")
			follow = true; place()
			return self
		end
		self._layout()
		return self
	end
	return M
end
