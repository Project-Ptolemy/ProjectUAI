-- What a reader can do with one message: copy, edit, retry, branch or quote it.
--
-- The session decides whether a prompt can still be replaced. This module owns the
-- wording, the confirmation and the edit dialog; message renderers only draw the
-- controls and call back with their event id.
return function(env)
	local util = env.require("runtime/util")
	local caps = env.require("runtime/caps")
	local clock = env.require("runtime/clock")
	local promptText = env.require("runtime/prompt_text")
	local sessions = env.require("agent/session")
	local providers = env.require("provider/registry")
	local theme = env.require("ui/theme")
	local P = env.require("ui/primitives")
	local overlay = env.require("ui/overlay")
	local M = {}

	function M.new(props)
		local A = { clipboard = caps.clipboard == true }
		local editor

		local function warn(why) overlay.toast(tostring(why), "warn", 4) end

		function A.copy(text, button)
			local ok, why = env.require("runtime/clipboard").write(tostring(text or ""))
			if not ok then warn(why); return false end
			if not button then overlay.toast("Copied", "good", 1.5); return true end
			button.setIcon("check", theme.color.success)
			clock.delay(1.6, function() if button.instance.Parent then button.setIcon("copy") end end)
			return true
		end

		function A.quote(text)
			local lines = util.lines(util.ellipsis(util.trim(tostring(text or "")), 600))
			props.insert("> " .. table.concat(lines, "\n> ") .. "\n\n")
		end

		-- Returns whether the request was sent, so an open editor can stay open.
		local function resend(session, prompt, text)
			local ok, why = session.resend(prompt.id, text)
			if not ok then warn(why) end
			return ok
		end
		local function laterNote(count)
			return count == 1 and "the message after it" or string.format("the %d messages after it", count)
		end

		-- `before` runs once the retry is certain, such as switching the model.
		function A.retry(eventId, before)
			local session = sessions.current()
			local prompt, why = session.promptFor(eventId)
			if not prompt then warn(why); return end
			local function go()
				if before and before() == false then return end
				resend(session, prompt)
			end
			if prompt.later == 0 then go(); return end
			overlay.confirm({
				title = "Retry from here?",
				description = "This reply and " .. laterNote(prompt.later) .. " will be replaced. Changes already made in the game stay. "
					.. "Use Branch instead to keep both versions.",
				confirmText = "Retry",
				onConfirm = go,
			})
		end

		function A.branch(eventId, text)
			local copy, why = sessions.branch(sessions.current(), eventId)
			if not copy then warn(why); return nil end
			local prompt = text or why
			if prompt then copy.setDraft({ text = prompt, attachments = {} }) end
			env.require("ui/app").openSession(copy.id)
			overlay.toast("Branched into a new conversation. The original is unchanged.", "good", 3)
			return copy
		end

		-- Branching after a reply stops before the next prompt, if there is one.
		function A.branchAfter(eventId)
			for _, event in ipairs(sessions.current().log) do
				if event.kind == "user" and event.transcriptId > eventId then
					return A.branch(event.transcriptId, "")
				end
			end
			return A.branch(nil)
		end

		function A.edit(eventId)
			local session = sessions.current()
			local prompt, why = session.promptFor(eventId)
			if not prompt then warn(why); return nil end
			if editor and not editor.closed then editor.close() end
			local modal = overlay.modal({ title = "Edit message", width = theme.size.modalWide,
				description = prompt.later == 0 and "The reply is written again from your new message. Changes already made in the game stay."
					or "Sending replaces this message and " .. laterNote(prompt.later) .. ". Changes already made in the game stay." })
			if not modal then return nil end
			editor = modal
			local question, files, carried = promptText.parse(prompt.text)
			local field = P.field(modal.content, { name = "EditPrompt", text = question, multiline = true,
				height = theme.size.promptTextarea, layoutOrder = 1 })
			local kept = #files + #(prompt.images or {})
			if kept > 0 then
				P.text(modal.content, { name = "EditAttachments", text = util.pluralise(kept, "attachment") .. " will be sent again with it.",
					role = "caption", color = theme.color.textTertiary, wrap = true, auto = "Y", size = UDim2.new(1, 0, 0, 0), layoutOrder = 2 })
			end
			local function edited() return promptText.join(carried, field.get()) end
			P.button(modal.footer, { name = "CancelEdit", text = "Cancel", variant = "ghost", size = "sm", layoutOrder = 1,
				onClick = function() modal.close() end })
			P.button(modal.footer, { name = "BranchEdit", text = "Open as branch", variant = "secondary", size = "sm", layoutOrder = 2,
				onClick = function()
					if A.branch(prompt.id, edited()) then modal.close() end
				end })
			P.button(modal.footer, { name = "SendEdit", text = "Send", variant = "primary", size = "sm", layoutOrder = 3,
				onClick = function()
					if resend(session, prompt, edited()) then modal.close() end
				end })
			field.focus()
			return modal
		end

		-- The newest prompt, for a keyboard shortcut or a command.
		function A.editLast() return A.edit(nil) end
		function A.retryLast() return A.retry(nil) end

		local function retryWith(eventId, target)
			local options = {}
			local active = providers.active()
			for _, record in ipairs(providers.list()) do
				for _, id in ipairs(record.enabled ~= false and env.require("provider/models").list(record) or {}) do
					if #options >= 60 then break end
					options[#options + 1] = { label = id, detail = record.label, value = { record.id, id },
						selected = active ~= nil and active.id == record.id and record.model == id }
				end
			end
			if #options == 0 then props.onModel(); return end
			overlay.menu({ target = target, width = theme.size.menuWide, searchable = true, options = options, onSelect = function(value)
				A.retry(eventId, function()
					local ok, why = providers.setModel(value[1], value[2])
					if ok ~= false then ok, why = providers.setActive(value[1]) end
					if ok == false then warn(why or "This model cannot be used right now"); return false end
				end)
			end })
		end

		-- Everything a prompt offers.
		function A.promptMenu(eventId, text, target)
			local options = {}
			options[#options + 1] = { label = "Edit", value = "edit", icon = "pencil" }
			if A.clipboard then options[#options + 1] = { label = "Copy", value = "copy", icon = "copy" } end
			options[#options + 1] = { label = "Send again", detail = "Replace the reply with a new one", value = "retry", icon = "refresh" }
			options[#options + 1] = { label = "Branch from here", detail = "Try another way in a copy", value = "branch", icon = "branch" }
			options[#options + 1] = { label = "Quote in message", detail = "Add this message to your draft", value = "quote", icon = "message" }
			overlay.menu({ target = target, width = theme.size.menuWide, options = options, onSelect = function(value)
				if value == "copy" then A.copy(text)
				elseif value == "edit" then A.edit(eventId)
				elseif value == "retry" then A.retry(eventId)
				elseif value == "branch" then A.branch(eventId)
				elseif value == "quote" then A.quote(text) end
			end })
		end

		function A.replyMenu(eventId, text, target)
			overlay.menu({ target = target, width = theme.size.menuWide, options = {
				{ label = "Quote in message", detail = "Add this reply to your draft", value = "quote", icon = "message" },
				{ label = "Save to Vault", detail = "Keep this reply as a note you can reuse", value = "vault", icon = "book" },
				{ label = "Branch from here", detail = "Continue in a copy, keep this one", value = "branch", icon = "branch" },
				{ label = "Retry with another model", detail = "Switch model and answer again", value = "model", icon = "bot" },
			}, onSelect = function(value)
				if value == "quote" then A.quote(text)
				elseif value == "vault" then A.saveToVault(text)
				elseif value == "branch" then A.branchAfter(eventId)
				elseif value == "model" then retryWith(eventId, target) end
			end })
		end

		-- Opens the reply as a note to review. Nothing is written until Save.
		function A.saveToVault(text)
			text = tostring(text or "")
			if #text > 64000 then warn("This reply is too long for one vault note. Copy the part you need into a new note."); return end
			local title
			for _, line in ipairs(util.lines(text)) do
				local clean = util.trim(line:gsub("^[#%s%-%*>]+", ""):gsub("[`*_]", ""))
				if clean ~= "" and not line:find("^%s*```") then title = clean; break end
			end
			local place = env.require("runtime/place")
			local here = place.id and place.id > 0
			env.require("ui/vault_editor").open({ title = util.ellipsis(title or "Saved reply", 80), content = text, kind = text:find("```", 1, true) and "recipe" or "reference",
				scope = here and "game" or "global", placeId = here and place.id or nil, status = "draft",
				sources = { { label = util.ellipsis("UAI conversation: " .. tostring(sessions.current().title or "Chat"), 150) } } })
		end

		function A.openCode(text)
			local store = env.require("runtime/code_store")
			local name = "From chat " .. os.date("%H-%M-%S") .. ".lua"
			local doc, why = store.create(name, text, { select = true })
			if not doc then warn(why); return end
			env.require("ui/app").show("code")
		end

		function A.send(text)
			local ok, why = sessions.current().send(text)
			if not ok then warn(why) end
			return ok
		end
		return A
	end
	return M
end
