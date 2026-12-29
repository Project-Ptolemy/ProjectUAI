-- Transcript message renderers.
--
-- Each kind of thing that can appear in a conversation gets its own builder, and
-- each returns a handle so the view can update it later -- a tool call is created
-- when the model asks for it and completed when the result arrives, which means the
-- row has to be mutable rather than a one-shot render.
return function(env)
	local util = env.require("runtime/util")
	local clock = env.require("runtime/clock")
	local config = env.require("runtime/config")
	local theme = env.require("ui/theme")
	local responsive = env.require("ui/responsive")
	local markdown = env.require("ui/markdown")
	local tableBlock = env.require("ui/chat/table")
	local icons = env.require("ui/icons")
	local P = env.require("ui/primitives")
	local C = env.require("ui/controls")
	local usage = env.require("agent/usage")
	local responseRate = env.require("runtime/response_rate")
	local deadlineHelp = env.require("ui/deadline_help")
	local promptText = env.require("runtime/prompt_text")

	-- How many lines of a block are shown before it folds. Generous, because the point
	-- of showing code at all is that it can be read; the fold is for a thousand-line
	-- file, not for a function.
	--
	-- A tool call's listing gets a much tighter one. Sixty lines of Luau between two
	-- paragraphs is the single largest thing in a transcript, and the model writes one
	-- of those per call: a turn that ran four scripts pushed the answer it was working
	-- towards several screens down. Twelve lines is enough to recognise what the call
	-- is doing, and "Show all N lines" is on the block.
	local CODE_LINES = 24
	local ARG_PREVIEW = 90
	local MOBILE_THOUGHT_BYTES, MOBILE_THOUGHT_RICH_BYTES = 8192, 32768

	-- Average glyph advance for the mono families, as a fraction of the font size.
	-- Used only to size the line-number gutter, which has to be wide enough for the
	-- largest number in the block and is the one width here that cannot come from a
	-- token: it depends on how many lines the block has.
	local MONO_RATIO = 0.62

	local M = {}

	-- Every row spans the reading column.
	--
	-- It used to leave a gutter -- 0.76 of the width for the user, 0.94 for the agent,
	-- the user's turn anchored to the right edge -- which is the chat-app convention of
	-- two speakers facing each other. This is not that: a turn here is a document with
	-- the questions marked in it, so both sides take the full measure and the
	-- difference between them is a fill, not a side. The column itself is what bounds
	-- the line length, and the panel caps that.
	local function wrapper(parent, props)
		return P.frame(parent, {
			name = props.name or "Message",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			layoutOrder = props.layoutOrder or 0,
		})
	end

	-- Shared disclosure states keep keyboard, pointer and touch feedback consistent.
	-- A quiet one is a line of text: its label answers the pointer instead of a fill.
	local function disclosure(header, stroke, quiet)
		local hovered, focused, pressed = false, false, false
		header.BorderSizePixel = 0
		header.Active = true
		header.BackgroundTransparency = 1
		stroke.Transparency = 1
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		local tone
		local function paint()
			local active = hovered or focused or pressed
			P.animate(header, pressed and "press" or "hover", {
				BackgroundColor3 = pressed and theme.color.surfaceActive or theme.color.surfaceHover,
				BackgroundTransparency = active and not quiet and 0 or 1,
			})
			P.animate(stroke, "hover", {
				Color = focused and theme.color.accent or tone or theme.color.borderSubtle,
				Transparency = (focused or tone) and 0 or 1,
			})
		end
		header.MouseEnter:Connect(function() hovered = true; paint() end)
		header.MouseLeave:Connect(function() hovered = false; pressed = false; paint() end)
		header.MouseButton1Down:Connect(function() pressed = true; paint() end)
		header.MouseButton1Up:Connect(function() pressed = false; paint() end)
		header.SelectionGained:Connect(function() focused = true; paint() end)
		header.SelectionLost:Connect(function() focused = false; pressed = false; paint() end)
		return function(value) tone = value; paint() end
	end

	-- A left rule beside a column of wrapped text.
	--
	-- The obvious construction is a row holding a 2px frame sized (0, 2, 1, 0) and a
	-- filling label beside it. That is circular and it does not work: the row is
	-- AutomaticSize.Y, so its height comes from its children, and one of those children
	-- asks for one hundred percent of that height. Roblox excludes scale-sized children
	-- from the measurement, but the UIListLayout's flex pass has already run against an
	-- unsettled height -- which inflates the row and can leave the filling label with no
	-- width at all, so a long message renders as a tall empty box with a coral line down
	-- the side of it.
	--
	-- The holder here has no UIListLayout. The rule is positioned rather than laid out,
	-- nothing measures it, and the text sits in an ordinary column with an explicit
	-- width. Callers get the column.
	local function ruled(parent, props)
		local holder = P.frame(parent, {
			name = props.name or "Ruled",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			layoutOrder = props.layoutOrder,
			bg = props.bg,
			radius = props.radius,
			clip = props.clip,
		})
		if props.strokeColor then P.stroke(holder, props.strokeColor) end
		local width = props.width or theme.stroke.hair
		local body = P.column(holder, {
			name = "Body",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = props.gap or theme.space.xs,
			padding = {
				left = width + (props.inset or theme.space.md),
				right = props.padRight or 0,
				top = props.padY or 0,
				bottom = props.padY or 0,
			},
		})
		P.frame(holder, {
			name = "Rule",
			size = UDim2.new(0, width, 1, 0),
			position = UDim2.new(0, props.ruleAt or 0, 0, 0),
			bg = props.color or theme.color.borderSubtle,
			radius = props.ruleRadius,
			zIndex = 2,
		})
		return body, holder
	end

	-- Code: monospace below the surface of the page, with the language, a line-number
	-- gutter, a copy control and horizontal scrolling.
	--
	-- Three things changed here and each was a real loss of information. Lines wrapped,
	-- so a Luau line past the reading column folded and the indentation of everything
	-- after it read as wrong; there were no line numbers, so an error naming line 40 had
	-- nothing to point at; and anything past the fold was replaced by a dead sentence
	-- saying how much had been hidden, with no way to see it. Code is now what the model
	-- actually wrote, scrolled rather than reflowed, and the fold opens.
	function M.codeBlock(parent, props)
		local caps = env.require("runtime/caps")
		local lines = util.lines(props.text)
		if #lines == 0 then lines = { "" } end
		local numbered = props.numbers ~= false
		local role = theme.textRole("mono")
		-- Looser than the rest of the mono text, and the one number in here that both
		-- labels and the row height have to agree on: the gutter is a separate label
		-- from the code, so a line height that is not shared puts number 11 beside line
		-- 9. Everything below reads `codeLine`; nothing recomputes it from the role.
		local codeLine = theme.line.code
		local lineHeight = math.ceil(role.size * codeLine)
		-- Air inside the block, on all four sides, and one number per axis.
		--
		-- It used to be neither. The vertical inset was a token here and the horizontal
		-- one was an accident of two other measurements: the left came out of the gutter's
		-- own width, which baked twelve pixels of margin into a column sized for digits,
		-- and the right came from padding on the scroll viewport. So the two edges never
		-- agreed with each other, the language bar above them agreed with neither, and a
		-- block with no gutter -- a result, a raw JSON envelope -- had its first character
		-- sitting on the border. Both axes are one padding on the body row now, the bar
		-- shares the horizontal one, and the gutter is only as wide as its digits plus the
		-- gap to the code.
		local padY = theme.space.md
		local padX = theme.space.lg

		local card = P.column(parent, {
			name = "Code",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			bg = theme.color.codeSurface,
			radius = theme.radius.lg,
			gap = 0,
			layoutOrder = props.layoutOrder,
			clip = true,
		})
		P.stroke(card, theme.color.codeBorder)

		local bar = P.row(card, {
			name = "Bar",
			-- Match the actual copy button height, including the hit-target minimum.
			size = UDim2.new(1, 0, 0, math.max(theme.size.controlSmall, responsive.minTarget())),
			gap = theme.space.xs,
			-- The same left inset the gutter gets, so the language names the column of code
			-- underneath it rather than floating four pixels to the left of it. The right is
			-- tighter because what sits there is a round ghost button with its own padding,
			-- and padX again would push it off the block's corner.
			padding = { left = padX, right = theme.space.xs },
			layoutOrder = 1,
		})
		local language = P.text(bar, {
			name = "Language",
			text = (props.label and (props.label .. " · ") or "")
				.. (props.lang and props.lang:lower() or "code") .. (props.unterminated and " (incomplete)" or ""),
			role = "caption",
			color = theme.color.codeGutter,
			-- Fill the space left by the actual copy button width.
			size = UDim2.new(0, 0, 1, 0),
			flex = "Fill",
			truncate = true,
			layoutOrder = 1,
		})
		-- What is in the block, on the right of its own bar. A line count is the one
		-- fact about a block of code that is worth reading before the code itself.
		local meta = P.text(bar, {
			name = "Meta",
			text = props.meta or util.pluralise(#lines, "line"),
			role = "caption",
			color = theme.color.codeGutter,
			align = "Right",
			auto = "X",
			layoutOrder = 2,
		})

		local copy
		if caps.clipboard then
			copy = P.button(bar, {
				name = "Copy",
				icon = "copy",
				text = "Copy",
				size = "sm",
				tight = true,
				variant = "code",
				iconColor = theme.color.codeGutter,
				layoutOrder = 3,
				onClick = function(handle)
					local ok, copied = pcall(caps.fn.clipboard, props.text)
					ok = ok and copied ~= false
					handle.setText(ok and "Copied" or "Retry")
					if not ok then env.require("ui/overlay").toast("Could not copy this code", "bad", 3) end
					clock.delay(2, function()
						if handle.instance.Parent then handle.setText("Copy") end
					end)
				end,
			})
			copy.instance.LayoutOrder = 3
		end
		-- A script in a reply goes to the editor as a new saved script.
		local openCode
		local codeLang = tostring(props.lang or ""):lower()
		if props.onOpenCode and not props.unterminated and (codeLang == "lua" or codeLang == "luau") then
			openCode = P.button(bar, { name = "OpenInCode", icon = "code", text = "Open in Code", size = "sm", tight = true,
				variant = "code", iconColor = theme.color.codeGutter, layoutOrder = 4,
				onClick = function() props.onOpenCode(props.text) end })
			openCode.instance.LayoutOrder = 4
		end
		local function fitBar()
			if openCode then openCode.instance.Visible = bar.AbsoluteSize.X >= theme.size.promptColumns * 0.7 end
			local copyWidth = copy and math.max(copy.instance.AbsoluteSize.X, responsive.minTarget()) or 0
			local wanted = math.min(theme.size.keyColumn, P.measureText(language.Text, { role = "caption" }).X)
				+ P.measureText(meta.Text, { role = "caption" }).X + copyWidth + padX + theme.space.xs * 3
				+ (openCode and openCode.instance.Visible and openCode.instance.AbsoluteSize.X + theme.space.xs or 0)
			meta.Visible = bar.AbsoluteSize.X >= wanted
		end
		bar:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitBar)
		if copy then copy.instance:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitBar) end
		if openCode then openCode.instance:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitBar) end
		fitBar()

		-- Body. The gutter is outside the scroll so it stays put while the code moves,
		-- which is the whole reason a sticky gutter is worth the extra frame.
		local bodyScroll = { instance = P.frame(card, {
			name = "CodeScroll",
			size = UDim2.new(1, 0, 0, 0),
			gap = 0,
			bg = theme.color.codeSurface,
			layoutOrder = 2,
		}) }
		local bodyRow = P.row(bodyScroll.instance, {
			name = "Body",
			size = UDim2.new(1, 0, 0, 0),
			gap = 0,
			alignY = "Top",
			padding = { left = padX, right = padX, top = padY, bottom = padY },
			layoutOrder = 2,
		})

		local gutter, gutterLabel
		local gutterWidth = 0
		if numbered then
			-- Wide enough for the largest number in this block, plus the gap to the code
			-- beside it. It is the one width in here that cannot come from a token, because
			-- it depends on how many lines there are; the ratio is what keeps it in step
			-- with the text scale, and the gap is a token because it is a gap.
			gutterWidth = math.ceil(#tostring(#lines) * role.size * MONO_RATIO) + theme.space.md
			gutter = P.frame(bodyRow, {
				name = "Gutter",
				clip = true,
				size = UDim2.fromOffset(gutterWidth, 0),
				layoutOrder = 1,
			})
			gutterLabel = P.text(gutter, {
				name = "Numbers",
				text = "",
				role = "mono",
				line = codeLine,
				color = theme.color.codeGutter,
				align = "Right",
				alignY = "Top",
				size = UDim2.new(1, -theme.space.md, 1, 0),
			})
		end

		local viewport = P.scroll(bodyRow, {
			name = "Viewport",
			horizontal = true,
			size = UDim2.new(0, 0, 1, 0),
			flex = "Fill",
			gap = 0,
			bar = theme.size.scrollbar,
			-- After the gutter: without an order the code sorted ahead of its own numbers.
			layoutOrder = 2,
		})
		viewport.instance.ScrollingDirection = Enum.ScrollingDirection.XY
		viewport.instance.AutomaticCanvasSize = Enum.AutomaticSize.XY
		viewport.instance.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
		viewport.instance:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
			if gutterLabel then
				gutterLabel.Position = UDim2.fromOffset(0, -viewport.instance.CanvasPosition.Y)
			end
		end)
		-- Not wrapped, and sized from the text: that is what makes the gutter line up
		-- with the code beside it. A wrapped body puts two visual lines against one
		-- number, and every number below it is then wrong.
		local body = P.text(viewport.instance, {
			name = "Source",
			text = "",
			rich = true,
			role = "mono",
			line = codeLine,
			color = theme.color.codeText,
			alignY = "Top",
			size = UDim2.new(0, 0, 1, 0),
			auto = "X",
		})

		local expanded = props.expanded == true
		local foldRow
		-- Where this block folds. A reply's code gets the generous default; a tool
		-- call's listing passes its own, because there are several of them per turn.
		local foldAt = math.max(tonumber(props.maxLines) or CODE_LINES, 1)

		local painted
		local function paint()
			local shown = lines
			if not expanded and #lines > foldAt then
				shown = util.slice(lines, 1, foldAt)
			end
			-- A resize changes the box, not the code: only a fold needs new markup.
			if painted ~= #shown then
				painted = #shown
				body.Text = markdown.highlight(table.concat(shown, "\n"), props.lang)
				if gutterLabel then
					local numbers = {}
					for index = 1, #shown do numbers[index] = tostring(index) end
					gutterLabel.Text = table.concat(numbers, "\n")
				end
			end
			local height = #shown * lineHeight
			local fullHeight = height + padY * 2 + theme.size.scrollbar
			local mobile = responsive.isMobile()
			local room = mobile and responsive.usableRect(env.root, 0).height or responsive.viewport.Y
			local minHeight = lineHeight * 4
			local capHeight = math.max(minHeight,
				math.min(theme.size.codeViewport, room * 0.45))
			local visibleHeight = math.min(fullHeight, capHeight)
			bodyRow.Size = UDim2.new(1, 0, 0, visibleHeight)
			bodyScroll.instance.Size = UDim2.new(1, 0, 0, visibleHeight)
			viewport.instance.Size = UDim2.new(0, 0, 0, visibleHeight - padY * 2)
			body.Size = UDim2.fromOffset(0, height + theme.size.scrollbar)
			if gutter then
				gutter.Size = UDim2.fromOffset(gutterWidth, visibleHeight - padY * 2 - theme.size.scrollbar)
				gutterLabel.Size = UDim2.new(1, -theme.space.md, 0, height)
			end
			if foldRow then
				foldRow.setText(expanded
					and "Show less"
					or string.format("Show all %s", util.pluralise(#lines, "line")))
			end
		end

		if #lines > foldAt then
			foldRow = P.button(card, {
				name = "Fold",
				-- Given its text up front, because P.button only builds a label when it
				-- has one to put in it -- an empty string leaves setText with nothing to
				-- write to.
				text = string.format("Show all %s", util.pluralise(#lines, "line")),
				variant = "code",
				size = "sm",
				fill = true,
				align = "Left",
				-- Starts where the code above it starts. On the button's own default inset
				-- the control read as belonging to the card's edge rather than to the
				-- listing it opens.
				padX = padX,
				radius = theme.radius.none,
				layoutOrder = 3,
				onClick = function()
					expanded = not expanded
					viewport.instance.CanvasPosition = Vector2.new(0, 0)
					paint()
				end,
			})
			foldRow.instance.LayoutOrder = 3
		end

		paint()
		local disconnect = responsive.changed:connect(paint)
		card.Destroying:Connect(disconnect)
		return card
	end

	-- Renders markdown blocks into an existing column. Returned so a streaming or
	-- edited message can clear and re-render.
	local function renderBlocks(column, text, supplied, first, onOpenCode)
		local blocks = supplied or markdown.blocks(text)
		if #blocks == 0 then
			P.text(column, { text = "", role = "body", wrap = true, auto = "Y" })
			return
		end

		for position, block in ipairs(blocks) do
			local index = position + (first or 1) - 1
			if block.kind == "code" then
				-- The Markdown column owns the gap around every block. Extra padding
				-- here doubles up between adjacent fences and leaves blank leading or
				-- trailing space on a reply containing only code.
				local slot = P.column(column, {
					name = "CodeSlot",
					size = UDim2.new(1, 0, 0, 0),
					auto = "Y",
					gap = 0,
					layoutOrder = index,
				})
				M.codeBlock(slot, {
					text = block.text,
					lang = block.lang,
					unterminated = block.unterminated,
					onOpenCode = onOpenCode,
					layoutOrder = 1,
				})
			elseif block.kind == "table" then
				tableBlock.render(column, { block = block, layoutOrder = index })
			elseif block.kind == "heading" then
				-- A heading belongs to what is under it, so it needs more air above than
				-- the uniform paragraph gap gives it. Without this a section title sits
				-- exactly as far from the paragraph it introduces as from the one it ends,
				-- and a long reply reads as an undifferentiated run of text.
				local head = P.column(column, {
					name = "Heading",
					size = UDim2.new(1, 0, 0, 0),
					auto = "Y",
					gap = 0,
					padding = index > 1 and { top = theme.space.md } or nil,
					layoutOrder = index,
				})
				local label = P.text(head, {
					text = markdown.inline(block.text),
					role = block.level == 1 and "title" or "heading",
					rich = true,
					wrap = true,
					auto = "Y",
					layoutOrder = 1,
				})
				label.Size = UDim2.new(1, 0, 0, 0)
			elseif block.kind == "rule" then
				P.divider(column, { layoutOrder = index })
			elseif block.kind == "quote" then
				local body = ruled(column, {
					name = "Quote",
					layoutOrder = index,
					color = theme.color.borderStrong,
					width = theme.stroke.focus,
					ruleRadius = theme.radius.xs,
					inset = theme.space.md,
				})
				local quoted = P.text(body, {
					text = markdown.inline(block.text),
					role = "body",
					color = theme.color.textSecondary,
					rich = true,
					wrap = true,
					auto = "Y",
				})
				quoted.Size = UDim2.new(1, 0, 0, 0)
			elseif block.kind == "bullets" then
				local list = P.column(column, {
					name = "List",
					size = UDim2.new(1, 0, 0, 0),
					auto = "Y",
					gap = theme.space.xs,
					layoutOrder = index,
				})
				-- One marker column for the whole list, wide enough for its longest
				-- marker, so "9." and "10." put their text at the same x.
				local markerWidth = theme.space.lg
				for _, item in ipairs(block.items) do
					if item.marker then
						markerWidth = math.max(markerWidth,
							math.ceil(#item.marker * theme.text.body.size * MONO_RATIO))
					end
				end
				-- The marker is text, in the same role and on the same line height as the
				-- item beside it, and both are top-aligned inside boxes of that same
				-- height. That is what makes them line up: two labels with one role, one
				-- line height and one top edge put their first line on one baseline by
				-- construction. It used to be a 4px frame centred in a 23px slot next to a
				-- label centred in its own measured bounds -- two heights computed
				-- separately, agreeing only by luck, and they did not: every bullet in a
				-- reply sat low, near the descender of the line it belonged to.
				local bulletRole = theme.textRole("body")
				-- The engine measures a paragraph's last line at the font's own height, not
				-- the line height, so an item that wrapped ended short and the next one
				-- crowded it. Every item reserves the difference instead.
				local lineGap = math.max(0, bulletRole.height - math.ceil(bulletRole.size * 1.1))
				for position, item in ipairs(block.items) do
					local row = P.row(list, {
						size = UDim2.new(1, 0, 0, 0),
						auto = "Y",
						-- Closer to its own text than to the item above it. At sm the gap
						-- was wider than the mark, which reads as a stray dot rather than
						-- as the start of a line.
						gap = theme.space.sm,
						alignY = "Top",
						layoutOrder = position,
					})
					if (item.depth or 0) > 0 then
						P.frame(row, {
							name = "Indent",
							size = UDim2.fromOffset(item.depth * theme.space.lg, bulletRole.height),
							layoutOrder = 1,
						})
					end
					P.text(row, {
						name = "Marker",
						-- A real bullet, kept quiet by its colour. The middle dot it replaces
						-- was so small that a list read as badly indented lines.
						text = item.marker or "\226\128\162",
						role = "body",
						line = bulletRole.line,
						color = theme.color.textTertiary,
						align = "Right",
						alignY = "Top",
						size = UDim2.new(0, markerWidth, 0, bulletRole.height),
						layoutOrder = 2,
					})
					P.text(row, {
						padding = { bottom = lineGap },
						text = markdown.inline(item.text),
						role = "body",
						line = bulletRole.line,
						rich = true,
						wrap = true,
						alignY = "Top",
						auto = "Y",
						size = UDim2.new(0, 0, 0, 0),
						flex = "Fill",
						layoutOrder = 3,
					})
				end
			else
				local label = P.text(column, {
					text = markdown.inline(block.text),
					role = "body",
					rich = true,
					wrap = true,
					auto = "Y",
					layoutOrder = index,
				})
				label.Size = UDim2.new(1, 0, 0, 0)
			end
		end
	end

	-- The height a block will take, before it is drawn. The engine's own measurement
	-- replaces it, so a close guess is what keeps the text still while scrolling.
	local function blockHeight(block, plain, width)
		local estimate = env.require("ui/chat/viewport").estimate
		local body = theme.text.body.height
		if block.kind == "table" then return (body + theme.space.sm * 2) * math.min(9, #(block.rows or {}) + 1) end
		if block.kind == "code" then
			local mono = theme.textRole("mono")
			local _, breaks = plain:gsub("\n", "")
			local lines = math.min(breaks + 1, CODE_LINES)
			local room = responsive.isMobile() and responsive.usableRect(env.root, 0).height or responsive.viewport.Y
			return math.max(theme.size.controlSmall, responsive.minTarget())
				+ math.min(lines * math.ceil(mono.size * theme.line.code) + theme.space.md * 2 + theme.size.scrollbar,
					math.max(mono.height * 4, math.min(theme.size.codeViewport, room * 0.45)))
		end
		if block.kind == "bullets" then
			return estimate(plain, width - theme.space.lg - theme.space.sm, (#block.items - 1) * theme.space.xs)
		end
		if block.kind == "heading" then return estimate(plain, width, theme.space.md) end
		return estimate(plain, width, 0)
	end

	-- Adds parsed blocks after `order` existing ones and returns the new last order.
	-- `ready` draws the final few at once, for text that is already being read.
	local function appendBlocks(target, blocks, order, viewport, ready, onOpenCode)
		if not viewport then
			if #blocks > 0 then renderBlocks(target, "", blocks, order + 1, onOpenCode) end
			return order + #blocks
		end
		local pieces = {}
		for _, source in ipairs(blocks) do
			-- Long lists are several independent drawing chunks. Code and tables
			-- already have bounded, scrollable previews of their own.
			if source.kind == "bullets" and #source.items > 16 then
				for first = 1, #source.items, 16 do
					pieces[#pieces + 1] = { kind = "bullets", items = util.slice(source.items, first, first + 15) }
				end
			else pieces[#pieces + 1] = source end
		end
		for index, block in ipairs(pieces) do
			local slot = order + index
			local plain = block.text or ""
			if block.items then
				local lines = {}; for _, item in ipairs(block.items) do lines[#lines + 1] = item.text end
				plain = table.concat(lines, "\n")
			end
			viewport.add(target, { order = slot, fallback = plain, immediate = ready and index > #pieces - 4,
				estimate = function(width) return blockHeight(block, plain, width) end,
				build = function(parent)
					local chunk = P.column(parent, { size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = 0 })
					renderBlocks(chunk, "", { block }, slot, onOpenCode)
					return { root = chunk }
				end,
			})
		end
		return order + #pieces
	end

	-- Code that is still arriving: a fixed-height window on its newest lines, so a
	-- thousand-line script costs the same to follow as a short one.
	local LIVE_CODE_LINES = 16
	local function liveCode(parent, order)
		local role = theme.textRole("mono")
		local lineHeight = math.ceil(role.size * theme.line.code)
		local card = P.column(parent, { name = "LiveCode", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = 0, clip = true,
			bg = theme.color.codeSurface, radius = theme.radius.lg, layoutOrder = order, visible = false })
		P.stroke(card, theme.color.codeBorder)
		local bar = P.row(card, { name = "Bar", size = UDim2.new(1, 0, 0, math.max(theme.size.controlSmall, responsive.minTarget())),
			padding = { x = theme.space.lg }, gap = theme.space.sm, layoutOrder = 1 })
		local title = P.text(bar, { name = "Language", text = "", role = "caption", color = theme.color.codeGutter, truncate = true,
			size = UDim2.new(0, 0, 1, 0), flex = "Fill", layoutOrder = 1 })
		local meta = P.text(bar, { name = "Meta", text = "", role = "caption", color = theme.color.accent, auto = "X",
			size = UDim2.new(0, 0, 1, 0), layoutOrder = 2 })
		local window = P.frame(card, { name = "LiveCodeWindow", clip = true, size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
		local body = P.text(window, { name = "LiveCodeText", text = "", role = "mono", rich = true, line = theme.line.code,
			color = theme.color.codeText, alignY = "Top", size = UDim2.new(1, -theme.space.lg * 2, 1, -theme.space.md * 2),
			position = UDim2.fromOffset(theme.space.lg, theme.space.md) })
		local handle = { root = card }
		function handle.set(text, scan)
			local source = text:sub(scan.code or 1)
			-- Bound the bytes first: one enormous line must not reach the label either.
			local recent = source
			if #source > 4096 then
				local first = #source - 4095
				while first < #source and source:byte(first) >= 128 and source:byte(first) < 192 do first = first + 1 end
				recent = source:sub(first)
			end
			local lines = util.lines(recent)
			local first = math.max(1, #lines - LIVE_CODE_LINES + 1)
			if #recent < #source and first == 1 and #lines > 1 then first = 2 end
			local shown = util.slice(lines, first, #lines)
			title.Text = scan.lang and scan.lang:lower() or "code"
			meta.Text = "Writing \194\183 " .. util.pluralise(scan.fenceLines + 1, "line")
			body.Text = markdown.highlight(table.concat(shown, "\n"), scan.lang)
			window.Size = UDim2.new(1, 0, 0, math.max(1, #shown) * lineHeight + theme.space.md * 2)
			card.Visible = true
		end
		return handle
	end

	-- Build a replacement before releasing the current reply/preview. An unusual
	-- Markdown block must not leave a byline above an empty, permanently broken row.
	function M.renderBlocks(column, text, viewport, state, onOpenCode)
		local staged = P.column(column, { name = "Blocks", size = UDim2.new(1, 0, 0, 0),
			auto = "Y", gap = theme.space.md, visible = false })
		local ok, err = pcall(function()
			if not viewport then renderBlocks(staged, tostring(text or ""), nil, nil, onOpenCode); return end
			local blocks = state and state.text == text and state.blocks or markdown.blocks(tostring(text or ""))
			if state then state.text, state.blocks = text, blocks end
			appendBlocks(staged, blocks, 0, viewport, false, onOpenCode)
		end)
		if not ok then
			staged:Destroy()
			staged = P.text(column, { name = "PlainTextFallback", text = util.sanitise(tostring(text or "")),
				role = "body", wrap = true, auto = "Y", visible = false })
			env.require("runtime/log").warn("ui", "Markdown displayed as plain text", err)
		end
		for _, child in ipairs(column:GetChildren()) do
			if child ~= staged and not child:IsA("UIListLayout") and not child:IsA("UIPadding") then child:Destroy() end
		end
		staged.Visible = true
	end

	-- When a prompt was sent and what can be done with it, beside its bubble. A pointer
	-- brings it up, so a conversation at rest is only its words. Touch and gamepad have
	-- no hover: there the menu alone stays visible.
	local function promptMeta(surface, line, sentAt, actions, eventId, text)
		local size = math.max(theme.size.controlSmall, responsive.minTarget())
		local hovers = responsive.pointer and not responsive.touch
		local meta = P.row(line, { name = "MessageMeta", size = UDim2.fromOffset(0, size), auto = "X",
			gap = theme.space.xxs, layoutOrder = 1 })
		local shown = {}
		local function add(name, icon, slot, onClick)
			local button = P.iconButton(meta, { name = name, icon = icon, diameter = size,
				iconColor = theme.color.textTertiary, onClick = onClick })
			button.instance.LayoutOrder = slot
			return button.instance
		end
		if hovers and sentAt then
			shown[1] = P.text(meta, { name = "SentAt", text = sentAt, role = "caption", color = theme.color.textTertiary,
				auto = "X", size = UDim2.new(0, 0, 1, 0), layoutOrder = 1 })
		end
		if actions and eventId then
			if hovers then
				shown[#shown + 1] = add("EditMessage", "pencil", 2, function() actions.edit(eventId) end)
				if actions.clipboard then shown[#shown + 1] = add("CopyMessage", "copy", 3, function(button) actions.copy(text, button) end) end
			end
			local menu = add("MessageMenu", "ellipsis", 4, function(button) actions.promptMenu(eventId, text, button.instance) end)
			if hovers then shown[#shown + 1] = menu end
		end
		-- It hangs to the left of the bubble, so nothing already on screen moves.
		local function hover(value) for _, item in ipairs(shown) do item.Visible = value end end
		hover(false)
		surface.MouseEnter:Connect(function() hover(true) end)
		surface.MouseLeave:Connect(function() hover(false) end)
	end

	-- A sent prompt is a bubble at the right edge, as wide as its text needs.
	local BUBBLE = 0.86
	-- A sent message is shown whole. Longer ones travel as a file, so only an old or
	-- imported message can pass this; it folds after its beginning, never in the middle.
	local SHOWN = env.require("runtime/attachments").INLINE_LIMIT
	local function folded(text)
		text = tostring(text)
		if #text <= SHOWN then return text end
		return text:sub(1, env.require("runtime/code_text").clamp(text, SHOWN) - 1) .. "..."
	end
	function M.user(parent, text, order, props)
		if props and props.viewport and not props.mounted then
			local options = util.copy(props); options.mounted, options.messageState = true, {}
			return props.viewport.add(parent, { name = "User", order = order, fallback = tostring(text), enter = props.enter,
				estimate = function(width) return env.require("ui/chat/viewport").estimate(folded(promptText.title(text)), width * BUBBLE - theme.space.lg * 2, theme.space.sm * 2) end,
				build = function(into) return M.user(into, text, 1, options) end })
		end
		local state = props and props.messageState or {}
		local holder = P.column(parent, {
			name = "User",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			layoutOrder = order or 0,
			-- A question starts a turn, so it stands further from the answer above it
			-- than that answer's own parts stand from each other.
			padding = props and props.startsTurn and { top = theme.space.lg } or nil,
		})
		local line = P.row(holder, { name = "BubbleLine", size = UDim2.new(1, 0, 0, 0), auto = "Y",
			gap = theme.space.xs, alignX = "Right", alignY = "Bottom" })
		local body = P.column(line, {
			name = "Bubble", size = UDim2.new(BUBBLE, 0, 0, 0), auto = "Y",
			bg = theme.color.bubbleUser, radius = theme.radius.xl,
			padding = { x = theme.space.lg, y = theme.space.sm }, gap = theme.space.xxs, layoutOrder = 2,
		})
		local question, files = promptText.parse(text)
		promptMeta(holder, line, props and props.sentAt, props and props.actions, props and props.eventId, question)
		if #files > 0 then
			local strip = P.row(body, { name = "SentFiles", size = UDim2.new(1, 0, 0, 0), auto = "Y", wrap = true,
				gap = theme.space.xs, padding = { y = theme.space.xxs }, layoutOrder = 3 })
			for index, file in ipairs(files) do
				local chip = P.row(strip, { name = "SentFile", size = UDim2.fromOffset(0, theme.size.chip), auto = "X",
					bg = theme.color.surfaceOverlay, radius = theme.radius.sm, gap = theme.space.xxs,
					padding = { x = theme.space.xs }, layoutOrder = index })
				icons.draw("document", P.frame(chip, { size = UDim2.fromOffset(theme.size.icon, theme.size.icon), layoutOrder = 1 }),
					theme.size.icon, theme.color.textTertiary)
				P.text(chip, { text = util.ellipsis(file.name, 40), role = "caption", color = theme.color.textSecondary,
					auto = "X", size = UDim2.new(0, 0, 1, 0), layoutOrder = 2 })
			end
		end

		text = question
		local label = P.text(body, {
			visible = #files == 0 or util.trim(question) ~= "",
			text = state.expanded and tostring(text) or folded(text),
			role = "body",
			layoutOrder = 2,
			wrap = true,
			auto = "Y",
		})
		label.Size = UDim2.new(1, 0, 0, 0)
		-- The engine cannot size a wrapping label to its longest line, so measure it.
		local fitted
		local function fit(changed)
			local room = math.floor(holder.AbsoluteSize.X * BUBBLE)
			if room <= 0 or (fitted == room and changed ~= true) then return end
			fitted = room
			local inner = room - theme.space.lg * 2
			local measured = P.measureText(label.Text, { role = "body", width = inner })
			local wanted = measured.X
			local strip = 0
			for _, file in ipairs(files) do
				strip = strip + P.measureText(util.ellipsis(file.name, 40), { role = "caption" }).X
					+ theme.size.icon + theme.space.xxs + theme.space.xs * 3
			end
			-- Shrinking around text that wraps can wrap it again, so it keeps the full width.
			if P.measureText(label.Text, { role = "body" }).X > inner then wanted = inner end
			-- One spare step, so rounding can never wrap the last word.
			local single = measured.Y <= theme.text.body.height * 1.5
			-- The measurement runs a little wide; centring one line splits what is left over.
			label.TextXAlignment = single and #files == 0 and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left
			body.Size = UDim2.new(0, math.ceil(math.min(inner, math.max(wanted, strip) + theme.space.xs)) + theme.space.lg * 2, 0, 0)
			-- Automatic height can stay at one line after the width changes, and a label
			-- does not draw wrapped lines that do not fit. Reserve the measured height.
			label.Size = UDim2.new(1, 0, 0, single and 0 or measured.Y)
		end
		holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() fit() end)
		fit()
		if #tostring(text) > SHOWN then
			P.button(body, {
				name = "ExpandMessage",
				text = state.expanded and "Show less" or "Show full message",
				variant = "ghost",
				size = "sm",
				align = "Left",
				fill = true,
				padX = 0,
				layoutOrder = 4,
				onClick = function(button)
					state.expanded = not state.expanded
					label.Text = state.expanded and tostring(text) or folded(text)
					fit(true)
					button.setText(state.expanded and "Show less" or "Show full message")
				end,
			})
		end
		return { root = holder, label = label }
	end

	function M.agent(parent, text, order, attribution, props)
		if props and props.viewport and not props.mounted then
			local value, model, partial = text or "", attribution, false
			local options = util.copy(props); options.mounted, options.renderState = true, {}
			local item = props.viewport.add(parent, { name = "Agent", order = order, fallback = tostring(text or ""), enter = props.enter,
				estimate = function(width) return env.require("ui/chat/viewport").estimate(value, width, theme.text.label.height + theme.space.lg) end,
				build = function(into)
					local handle = M.agent(into, partial and "" or value, 1, model, options)
					if partial then handle.stream(value) end
					return handle
				end })
			function item.setModel(nextModel) model = nextModel or model; item.update("setModel", model) end
			function item.setText(nextText) value, partial = nextText or "", false; item.fallback = value; item.update("setText", value) end
			function item.stream(nextText) value, partial = tostring(nextText or ""), true; item.fallback = value; item.update("stream", value) end
			function item.setEvent(id) options.eventId = id; item.update("setEvent", id) end
			function item.setRequestMetrics(outputTokens, requestMs)
				options.outputTokens, options.requestMs = outputTokens, requestMs
				item.update("setRequestMetrics", outputTokens, requestMs)
			end
			function item.finish(nextText, nextModel, outputTokens, requestMs)
				item.setModel(nextModel); item.setText(nextText or value); item.setRequestMetrics(outputTokens, requestMs)
			end
			return item
		end
		local holder = P.column(parent, {
			name = "Agent",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.sm,
			layoutOrder = order or 0,
		})
		-- The model that answered, kept when replaying or completing a live preview. It
		-- is named under the reply: the text itself needs no introduction.
		local record = env.require("provider/registry").active()
		local model = attribution or (record and util.trim(tostring(record.model or "")) or "")
		if model == "" then model = record and record.label or "no model" end
		local column = P.column(holder, {
			name = "Body",
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			-- Paragraphs need more than eight pixels between them or a long reply
			-- arrives as one grey slab with no shape to it.
			gap = theme.space.md,
			layoutOrder = 2,
		})

		local currentText = text or ""
		-- A streamed reply is settled blocks followed by one label for the paragraph
		-- still being written. Settled blocks are formatted once and never touched
		-- again, so following a long reply costs the same as following a short one.
		local live = nil
		local streamViewport = props and props.viewport
		local actions = props and props.actions
		local openInCode = actions and actions.openCode or nil

		local handle = { root = holder, column = column }
		-- One line under the finished reply: what can be done with it, who wrote it and how fast.
		local footer = P.row(holder, { name = "ReplyFooter", size = UDim2.new(1, 0, 0, 0), auto = "Y",
			gap = theme.space.sm, visible = false, layoutOrder = 3 })
		local streaming, hasActions = false, false
		local rateLabel = P.text(footer, { name = "RequestTokenRate", text = "", role = "caption",
			color = theme.color.textTertiary, size = UDim2.fromOffset(0, theme.text.caption.height), auto = "X", align = "Right",
			visible = false, layoutOrder = 9 })
		-- A long model name gives way; the speed beside it never loses its unit.
		local modelLabel = P.text(footer, { name = "ModelAttribution", text = model, role = "caption",
			color = theme.color.textTertiary, size = UDim2.fromOffset(0, theme.text.caption.height), flex = "Fill",
			align = "Right", truncate = true, layoutOrder = 8 })
		local function syncFooter() footer.Visible = not streaming end
		function handle.setEvent(id)
			if hasActions or not id or not actions then return end
			hasActions = true
			-- Placed by hand so the first glyph lines up with the text above it.
			local size = math.max(theme.size.controlSmall, responsive.minTarget())
			local inset, count = math.floor((size - theme.size.icon) / 2), 0
			local slot = P.frame(footer, { name = "ReplyActions", layoutOrder = 1 })
			local function add(name, icon, onClick)
				local button = P.iconButton(slot, { name = name, icon = icon, diameter = size,
					iconColor = theme.color.textTertiary, onClick = onClick })
				button.instance.Position = UDim2.fromOffset(count * size - inset, 0)
				count = count + 1
				slot.Size = UDim2.fromOffset(count * size - inset, size)
			end
			if actions.clipboard then add("CopyReply", "copy", function(button) actions.copy(currentText, button) end) end
			add("RetryReply", "refresh", function() actions.retry(id) end)
			add("ReplyMenu", "ellipsis", function(button) actions.replyMenu(id, currentText, button.instance) end)
			syncFooter()
		end
		function handle.setRequestMetrics(outputTokens, requestMs)
			local text = responseRate.text(outputTokens, requestMs)
			rateLabel.Text, rateLabel.Visible = text or "", text ~= nil
			syncFooter()
		end

		function handle.setModel(value)
			local text = util.trim(tostring(value or ""))
			if text ~= "" then modelLabel.Text = text end
		end

		local function settleLive(value)
			if not live or live.scan.raw or #live.prefix == 0 or live.column.Parent ~= column
				or value:sub(1, #live.prefix) ~= live.prefix then return false end
			-- Parse before releasing the tail: a failure must leave readable text.
			local ok = pcall(function()
				local blocks = markdown.blocks(value:sub(#live.prefix + 1))
				appendBlocks(live.column, blocks, live.order, streamViewport, true, openInCode)
			end)
			if not ok then return false end
			live.label:Destroy()
			if live.code then live.code.root:Destroy() end
			return true
		end

		function handle.setText(value)
			currentText, streaming = value or "", false
			syncFooter()
			-- What the reader followed stays exactly where it is when the reply ends.
			local settled = settleLive(currentText)
			live = nil
			if settled then return end
			M.renderBlocks(column, currentText, props and props.viewport, props and props.renderState, openInCode)
		end

		function handle.stream(partial)
			currentText, streaming = tostring(partial or ""), true
			syncFooter()
			local function begin(plain)
				for _, child in ipairs(column:GetChildren()) do
					if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then child:Destroy() end
				end
				local holder = P.column(column, { name = "LiveBlocks", size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.md })
				live = { column = holder, prefix = "", order = 0, scan = markdown.newScan(), plain = plain,
					label = P.text(holder, { name = "StreamText", text = "", role = "body", wrap = true, rich = true,
						auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 1000001 }) }
			end
			if not live or live.column.Parent ~= column or currentText:sub(1, #live.prefix) ~= live.prefix then begin(false) end
			local settled = live.plain and 0 or markdown.settle(currentText, live.scan)
			if settled > #live.prefix then
				local ok, order = pcall(function()
					return appendBlocks(live.column, markdown.blocks(currentText:sub(#live.prefix + 1, settled)), live.order, streamViewport, true, openInCode)
				end)
				if ok then live.order, live.prefix = order, currentText:sub(1, settled)
				else begin(true) end
			end
			local writingCode = not live.plain and live.scan.fence ~= nil
			live.label.Visible = not writingCode
			if live.code then live.code.root.Visible = false end
			if writingCode then
				live.code = live.code or liveCode(live.column, 1000000)
				live.code.set(currentText, live.scan)
				live.label.Text = ""
			else
				-- Emphasis closes as it is typed. Very long unbroken text stays plain.
				local tail = currentText:sub(#live.prefix + 1)
				local ok, rich = false, nil
				if #tail <= 4096 then ok, rich = pcall(markdown.inline, tail) end
				live.label.Text = (ok and rich or markdown.escape(tail)) .. " ●"
			end
		end

		function handle.finish(finalText, finalModel, outputTokens, requestMs)
			handle.setModel(finalModel)
			handle.setText(finalText or currentText)
			handle.setRequestMetrics(outputTokens, requestMs)
		end

		handle.setText(text or "")
		handle.setRequestMetrics(props and props.outputTokens, props and props.requestMs)
		handle.setEvent(props and props.eventId)
		return handle
	end

	function M.workUpdate(parent, value, order, viewport)
		return viewport.add(parent, { name = "WorkUpdate", order = order, fallback = value,
			estimate = function(width) return env.require("ui/chat/viewport").estimate(value, width, 0) end,
			build = function(into)
				local body = P.column(into, { name = "WorkUpdateBody", size = UDim2.new(1, 0, 0, 0), auto = "Y",
					gap = theme.space.xs })
				M.renderBlocks(body, value, viewport)
				return { root = body }
			end })
	end

	-- Reasoning is a quieter register of the same page, not an object on it: a header
	-- row and muted body text, no card and no outline. It used to be a bordered panel,
	-- which gave a paragraph of thinking the same visual weight as a settings group.
	--
	-- The body now sits behind a rule and an indent. Flush left in the same measure as
	-- the reply, at 13px against the reply's 14 and one step down in colour, thinking
	-- and answer were two paragraphs that looked alike -- so a turn read as the model
	-- saying the same thing twice, which is exactly what it looks like when a model
	-- restates its conclusion in prose.
	function M.reasoning(parent, text, order)
		text = tostring(text or "")
		local truncated = false
		local function mobileThought()
			return responsive.touch and not responsive.pointer and not responsive.console
		end
		local function tokenLabel()
			-- Older transcripts predate explicit truncation metadata.
			local excerpt = truncated or (mobileThought() and #text > MOBILE_THOUGHT_BYTES)
				or text:find("%.%.%. %[%d+ characters omitted") ~= nil
			if excerpt then return "Excerpt" end
			local tokens = usage.estimateText(text)
			return "~" .. util.formatNumber(tokens) .. (tokens == 1 and " token shown" or " tokens shown")
		end
		local holder = wrapper(parent, { name = "Reasoning", layoutOrder = order })
		local card = P.column(holder, {
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			gap = theme.space.xs,
		})

		local header = Instance.new("TextButton", card)
		header.Name = "ReasoningHeader"
		header.Text = ""
		header.AutoButtonColor = false
		header.Size = UDim2.new(1, 0, 0, math.max(theme.size.rowSmall,
			responsive.minTarget()))
		header.LayoutOrder = 1
		header.Selectable = true
		Instance.new("UICorner", header).CornerRadius = UDim.new(0, theme.radius.md)
		local thinkStroke = Instance.new("UIStroke", header)
		thinkStroke.Color = theme.color.borderSubtle
		thinkStroke.Thickness = theme.stroke.hair

		local row = P.row(header, {
			size = UDim2.fromScale(1, 1),
			gap = theme.space.sm,
			padding = { left = theme.space.sm, right = theme.space.sm },
			alignY = "Center",
		})
		local open = config.get("ui.expandThinking", false) == true
		local caretSlot = P.frame(row, {
			name = "Caret",
			size = UDim2.fromOffset(theme.size.icon, theme.size.icon),
			layoutOrder = 1,
		})
		local caret = icons.chevron(caretSlot, theme.size.icon, theme.color.textTertiary, open and "down" or "right")

		local sparkBadge = P.frame(row, {
			name = "SparkBadge",
			size = UDim2.fromOffset(theme.size.icon, theme.size.icon),
			layoutOrder = 2,
		})
		icons.spark(sparkBadge, theme.size.icon, theme.color.textSecondary)

		local title = P.text(row, {
			text = "Thinking",
			role = "label",
			color = theme.color.textSecondary,
			auto = "X",
			layoutOrder = 3,
		})

		local tokenPill = P.frame(row, {
			name = "TokenPill",
			size = UDim2.fromOffset(0, theme.text.caption.height),
			padding = { x = theme.space.xxs },
			auto = "X",
			layoutOrder = 4,
		})
		local tokenText = P.text(tokenPill, {
			name = "ReasoningExtent", text = tokenLabel(),
			role = "caption",
			color = theme.color.textTertiary,
			auto = "X",
		})
		local function fitHeader()
			local required = P.measureText(title.Text, { role = "label" }).X
				+ P.measureText(tokenText.Text, { role = "caption" }).X
				+ theme.size.icon * 2 + theme.space.sm * 5 + theme.space.xxs * 2
			tokenPill.Visible = header.AbsoluteSize.X >= required
		end
		header:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitHeader)
		fitHeader()

		local bodyRow = P.frame(card, { name = "Aside", size = UDim2.new(1, 0, 0, 0), layoutOrder = 2, visible = false, clip = true })
		P.frame(bodyRow, { name = "Rule", size = UDim2.new(0, theme.stroke.hair, 1, 0),
			position = UDim2.fromOffset(theme.space.sm, 0), bg = theme.color.borderSubtle })
		local indent = theme.space.xl
		local viewport = P.scroll(bodyRow, { name = "ThoughtViewport", size = UDim2.new(1, -indent, 0, 0),
			position = UDim2.fromOffset(indent, 0), gap = theme.space.sm,
			padding = { right = theme.space.sm, y = theme.space.xxs } })
		-- Retain folded traces in Lua only. Hidden AutoSize labels still hand their
		-- full text to the engine, so defer that native layout work until opened.
		local body = P.text(viewport.instance, { name = "ThoughtText", text = "", role = "small",
			color = theme.color.textSecondary, rich = false, wrap = true,
			alignY = "Top", size = UDim2.new(1, 0, 0, 0) })
		P.text(viewport.instance, { name = "ReasoningNote",
			text = "Visible reasoning may be summarized or shortened. Its estimated size is not the model's thinking budget or billed token usage.",
			role = "caption", color = theme.color.textTertiary, wrap = true, auto = "Y",
			size = UDim2.new(1, 0, 0, 0), layoutOrder = 1 })
		local formatted, formattedMobile, formattedText, formattedRich, plainText
		local function drawBody()
			local mobile = mobileThought()
			if formatted ~= text or formattedMobile ~= mobile then
				-- A short viewport still lays out the whole native label. Bound the
				-- phone's drawing source before formatting and measurement, retaining
				-- the original trace for context and persistence outside presentation.
				local shown = mobile and util.truncate(text, MOBILE_THOUGHT_BYTES) or text
				local ok, rich = pcall(markdown.inline, shown)
				ok = ok and type(rich) == "string" and (not mobile or #rich <= MOBILE_THOUGHT_RICH_BYTES)
				local plainOk, plain = pcall(markdown.plain, shown)
				plainText = ok and plainOk and type(plain) == "string" and plain or shown
				formatted, formattedMobile = text, mobile
				-- RichText tags can expand a small source. Fall back to its bounded
				-- plain form rather than cutting through generated markup.
				formattedRich, formattedText = ok, ok and rich or shown
			end
			body.RichText = formattedRich
			body.Text = formattedText
		end
		local fitting, moving = false, false
		-- The text keeps its final size; only the window over it opens and closes.
		local function slide(height, done)
			moving = true
			P.animate(bodyRow, open and "enter" or "exit", { Size = UDim2.new(1, 0, 0, height) }, function()
				moving = false
				if done then done() end
			end)
		end
		local function fit()
			if not open or not bodyRow.Parent or fitting then return end
			fitting = true
			local width = math.max(1, viewport.instance.AbsoluteSize.X - theme.space.sm)
			local measured = math.max(body.TextBounds.Y, body.AbsoluteSize.Y,
				P.measureText(plainText or "", { role = "small", width = width }).Y)
			local room = responsive.isMobile() and responsive.usableRect(env.root, 0).height or responsive.viewport.Y
			local height = math.min(math.max(theme.text.small.height, measured) + theme.space.xxs * 2,
				math.max(theme.text.small.height * 2, math.min(theme.size.thinkingViewport, room * 0.3)))
			if moving then slide(height) else bodyRow.Size = UDim2.new(1, 0, 0, height) end
			viewport.instance.Size = UDim2.new(1, -indent, 0, height)
			fitting = false
		end
		body:GetPropertyChangedSignal("TextBounds"):Connect(fit)
		body:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
		local lastWidth = 0
		viewport.instance:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			local width = viewport.instance.AbsoluteSize.X
			if width ~= lastWidth then lastWidth = width; fit() end
		end)
		local unsubscribe = responsive.changed:connect(function()
			if open then drawBody() end
			tokenText.Text = tokenLabel()
			fitHeader()
			fit()
		end)
		holder.Destroying:Connect(unsubscribe)
		local function release()
			body.AutomaticSize = Enum.AutomaticSize.None
			body.Text, body.RichText = "", false
			bodyRow.Visible = false
		end
		local function setOpen(value, animated)
			open, moving = value, false
			P.rest(bodyRow)
			if open then
				if animated then
					if not bodyRow.Visible then bodyRow.Size = UDim2.new(1, 0, 0, 0) end
					moving = true
				end
				bodyRow.Visible = true
				drawBody()
				body.AutomaticSize = Enum.AutomaticSize.Y
				fit()
			elseif animated then slide(0, release)
			else release() end
		end
		header.Activated:Connect(function()
			setOpen(not open, true)
			P.animate(caret, "slide", { Rotation = open and 0 or -90 })
		end)
		setOpen(open)
		disclosure(header, thinkStroke)
		-- The wrapper, not the card: hiding the card alone left its frame in the list
		-- layout, so a hidden reasoning row still pushed the reply down by its padding.
		if config.get("ui.showReasoning", true) == false then holder.Visible = false end

		local handle = { root = holder, body = body }
		function handle.setText(value, isTruncated)
			local nextText = tostring(value or "")
			if text == nextText and truncated == (isTruncated == true) then return end
			if text ~= nextText then formatted, formattedMobile, formattedText, formattedRich, plainText = nil, nil, nil, nil, nil end
			text = nextText
			truncated = isTruncated == true
			if open then drawBody() end
			tokenText.Text = tokenLabel()
			fitHeader()
			if open then fit() end
		end
		function handle.append(value)
			value = tostring(value or "")
			if value ~= "" and value ~= text then handle.setText(text .. "\n\n" .. value, truncated) end
		end
		return handle
	end

	-- Which argument on a call is a listing rather than a value, and what language it
	-- is in.
	--
	-- Ordered, because a call can carry more than one: file_write takes a `path` and a
	-- `content`, run_luau takes only `code`. Anything matched here is drawn as code and
	-- kept out of the key/value list, so the same string is never shown twice.
	local CODE_KEYS = {
		{ key = "code", lang = "lua" },
		{ key = "source", lang = "lua" },
		{ key = "script", lang = "lua" },
		{ key = "expression", lang = "lua" },
		{ key = "patch", lang = "diff" },
		{ key = "diff", lang = "diff" },
		{ key = "old_text", label = "Before" },
		{ key = "new_text", label = "After" },
		-- Language from the path it is being written to, since a file_write is whatever
		-- the extension says it is.
		{ key = "content" },
		{ key = "body" },
		{ key = "text" },
	}

	local EXTENSION_LANGS = {
		lua = "lua", luau = "lua", json = "json", md = "markdown", markdown = "markdown",
		js = "javascript", ts = "typescript", py = "python", html = "html", css = "css",
		yml = "yaml", yaml = "yaml", toml = "toml", sh = "bash", xml = "xml", csv = "csv",
		rbxmx = "xml", rbxlx = "xml",
	}

	-- The fields worth putting on the header line, most identifying first. Raw JSON
	-- used to go here, which at ninety characters shows the shape of the payload and
	-- none of its meaning: `{"path":"notes/plan.txt","content":"# Pl`.
	local SUMMARY_KEYS = {
		"path", "file", "query", "url", "class", "property", "name", "id",
		"command", "task", "question", "key", "value",
	}

	local function langForPath(path)
		local extension = tostring(path or ""):match("%.([%w]+)$")
		if not extension then return nil end
		return EXTENSION_LANGS[extension:lower()]
	end

	-- Splits decoded arguments into the listings and the scalar facts.
	local function splitArguments(args)
		local code, facts = {}, {}
		if type(args) ~= "table" then return code, facts end
		local taken = {}
		local pathHint = args.path or args.file or args.name
		for _, spec in ipairs(CODE_KEYS) do
			local value = args[spec.key]
			if type(value) == "string" and (value ~= "" or spec.label) and not taken[spec.key] then
				-- Only a listing if there is something to look at. A one-line `text` is a
				-- value, and a code card around three words is more chrome than content.
				local multiline = value:find("\n") ~= nil
				if spec.lang or spec.label or multiline then
					code[#code + 1] = {
						key = spec.key,
						text = value,
						lang = spec.lang or langForPath(pathHint),
						label = spec.label,
					}
					taken[spec.key] = true
				end
			end
		end
		for _, key in ipairs(util.keys(args, true)) do
			if not taken[key] then
				local value = args[key]
				local kind = type(value)
				if kind == "string" or kind == "number" or kind == "boolean" then
					facts[#facts + 1] = { key = tostring(key), value = tostring(value) }
				elseif kind == "table" then
					-- A nested structure is still shown verbatim: it is what an
					-- instance_create property map and a remote_fire argument list are, and
					-- both were previously invisible.
					local ok, encoded = pcall(util.encode, value)
					facts[#facts + 1] = { key = tostring(key), value = ok and encoded or "(not encodable)" }
				end
			end
		end
		return code, facts
	end

	local function summarise(args, raw)
		local function preview(value)
			return (util.ellipsis(value == nil and "" or tostring(value), ARG_PREVIEW):gsub("[\n\r]+", " "))
		end
		if type(args) ~= "table" then
			return preview(raw)
		end
		local parts = {}
		for _, key in ipairs(SUMMARY_KEYS) do
			local value = args[key]
			if type(value) == "string" or type(value) == "number" then
				parts[#parts + 1] = preview(value)
			end
		end
		if #parts == 0 then
			for _, key in ipairs(util.keys(args, true)) do
				local value = args[key]
				local kind = type(value)
				if kind == "string" or kind == "number" or kind == "boolean" then
					parts[#parts + 1] = key .. " " .. preview(value)
				end
				if #parts >= 3 then break end
			end
		end
		return util.ellipsis(table.concat(parts, "  \194\183  "), ARG_PREVIEW)
	end

	-- Activity owns compact disclosures and lazy details; message rendering supplies
	-- the same code and argument presentation used by ordinary replies.
	local activity = env.require("ui/chat/activity").new({
		wrapper = wrapper, disclosure = disclosure, codeBlock = M.codeBlock,
		splitArguments = splitArguments, summarise = summarise,
	})
	M.toolRun, M.toolCall, M.subagent = activity.toolRun, activity.toolCall, activity.subagent
	M.splitArguments = splitArguments

	-- An inline note: a retry, a provider switch, a compaction, an error.
	--
	-- Only a bad one gets a fill. The rest are ordinary events in the life of a turn
	-- and were each arriving as a tinted panel, so a conversation that retried twice
	-- and compacted once read as three warnings rather than as three footnotes.
	function M.notice(parent, props, order)
		local tone = props.tone or "info"
		local holder = P.column(parent, { name = "Notice", layoutOrder = order,
			size = UDim2.new(1, 0, 0, 0), auto = "Y", gap = theme.space.sm,
			padding = props.onContinue and { top = theme.space.sm, bottom = theme.space.sm } or nil })
		local bad = tone == "bad"
		local row = P.row(holder, {
			size = UDim2.new(1, 0, 0, 0),
			auto = "Y",
			bg = bad and theme.color.dangerSurface or nil,
			radius = bad and theme.radius.md or nil,
			gap = theme.space.xs,
			-- Padded either way, so a bad notice does not indent its own text eight pixels
			-- further than the plain one above it. The fill is what marks it, not the inset.
			padding = { x = bad and theme.space.md or 0, y = bad and theme.space.sm or 0 },
			alignY = "Top",
			layoutOrder = 1,
		})
		-- The same slot width the tool and reasoning rows put their caret in, so every
		-- top-level row in the transcript starts its text at one x. This was a bare 4px
		-- dot: a notice's text began twelve pixels left of the tool call above it.
		local dotSlot = P.frame(row, {
			name = "DotSlot",
			size = UDim2.fromOffset(theme.size.icon, theme.text.small.size),
			layoutOrder = 1,
		})
		P.statusDot(dotSlot, {
			color = theme.toneColor(tone),
			diameter = theme.size.dot,
			anchor = Vector2.new(0.5, 0.5),
			position = UDim2.fromScale(0.5, 0.5),
		})
		local label = P.text(row, {
			text = env.require("runtime/support").plain(props.text),
			role = "small",
			color = bad and theme.color.text or theme.color.textTertiary,
			wrap = true,
			auto = "Y",
			size = UDim2.new(0, 0, 0, 0),
			flex = "Fill",
			layoutOrder = 2,
		})
		local help = bad and deadlineHelp.matches(props.text) and deadlineHelp.new(holder, 2) or nil
		-- The next step, where the reader already is. Only the newest failure has one.
		local actions
		if props.onContinue then
			local freeHelp = bad and env.require("runtime/support").opencodeFreeRefusal(props.text)
			actions = P.row(holder, { name = "RecoveryActions", size = UDim2.new(1, 0, 0, 0), auto = "Y",
				wrap = true, gap = theme.space.xs, layoutOrder = 3 })
			-- Continuing would only be refused again, so another free model comes first.
			if freeHelp then
				local route = env.require("provider/keyless_route")
				P.button(actions, { name = "UseKeylessRoute", text = "Use " .. route.label .. " for free", variant = "primary", size = "sm",
					layoutOrder = 0, onClick = function()
						local ok, why = route.use()
						local overlay = env.require("ui/overlay")
						if not ok then overlay.toast(tostring(why), "warn", 4); return end
						overlay.toast("Now using " .. route.label .. ". Your messages go to its gateway.", "good", 4)
						if props.onRetry then props.onRetry() end
					end })
			end
			P.button(actions, { name = "ContinueTurn", text = "Continue", variant = freeHelp and "secondary" or "primary", size = "sm",
				layoutOrder = 1, onClick = props.onContinue })
			if props.onRetry then
				P.button(actions, { name = "RetryTurn", text = "Retry", variant = "secondary", size = "sm",
					layoutOrder = 2, onClick = props.onRetry })
			end
			if bad and props.onModel then
				P.button(actions, { name = "RecoveryModel", text = "Change model", variant = "secondary", size = "sm",
					layoutOrder = 3, onClick = props.onModel })
			end
			if bad then
				P.button(actions, { name = "RecoveryHelp", text = "Report this problem", variant = "secondary", size = "sm",
					layoutOrder = 4, onClick = function() env.require("ui/report").open({ problem = props.text }) end })
				P.text(holder, { name = "ReportHint", text = "Keeps happening? Post a report on our Discord and we can help fix it.",
					role = "caption", color = theme.color.textSecondary, wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 4 })
			end
		end
		return { root = holder, label = label, help = help, actions = actions }
	end

	-- The working indicator: one row that reports the current status text, replaced
	-- by the answer when the turn ends. It carries the two signals that separate
	-- "thinking" from "hung" -- a label that moves and a clock that counts up --
	-- because the HTTP call it covers can take a minute and says nothing while it
	-- does.
	function M.working(parent, order, startedAt)
		local holder = wrapper(parent, { name = "Working", layoutOrder = order })
		local rowHeight = math.max(theme.size.row, theme.text.small.height + theme.space.md)
		local row = P.row(holder, {
			name = "WorkingStatus",
			size = UDim2.new(1, 0, 0, rowHeight),
			gap = theme.space.sm, padding = { x = theme.space.md },
		})
		C.spinner(row, { diameter = theme.size.iconLarge, layoutOrder = 1 })
		local label = P.text(row, {
			text = "Thinking",
			truncate = true,
			role = "small",
			color = theme.color.textSecondary,
			-- Fills, rather than subtracting the spinner and the clock by hand. That
			-- remainder was three numbers deep and one of them was a literal 52 that
			-- also appeared, separately, as the clock's own width.
			size = UDim2.new(0, 0, 1, 0),
			flex = "Fill",
			layoutOrder = 2,
		})
		local elapsed = P.text(row, {
			text = "",
			role = "caption",
			color = theme.color.textTertiary,
			align = "Right",
			layoutOrder = 3,
		})
		elapsed.Size = UDim2.fromOffset(theme.size.metaColumn, rowHeight)

		local handle = { root = holder, label = label }
		local started = tonumber(startedAt) or clock.ms()
		-- Elapsed time remains readable even with reduced motion enabled.
		local stop = clock.interval(1, function()
			local waited = clock.since(started)
			if waited >= 1000 then elapsed.Text = util.formatDuration(waited) end
		end)
		holder.Destroying:Connect(function() pcall(stop) end)

		-- Progress updates do not restart the spinner or elapsed timer.
		function handle.set(text)
			label.Text = tostring(text)
		end
		return handle
	end

	return M
end
