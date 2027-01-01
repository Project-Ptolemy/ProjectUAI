return function(env)
	local tokens = env.require("theme")
	local M = { services = env.services, tokens = tokens }
	local unpackValues = table.unpack or unpack
	local nodeOwners = setmetatable({}, { __mode = "kv" })

	-- string.lower and string.upper only know A to Z. These also cover accented Latin
	-- and Cyrillic letters, and keep the length of the text.
	local LOWER, UPPER = {}, {}
	do
		local function put(code, to)
			local function char(value)
				if value < 0x800 then return string.char(192 + math.floor(value / 64), 128 + value % 64) end
				return string.char(224 + math.floor(value / 4096), 128 + math.floor(value / 64) % 64, 128 + value % 64)
			end
			LOWER[char(code)], UPPER[char(to)] = char(to), char(code)
		end
		for code = 0xC0, 0xDE do if code ~= 0xD7 then put(code, code + 32) end end
		-- Upper and lower case alternate here. The gaps are letters without a pair.
		for _, range in ipairs({ { 0x100, 0x12E }, { 0x132, 0x136 }, { 0x139, 0x147 }, { 0x14A, 0x176 }, { 0x179, 0x17D },
			{ 0x1A0, 0x1A0 }, { 0x1AF, 0x1AF }, { 0x1E00, 0x1E94 }, { 0x1EA0, 0x1EFE } }) do
			for code = range[1], range[2], 2 do put(code, code + 1) end
		end
		for code = 0x400, 0x40F do put(code, code + 80) end
		for code = 0x410, 0x42F do put(code, code + 32) end
	end
	function M.lower(text)
		text = text:lower()
		if not text:find("[\195-\225]") then return text end
		return (text:gsub("[\195-\209][\128-\191]", LOWER):gsub("\225[\184-\187][\128-\191]", LOWER))
	end
	function M.upper(text)
		return (text:upper():gsub("[\195-\209][\128-\191]", UPPER):gsub("\225[\184-\187][\128-\191]", UPPER))
	end

	-- Thread identity -----------------------------------------------------------
	-- The window lives under gethui/CoreGui, where writes need the Plugin
	-- capability. Engine signals (Heartbeat, RemoteEvents, input) and some
	-- executors' task scheduling resume consumer code at game identity, so a
	-- control update from such a thread is refused with "lacking capability
	-- Plugin". The identity of the thread that loads the library is captured
	-- here and re-applied before public methods and scheduled callbacks run. A
	-- host without the identity functions keeps its previous behaviour.
	local getIdentity = (type(getidentity) == "function" and getidentity)
		or (type(getthreadidentity) == "function" and getthreadidentity) or nil
	local setIdentity = (type(setidentity) == "function" and setidentity)
		or (type(setthreadidentity) == "function" and setthreadidentity) or nil
	local identity
	if getIdentity and setIdentity then
		local ok, value = pcall(getIdentity)
		if ok and type(value) == "number" then identity = value end
	end
	M.identity = identity
	function M.reclaim()
		if identity then pcall(setIdentity, identity) end
	end
	function M.reclaimed(callback)
		if not identity then return callback end
		return function(...)
			pcall(setIdentity, identity)
			return callback(...)
		end
	end
	-- Wraps each public method (a function field whose name starts with an
	-- uppercase letter) stored directly on `target`. Inherited methods are left
	-- to their own class table, so nothing is wrapped twice.
	function M.elevate(target)
		if not identity then return target end
		local methods = {}
		for key, value in pairs(target) do
			if type(key) == "string" and type(value) == "function" and key:match("^%u") then methods[key] = value end
		end
		for key, value in pairs(methods) do rawset(target, key, M.reclaimed(value)) end
		return target
	end

	local Scope = {}
	Scope.__index = Scope

	local function dispose(resource)
		local kind = typeof(resource)
		if type(resource) == "function" then resource()
		elseif kind == "RBXScriptConnection" or (type(resource) == "table" and resource.Disconnect) then resource:Disconnect()
		elseif kind == "Instance" or (type(resource) == "table" and resource.Destroy) then resource:Destroy()
		elseif type(resource) == "thread" and task.cancel then pcall(task.cancel, resource)
		end
	end
	function M.scope(parent)
		local scope = setmetatable({ alive = true, items = {} }, Scope)
		if parent then scope.release = parent:Add(function() scope:Destroy() end) end
		return scope
	end
	function Scope:Add(resource)
		assert(resource ~= nil, "Give expects a cleanup function, connection, instance, or task")
		if not self.alive then pcall(dispose, resource); return function() end end
		local key = {}
		self.items[key] = resource
		return function(clean)
			local value = self.items[key]
			self.items[key] = nil
			if value ~= nil and clean ~= false then pcall(dispose, value) end
		end
	end
	function Scope:Connect(signal, callback)
		local connection = signal:Connect(function(...)
			if self.alive then M.reclaim(); callback(...) end
		end)
		self:Add(connection)
		return connection
	end
	function Scope:Delay(seconds, callback)
		local release, finished
		local thread = task.delay(seconds, function()
			if self.alive then M.reclaim(); callback() end
			finished = true
			if release then release(false) end
		end)
		if not finished then release = self:Add(thread) end
		return function() if release then release(); release = nil end end
	end
	function Scope:Spawn(callback)
		local release, finished
		local thread = task.spawn(function()
			if self.alive then M.reclaim(); callback() end
			finished = true
			if release then release(false) end
		end)
		if not finished then release = self:Add(thread) end
		return thread
	end
	function Scope:Destroy()
		if not self.alive then return end
		self.alive = false
		local items = self.items
		self.items = {}
		for _, resource in pairs(items) do
			local ok, why = pcall(dispose, resource)
			if not ok then warn("UI LIB cleanup: " .. tostring(why)) end
		end
		if self.release then self.release(false); self.release = nil end
	end

	function M.clamp(value, low, high) return math.max(low, math.min(high, value)) end
	function M.finite(value) return type(value) == "number" and value == value and value > -math.huge and value < math.huge end
	-- A number as people write it: whole amounts in full, fractions without float noise.
	function M.display(value)
		if type(value) ~= "number" then return tostring(value) end
		if value == 0 then return "0" end
		return string.format(value == math.floor(value) and math.abs(value) < 1e15 and "%.0f" or "%.10g", value)
	end
	function M.number(value, fallback, low, high)
		if not M.finite(value) then value = fallback end
		return M.clamp(value, low, high)
	end
	function M.truncate(value, limit)
		if #value <= limit then return value end
		local cut = limit + 1
		while cut > 1 do
			local byte = value:byte(cut)
			if not byte or byte < 128 or byte >= 192 then break end
			cut = cut - 1
		end
		return value:sub(1, cut - 1)
	end
	function M.copy(value, seen)
		if typeof(value) ~= "table" then return value end
		seen = seen or {}
		if seen[value] then return seen[value] end
		local result = {}
		seen[value] = result
		for key, item in pairs(value) do result[key] = M.copy(item, seen) end
		return result
	end
	function M.equal(a, b, seen)
		if a == b then return true end
		if typeof(a) ~= "table" or typeof(b) ~= "table" then return false end
		seen = seen or {}
		if seen[a] and seen[a][b] then return true end
		seen[a] = seen[a] or {}; seen[a][b] = true
		for key, value in pairs(a) do if not M.equal(value, b[key], seen) then return false end end
		for key in pairs(b) do if a[key] == nil then return false end end
		return true
	end
	function M.call(window, callback, ...)
		if type(callback) ~= "function" then return true end
		local result = { pcall(callback, ...) }
		if not result[1] then
			warn("Project UAI UI LIB: " .. tostring(result[2]))
			if window and window.Alive and window.Notify then
				window:Notify({ Title = "Action failed", Content = tostring(result[2]), Kind = "Danger" })
			end
		end
		return unpackValues(result)
	end
	function M.owner(window, parentScope)
		return { _window = window, _scope = M.scope(parentScope or window._scope) }
	end
	function M.bind(owner, instance, properties)
		local window = owner._window
		local binding = window._paintNodes[instance]
		if not binding then
			binding = { node = instance, owner = owner, properties = {} }
			window._paint[binding], window._paintNodes[instance] = true, binding
			owner._bindings = owner._bindings or {}
			owner._bindings[binding] = true
			owner._scope:Add(function()
				window._paint[binding], owner._bindings[binding] = nil, nil
				if window._paintNodes[instance] == binding then window._paintNodes[instance] = nil end
			end)
		end
		for key, value in pairs(properties) do
			binding.properties[key] = value
			if type(value) == "function" then instance[key] = value(window.Theme)
			else instance[key] = window.Theme[value] end
		end
		return instance
	end
	function M.node(owner, class, parent, props, colors)
		local instance = Instance.new(class)
		nodeOwners[instance] = owner
		if instance:IsA("GuiObject") then instance.BorderSizePixel = 0 end
		if class == "TextButton" or class == "ImageButton" then
			instance.AutoButtonColor = false
			instance.Selectable = true
			if class == "TextButton" then instance.Text = "" end
		end
		for key, value in pairs(props or {}) do instance[key] = value end
		if class == "TextBox" then
			env.require("typography").attach(M, owner, instance, "Body", props and props.Font == Enum.Font.Code)
		end
		if colors then M.bind(owner, instance, colors) end
		instance.Parent = parent
		return instance
	end
	function M.corner(parent, radius, owner)
		local node = Instance.new("UICorner")
		node.CornerRadius = UDim.new(0, radius or tokens.Size.FieldRadius)
		owner = owner or (radius == nil and nodeOwners[parent])
		if owner then
			local base = radius or tokens.Size.FieldRadius
			M.bind(owner, node, { CornerRadius = function()
				return UDim.new(0, math.floor(base * (owner._window.CornerRadius or tokens.Size.Radius) / tokens.Size.Radius + 0.5))
			end })
		end
		node.Parent = parent
		return node
	end
	-- UICorner rounds a surface, not its descendants, so a square pane would cut
	-- across the window's own corner. A pane is a clipped, oversized rounded
	-- surface whose outer edges are pushed out of view: only the corners it
	-- shares with the window stay round.
	function M.pane(owner, parent, name, color)
		local pane = M.node(owner, "Frame", parent, { Name = name, BackgroundTransparency = 1, ClipsDescendants = true, Active = false }, { BackgroundColor3 = color })
		local surface = M.node(owner, "Frame", pane, { Name = "Surface" }, { BackgroundColor3 = color })
		M.corner(surface, tokens.Size.Radius, owner)
		return pane, surface
	end
	function M.stroke(owner, parent, color)
		local node = M.node(owner, "UIStroke", parent, { Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, { Color = color or "Border" })
		return node
	end
	function M.fieldBorder(owner, field, invalid)
		local editing = false
		local border = M.stroke(owner, field, "Edge")
		-- A resting field is a plain fill. The outline marks focus, an invalid
		-- draft, or the High contrast preference.
		local function opacity()
			return (editing or (invalid and invalid()) or owner._window.Contrast == "High") and 0 or 1
		end
		local function color(theme)
			if invalid and invalid() then return theme.Danger end
			return editing and theme.Accent or theme.Edge
		end
		M.bind(owner, border, { Color = color, Transparency = opacity })
		local function refresh()
			if not owner._scope.alive then return end
			env.require("motion").to(owner, border, { Color = color(owner._window.Theme), Transparency = opacity() })
		end
		owner._scope:Connect(field.Focused, function() editing = true; refresh() end)
		owner._scope:Connect(field.FocusLost, function() editing = false; refresh() end)
		return border, refresh
	end
	function M.pad(parent, x, y)
		local node = Instance.new("UIPadding")
		node.PaddingLeft, node.PaddingRight = UDim.new(0, x), UDim.new(0, x)
		node.PaddingTop, node.PaddingBottom = UDim.new(0, y or x), UDim.new(0, y or x)
		node.Parent = parent
		return node
	end
	function M.list(parent, horizontal, gap)
		local node = Instance.new("UIListLayout")
		node.SortOrder = Enum.SortOrder.LayoutOrder
		node.FillDirection = horizontal and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical
		node.Padding = UDim.new(0, gap or 0)
		node.Parent = parent
		return node
	end
	local typography = env.require("typography")
	local font = typography.font("Sans", "Body")
	M.Font = font
	function M.text(owner, parent, text, role, color, props)
		local config = {
			BackgroundTransparency = 1, Text = tostring(text or ""), RichText = false,
			Font = typography.font(owner._window.Typography, role),
			TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center,
			TextWrapped = true, TextSize = tokens.Type[role or "Body"] or tokens.Type.Body,
			Size = UDim2.new(1, 0, 0, 20),
		}
		for key, value in pairs(props or {}) do config[key] = value end
		local node = M.node(owner, "TextLabel", parent, config, {
			TextColor3 = color or "Text",
			TextSize = function() return math.floor((tokens.Type[role or "Body"] or tokens.Type.Body) * owner._window.TextScale + 0.5) end,
		})
		typography.attach(M, owner, node, role, props and props.Font == Enum.Font.Code)
		return node
	end
	function M.measure(text, size, width, textFont)
		width = math.max(1, width)
		local ok, bounds = pcall(function()
			return env.services.TextService:GetTextSize(tostring(text), size, textFont or font, Vector2.new(width, 100000))
		end)
		-- Reported bounds stop at the line box. The extra keeps descenders and a
		-- little air between wrapped lines and whatever follows.
		return ok and math.ceil(bounds.Y * 1.2) or math.ceil(math.max(1, #tostring(text) * size * 0.55 / width)) * math.ceil(size * 1.3)
	end
	-- Unwrapped width, for chips and rows that hug their text.
	function M.width(text, size, textFont)
		local ok, bounds = pcall(function()
			return env.services.TextService:GetTextSize(tostring(text), size, textFont or font, Vector2.new(100000, 100000))
		end)
		return ok and math.ceil(bounds.X) or math.ceil(#tostring(text) * size * 0.55)
	end
	function M.reflow(owner, callback)
		local window = owner._window
		window._reflow[callback] = true
		owner._scope:Add(function() window._reflow[callback] = nil end)
		callback()
	end
	function M.scroll(owner, parent, name)
		return M.node(owner, "ScrollingFrame", parent, {
			Name = name, BackgroundTransparency = 1, BorderSizePixel = 0,
			CanvasSize = UDim2.fromOffset(0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollBarThickness = tokens.Size.Scrollbar, ScrollingDirection = Enum.ScrollingDirection.Y,
			ClipsDescendants = true, Size = UDim2.fromScale(1, 1),
		}, { ScrollBarImageColor3 = "Muted" })
	end
	-- The two mode glyphs trace the reference art kept in assets/icons (moon.png
	-- and sun.png): a crescent built from two arcs, and a ringed ray. Both are
	-- assembled from the same frame strokes as every other control, so the
	-- library still needs no uploaded image and the glyph takes its color from
	-- the live theme like the rest of the window.
	local function ray(cx, cy, inner, outer, angle)
		local radians = math.rad(angle)
		local dx, dy = math.cos(radians), math.sin(radians)
		return { cx + dx * inner, cy + dy * inner, cx + dx * outer, cy + dy * outer }
	end
	local function arc(cx, cy, radius, from, sweep, steps)
		local lines = {}
		for index = 0, steps - 1 do
			local start = math.rad(from + sweep * index / steps)
			local finish = math.rad(from + sweep * (index + 1) / steps)
			lines[index + 1] = {
				cx + math.cos(start) * radius, cy + math.sin(start) * radius,
				cx + math.cos(finish) * radius, cy + math.sin(finish) * radius,
			}
		end
		return lines
	end
	local MOON = {}
	for _, line in ipairs(arc(9.77, 9.90, 7.43, 3.2, 261.3, 15)) do MOON[#MOON + 1] = line end
	for _, line in ipairs(arc(14.46, 5.13, 5.72, -152.7, -142.3, 8)) do MOON[#MOON + 1] = line end
	local SUN = {}
	for _, line in ipairs(arc(10, 10, 3.33, 0, 360, 16)) do SUN[#SUN + 1] = line end
	for index = 0, 7 do SUN[#SUN + 1] = ray(10, 10, 5.78, 9.22, index * 45) end
	local SEARCH = { { 12.6, 12.6, 17, 17 } }
	for _, line in ipairs(arc(8.6, 8.6, 5.4, 0, 360, 14)) do SEARCH[#SEARCH + 1] = line end
	local ICONS = {
		close = { { 4, 4, 16, 16 }, { 16, 4, 4, 16 } },
		minus = { { 4, 10, 16, 10 } },
		plus = { { 4, 10, 16, 10 }, { 10, 4, 10, 16 } },
		chevron = { { 3.5, 7, 10, 13.5 }, { 10, 13.5, 16.5, 7 } },
		check = { { 3.5, 10.5, 8, 15 }, { 8, 15, 16.5, 5.5 } },
		arrow = { { 4, 10, 16, 10 }, { 11, 5, 16, 10 }, { 16, 10, 11, 15 } },
		sliders = { { 3, 5, 17, 5 }, { 3, 10, 17, 10 }, { 3, 15, 17, 15 }, { 7, 3, 7, 7 }, { 13, 8, 13, 12 }, { 8, 13, 8, 17 } },
		grid = { { 4, 4, 8, 4 }, { 12, 4, 16, 4 }, { 4, 10, 8, 10 }, { 12, 10, 16, 10 }, { 4, 16, 8, 16 }, { 12, 16, 16, 16 } },
		more = { { 3.5, 10, 4, 10 }, { 9.75, 10, 10.25, 10 }, { 16, 10, 16.5, 10 } },
		grip = { { 4, 7.5, 16, 7.5 }, { 4, 12.5, 16, 12.5 } },
		code = { { 6, 5, 2, 10 }, { 2, 10, 6, 15 }, { 14, 5, 18, 10 }, { 18, 10, 14, 15 }, { 12, 3, 8, 17 } },
		search = SEARCH,
		moon = MOON,
		sun = SUN,
	}
	function M.icon(owner, parent, name, color, size)
		size = size or 18
		local lines = {}
		local frame = M.node(owner, "Frame", parent, { Name = name, BackgroundTransparency = 1, Size = UDim2.fromOffset(size, size) })
		for _, points in ipairs(ICONS[name] or ICONS.grid) do
			local dx, dy = points[3] - points[1], points[4] - points[2]
			local line = M.node(owner, "Frame", frame, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale((points[1] + points[3]) / 40, (points[2] + points[4]) / 40),
				-- Half a stroke past each end, so joined strokes meet in a clean corner.
				Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy) * size / 20 + 1.5, 1.5),
				Rotation = math.deg(math.atan2(dy, dx)),
			}, { BackgroundColor3 = color or "Secondary" })
			M.corner(line, 1)
			lines[#lines + 1] = line
		end
		-- Roblox does not clip rotated frames. An icon in a scrolling page would show
		-- past its edge, so its strokes leave as soon as it is not wholly inside. A
		-- list that scrolls inside a page has two edges to mind.
		local views, above = {}, parent
		while above do
			if above:IsA("ScrollingFrame") then views[#views + 1] = above end
			above = above.Parent
		end
		if #views > 0 then
			local inside = true
			local function cull()
				local top, now = frame.AbsolutePosition.Y, true
				for _, view in ipairs(views) do
					local edge = view.AbsolutePosition.Y
					now = now and top >= edge - 1 and top + frame.AbsoluteSize.Y <= edge + view.AbsoluteSize.Y + 1
				end
				if now == inside then return end
				inside = now
				for _, line in ipairs(lines) do line.Visible = now end
			end
			owner._scope:Connect(frame:GetPropertyChangedSignal("AbsolutePosition"), cull)
			for _, view in ipairs(views) do owner._scope:Connect(view:GetPropertyChangedSignal("AbsoluteSize"), cull) end
		end
		return frame
	end
	-- Destructive actions stay quiet until read: a normal fill, danger-colored text.
	function M.actionColor(style, theme, active)
		if not active then return theme.Muted end
		return style == "Primary" and theme.OnPrimary or style == "Danger" and theme.Danger or theme.Text
	end
	function M.feedback(owner, button, style, enabled)
		local window, hovered, selected, pressed = owner._window, false, false, false
		local motion = env.require("motion")
		local stroke = M.node(owner, "UIStroke", button, { Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
		local function edgeColor(theme)
			return selected and (not enabled or enabled()) and theme.Accent or theme.Edge
		end
		-- Hover changes the fill; only focus and High contrast draw an outline.
		local function edgeOpacity()
			return (selected or window.Contrast == "High") and 0 or 1
		end
		local function edgeThickness() return selected and 2 or 1 end
		local function paint(theme)
			local active = not enabled or enabled()
			if style == "Primary" then
				if not active then return theme.Raised end
				if pressed then return theme.Primary:Lerp(theme.OnPrimary, 0.16) end
				if hovered then return theme.Primary:Lerp(theme.Text, 0.12) end
				return theme.Primary
			end
			return active and pressed and theme.Pressed or active and hovered and theme.Hover or style == "Field" and theme.Input or theme.Raised
		end
		M.bind(owner, button, { BackgroundColor3 = paint })
		M.bind(owner, stroke, { Color = edgeColor, Transparency = edgeOpacity, Thickness = edgeThickness })
		local function refresh()
			if not owner._scope.alive then return end
			local duration = pressed and tokens.Motion.Press or tokens.Motion.Fast
			motion.to(owner, button, { BackgroundColor3 = paint(window.Theme) }, duration)
			motion.to(owner, stroke, { Color = edgeColor(window.Theme), Transparency = edgeOpacity(), Thickness = edgeThickness() }, duration)
		end
		local function release() if pressed then pressed = false; refresh() end end
		window._presses[release] = true
		owner._scope:Add(function() window._presses[release] = nil end)
		owner._scope:Connect(button.MouseEnter, function() hovered = true; refresh() end)
		owner._scope:Connect(button.MouseLeave, function() hovered, pressed = false, false; refresh() end)
		owner._scope:Connect(button.SelectionGained, function() selected = true; refresh() end)
		owner._scope:Connect(button.SelectionLost, function() selected, pressed = false, false; refresh() end)
		owner._scope:Connect(button.InputBegan, function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
				or input.KeyCode == Enum.KeyCode.ButtonA or input.KeyCode == Enum.KeyCode.Return then pressed = true; refresh() end
		end)
		return refresh
	end
	-- Choice rows share a stateful focus/hover treatment without changing values.
	-- `rest` names the surface an unselected row blends into.
	function M.selection(owner, button, chosen, enabled, rest)
		local hovered, focused = false, false
		local edge = M.stroke(owner, button, "Accent")
		local function background(theme)
			if chosen() then return theme.Selected end
			return hovered and (not enabled or enabled()) and theme.Hover or theme[rest or "Input"]
		end
		local function opacity()
			return (focused or (chosen() and owner._window.Contrast == "High")) and 0 or 1
		end
		M.bind(owner, button, { BackgroundColor3 = background })
		M.bind(owner, edge, { Transparency = opacity })
		local function refresh()
			local motion = env.require("motion")
			motion.to(owner, button, { BackgroundColor3 = background(owner._window.Theme) })
			motion.to(owner, edge, { Transparency = opacity() })
		end
		owner._scope:Connect(button.MouseEnter, function() hovered = true; refresh() end)
		owner._scope:Connect(button.MouseLeave, function() hovered = false; refresh() end)
		owner._scope:Connect(button.SelectionGained, function() focused = true; refresh() end)
		owner._scope:Connect(button.SelectionLost, function() focused = false; refresh() end)
		return refresh
	end
	function M.releaseFocus(window, root)
		local focused = env.services.UserInputService:GetFocusedTextBox()
		if focused and focused:IsDescendantOf(root or window.ScreenGui) then
			pcall(function() focused:ReleaseFocus() end)
		end
	end
	function M.cancelGesture(window, owner)
		local gesture = window._gesture
		if not gesture or (owner and gesture.owner ~= owner) then return end
		window._gesture = nil
		if gesture.release then gesture.release() end
	end
	function M.pointer(owner, target, began, moved, ended, options)
		-- One window-level router; an initiating touch owns the whole gesture.
		local window = owner._window
		owner._scope:Connect(target.InputBegan, function(input)
			local kind = input.UserInputType
			if window._gesture or not window.Alive then return end
			if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then return end
			if options and options.CanStart and not options.CanStart() then return end
			local touch = kind == Enum.UserInputType.Touch
			local pending = touch and options and options.TouchAxis == "X"
			local origin, scrolls = input.Position, {}
			local gesture = { input = input, owner = owner }
			function gesture.release()
				for scroll, enabled in pairs(scrolls) do
					if scroll.Parent then scroll.ScrollingEnabled = enabled end
				end
				scrolls = {}
			end
			local function start(current)
				if began(current) == false or not owner._scope.alive or not window.Alive or window._gesture ~= gesture then
					if window._gesture == gesture then M.cancelGesture(window) end
					return false
				end
				pending = false
				if touch and options and (options.TouchAxis or options.LockScroll) then
					local ancestor = target.Parent
					while ancestor and ancestor ~= window.ScreenGui do
						if ancestor:IsA("ScrollingFrame") then
							scrolls[ancestor] = ancestor.ScrollingEnabled
							ancestor.ScrollingEnabled = false
						end
						ancestor = ancestor.Parent
					end
				end
				return true
			end
			function gesture.move(current)
				if pending then
					local delta = current.Position - origin
					if math.max(math.abs(delta.X), math.abs(delta.Y)) < tokens.Size.TouchSlop then return end
					-- A vertical swipe belongs to the native scroll container. Only
					-- a tap or a horizontal drag may change a horizontal value.
					if math.abs(delta.Y) >= math.abs(delta.X) then M.cancelGesture(window); return end
					if not start(current) then return end
				end
				if moved then moved(current) end
			end
			function gesture.finish(current)
				if pending then gesture.move(current) end
				if window._gesture ~= gesture then return end
				if pending and not start(current) then return end
				if ended then ended(current) end
			end
			window._gesture = gesture
			if not pending then start(input) end
		end)
		owner._scope:Add(function()
			M.cancelGesture(window, owner)
		end)
	end
	function M.isInside(node, x, y)
		local origin, size = node.AbsolutePosition, node.AbsoluteSize
		return x >= origin.X and y >= origin.Y and x <= origin.X + size.X and y <= origin.Y + size.Y
	end
	return M
end
