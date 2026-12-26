return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local runner = env.require("tools/code_runner")
	local store = env.require("runtime/code_store")
	local common = env.require("ui/code/common")
	local overlay = env.require("ui/overlay")
	local M = {}
	function M.new(parent)
		local root = P.frame(parent, { name = "CodeOutput", size = UDim2.fromScale(1, 1), clip = true })
		local header = common.toolbar(root, { name = "OutputActions" })
		local picker, selected = nil, store.workspace.outputRun
		local scroll = P.scroll(root, { name = "OutputTextScroll", position = UDim2.fromOffset(0, common.barHeight()), size = UDim2.new(1, 0, 1, -common.barHeight()), padding = { x = common.textInset(), y = theme.space.md }, bg = theme.color.codeSurface })
		local label = P.text(scroll.instance, { name = "OutputText", text = "Run a script to see its output here.", role = "mono", auto = "Y", wrap = true, color = theme.color.codeText })
		local handle = { root = root, visible = true, alive = true }
		local rawOutput = label.Text
		local function show(text, empty) rawOutput = text; label.Text, label.TextColor3 = text, empty and theme.color.codeGutter or theme.color.codeText end
		label.RichText = false
		local function render()
			if not handle.alive or not handle.visible then return end
			local run
			for _, item in ipairs(runner.runs) do if item.id == selected then run = item end end
			run = run or runner.runs[#runner.runs]
			if not run then selected, store.workspace.outputRun = nil, nil; show("Run a script to see its output here.", true); picker.setText("Run output"); return end
			selected = run.id; store.workspace.outputRun = selected; local follow = scroll.atBottom()
			local doc = run.documentId and store.resolve(run.documentId)
			picker.setText(run.name .. " · r" .. run.revision .. " · " .. run.status)
			rawOutput = "Run " .. run.id .. (doc and doc.revision ~= run.revision and ("\nRan revision " .. run.revision .. "; current revision " .. doc.revision) or "")
				.. "\n" .. (run.result and run.result.text or table.concat(run.output, "\n")) .. (#run.output == 0 and run.status ~= "running" and "\nNo printed output." or "")
			if (run.outputOmitted or 0) > 0 then rawOutput = rawOutput .. "\n" .. run.outputOmitted .. " printed lines omitted from retained output." end
			show(rawOutput)
			if follow then scroll.toBottom() end
		end
		picker = header.add("Run output", function()
			local options = {}; for i = #runner.runs, 1, -1 do local run = runner.runs[i]; options[#options + 1] = { label = run.name .. " · r" .. run.revision .. " · " .. run.status, value = run.id } end
			common.menu(picker, "Runs", options, function(key) selected = key; render() end)
		end, { flex = true, name = "OutputRunPicker" })
		header.add("", function(button) common.menu(button, "Output actions", { { label = "Copy output", value = "copy" }, { label = "Expand output", value = "expand" }, { label = "Latest run", value = "latest" }, { label = "Clear completed run output", value = "clear" } }, function(action)
			if action == "copy" then common.copy(rawOutput) elseif action == "expand" then overlay.code({ title = "Run output", code = rawOutput })
			elseif action == "clear" then runner.clearCompleted(); selected = nil; render()
			else selected = nil; render(); scroll.toBottom() end
		end) end, { icon = "ellipsis", iconOnly = true, name = "OutputMore" })
		local function layout()
			if not handle.alive then return end
			local top = common.barHeight()
			header.root.Size = UDim2.new(1, 0, 0, top)
			scroll.instance.Position, scroll.instance.Size = UDim2.fromOffset(0, top), UDim2.new(1, 0, 1, -top)
			header.layout()
		end
		local queued = false
		local off = runner.changed:connect(function() if queued or not handle.visible then return end; queued = true; env.require("runtime/clock").delay(0.1, function() queued = false; render() end) end)
		function handle.setVisible(visible) handle.visible = visible; if visible then layout(); render() end end
		local function cleanup()
			if not handle.alive then return false end
			handle.alive = false; store.workspace.outputY = scroll.instance.CanvasPosition.Y; off()
			return true
		end
		function handle.destroy() if cleanup() then root:Destroy() end end
		root:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
		root.Destroying:Connect(cleanup)
		scroll.instance.CanvasPosition = Vector2.new(0, store.workspace.outputY or 0)
		handle.render = render; layout(); render(); return handle
	end
	return M
end
