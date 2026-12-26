-- Code-only pane resize handle. Global input listeners live exactly as long as
-- their owning pane, and releases outside the handle still end the drag.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local M = {}
	function M.new(parent, onMove, horizontal)
		local button = Instance.new("TextButton", parent)
		button.Name, button.Text, button.AutoButtonColor = "PaneDivider", "", false
		button.BackgroundTransparency, button.BorderSizePixel, button.ZIndex = 1, 0, 8
		button.Active, button.Selectable = true, false
		-- The rule sits on the seam; the rest of the strip is grab area.
		local rule = P.frame(button, { name = "Rule", bg = theme.color.borderSubtle, size = horizontal and UDim2.new(1, 0, 0, theme.stroke.hair) or UDim2.new(0, theme.stroke.hair, 1, 0) })
		local dragging, touch, alive, hovered = false, nil, true, false
		local function paint()
			if not alive then return end
			local width = (hovered or dragging) and theme.stroke.focus or theme.stroke.hair
			P.animate(rule, "hover", { BackgroundColor3 = dragging and theme.color.textTertiary or hovered and theme.color.borderStrong or theme.color.borderSubtle,
				Size = horizontal and UDim2.new(1, 0, 0, width) or UDim2.new(0, width, 1, 0) })
		end
		local function release()
			local active = dragging
			dragging, touch = false, nil
			if active then paint() end
		end
		button.MouseEnter:Connect(function() hovered = true; paint() end)
		button.MouseLeave:Connect(function() hovered = false; paint() end)
		local function begin(input)
			if alive and button.Visible and not dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
				dragging, touch = true, input.UserInputType == Enum.UserInputType.Touch and input or nil
				paint()
			end
		end
		button.InputBegan:Connect(begin)
		if responsive.touch then
			-- The strip is a few pixels wide, too thin for a finger.
			local reach = theme.space.xl
			local grab = Instance.new("TextButton", button)
			grab.Name, grab.Text, grab.AutoButtonColor = "DividerGrab", "", false
			grab.BackgroundTransparency, grab.BorderSizePixel, grab.Selectable = 1, 0, false
			grab.AnchorPoint, grab.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
			grab.Size = horizontal and UDim2.new(0, reach * 4, 0, reach) or UDim2.new(0, reach, 0, reach * 4)
			grab.InputBegan:Connect(begin)
		end
		local move = env.uis.InputChanged:Connect(function(input)
			if alive and dragging and button.Visible and ((touch and input == touch) or (not touch and input.UserInputType == Enum.UserInputType.MouseMovement)) then onMove(input.Position) end
		end)
		local ended = env.uis.InputEnded:Connect(function(input)
			if (touch and input == touch) or (not touch and input.UserInputType == Enum.UserInputType.MouseButton1) then release() end
		end)
		local focus = env.uis.WindowFocusReleased:Connect(release)
		button:GetPropertyChangedSignal("Visible"):Connect(function() if not button.Visible then release() end end)
		local function cleanup()
			if not alive then return false end
			alive = false; release(); move:Disconnect(); ended:Disconnect(); focus:Disconnect(); return true
		end
		button.Destroying:Connect(cleanup)
		local function destroy() if cleanup() then button:Destroy() end end
		return { root = button, destroy = destroy }
	end
	return M
end
