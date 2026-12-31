-- An original, code-drawn asterisk. Each ray has its own angle and proportion;
-- the open gaps and softly cut ends stay legible at small interface sizes.
-- No backing tile, external assets or animation is required. `coral` is the mark's own
-- colour; `color` is what is drawn, which only a black and white theme changes.
return function(env)
	local CORAL = Color3.fromRGB(220, 126, 91)
	local M = { coral = CORAL, color = CORAL }
	local RAYS = {
		{ -8, 0.440, 0.086 }, { 24, 0.365, 0.105 }, { 58, 0.425, 0.080 },
		{ 91, 0.390, 0.096 }, { 126, 0.445, 0.078 }, { 158, 0.380, 0.106 },
		{ 192, 0.435, 0.088 }, { 225, 0.370, 0.105 }, { 257, 0.445, 0.079 },
		{ 291, 0.390, 0.096 }, { 325, 0.430, 0.082 },
	}

	function M.draw(parent, size)
		local frame = Instance.new("Frame", parent)
		frame.Name = "IconBrand"
		frame.BackgroundTransparency = 1
		frame.BorderSizePixel = 0
		frame.Size = UDim2.fromOffset(size, size)
		frame.AnchorPoint = Vector2.new(0.5, 0.5)
		frame.Position = UDim2.fromScale(0.5, 0.5)
		Instance.new("UIAspectRatioConstraint", frame).AspectRatio = 1
		for index, ray in ipairs(RAYS) do
			local radians = math.rad(ray[1])
			local overlap = 0.055
			local centre = (ray[2] - overlap) * 0.5
			local piece = Instance.new("Frame", frame)
			piece.Name = "Ray" .. index
			piece.BorderSizePixel = 0
			piece.BackgroundColor3 = M.color
			piece.AnchorPoint = Vector2.new(0.5, 0.5)
			local x = 0.49 + math.cos(radians) * centre
			local y = 0.51 + math.sin(radians) * centre
			if size > 0 and size <= 12 then
				-- Preserve the original rays while giving tiny strokes whole-pixel bounds.
				local width = math.max(1, math.floor(size * (ray[2] + overlap) + 0.5))
				local height = math.max(1, math.floor(size * ray[3] + 0.5))
				piece.Position = UDim2.fromOffset(math.floor(size * x - width * 0.5 + 0.5) + width * 0.5,
					math.floor(size * y - height * 0.5 + 0.5) + height * 0.5)
				piece.Size = UDim2.fromOffset(width, height)
			else
				piece.Position = UDim2.fromScale(x, y)
				piece.Size = UDim2.fromScale(ray[2] + overlap, ray[3])
			end
			piece.Rotation = ray[1]
			piece.ZIndex = 2
			Instance.new("UICorner", piece).CornerRadius = UDim.new(0, size * 0.009)
		end
		return frame
	end

	return M
end
