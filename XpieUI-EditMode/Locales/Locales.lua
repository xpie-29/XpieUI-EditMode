-- Localization table, from XpieUI: Core's Locale lib. Keys are the English strings; a missing
-- translation falls back to the key itself, so enUS needs no entries of its own.
-- Runs before Core.lua, so it can't stop on a missing core (the Locale lib is in every core).
local _, ns = ...

ns.L = XpieUI:Lib("Locale", 1):New()
