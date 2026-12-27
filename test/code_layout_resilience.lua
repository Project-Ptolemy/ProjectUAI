-- Code workspace and app panel switching layout resilience regressions.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local suite = F.suite("Code layout resilience")
local case, check = suite.case, suite.check

local function hostOf(view) return view and view.root and view.root.Parent or nil end
local function overlaps(a, b)
	if not (a and b and a.Visible and b.Visible) then return false end
	local ax1, ax2 = a.AbsolutePosition.X, a.AbsolutePosition.X + a.AbsoluteSize.X
	local ay1, ay2 = a.AbsolutePosition.Y, a.AbsolutePosition.Y + a.AbsoluteSize.Y
	local bx1, bx2 = b.AbsolutePosition.X, b.AbsolutePosition.X + b.AbsoluteSize.X
	local by1, by2 = b.AbsolutePosition.Y, b.AbsolutePosition.Y + b.AbsoluteSize.Y
	return ax1 < bx2 - 0.5 and bx1 < ax2 - 0.5 and ay1 < by2 - 0.5 and by1 < ay2 - 0.5
end

case("showPanel never leaves two panel holders visible or a stale M.panel on callback failure", function()
	local f = F.new()
	local config = f.env.require("runtime/config")
	config.set("ui.tutorial.seen", true)
	config.set("ui.communityInvite.disabled", true)
	local app = f.env.require("ui/app").mount()
	app.show("chat"); f.h.settle(0.4)
	f.env.require("ui/overlay").closeAll(); f.h.settle(0.2)
	app.show("code"); f.h.settle(0.4)
	f.env.require("ui/overlay").closeAll(); f.h.settle(0.1)

	local codePanel, chatPanel = app.panels.code, app.panels.chat
	check("both panels constructed for test", codePanel ~= nil and chatPanel ~= nil)

	local originalCode = codePanel.setVisible
	codePanel.setVisible = function() error("synthetic code setVisible failure") end
	local ok = pcall(app.showPanel, "code")
	check("failing target setVisible does not escape showPanel", ok)
	check("target code panel shown and chat holder hidden despite callback failure", app.panel == "code"
		and codePanel.root.Visible == true and chatPanel.root.Visible == false)

	codePanel.setVisible = originalCode
	app.showPanel("code"); f.h.settle(0.2)
	local originalChat = chatPanel.setVisible
	chatPanel.setVisible = function() error("synthetic chat setVisible failure") end
	local okChat = pcall(app.showPanel, "chat")
	check("failing chat callback also contained", okChat)
	check("chat target active, code holder hidden and nav synced", app.panel == "chat"
		and chatPanel.root.Visible == true and codePanel.root.Visible == false)
	chatPanel.setVisible = originalChat
	f.env.require("ui/overlay").closeAll(); f.h.settle(0.2)
	f.healthy(); f.close()
end)

case("Code opens a saved script longer than the native Text limit without losing source", function()
	local f = F.ui(1200, 800)
	local store = f.env.require("runtime/code_store")
	local source = string.rep("local value = 1 -- é\n", 11270)
	check("fixture exceeds the native limit but fits the store", #source > 200000 and #source <= 256000)
	local doc = assert(store.create("Large.lua", source, { select = true }))
	local panel = f.env.require("ui/panels/code").new(f.host)
	panel.setVisible(true); f.h.settle(0.7)
	local editor = assert(panel.views.Editor, "Editor did not open")
	local box = editor.box
	check("native text stays under the limit", #box.Text < 200000 and #box.Text > 199990 and source:sub(1, #box.Text) == box.Text)
	check("prefix is read-only and explained", box.TextEditable == false and editor.syntax:find("Read only", 1, true) ~= nil)
	box.Text = "late native signal"; editor.indent()
	check("a prefix never replaces the saved source", store.resolve(doc.id).source == source)
	check("transforms are refused", editor.transform("comment") == nil)
	assert(store.update(doc.id, "return 1", { origin = "user" })); f.h.settle(0.7)
	check("a shortened script becomes editable", box.Text == "return 1" and box.TextEditable == true)
	box.Text = "return 2"; f.h.settle(0.1)
	check("editing works again", store.resolve(doc.id).source == "return 2")
	assert(store.update(doc.id, source, { origin = "user" })); f.h.settle(0.7)
	check("growing past the limit is bounded", #box.Text < 200000 and box.TextEditable == false and store.resolve(doc.id).source == source)
	local preview = f.env.require("ui/code/preview").new(f.host, source)
	check("source previews stay under the limit", #preview.box.Text < 200000 and preview.box.Text:find("Preview shortened", 1, true) ~= nil)
	preview.destroy()
	panel.destroy(); f.healthy(); f.close()
end)

case("Code docked panes never overlap when view setVisible throws and layout never wedges", function()
	local f = F.ui(1200, 800)
	local store = f.env.require("runtime/code_store")
	local theme = f.env.require("ui/theme")
	local panel = f.env.require("ui/panels/code").new(f.host)
	store.workspace.destination = "Editor"
	store.workspace.filesVisible = true
	store.workspace.filePaneWidth = 240
	panel.navigate("Editor"); panel.setVisible(true); f.h.settle(0.3)

	local editorHost, filesHost = hostOf(panel.views.Editor), hostOf(panel.views.Files)
	check("Editor and docked Files hosts exist side by side", editorHost ~= nil and filesHost ~= nil)
	check("default docked panes do not overlap and files width is bounded", not overlaps(filesHost, editorHost)
		and filesHost.Size.X.Offset <= editorHost.Position.X.Offset)

	local originalEditorVisible = panel.views.Editor.setVisible
	panel.views.Editor.setVisible = function() error("synthetic editor setVisible crash") end
	local ok = pcall(panel.setVisible, true)
	check("view setVisible error contained inside layout", ok)
	check("rects and visibility re-asserted after setVisible error", filesHost.Visible and editorHost.Visible
		and filesHost.Size.X.Offset <= editorHost.Position.X.Offset and not overlaps(filesHost, editorHost))

	-- Layout flag must not remain wedged true: restore callback and verify a later layout reaches it.
	local calls = 0
	panel.views.Editor.setVisible = function(visible) calls = calls + 1; originalEditorVisible(visible) end
	panel.setVisible(false); panel.setVisible(true); f.h.settle(0.2)
	check("subsequent layouts still run after a contained failure", calls >= 2)
	check("panes remain non-overlapping after recovery", not overlaps(filesHost, editorHost))

	-- Controller fallback when main view cannot be built at all: one clean pane, no Files overlap.
	panel.views.Editor.setVisible = originalEditorVisible
	local filesMod = f.env.require("ui/code/files")
	local originalNew = filesMod.new
	filesMod.new = function() error("synthetic files constructor failure") end
	local panel2 = f.env.require("ui/panels/code").new(f.host)
	panel2.setVisible(true); f.h.settle(0.2)
	local editor2Host = hostOf(panel2.views.Editor)
	check("Files constructor failure degrades to clean single Editor pane", panel2.views.Files == nil and editor2Host ~= nil
		and editor2Host.Visible and editor2Host.Position.X.Offset == 0 and editor2Host.Size.X.Scale == 1)
	check("fallback notice not covering a working Editor", f.h.byName("CodeViewFallback", panel2.root) == nil
		or not f.h.byName("CodeViewFallback", panel2.root).Visible)

	filesMod.new = originalNew
	panel2.navigate("Explorer"); panel2.navigate("Editor"); panel2.setVisible(true); f.h.settle(0.2)
	check("navigating away and back clears blocked view and rebuilds Files", panel2.views.Files ~= nil
		and hostOf(panel2.views.Editor) ~= nil and not overlaps(hostOf(panel2.views.Files), hostOf(panel2.views.Editor)))

	-- Main destination constructor failure on first mount fails cleanly via pcall (caught by app builder)
	-- rather than mounting overlapping full-size leftover panes.
	local editorMod = f.env.require("ui/code/editor")
	local originalEditorNew = editorMod.new
	editorMod.new = function() error("synthetic editor constructor failure") end
	local builtOk, brokenPanel = pcall(f.env.require("ui/panels/code").new, f.host)
	check("main Editor initial build failure does not mount a broken half-laid-out panel", not builtOk and brokenPanel ~= nil)
	editorMod.new = originalEditorNew
	filesMod.new = originalNew
	if type(brokenPanel) == "table" and brokenPanel.destroy then brokenPanel.destroy() end
	panel.destroy(); panel2.destroy()
	f.h.settle(0.2)
	f.healthy(); f.close()
end)

case("workspace files tree omits row close/delete glyphs and fits toolbar and visibility", function()
	local f = F.ui(1200, 800)
	local common = f.env.require("ui/code/common")
	local fs = f.env.require("runtime/fsx")
	assert(fs.write("files/demo.lua", "return 1"))
	assert(fs.write("files/second.lua", "return 2"))
	local filesView = f.env.require("ui/code/files").new(f.host, function() end)
	filesView.root.Size = f.h.sandbox.UDim2.fromOffset(common.pixels(200), 500)
	f.h.settle(0.2)
	filesView.refresh(); f.h.settle(0.1)

	check("no per-row RowClose buttons exist in workspace file tree", #f.h.allByName("RowClose", filesView.root) == 0)
	check("all four compact toolbar controls are mounted by name", f.h.byName("WorkspaceFilesMenu", filesView.root) ~= nil
		and f.h.byName("NewWorkspaceFile", filesView.root) ~= nil and f.h.byName("DeleteWorkspaceEntry", filesView.root) ~= nil
		and f.h.byName("RefreshWorkspaceFiles", filesView.root) ~= nil)
	local naturalWidth = filesView.toolbar.width()
	check("toolbar natural width fits the 200px minimum docked pane", naturalWidth <= common.pixels(200),
		"naturalWidth=" .. tostring(naturalWidth) .. " pane=" .. tostring(common.pixels(200)))
	local searchShell = f.h.byName("WorkspaceFileSearch", filesView.root)
	local searchBox = searchShell and searchShell:FindFirstChildOfClass("TextBox")
	check("filter placeholder is concise and file-focused", searchBox ~= nil and searchBox.PlaceholderText == "Filter files")
	check("pane root has an opaque background", filesView.root.BackgroundTransparency == 0)

	filesView.setVisible(false)
	local rowsHidden = true
	for _, child in ipairs(filesView.list.root:GetChildren()) do
		if (child.Name == "VirtualRow" or child.Name == "RowClose" or child.Name == "ChevronSlot") and child.Visible then rowsHidden = false end
	end
	check("setVisible(false) hides whole pane chrome and every pooled row", filesView.root.Visible == false
		and filesView.list.root.Visible == false and filesView.toolbar.root.Visible == false and rowsHidden)

	filesView.setVisible(true)
	check("setVisible(true) restores pane chrome and list", filesView.root.Visible == true and filesView.list.root.Visible == true
		and filesView.toolbar.root.Visible == true)
	filesView.destroy(); f.h.settle(0.1); f.healthy(); f.close()
end)

case("editor metrics helpers tolerate missing line metrics without throwing", function()
	local f = F.new()
	local metrics = f.env.require("ui/code/metrics")
	local okAt, atValue = pcall(metrics.at, nil, "local value = 123", 7)
	local okWin, first, byteFirst, after = pcall(metrics.window, nil, string.rep("x", 3000), 0, 100)
	check("metrics.at nil-safe", okAt and type(atValue) == "number" and atValue >= 0)
	check("metrics.window nil-safe for long lines", okWin and first == 0 and byteFirst == 1 and after == 3001)
	f.healthy(); f.close()
end)

suite.finish()
