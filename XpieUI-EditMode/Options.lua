-- The page under XpieUI in the game's Options > AddOns, built with XpieUI: Core's Settings lib
-- (Blizzard's own Settings API and controls):
--   XpieUI
--     Edit Mode     account-wide settings: Fade Settings While Dragging (DialogFade.lua)
-- Per-frame settings are not here: they sit inside Edit Mode's own settings dialog (Dialog.lua, step 1).
-- The page is added at DB_READY; Core registers the XpieUI page with the AddOns list at PLAYER_LOGIN.
local _, ns = ...
local EM = ns.EM
if not EM then return end -- XpieUI: Core too old (Core.lua)
local S = XpieUI:Lib("Settings", 2)
local L = EM.L

EM:On("DB_READY", function()
	EM.settingsCategory, EM.settingsLayout = S:RegisterAddonPage(EM)
	-- DialogFade.lua (DESIGN.md §8.14): here, not on Edit Mode's main window, which has no free room (Xpie).
	S:Checkbox(EM, EM.settingsCategory, "FADE_DIALOG", L["Fade Settings While Dragging"], true,
		function() return EM.DialogFade.IsOn() end,
		function(value) EM.DialogFade.SetOn(value) end,
		L["In Edit Mode, the settings of the frame you're dragging fade out until you let go, so you can see what's under them."])
end)
