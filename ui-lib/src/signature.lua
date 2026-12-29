-- A quiet maker's mark that closes each page: two words between hairlines that
-- fade out toward the edges. It scrolls with the page, so it takes no space
-- from the window itself.
return function(env)
	local C = env.require("core")
	local M = {}
	local LEAD, NAME = "Made with", "Project UAI"
	function M.mount(tab)
		local window = tab._window
		local frame = C.node(tab, "Frame", tab.Frame, { Name = "Signature", BackgroundTransparency = 1, LayoutOrder = 1000000, Visible = false })
		local function hairline(name, clearFirst)
			local line = C.node(tab, "Frame", frame, { Name = name }, { BackgroundColor3 = "Border" })
			C.node(tab, "UIGradient", line, { Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, clearFirst and 1 or 0.35), NumberSequenceKeypoint.new(1, clearFirst and 0.35 or 1),
			}) })
			return line
		end
		local left, right = hairline("Left", true), hairline("Right", false)
		local lead = C.text(tab, frame, LEAD, "Caption", "Muted", { Name = "Lead", TextWrapped = false })
		local name = C.text(tab, frame, NAME, "Caption", "Secondary", { Name = "Maker", TextWrapped = false })
		C.bind(tab, name, { Font = function() return env.require("typography").font(window.Typography, "Bar") end })
		C.reflow(tab, function()
			local scale = window.TextScale
			local size = 12 * scale
			local height = math.ceil(20 * scale)
			local width = math.max(1, window._contentWidth - window._contentPad * 2)
			local leadWidth, nameWidth = math.ceil(C.width(LEAD, size, lead.Font)) + 1, math.ceil(C.width(NAME, size, name.Font)) + 1
			local space = math.ceil(4 * scale)
			local start = math.floor((width - leadWidth - space - nameWidth) / 2)
			-- The lines are only as long as they need to be, however wide the page is.
			local reach = math.max(0, math.min(72, start - 12))
			frame.Size = UDim2.new(1, 0, 0, height)
			lead.Position, lead.Size = UDim2.fromOffset(start, 0), UDim2.fromOffset(leadWidth, height)
			name.Position, name.Size = UDim2.fromOffset(start + leadWidth + space, 0), UDim2.fromOffset(nameWidth, height)
			local middle = math.floor(height / 2)
			left.Position, left.Size = UDim2.fromOffset(start - 12 - reach, middle), UDim2.fromOffset(reach, 1)
			right.Position, right.Size = UDim2.fromOffset(start + leadWidth + space + nameWidth + 12, middle), UDim2.fromOffset(reach, 1)
		end)
		tab._signature = frame
		return frame
	end
	return M
end
