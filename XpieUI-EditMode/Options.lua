-- The page under XpieUI in the game's Options > AddOns, built with XpieUI: Core's Settings lib
-- (Blizzard's own Settings API and controls):
--   XpieUI
--     Edit Mode     account-wide settings: Saved Layouts (the layout library, Library.lua)
-- Per-frame settings are not here: they sit inside Edit Mode's own settings dialog (Dialog.lua, step 1).
-- The page is added at DB_READY; Core registers the XpieUI page with the AddOns list at PLAYER_LOGIN.
local _, ns = ...
local EM = ns.EM
if not EM then return end -- XpieUI: Core too old (Core.lua)
local S = XpieUI:Lib("Settings", 2)

EM:On("DB_READY", function()
	EM.settingsCategory, EM.settingsLayout = S:RegisterAddonPage(EM)
	-- Saved Layouts: the layout library (Library.lua)
	if EM.Library then EM.Library.AddToPage(EM.settingsCategory, EM.settingsLayout) end
end)
