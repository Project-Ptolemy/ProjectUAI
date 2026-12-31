-- The language question of a new start, through the shipped bundle.
-- Run: luajit test/language_start.lua
package.path = "test/?.lua;test/mock/?.lua;" .. package.path
local newHost = require("env").new
require("luau").askLanguage = true
local passed, failed = 0, 0
local function check(name, value) if value then passed = passed + 1 else failed = failed + 1; print("FAIL " .. name) end end
local function named(root, name)
	if not root then return end
	for _, node in ipairs(root:GetDescendants()) do if node.Name == name then return node end end
end
local function start(locale)
	local h = newHost()
	h.services.LocalizationService.RobloxLocaleId = locale
	local client = assert(h.boot("dist/uai.lua")); h.settle(1)
	return h, client, function(name) return named(client.app.screen, name) end
end
local function click(h, node) node.Activated:Fire(); h.settle(1) end
local function healthy(h) local last = h.sched.errors[#h.sched.errors]; check("no errors " .. tostring(last and last.traceback), not last) end

local h, client, find = start("es-es")
check("the question comes first, before the password", find("LanguagePicker") and not find("CredentialVault"))
check("in Roblox's language", find("LanguageHeading").Text == "Elige tu idioma")
check("the window and launcher wait for it", not client.app.window.visible and not client.app.launcher.Visible)
local count = 0
for _, option in ipairs(client.env.require("ui/language").options()) do
	if option.value ~= "auto" then count = count + 1; check("offers " .. option.label, find("Language_" .. option.value) ~= nil) end
end
check("fifteen languages", count == 15)
click(h, find("Language_ja"))
check("the password follows, in the chosen language", not find("LanguagePicker") and find("CredentialVault") and find("VaultHeading").Text == "マスターパスワードを設定")
check("the choice is kept", client.config.get("ui.language") == "ja" and client.config.get("ui.languageAsked") == true)
click(h, find("VaultContinueUnprotected"))
check("then the app opens in it", client.app.window.visible and find("GreetingText") and find("GreetingText").Text:find("何を作る", 1, true))
client.config.reset("ui"); h.settle(1)
check("resetting settings does not ask again", client.config.get("ui.languageAsked") == true and not find("LanguagePicker"))
healthy(h); client.destroy()

h, client, find = start("es-es")
click(h, find("Language_es"))
check("the suggested language can be chosen", client.config.get("ui.language") == "es" and find("VaultHeading").Text == "Define una contraseña maestra")
healthy(h); client.destroy()

-- Someone who already uses UAI, without encryption, meets the question before the window.
h, client, find = start("en-us")
click(h, find("Language_en")); click(h, find("VaultContinueUnprotected"))
client.config.data.ui.languageAsked = false; client.app.syncCredentialAccess(); h.settle(1)
check("a ready client asks too", find("LanguagePicker") and not client.app.window.visible)
click(h, find("Language_ko"))
check("and opens again after the answer", client.app.window.visible and not find("LanguagePicker") and not find("CredentialVault"))
healthy(h); client.destroy()

print(string.format("Language start: %d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
