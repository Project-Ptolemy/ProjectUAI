-- A wide illustration packed with the icons. It keeps its shape at any width.
-- Returns nil where custom assets are missing or the screen is short, so callers show their text alone.
return function(env)
	local theme = env.require("ui/theme")
	local icons = env.require("ui/icons")
	local P = env.require("ui/primitives")
	local M = {}
	-- Below this a picture would push the words it illustrates off the card, as on a
	-- phone held sideways.
	local ROOM = 480

	function M.available(name)
		local layer = env.require("ui/overlay").layer
		return layer ~= nil and env.require("ui/responsive").usableRect(layer, theme.space.lg).height >= ROOM
			and icons.image(name) ~= nil
	end

	-- props: image (a name in ui/icons), ratio (width / height), name, layoutOrder.
	-- Returns the frame that holds the picture and the ImageLabel itself.
	function M.add(parent, props)
		if not M.available(props.image) then return nil end
		local image = icons.image(props.image)
		local screen = P.frame(parent, { name = props.name .. "Screen", size = UDim2.new(1, 0, 0, 0), layoutOrder = props.layoutOrder })
		screen.ClipsDescendants = true
		local function fit()
			local height = math.floor(screen.AbsoluteSize.X / props.ratio + 0.5)
			if screen.Size.Y.Offset ~= height then screen.Size = UDim2.new(1, 0, 0, height) end
		end
		screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
		fit()
		local picture = Instance.new("ImageLabel", screen)
		picture.Name, picture.Image, picture.BackgroundTransparency, picture.Size = props.name, image, 1, UDim2.fromScale(1, 1)
		P.corner(picture, theme.radius.lg)
		return screen, picture
	end

	return M
end
