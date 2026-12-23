-- The addon object, from XpieUI: Core (XpieUI:NewAddon, Libs/Addon.lua in the core). It brings:
--   EM:RegisterEvent(event)   game events go to EM:EVENT_NAME(...)
--   EM:On(message, fn)        internal messages; EM:Fire("X") also reaches the family as "editmode.X"
--   EM:Print  EM:Debug  EM.IsSecret  EM.title  EM.version
--   EM.db / EM.dbWritable     set before the DB_READY message
--   EM:OpenSettings()         the page under XpieUI in Options > AddOns (Options.lua)
-- /xui editmode opens that page (no OnSlash, so Core's default route).
--
-- Edit Mode stays in charge (DESIGN.md §2): positions live in the player's Edit Mode layouts. We save
-- only what Edit Mode doesn't (strata, level, extras), per Edit Mode layout, plus account-wide chat
-- switches.
local ADDON_NAME, ns = ...

-- XpieUI_EditModeDB. Core's DB lib fills in defaults and keeps the schema in db.schemaVersion.
--   layouts[layoutKey][systemKey] = { strata = "HIGH", level = 5, gryphons = "behind" }   (Strata.lua)
--     layoutKey: the layout's name, "char:<Name-Realm>:<name>" for character layouts (DESIGN.md §7.8)
--     systemKey: Edit Mode's system ID and index ("<system>:<index or 0>"); positions are never stored here.
--   chat.hide[button] = true    a button around the chat panel is hidden (account-wide)
--   chat.unclamped              the chat frame may sit partly off screen (only while its buttons are hidden)
--   chat.editBoxTop             every chat window's edit box sits above it (ChatExtras.lua)
--   layouts[layoutKey][systemKey].mouseover, .fadedOpacity (0-100)   an action bar shown on mouseover (BarFade.lua)
--   layouts[layoutKey][systemKey].hidden = true   the Micro Menu or Bag Bar hidden (HideBars.lua)
--   layouts[layoutKey]["<chat system>:0"].width   the chat frame narrower than Edit Mode allows (200-249)
--   guides.shown, guides.snap   guide lines drawn in Edit Mode, and frames snapping to them (account-wide)
--   guides.list[slot] = { axis = "x" | "y", at = screen pixels, mirror = true }   (Guides.lua)
local DEFAULTS = {
	layouts = {},
	chat = { hide = {}, unclamped = false, editBoxTop = false },
	guides = { shown = true, snap = true, list = {} },
}
local SCHEMA = 1
-- MIGRATIONS[n] upgrades schema n-1 to n. Bump SCHEMA with each one.
local MIGRATIONS = {}

local EM = XpieUI:NewAddon("editmode", {
	folder = ADDON_NAME,
	title = "XpieUI: Edit Mode",
	needs = 1, -- XpieUI.API 1 is the first core
	-- Every XpieUI: Core lib these files look up, at the version they need (a test keeps this in step).
	-- Missing one, or a lib too old: the addon stays off (with /xui debug on, a debug line says why).
	libs = { Addon = 3, Keys = 1, Locale = 1, Settings = 2 }, -- Keys: XpieUI:RunOutOfCombat
	savedVariables = "XpieUI_EditModeDB",
	defaults = DEFAULTS,
	schema = SCHEMA,
	migrations = MIGRATIONS,
	slash = "editmode",
})
ns.EM = EM
-- Core too old: stay off. Every later file stops too (`if not EM then return end`, before its lib lookups).
if not EM then return end
EM.L = ns.L
EM.DEFAULTS = DEFAULTS
