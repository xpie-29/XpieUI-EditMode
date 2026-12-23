-- Show on Mouseover for action bars, the minimap, the quest tracker, the Micro Menu and the Bag Bar (DESIGN.md §7.12b; build step 4e).
-- Per layout and frame, in the Strata-style entry: { mouseover = true, fadedOpacity = 0-100 }.
--
-- A frame with it faded to its Faded Opacity, and fully shown while the mouse is over it and while Edit
-- Mode is open; a bar also while its spell flyout is open or something is on the cursor to place on it.
--
-- Minimap: the Edit Mode system frame MinimapCluster (Blizzard_Minimap/Mainline/Minimap.xml:3). Quest
-- tracker: ObjectiveTrackerFrame (Blizzard_ObjectiveTracker.xml:3); Edit Mode's own Opacity setting only
-- sets its background (ObjectiveTrackerContainerMixin:SetBackgroundAlpha, Container.lua:187-189), so
-- the frame's alpha is ours here too. Nothing in Blizzard's code sets either frame's own alpha.
--
-- Taint: only SetAlpha on the bar. Alpha isn't one of the calls locked on protected frames in combat, no
-- Blizzard script runs on it, and Blizzard never sets a bar's own alpha (only parts of its buttons:
-- Blizzard_ActionBar, grep SetAlpha), so it's ours to set, in combat too. Bar 1's gryphons (EndCaps) are
-- a child of the bar (MainActionBar.xml:92) and fade with it; our bar art follows (BarArt.SyncAlpha).
-- A bar Blizzard hides (its Bar Visible setting) stays hidden: we never show or hide bars.
local _, ns = ...
local EM = ns.EM
if not EM then return end -- XpieUI: Core too old (Core.lua)
local L = EM.L
local Dialog = EM.Dialog
local Strata = EM.Strata

local BarFade = {}
EM.BarFade = BarFade

-- The other frames it applies to (besides action bars): system and global name.
local OTHERS = {
	{ system = "Minimap", frame = "MinimapCluster" },
	{ system = "ObjectiveTracker", frame = "ObjectiveTrackerFrame" },
	{ system = "MicroMenu", frame = "MicroMenuContainer" },
	{ system = "Bags", frame = "BagsBar" },
}

-- Hidden (HideBars.lua: Micro Menu, Bag Bar, Minimap) wins over Show on Mouseover.
local function Hidden(frame)
	return EM.HideBars ~= nil and EM.HideBars.IsHidden(frame)
end

local function IsOther(frame)
	local systems = Enum and Enum.EditModeSystem
	if not frame or not systems then return false end
	for _, other in ipairs(OTHERS) do
		if systems[other.system] ~= nil and frame.system == systems[other.system] then return true end
	end
	return false
end

function BarFade.Applies(frame)
	return Strata.IsBar(frame) or IsOther(frame)
end

-- Every frame it may apply to right now.
function BarFade.Frames()
	local frames = {}
	for _, bar in ipairs(Strata.Bars()) do frames[#frames + 1] = bar end
	for _, other in ipairs(OTHERS) do
		local frame = _G[other.frame]
		if IsOther(frame) then frames[#frames + 1] = frame end
	end
	return frames
end

BarFade.FADE_TIME = 0.2 -- seconds from faded to shown and back
BarFade.CHECK_EVERY = 0.05

function BarFade.Get(bar)
	local entry = Strata.Get(bar)
	if entry and entry.mouseover and not Hidden(bar) then
		return true, (entry.fadedOpacity or 0) / 100
	end
	return false
end

-- Faded Opacity typed in: a whole percent, 0 to 100.
function BarFade.CleanOpacity(value)
	value = tonumber(value)
	if not value then return nil end
	return math.max(0, math.min(100, math.floor(value + 0.5)))
end

local function EditModeOpen()
	local manager = EditModeManagerFrame
	return manager ~= nil and manager.editModeActive == true
end

-- Whether this bar's spell flyout is open (SpellFlyout is parented to the button that opened it:
-- SpellFlyout.lua:278, ActionButtonOverrides.lua:399).
local function FlyoutOpen(bar)
	local flyout = SpellFlyout
	if not flyout or not flyout:IsShown() then return false end
	local owner = flyout:GetParent()
	return owner ~= nil and (owner == bar or owner.bar == bar or owner:GetParent() == bar)
end

-- Something on the cursor that could go on a bar.
local PLACEABLE = { spell = true, item = true, macro = true, petaction = true, mount = true, flyout = true,
	battlepet = true, companion = true, equipmentset = true, action = true }
local function Dragging()
	local kind = GetCursorInfo and GetCursorInfo()
	return kind ~= nil and PLACEABLE[kind] == true
end

-- The alpha this frame wants right now: 1 (shown) or its faded opacity.
function BarFade.Target(frame)
	local on, faded = BarFade.Get(frame)
	if not on then return nil end
	if EditModeOpen() or (frame:IsVisible() and frame:IsMouseOver()) then
		return 1
	end
	if Strata.IsBar(frame) and (Dragging() or FlyoutOpen(frame)) then
		return 1
	end
	return faded
end

-- The minimap's icons (gathering nodes, objects, party, quest blips) are drawn by the game and ignore
-- alpha; 12.1.7 has no blip alpha or texture call (MinimapFrameAPIDocumentation.lua). So once the minimap
-- has faded, its inner Minimap frame is hidden, as Blizzard's own Toggle Minimap binding does
-- (ToggleMinimap, Blizzard_Minimap/Mainline/Minimap.lua:154-167), and shown again as it fades in.
-- Only a map we hid is ever shown again by us.
local mapHiddenByUs = false

local function UpdateMinimapIcons(frame, alpha, target)
	if frame ~= MinimapCluster then return end
	local map = frame.Minimap or Minimap
	if not map then return end
	local faded = target ~= nil and target < 1 and alpha <= target
	if faded and map:IsShown() and not mapHiddenByUs then
		mapHiddenByUs = true
		map:Hide()
	elseif not faded and mapHiddenByUs then
		mapHiddenByUs = false
		map:Show()
	end
end

-- Bars we've faded: their current alpha, so turning it off puts 1 back (only on those).
local current = {}
local watched = {}

local function SetBarAlpha(bar, alpha)
	current[bar] = alpha
	bar:SetAlpha(alpha)
	if EM.BarArt and EM.BarArt.SyncAlpha then EM.BarArt.SyncAlpha(bar) end
end

-- One step toward each bar's target (elapsed: seconds since the last step; nil jumps straight there).
function BarFade.Step(elapsed)
	local any = false
	for bar in pairs(watched) do
		local target = BarFade.Target(bar)
		if target then
			any = true
			-- The frame's own alpha, not our last value: Hide (HideBars.lua) may have set it since.
			local now = bar:GetAlpha()
			if now ~= target then
				local step = elapsed and (elapsed / BarFade.FADE_TIME) or 1
				local nextAlpha = now < target and math.min(target, now + step) or math.max(target, now - step)
				SetBarAlpha(bar, nextAlpha)
				now = nextAlpha
			end
			UpdateMinimapIcons(bar, now, target)
		else
			watched[bar] = nil
			UpdateMinimapIcons(bar, 1, nil)
			if current[bar] then
				current[bar] = nil
				bar:SetAlpha(1)
				if EM.BarArt and EM.BarArt.SyncAlpha then EM.BarArt.SyncAlpha(bar) end
			end
		end
	end
	return any
end

local ticker = CreateFrame("Frame")
ticker:Hide()
local sinceCheck = 0
ticker:SetScript("OnUpdate", function(self, elapsed)
	sinceCheck = sinceCheck + elapsed
	if sinceCheck < BarFade.CHECK_EVERY then return end
	if not BarFade.Step(sinceCheck) then self:Hide() end
	sinceCheck = 0
end)
BarFade.ticker = ticker

-- Which bars to watch, from the active layout; snaps each straight to where it should be.
function BarFade.ApplyAll()
	if not EM.db then return end
	for _, frame in ipairs(BarFade.Frames()) do
		if BarFade.Get(frame) or current[frame] then watched[frame] = true end
	end
	BarFade.Step(nil)
	ticker:SetShown(next(watched) ~= nil)
end

EM:On("LAYOUT_APPLIED", BarFade.ApplyAll)
EM:On("ENTERING_WORLD", BarFade.ApplyAll)
local hookedManager
EM:On("DIALOG_READY", function()
	local manager = EditModeManagerFrame
	if manager and not hookedManager then
		hookedManager = true
		hooksecurefunc(manager, "EnterEditMode", BarFade.ApplyAll)
		hooksecurefunc(manager, "ExitEditMode", BarFade.ApplyAll)
	end
	BarFade.ApplyAll()
end)

-- Rows ---------------------------------------------------------------------------------------------

local function Change(field, value)
	local frame = Dialog:GetSystemFrame()
	if frame then
		Strata.Set(frame, field, value)
		BarFade.ApplyAll()
	end
end

Dialog:AddRow({
	label = L["Show on Mouseover"],
	tooltip = L["Faded until the mouse is over it."],
	shown = BarFade.Applies,
	blocked = function(frame)
		local _, isPreset = Strata.Active()
		if isPreset then return L["Copy this layout to change these settings."] end
		if Hidden(frame) then return L["Not while it's hidden."] end
	end,
	build = function(row)
		BarFade.checkbox = Dialog.AddCheckbox(row, function(checked)
			local frame = Dialog:GetSystemFrame()
			if not frame then return end
			-- Faded Opacity is kept with it: cleared together.
			if not checked then Strata.Set(frame, "fadedOpacity", nil) end
			Change("mouseover", checked and true or nil)
		end)
	end,
	update = function(_, frame)
		BarFade.checkbox:SetChecked((BarFade.Get(frame)))
		BarFade.checkbox:SetEnabled(Strata.CanEdit() and not Hidden(frame))
	end,
})

Dialog:AddRow({
	label = L["Faded Opacity"],
	tooltip = L["How visible it stays while faded: 0 to 100."],
	shown = function(frame) return BarFade.Applies(frame) and (BarFade.Get(frame)) end,
	build = function(row)
		BarFade.opacityBox = Dialog.AddBox(row, row.Label, nil, function(value)
			Change("fadedOpacity", BarFade.CleanOpacity(value))
		end)
	end,
	update = function(_, frame)
		local entry = Strata.Get(frame)
		Dialog.SetBox(BarFade.opacityBox, entry and entry.fadedOpacity or 0, Strata.CanEdit())
	end,
})
