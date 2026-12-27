-- Lightweight spacers keep the transcript's geometry; only nearby content owns
-- text, syntax highlighting and input connections. No conversation data lives here.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local clock = env.require("runtime/clock")
	local M = {}

	function M.estimate(text, width, extra)
		local role = theme.textRole("body")
		local columns = math.max(12, math.floor(math.max(1, width) / (role.size * 0.55)))
		local lines = 0
		for line in (tostring(text or "") .. "\n"):gmatch("(.-)\n") do
			lines = lines + math.max(1, math.ceil(#line / columns))
		end
		return math.max(role.height, lines * role.height + (extra or 0))
	end

	function M.new(scroll, options)
		options = options or {}
		local frame = scroll.instance
		local items, live, alive, enabled, queued = {}, {}, true, true, false
		local previousWidth, previousY
		local connections = {}
		local manager = { mounted = 0, created = 0, warm = 0 }
		local geometry
		local queue
		local function invalidate()
			geometry = nil
		end
		local function connect(signal, fn)
			local connection = signal:Connect(fn)
			connections[#connections + 1] = connection
		end
		local function unmount(item)
			local handle = item.handle
			if not handle then return end
			item.handle = nil; live[item] = nil
			manager.mounted = math.max(0, manager.mounted - 1)
			if item.measure then item.measure:Disconnect(); item.measure = nil end
			item.remeasure = nil
			handle.root:Destroy()
			invalidate()
		end
		local function heightOf(node)
			local item = items[node]
			return item and item.height or math.max(node.AbsoluteSize.Y, node.Size.Y.Offset, 0)
		end
		-- Scrolling changes only the viewing range. Retain sibling order/offsets
		-- until content or geometry changes, rather than sorting the whole history
		-- on every wheel/touch tick. These offsets also work before native layout
		-- publishes AbsolutePosition after a hidden window returns.
		local function top(node, cache)
			if not cache then
				if not geometry then geometry = { positions = {}, lists = {}, tops = { [frame] = 0 } } end
				cache = geometry
			end
			-- Native geometry reads can deliver layout callbacks that invalidate the
			-- next lookup. Retain this calculation's tables through its parent walk;
			-- an invalidated calculation must not publish its cache again.
			local positions, tops = cache.positions, cache.tops
			if tops[node] ~= nil then return tops[node] end
			local parent = node.Parent
			if not parent or (parent ~= frame and not parent:IsDescendantOf(frame)) then return nil end
			if not node.Visible or (parent ~= frame and parent:IsA("GuiObject") and not parent.Visible) then return nil end
			local parentTop = top(parent, cache)
			if parentTop == nil then return nil end
			local offsets = positions[parent]
			if not offsets then
				offsets = {}; positions[parent] = offsets
				local layout = parent:FindFirstChildOfClass("UIListLayout")
				if layout and layout.FillDirection == Enum.FillDirection.Vertical then
					-- Rows are created in reading order, so one pass usually proves the
					-- order. Read each native property once instead of per comparison.
					local children, previous, sorted = {}, nil, true
					for index, child in ipairs(parent:GetChildren()) do
						if child:IsA("GuiObject") and child.Visible then
							local order = child.LayoutOrder
							if previous and order < previous then sorted = false end
							previous = order
							children[#children + 1] = { node = child, index = index, order = order }
						end
					end
					if not sorted then
						table.sort(children, function(a, b)
							if a.order == b.order then return a.index < b.index end
							return a.order < b.order
						end)
					end
					local padding = parent:FindFirstChildOfClass("UIPadding")
					local offset, gap = padding and padding.PaddingTop.Offset or 0, layout.Padding.Offset
					for _, child in ipairs(children) do
						offsets[child.node] = offset
						child.top, child.bottom = offset, offset + heightOf(child.node)
						offset = child.bottom + gap
					end
					cache.lists[parent] = children
				end
			end
			local offset = offsets[node]
			if offset == nil then offset = node.Position.Y.Offset + node.Position.Y.Scale * parent.AbsoluteSize.Y - node.AnchorPoint.Y * heightOf(node) end
			tops[node] = parentTop + offset
			return tops[node]
		end
		-- Only transcript rows overlapping a range can hold visible chunks. Finding
		-- them by offset keeps scrolling independent of the conversation's length.
		local function branches()
			if not geometry then geometry = { positions = {}, lists = {}, tops = { [frame] = 0 } } end
			local cache = geometry
			if not cache.groups then
				local first = next(items)
				if first then top(first, cache) end
				-- The first item can be inside a hidden row; any direct child will do.
				if not cache.lists[frame] then
					for _, child in ipairs(frame:GetChildren()) do
						if child:IsA("GuiObject") and child.Visible then top(child, cache); break end
					end
				end
				local groups = {}
				for root, item in pairs(items) do
					local branch = root
					while branch and branch.Parent ~= frame do branch = branch.Parent end
					if branch then
						local group = groups[branch]
						if not group then group = {}; groups[branch] = group end
						group[#group + 1] = item
					end
				end
				cache.groups = groups
			end
			return cache.lists[frame], cache.groups, cache
		end
		-- Index of the first row whose bottom is below `y`.
		local function firstBelow(rows, y)
			local low, high = 1, #rows + 1
			while low < high do
				local middle = math.floor((low + high) / 2)
				if rows[middle].bottom > y then high = middle else low = middle + 1 end
			end
			return low
		end
		-- Calls visit(root, item, offset) for each laid-out item touching the range.
		local function within(low, high, visit)
			local rows, groups, cache = branches()
			if not rows then
				for root, item in pairs(items) do visit(root, item, top(root)) end
				return
			end
			-- A nested renderer can outgrow its row until the next measurement.
			for index = math.max(1, firstBelow(rows, low) - 1), #rows do
				local row = rows[index]
				if row.top > high then break end
				for _, item in ipairs(groups[row.node] or {}) do
					if items[item.root] == item then visit(item.root, item, top(item.root, cache)) end
				end
			end
		end
		local function mount(item)
			local ok, handle = pcall(item.build, item.root)
			if not ok or not handle or not handle.root then
				for _, child in ipairs(item.root:GetChildren()) do child:Destroy() end
				handle = { root = P.text(item.root, { text = item.fallback or "This content could not be displayed. Refresh the conversation to retry.",
					role = "body", wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0) }) }
				env.require("runtime/log").warn("ui", "Transcript chunk could not be rendered")
			end
			if not alive or not item.root.Parent then handle.root:Destroy(); return false end
			handle.root.Name = "Content"
			item.handle = handle; live[item] = true
			manager.mounted, manager.created = manager.mounted + 1, manager.created + 1
			local function measure()
				if item.handle ~= handle or not enabled then return end
				local height = math.ceil(handle.root.AbsoluteSize.Y)
				if height > 0 and height ~= item.height then
					local previous = item.height
					if options.beforeMeasure then options.beforeMeasure(item.root, previous, height) end
					item.height = height; item.root.Size = UDim2.new(1, 0, 0, height)
					invalidate()
					if options.afterMeasure then options.afterMeasure(item.root, previous, height) end
					queue()
				end
			end
			item.measure = handle.root:GetPropertyChangedSignal("AbsoluteSize"):Connect(measure)
			item.remeasure = measure
			measure()
			-- New messages arrive; the same row drawn again after scrolling does not.
			if item.enter then
				item.enter = false
				P.unveil(item.root, theme.color.canvas)
				P.arrive(handle.root, theme.space.lg)
			end
			return true
		end
		local function pass()
			queued = false
			if not alive or not enabled or not frame.Parent then return end
			if options.defer and options.defer() then queue(0.05); return end
			local size = scroll.viewportSize()
			if size.X <= 0 or size.Y <= 0 then return end
			if previousWidth and math.abs(previousWidth - size.X) >= 1 then
				for _, item in pairs(items) do if not item.handle then item.resize() end end
			end
			previousWidth = size.X
			local y = frame.CanvasPosition.Y
			local direction = previousY and y - previousY or 0
			previousY = y
			local margin = math.max(theme.space.huge, size.Y * 0.65)
			local ahead = math.max(margin, math.min(size.Y, math.abs(direction) * 2))
			local low, high = y - (direction < 0 and ahead or margin), y + size.Y + (direction > 0 and ahead or margin)
			local warmLow, warmHigh = y - size.Y * 3, y + size.Y * 4
			local candidates, warm, releases = {}, {}, {}
			local focused = env.uis and env.uis:GetFocusedTextBox()
			local selected = env.guisvc and env.guisvc.SelectedObject
			local wantedItems = {}
			within(low, high, function(_, item, offset)
				if offset ~= nil and offset + item.height >= low and offset <= high then
					wantedItems[item] = true
					item.distance = math.max(offset - (y + size.Y), y - offset - item.height, 0)
					item.visible = offset < y + size.Y and offset + item.height > y
					if not item.handle then candidates[#candidates + 1] = item end
				end
			end)
			for item in pairs(live) do
				local root = item.root
				if not wantedItems[item] and not ((focused and focused:IsDescendantOf(root))
					or (selected and selected:IsDescendantOf(root))) then
					local offset = top(root)
					if offset and offset + item.height >= warmLow and offset <= warmHigh then
						item.distance = math.max(offset - (y + size.Y), y - offset - item.height, 0)
						warm[#warm + 1] = item
					else releases[#releases + 1] = item end
				end
			end
			-- Keep a bounded band of previously drawn content ready for reversals.
			-- A small backtrack must not rebuild every paragraph and its connections.
			table.sort(warm, function(a, b) return a.distance < b.distance end)
			manager.warm = math.min(24, #warm)
			for index = 25, #warm do releases[#releases + 1] = warm[index] end
			for _, item in ipairs(releases) do unmount(item) end
			table.sort(candidates, function(a, b)
				if a.visible ~= b.visible then return a.visible end
				if a.distance == b.distance then return a.root.LayoutOrder < b.root.LayoutOrder end
				return a.distance < b.distance
			end)
			local started, count = clock.ms(), 0
			for _, item in ipairs(candidates) do
				if count >= 4 or (count > 0 and clock.since(started) >= 6) then queue(); break end
				if items[item.root] == item and item.root.Parent then
					if not mount(item) then return end
					count = count + 1
				end
			end
		end
		queue = function(delay)
			if not alive or not enabled or queued then return end
			queued = true
			clock.delay(delay or 0.016, pass)
		end
		function manager.add(parent, spec)
			local width = math.max(1, parent.AbsoluteSize.X > 0 and parent.AbsoluteSize.X or frame.AbsoluteSize.X)
			local estimate = type(spec.estimate) == "function" and spec.estimate(width) or spec.estimate
			local item = { height = math.ceil(math.max(1, estimate or theme.text.body.height)), build = spec.build, fallback = spec.fallback,
				enter = spec.enter == true }
			item.root = P.frame(parent, { name = spec.name or "TranscriptChunk", size = UDim2.new(1, 0, 0, item.height), layoutOrder = spec.order or 0 })
			items[item.root] = item
			invalidate()
			item.root.Destroying:Connect(function() items[item.root] = nil; unmount(item); invalidate() end)
			function item.resize()
				if not item.root.Parent or type(spec.estimate) ~= "function" then return end
				local available = parent.AbsoluteSize.X > 0 and parent.AbsoluteSize.X or scroll.viewportSize().X
				item.height = math.ceil(math.max(1, spec.estimate(math.max(1, available))))
				item.root.Size = UDim2.new(1, 0, 0, item.height)
				invalidate()
			end
			function item.update(method, ...)
				if item.handle and item.handle[method] then item.handle[method](...)
				elseif method ~= "setModel" then item.resize() end
				invalidate()
				queue()
			end
			-- Text that was already on screen moves into this chunk; drawing it now
			-- avoids an empty frame between the two.
			if spec.immediate and enabled and alive then mount(item) end
			queue()
			return item
		end
		-- The view keeps this finer anchor only while its spacers exist. Its saved
		-- transcript-id anchor still covers refresh, session switches and pruning.
		function manager.anchor()
			if not alive or not enabled then return nil end
			local y, height = frame.CanvasPosition.Y, scroll.viewportSize().Y
			local best, distance
			within(y, y + height, function(root, item, offset)
				if offset and offset < y + height and offset + item.height > y then
					local gap = math.max(0, offset - y)
					if not best or gap < distance or (gap == distance and root:IsDescendantOf(best.root)) then
						best, distance = { root = root, offset = offset - y }, gap
					end
				end
			end)
			return best
		end
		function manager.restoreAnchor(anchor)
			if not alive or not anchor or not items[anchor.root] then return nil end
			local offset = top(anchor.root)
			return offset and math.max(0, offset - anchor.offset) or nil
		end
		function manager.offset(root)
			if not alive or not root or not root.Parent then return nil end
			invalidate()
			return top(root)
		end
		-- The same offset from the shared index, for reads on every scroll tick.
		function manager.top(root)
			if not alive or not root or not root.Parent then return nil end
			return top(root)
		end
		-- Transcript rows in reading order, for a caller's own range lookup.
		function manager.rows() return alive and branches() or nil end
		function manager.wake() invalidate(); queue() end
		function manager.setVisible(value)
			enabled = value == true
			invalidate(); previousY = nil
			-- Minimize and Settings suspend drawing without throwing away the
			-- bounded set the reader just paid to render. Remeasure it on return in
			-- case hidden window geometry changed; destruction still releases it.
			if enabled then
				for _, item in pairs(items) do if item.remeasure then item.remeasure() end end
				queue()
			end
		end
		function manager.destroy()
			if not alive then return end
			alive = false
			for _, connection in ipairs(connections) do connection:Disconnect() end
			for _, item in pairs(items) do unmount(item) end
			items, live = {}, {}; manager.warm = 0; invalidate()
		end
		connect(frame:GetPropertyChangedSignal("CanvasPosition"), queue)
		connect(frame:GetPropertyChangedSignal("AbsoluteSize"), manager.wake)
		connect(frame:GetPropertyChangedSignal("AbsoluteWindowSize"), manager.wake)
		connect(scroll.layout:GetPropertyChangedSignal("AbsoluteContentSize"), manager.wake)
		connect(frame.Destroying, manager.destroy)
		return manager
	end
	return M
end
