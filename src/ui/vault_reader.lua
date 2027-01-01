-- A saved note as something to read. Editing it is one button away, and so is handing it
-- to the agent. Code in a note is shown, never run.
return function(env)
	local util = env.require("runtime/util")
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local overlay = env.require("ui/overlay")
	local labels = env.require("ui/vault_labels")
	local editor = env.require("ui/vault_editor")
	local M = {}
	-- Attaches a note to the message being written and goes there.
	function M.use(document)
		local app = env.require("ui/app")
		app.show("chat")
		local composer = app.chatPanel and app.chatPanel.composer
		if not composer then overlay.toast("Open a conversation first.", "warn", 3); return false end
		composer.attachVault(document)
		composer.focus()
		return true
	end
	function M.open(document, onSaved)
		-- Unsaved changes come before the saved text they started from.
		for _, draft in ipairs(editor.listDrafts()) do
			if draft.id and draft.id == document.id then return editor.open(document, onSaved) end
		end
		local kind, status = labels.kind(document.kind), labels.status(document.status)
		local modal = overlay.modal({ title = document.title, width = theme.size.providerPicker, scroll = true, fitContent = true })
		if not modal then return nil end
		modal.card.Name = "VaultReader"
		local facts = P.row(modal.content, { name = "VaultReaderFacts", auto = "Y", wrap = true, size = UDim2.new(1, 0, 0, 0),
			gap = theme.space.xs, alignY = "Center", layoutOrder = 1 })
		P.badge(facts, { text = status.label, tone = status.tone, layoutOrder = 1 })
		P.badge(facts, { text = kind.label, layoutOrder = 2 })
		P.badge(facts, { text = labels.scope(document), layoutOrder = 3 })
		local age = labels.age(document.updatedAt)
		P.text(facts, { text = document.readOnly and "Starter library" or age and "Saved " .. age or "My note", role = "caption",
			color = theme.color.textTertiary, auto = "X", layoutOrder = 4 })
		if util.trim(document.description or "") ~= "" then
			P.text(modal.content, { name = "VaultReaderDescription", text = document.description, role = "small", color = theme.color.textSecondary,
				wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
		end
		P.divider(modal.content, { layoutOrder = 3 })
		local body = P.column(modal.content, { name = "VaultReaderBody", auto = "Y", size = UDim2.new(1, 0, 0, 0), gap = theme.space.md, layoutOrder = 4 })
		env.require("ui/chat/message").renderBlocks(body, document.content)
		local proof = {}
		if document.verification then proof[#proof + 1] = "Checked: " .. document.verification end
		for _, source in ipairs(document.sources or {}) do
			proof[#proof + 1] = "Source: " .. source.label .. (source.url and source.url ~= "" and " (" .. source.url .. ")" or "")
		end
		if document.tags and #document.tags > 0 then proof[#proof + 1] = "Tags: " .. table.concat(document.tags, ", ") end
		if #proof > 0 then
			P.divider(modal.content, { layoutOrder = 5 })
			P.text(modal.content, { name = "VaultReaderSources", text = table.concat(proof, "\n"), role = "caption", color = theme.color.textSecondary,
				wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 6 })
		end
		local function report(text) overlay.toast(text, "info", 2) end
		P.button(modal.footer, { name = "VaultReaderMore", text = "Copy", variant = "ghost", size = "sm", trailing = "chevron", layoutOrder = 2,
			onClick = function(button)
				overlay.menu({ target = button.instance, options = {
					{ label = "Copy text", value = "text", icon = "copy" },
					{ label = "Copy Markdown file", detail = "With title, tags and sources", value = "markdown", icon = "document" },
				}, onSelect = function(value)
					if value == "markdown" then editor.copyMarkdown(document, report); return end
					local ok, why = env.require("runtime/clipboard").write(document.content); report(ok and "Copied" or tostring(why))
				end })
			end })
		P.button(modal.footer, { text = "Close", variant = "ghost", size = "sm", layoutOrder = 1, onClick = modal.close })
		P.button(modal.footer, { name = "VaultEditNote", text = document.readOnly and "Copy and edit" or "Edit", variant = "secondary", size = "sm", layoutOrder = 3,
			onClick = function()
				local target = document
				if document.readOnly then
					if env.require("runtime/master_vault").stats().writable ~= true then overlay.toast("This host cannot save notes.", "warn", 3); return end
					target = util.deepCopy(document); target.id, target.readOnly, target.revision, target.status = nil, nil, nil, "draft"
				end
				modal.close(); editor.open(target, onSaved)
			end })
		P.button(modal.footer, { name = "VaultUseNote", text = "Use in chat", variant = "primary", size = "sm", layoutOrder = 4,
			onClick = function() modal.close(); M.use(document) end })
		return modal
	end
	return M
end
