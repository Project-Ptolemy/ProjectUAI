-- Invitation cadence and interruption guards, with no external requests.
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local F = require("coding_fixture")
local suite = F.suite("Community invitation")
local check, case = suite.check, suite.case
local DAY = 86400000

case("both prompts keep coming back on their own schedule", function()
	local f = F.ui(320, 568)
	local clock, config = f.env.require("runtime/clock"), f.env.require("runtime/config")
	local now = 1800000000000
	clock.ms = function() return now end
	local policy = f.env.require("runtime/community")
	check("a new install meets the invitation first", policy.next() == "discord")
	policy.markShown("discord")
	check("nothing follows the same day", policy.next() == nil)
	f.loaded["runtime/community"] = nil
	policy = f.env.require("runtime/community")
	now = now + DAY - 1
	check("the pause carries across a reload", policy.next() == nil)
	now = now + 1
	check("the donation reminder comes a day later", policy.next() == "donate")
	policy.markShown("donate")
	now = now + 3 * DAY - 1; check("it then waits three days", policy.next() == nil)
	now = now + 1; check("and returns after Not now", policy.next() == "donate")
	policy.markShown("donate"); now = now + DAY
	check("the invitation returns after five days", policy.next() == "discord")
	policy.markShown("discord"); policy.rest("discord"); policy.rest("donate")
	now = now + 14 * DAY
	check("donating rests two weeks, not forever", policy.next() == "donate")
	policy.markShown("donate"); policy.rest("donate")
	now = now + 14 * DAY; policy.markShown("donate"); now = now + 2 * DAY
	check("joining rests a month, not forever", policy.next() == "discord")
	config.set("ui.communityInvite.lastShown", now + 900 * DAY); config.set("ui.communityInvite.snoozedUntil", now + 900 * DAY)
	config.set("ui.donationPrompt.lastShown", 0/0)
	check("damaged or future times do not silence prompts", policy.due("discord") and policy.due("donate"))
	f.healthy(); f.close()
end)

case("an old permanent opt-out becomes one quiet week", function()
	local f = F.ui(320, 568)
	local clock, config = f.env.require("runtime/clock"), f.env.require("runtime/config")
	local now = 1800000000000; clock.ms = function() return now end
	config.set("ui.communityInvite.disabled", true)
	local policy = f.env.require("runtime/community")
	check("it stays quiet at first", not policy.due("discord") and config.get("ui.communityInvite.disabled") == false)
	now = now + 7 * DAY; check("then rejoins the normal schedule", policy.due("discord"))
	local modal = f.env.require("ui/community").open()
	check("there is no permanent dismissal left", modal and f.h.byName("CommunityNever", modal.card) == nil)
	f.healthy(); f.close()
end)

case("copy failure keeps the selectable invite and successful copy rests the reminder", function()
	local f = F.ui(320, 568)
	local caps = f.env.require("runtime/caps")
	local modal = f.env.require("ui/community").open()
	caps.fn.clipboard = function() return false end
	f.h.click(f.h.byName("CommunityCopy", modal.card))
	check("failed clipboard keeps the modal open", not modal.closed)
	local invite = f.h.byName("CommunityInvite", modal.card):FindFirstChildOfClass("TextBox")
	check("manual copy fallback retains the full invite", invite.Text == "https://discord.gg/9xYyyYuKap" and invite.TextEditable == false)
	local copied
	caps.fn.clipboard = function(value) copied = value end
	f.h.click(f.h.byName("CommunityCopy", modal.card))
	check("copy uses the invite and rests the reminder", copied == invite.Text and modal.closed
		and f.env.require("runtime/config").get("ui.communityInvite.snoozedUntil") > 0)
	f.healthy(); f.close()
end)

case("reminders wait for idle visible chat without taking focus or interrupting work", function()
	local f = F.ui(390, 844)
	local clock = f.env.require("runtime/clock")
	local now, draft, busy, focused = 1800000000000, false, false, nil
	clock.ms = function() return now end
	f.loaded["ui/chat/composer"] = { hasDrafts = function() return draft end }
	f.env.require("agent/session").busyCount = function() return busy and 1 or 0 end
	f.h.services.UserInputService.GetFocusedTextBox = function() return focused end
	local app = { screen = f.env.root, window = { visible = true }, panel = "chat",
		chatPanel = { view = { pinned = true } } }
	local ui = f.env.require("ui/community")
	local stop = ui.watch(app)
	local function tick(seconds)
		now = now + seconds * 1000; f.h.sched.advance(30)
	end
	local function absent(label) check(label, f.h.byName("CommunityInvite") == nil) end
	tick(179); absent("no startup interruption")
	f.h.services.UserInputService.InputBegan:Fire({})
	tick(10); absent("recent input delays the invitation")
	app.window.visible = false; tick(31); absent("minimized window stays quiet")
	app.window.visible = true; app.panel = "code"; tick(31); absent("Code work stays uninterrupted")
	app.panel = "chat"; busy = true; tick(31); absent("requests stay uninterrupted")
	busy = false; now = now + 30000
	f.env.require("agent/session").listChanged:fire()
	tick(1); absent("a just-finished request gets a new idle pause")
	f.h.services.UserInputService.WindowFocusReleased:Fire()
	tick(31); absent("unfocused Roblox stays quiet")
	f.h.services.UserInputService.WindowFocused:Fire()
	tick(1); absent("returning to Roblox starts a new idle pause")
	busy = false; draft = true; tick(31); absent("drafts stay uninterrupted")
	draft = false; focused = {}; tick(31); absent("focused fields stay uninterrupted")
	focused = nil; app.chatPanel.view.pinned = false; tick(31); absent("history reading stays uninterrupted")
	app.chatPanel.view.pinned = true
	local other = f.env.require("ui/overlay").modal({ title = "Existing dialog" })
	tick(31); absent("other dialogs stay uninterrupted")
	other.close(); f.h.settle(0.3)
	tick(31)
	check("idle invitation finally appears", f.h.byName("CommunityInvite") ~= nil)
	local modal = ui.open()
	f.h.click(f.h.byName("CommunityLater", modal.card)); f.h.settle(0.3)
	local donations = 0
	app.donate = function() donations = donations + 1; f.env.require("runtime/community").markShown("donate") end
	tick(3600); absent("Not now is quiet for the day")
	check("so is the donation reminder", donations == 0)
	tick(DAY / 1000); check("the donation reminder follows in the same session", donations == 1)
	tick(3600); check("only once", donations == 1)
	stop(); stop(); f.healthy(); f.close()
end)

case("the invite wraps on narrow surfaces without replacing its selectable field", function()
	local f = F.ui(900, 650)
	local modal = f.env.require("ui/community").open()
	local invite = f.h.byName("CommunityInvite", modal.card)
	local field = invite:FindFirstChildOfClass("TextBox")
	local card = f.h.byName("CommunityCard", modal.card)
	local theme, P = f.env.require("ui/theme"), f.env.require("ui/primitives")
	-- Publish the width change that native layout sends after a viewport resize.
	card.Size = f.h.dt.UDim2.new(0, 170, 0, 0)
	invite:GetPropertyChangedSignal("AbsoluteSize"):Fire()
	local narrowHeight = invite.Size.Y.Offset
	local measured = P.measureText(field.Text, { role = "small", width = 170 - theme.space.md * 2 }).Y
	check("wrapped invite reserves every line and its vertical inset", narrowHeight >= measured + theme.space.sm * 2)
	field:CaptureFocus(); field.CursorPosition, field.SelectionStart = 12, 3
	card.Size = f.h.dt.UDim2.new(0, 380, 0, 0)
	invite:GetPropertyChangedSignal("AbsoluteSize"):Fire()
	check("more width releases the unused line height", invite.Size.Y.Offset < narrowHeight)
	check("resizing retains the same native field, focus and selection", invite:FindFirstChildOfClass("TextBox") == field
		and field:IsFocused() and field.CursorPosition == 12 and field.SelectionStart == 3
		and field.Text == "https://discord.gg/9xYyyYuKap" and field.TextEditable == false)
	modal.close(); f.h.settle(0.3)
	f.healthy(); f.close()
end)

case("watch cleanup releases listeners and prevents future invitations", function()
	local f = F.ui(390, 844)
	local clock = f.env.require("runtime/clock")
	local now = 1800000000000; clock.ms = function() return now end
	local input = f.h.services.UserInputService.InputBegan
	local before = input:Count()
	local stop = f.env.require("ui/community").watch({ screen = f.env.root, window = { visible = true }, panel = "chat" })
	stop(); now = now + DAY; f.h.sched.advance(60)
	check("no invitation after destruction", f.h.byName("CommunityInvite") == nil)
	check("watch destruction releases input listeners", input:Count() == before)
	f.healthy(); f.close()
end)

case("the donation dialog rests only after someone acts on it", function()
	local f = F.ui(900, 650)
	local config, app = f.env.require("runtime/config"), f.env.require("ui/app")
	f.env.require("runtime/caps").fn.clipboard = function() end
	local modal = app.donate()
	check("opening counts as shown", modal and config.get("ui.donationPrompt.lastShown") > 0)
	f.h.click(f.h.byName("DonationLater", modal.card))
	check("Not now closes without a long pause", modal.closed and config.get("ui.donationPrompt.snoozedUntil") == 0)
	modal = app.donate()
	for _, node in ipairs(modal.card:GetDescendants()) do
		if node:IsA("TextButton") and f.h.textOf(node) == "Ko-fi" then f.h.click(node); break end
	end
	check("choosing Ko-fi rests it", modal.closed and config.get("ui.donationPrompt.snoozedUntil") > 0)
	f.healthy(); f.close()
end)

suite.finish()
