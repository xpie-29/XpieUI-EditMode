-- Strata and frame level for the action bars, and Action Bar 1's gryphons behind or in front
-- (DESIGN.md §7.9; build step 3). Saved per Edit Mode layout (§7.8), applied on top of Blizzard's.
--
--   XpieUI_EditModeDB.layouts[layoutKey][systemKey] = { strata = "HIGH", level = 30, gryphons = "behind" }
--     layoutKey: the layout's name; "char:<Name-Realm>:<name>" for a character layout (two characters'
--                layouts may share a name). Followed through rename, delete and copy.
--     systemKey: "<system>:<systemIndex or 0>" (DEV.md §4).
--
-- Applying: SetFrameStrata / SetFrameLevel on the bar, out of combat only (XpieUI:RunOutOfCombat, tagged
-- per bar so only the newest change waits). Blizzard sets a bar back to MEDIUM whenever the spell grid
-- shows or hides, and raises it to TOOLTIP while a spell is dragged (ActionBar.lua:198-200): we put ours
-- back after, and leave the drag raise alone.
--
-- Gryphons "behind" move Action Bar 1's end caps one strata below the lowest action bar. Not a lower
-- frame level: Blizzard puts the Assisted Combat glow at the end caps' level + 1 on every loading screen
-- (ActionButton.lua:1984, 2007), so a lower level would sink the glow under the buttons.
--
-- Hooks only (hooksecurefunc). We call getters on Blizzard's frames and never write their fields.
local _, ns = ...
local EM = ns.EM
if not EM then return end -- XpieUI: Core too old (Core.lua)
local L = EM.L
local Dialog = EM.Dialog

local Strata = {}
EM.Strata = Strata

-- The choices, in order (DESIGN.md §7.1: no FULLSCREEN or TOOLTIP, so no bar can cover menus).
Strata.CHOICES = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG" }
-- Every strata, bottom to top, for "one below".
local ORDER = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
local RANK = {}
for i, name in ipairs(ORDER) do RANK[name] = i end
local MAX_LEVEL = 10000 -- the game's highest frame level

-- The action bars with these rows: Bars 1-8, Stance, Pet, Possess (Enum.EditModeActionBarSystemIndices).
Strata.BAR_INDICES = { 1, 2, 3, 4, 5, 6, 7, 8, 11, 12, 13 }

-- Keys -------------------------------------------------------------------------------------------------

function Strata.SystemKey(frame)
	return ("%d:%d"):format(frame.system, frame.systemIndex or 0)
end

function Strata.CharacterName()
	local name = UnitName("player")
	local realm = GetNormalizedRealmName and GetNormalizedRealmName()
	return realm and realm ~= "" and (name .. "-" .. realm) or name
end

-- A layout's key from its info ({ layoutName, layoutType }).
function Strata.LayoutKey(info)
	if not info or not info.layoutName then
		return nil
	end
	if info.layoutType == Enum.EditModeLayoutType.Character then
		return ("char:%s:%s"):format(Strata.CharacterName(), info.layoutName)
	end
	return info.layoutName
end

local function ActiveLayout()
	return EditModeManagerFrame and EditModeManagerFrame:GetActiveLayoutInfo()
end

-- The active layout's key, and whether it is one of Blizzard's presets (our rows are off there, §7.8).
function Strata.Active()
	local info = ActiveLayout()
	return Strata.LayoutKey(info), info ~= nil and info.layoutType == Enum.EditModeLayoutType.Preset
end

function Strata.IsBar(frame)
	return frame ~= nil and Enum and Enum.EditModeSystem and frame.system == Enum.EditModeSystem.ActionBar
		and frame.systemIndex ~= nil
end

function Strata.Bars()
	local list = {}
	if not EditModeManagerFrame then
		return list
	end
	for _, index in ipairs(Strata.BAR_INDICES) do
		local bar = EditModeManagerFrame:GetRegisteredSystemFrame(Enum.EditModeSystem.ActionBar, index)
		if bar then list[#list + 1] = bar end
	end
	return list
end

-- Saved settings ---------------------------------------------------------------------------------------

-- This frame's settings in the active layout (read only; nil if none).
function Strata.Get(frame, layoutKey)
	layoutKey = layoutKey or Strata.Active()
	local layout = layoutKey and EM.db.layouts[layoutKey]
	return layout and layout[Strata.SystemKey(frame)]
end

-- Whether the player can change these now: our data is writable, and the layout isn't a preset.
function Strata.CanEdit()
	local key, isPreset = Strata.Active()
	return EM.dbWritable and key ~= nil and not isPreset
end

-- Sets (or with nil clears) one setting of `frame` in the active layout, then applies it.
function Strata.Set(frame, field, value)
	if not Strata.CanEdit() then
		return false
	end
	local key = Strata.Active()
	local layouts = EM.db.layouts
	local systemKey = Strata.SystemKey(frame)
	layouts[key] = layouts[key] or {}
	local entry = layouts[key][systemKey] or {}
	entry[field] = value
	layouts[key][systemKey] = next(entry) and entry or nil
	if not next(layouts[key]) then
		layouts[key] = nil
	end
	Strata.ApplyAll()
	return true
end

-- Restore default: strata and level back to Blizzard's (DESIGN.md §7.7). The gryphons keep their own.
function Strata.RestoreDefault(frame)
	if not Strata.CanEdit() then
		return false
	end
	Strata.Set(frame, "strata", nil)
	return Strata.Set(frame, "level", nil)
end

-- Applying ---------------------------------------------------------------------------------------------

-- Blizzard's own strata and level for each bar and the end caps, read before we first change them, and
-- which of them we have changed. A frame with no setting of ours that we never changed is never touched:
-- Blizzard stays in charge of it.
local blizzard = {}
local changed = {}
local function Remember(frame)
	if frame and not blizzard[frame] then
		blizzard[frame] = { strata = frame:GetFrameStrata(), level = frame:GetFrameLevel() }
	end
end

-- Whether any change is waiting for combat to end.
Strata.pending = {}

local function Run(tag, fn)
	if not XpieUI:RunOutOfCombat(function()
		Strata.pending[tag] = nil
		fn()
		Dialog:Refresh()
	end, "editmode.strata." .. tag) then
		Strata.pending[tag] = true
	end
end

-- One strata below `strata` (BACKGROUND stays BACKGROUND).
function Strata.Below(strata)
	return ORDER[math.max(1, (RANK[strata] or RANK.MEDIUM) - 1)]
end

-- The end caps' strata for "behind other bars": one below the lowest action bar's, Bar 1 included.
function Strata.GryphonsBehind(bars)
	local lowest
	for _, bar in ipairs(bars) do
		local rank = RANK[bar:GetFrameStrata()]
		if rank and (not lowest or rank < lowest) then lowest = rank end
	end
	return Strata.Below(ORDER[lowest or RANK.MEDIUM])
end

local function ApplyBar(bar, entry)
	if not entry and not changed[bar] then
		return
	end
	Remember(bar)
	changed[bar] = entry ~= nil or nil
	local base = blizzard[bar]
	-- Leave Blizzard's drag-a-spell raise alone; ours comes back when it drops (UpdateFrameStrata hook).
	if bar:GetFrameStrata() ~= "TOOLTIP" then
		local strata = entry and entry.strata or base.strata
		if bar:GetFrameStrata() ~= strata then
			bar:SetFrameStrata(strata)
		end
	end
	local level = entry and entry.level or base.level
	if bar:GetFrameLevel() ~= level then
		bar:SetFrameLevel(level)
	end
end

local function ApplyGryphons(bars)
	local main = EditModeManagerFrame:GetRegisteredSystemFrame(Enum.EditModeSystem.ActionBar, 1)
	local caps = main and main.EndCaps
	if not caps then
		return
	end
	local entry = Strata.Get(main)
	local behind = entry and entry.gryphons == "behind"
	if not behind and not changed[caps] then
		return
	end
	Remember(caps)
	changed[caps] = behind or nil
	local strata
	if behind then
		strata = Strata.GryphonsBehind(bars)
	else
		strata = main:GetFrameStrata() -- in front: with their bar, as Blizzard has them
	end
	if caps:GetFrameStrata() ~= strata then
		caps:SetFrameStrata(strata)
	end
end

-- Puts every bar (and the gryphons) as the active layout says, once combat allows.
function Strata.ApplyAll()
	if not EditModeManagerFrame or not EM.db then
		return
	end
	Run("all", function()
		local key = Strata.Active()
		local bars = Strata.Bars()
		for _, bar in ipairs(bars) do
			ApplyBar(bar, key and Strata.Get(bar, key))
		end
		ApplyGryphons(bars)
		-- Other per-layout bar settings (BarArt.lua) follow the bars' strata and level.
		EM:Fire("BARS_APPLIED", bars)
	end)
	Dialog:Refresh()
end

-- Following layouts (§7.8) -----------------------------------------------------------------------------

-- The key of each layout by its index, as of the last time we looked (indices shift on delete).
local knownKeys = {}
local function RememberLayouts()
	knownKeys = {}
	local info = EditModeManagerFrame.layoutInfo
	for index, layout in ipairs(info and info.layouts or {}) do
		knownKeys[index] = Strata.LayoutKey(layout)
	end
end

local function LayoutExists(key)
	local info = EditModeManagerFrame.layoutInfo
	for _, layout in ipairs(info and info.layouts or {}) do
		if Strata.LayoutKey(layout) == key then return true end
	end
	return false
end

local function OnRename(_, layoutIndex)
	local old = knownKeys[layoutIndex]
	local info = EditModeManagerFrame.layoutInfo
	local new = Strata.LayoutKey(info and info.layouts[layoutIndex])
	local layouts = EM.db.layouts
	if EM.dbWritable and old and new and old ~= new and layouts[old] then
		layouts[new], layouts[old] = layouts[old], nil
	end
	RememberLayouts()
end

local function OnDelete()
	if EM.dbWritable then
		for _, key in pairs(knownKeys) do
			if EM.db.layouts[key] and not LayoutExists(key) then
				EM.db.layouts[key] = nil
			end
		end
	end
	RememberLayouts()
end

local function OnCopy(_, dialog)
	local source = Strata.LayoutKey(dialog:GetLayoutInfo())
	local new = Strata.LayoutKey({ layoutName = dialog:GetEditBoxText(), layoutType = dialog:GetDesiredLayoutType() })
	local layouts = EM.db.layouts
	if EM.dbWritable and source and new and source ~= new and layouts[source] and LayoutExists(new) then
		layouts[new] = CopyTable(layouts[source])
	end
	RememberLayouts()
end

-- Hooks --------------------------------------------------------------------------------------------

local hookedBars = {}
local function HookBars()
	for _, bar in ipairs(Strata.Bars()) do
		if not hookedBars[bar] and bar.UpdateFrameStrata then
			hookedBars[bar] = true
			hooksecurefunc(bar, "UpdateFrameStrata", function() Strata.ApplyAll() end)
		end
	end
end

function Strata.Init()
	if Strata.ready or not EditModeManagerFrame or not EM.db then
		return
	end
	Strata.ready = true
	local manager = EditModeManagerFrame
	-- Login, layout switch, leaving Edit Mode without saving, spec change: all come through here.
	hooksecurefunc(manager, "UpdateLayoutInfo", function()
		RememberLayouts()
		HookBars()
		Strata.ApplyAll()
	end)
	hooksecurefunc(manager, "RenameLayout", OnRename)
	hooksecurefunc(manager, "DeleteLayout", OnDelete)
	hooksecurefunc(manager, "CreateNewLayoutFromDialog", OnCopy)
	if manager.layoutInfo then
		RememberLayouts()
		HookBars()
		Strata.ApplyAll()
	end
end

EM:On("DIALOG_READY", Strata.Init)
EM:On("ADDON_LOADED", function(_, name)
	if name == "Blizzard_EditMode" then Strata.Init() end
end)
-- One handler per game event (Core's Addon lib), so other files hear it as the ENTERING_WORLD message.
function EM:PLAYER_ENTERING_WORLD()
	Strata.Init()
	EM:Fire("ENTERING_WORLD")
end
EM:RegisterEvent("PLAYER_ENTERING_WORLD")

-- Rows ---------------------------------------------------------------------------------------------

local function Selected() return Dialog:GetSystemFrame() end

local function Blocked()
	local _, isPreset = Strata.Active()
	if isPreset then
		return L["Copy this layout to change these settings."]
	end
end

local STRATA_CHOICES = { { "DEFAULT", DEFAULT or L["Default"] } }
local STRATA_NAMES = {
	BACKGROUND = L["Background"], LOW = L["Low"], MEDIUM = L["Medium"], HIGH = L["High"], DIALOG = L["Dialog"],
}
for _, name in ipairs(Strata.CHOICES) do
	STRATA_CHOICES[#STRATA_CHOICES + 1] = { name, STRATA_NAMES[name] }
end

Dialog:AddRow({
	label = L["Strata"],
	shown = Strata.IsBar,
	blocked = Blocked,
	build = function(row)
		Strata.strataDropdown = Dialog.AddDropdown(row, STRATA_CHOICES, function()
			local entry = Selected() and Strata.Get(Selected())
			return entry and entry.strata or "DEFAULT"
		end, function(value)
			local frame = Selected()
			if frame then Strata.Set(frame, "strata", value ~= "DEFAULT" and value or nil) end
		end)
	end,
	update = function()
		Strata.strataDropdown:SetEnabled(Strata.CanEdit())
		Strata.strataDropdown:GenerateMenu()
	end,
})

Dialog:AddRow({
	label = L["Frame Level"],
	shown = Strata.IsBar,
	blocked = Blocked,
	build = function(row)
		Strata.levelBox = Dialog.AddBox(row, row.Label, nil, function(value)
			local frame = Selected()
			if frame then
				Strata.Set(frame, "level", math.max(0, math.min(MAX_LEVEL, math.floor(value + 0.5))))
			end
		end)
		Strata.restoreButton = Dialog.AddButton(row, Strata.levelBox, L["Restore default"], 120, function()
			local frame = Selected()
			if frame then Strata.RestoreDefault(frame) end
		end)
	end,
	update = function(_, frame)
		local entry = Strata.Get(frame)
		local on = Strata.CanEdit()
		Dialog.SetBox(Strata.levelBox, entry and entry.level or frame:GetFrameLevel(), on)
		Strata.restoreButton:SetEnabled(on and entry ~= nil and (entry.strata ~= nil or entry.level ~= nil))
	end,
})

local GRYPHON_CHOICES = { { "front", L["In front"] }, { "behind", L["Behind other bars"] } }
Dialog:AddRow({
	label = UnitFactionGroup and UnitFactionGroup("player") == "Horde" and L["Wyverns"] or L["Gryphons"],
	shown = function(frame) return Strata.IsBar(frame) and frame.systemIndex == 1 and frame.EndCaps ~= nil end,
	blocked = Blocked,
	build = function(row)
		Strata.gryphonDropdown = Dialog.AddDropdown(row, GRYPHON_CHOICES, function()
			local entry = Selected() and Strata.Get(Selected())
			return entry and entry.gryphons or "front"
		end, function(value)
			local frame = Selected()
			if frame then Strata.Set(frame, "gryphons", value ~= "front" and value or nil) end
		end)
	end,
	update = function()
		Strata.gryphonDropdown:SetEnabled(Strata.CanEdit())
		Strata.gryphonDropdown:GenerateMenu()
	end,
})

-- A note under the bar rows: on a preset, why they're off; in combat, that changes wait.
Dialog:AddRow({
	last = true,
	shown = function(frame)
		if not Strata.IsBar(frame) then return false end
		local _, isPreset = Strata.Active()
		return isPreset or Dialog:InCombat() or next(Strata.pending) ~= nil
	end,
	build = function(row)
		row.Label:SetWidth(Dialog.CONTROL_WIDTH + 100)
		row.Label:SetFontObject("GameFontDisable")
		row.Label:SetWordWrap(true)
	end,
	update = function(row)
		local _, isPreset = Strata.Active()
		row.Label:SetText(isPreset and L["Copy this layout to change these settings."] or L["Applies after combat"])
	end,
})
