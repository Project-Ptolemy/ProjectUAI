-- Previous / position / Next, shared by every control that shows its rows in pages.
return function(env)
	local C = env.require("core")
	local M = {}
	function M.mount(control, emptyText, select)
		local input = env.require("controls").input
		local page, pages, count = 1, 1, 0
		local footer = C.node(control, "Frame", control._slot, { Name = "ListPages", BackgroundTransparency = 1 })
		local function step(name, offset)
			local button = input(control, "TextButton", footer, { Name = name })
			C.corner(button)
			local function enabled() return not control.Disabled and page + offset >= 1 and page + offset <= pages end
			local refresh = C.feedback(control, button, nil, enabled)
			local caption = C.text(control, button, name, "Small", function(theme) return enabled() and theme.Text or theme.Disabled end,
				{ Name = "Caption", Size = UDim2.fromScale(1, 1), TextWrapped = false, TextXAlignment = Enum.TextXAlignment.Center })
			control._scope:Connect(button.Activated, function() if control:_Interactive() and enabled() then select(page + offset) end end)
			return button, function()
				button.Active, button.Selectable = enabled(), enabled()
				caption.TextColor3 = enabled() and control._window.Theme.Text or control._window.Theme.Disabled
				refresh()
			end
		end
		local previous, refreshPrevious = step("Previous", -1)
		local following, refreshNext = step("Next", 1)
		local status = C.text(control, footer, "", "Small", "Muted", { Name = "PageStatus", TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center })
		local pager = {}
		function pager.show(nextPage, total, matching)
			page, pages, count = nextPage, total, matching
			refreshPrevious(); refreshNext()
			status.Text = count == 0 and emptyText or tostring(page) .. " / " .. tostring(pages) .. "  (" .. count .. ")"
		end
		-- One page needs no paging row; an empty result still says so. Returns where
		-- the row ends, or nil when it is not shown.
		function pager.place(top, width)
			local target = control._window.Target
			footer.Visible = pages > 1 or count == 0
			previous.Visible, following.Visible = count > 0, count > 0
			footer.Position, footer.Size = UDim2.fromOffset(0, top), UDim2.fromOffset(width, target)
			local actionWidth = math.min(76, width * 0.3)
			previous.Size, following.Size = UDim2.fromOffset(actionWidth, target), UDim2.fromOffset(actionWidth, target)
			following.Position = UDim2.new(1, -actionWidth, 0, 0)
			status.Position, status.Size = UDim2.fromOffset(actionWidth + 4, 0), UDim2.new(1, -actionWidth * 2 - 8, 1, 0)
			return footer.Visible and top + target or nil
		end
		return pager
	end
	return M
end
