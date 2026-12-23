-- Action Bar 1's look on any other action bar: its border, the dividers between buttons, and its button
-- slots (DESIGN.md §7.10; build step 6a). Saved per Edit Mode layout as { barArt = true } beside the
-- strata settings (Strata.lua's Get/Set).
--
-- Bar 1 draws these itself (DEV.md §6):
--   - border: the BorderArt texture, atlas UI-HUD-ActionBar-Frame, BACKGROUND -3, from (-6, 6) to (4, -5)
--     past the bar's corners, scaled with Icon Size (MainActionBar.xml:52-61; MainActionBar.lua:104-112);
--   - dividers: HorizontalDividerTemplate / VerticalDividerTemplate between shown buttons, only with one row
--     at the smallest padding (MainActionBar.lua:114-153);
--   - button slots: UpdateButtonArt's "bar art shown" look (Mainline/ActionButtonOverrides.lua:1-35).
--
-- Taint: an action bar is a ResizeLayoutFrame that sizes itself to every shown child and region unless
-- it carries ignoreInLayout (LayoutFrame.lua:33-42, 58-62). Blizzard reading a key we wrote would taint
-- the bar's layout, so our border and dividers are NOT on the bar: they sit in a frame of our own, parented
-- to UIParent and anchored to the bar, kept at the bar's strata, level, scale and visibility. The button
-- slots are Blizzard's own textures, changed with widget calls only (no Lua fields written), out of combat,
-- and put back by Blizzard's own UpdateButtonArt when the option is turned off.
local _, ns = ...
local EM = ns.EM
if not EM then return end -- XpieUI: Core too old (Core.lua)
local L = EM.L
local Dialog = EM.Dialog
local Strata = EM.Strata

local BarArt = {}
EM.BarArt = BarArt

-- Bar 1's border offsets past the bar's corners (MainActionBar.xml:56-57).
local BORDER = { left = -6, top = 6, right = 4, bottom = -5 }
local DIVIDER_OVERLAP = 5 -- each divider reaches this far into the next button (MainActionBar.lua:136, 141)

-- The bars this applies to: every action bar but Bar 1, which has its own.
function BarArt.Applies(frame)
	return Strata.IsBar(frame) and frame.systemIndex ~= 1
end

function BarArt.IsOn(bar)
	local entry = Strata.Get(bar)
	return entry ~= nil and entry.barArt == true
end

-- The bar's Icon Size, as Blizzard applies it: the scale of its button containers
-- (EditModeSystemTemplates.lua:1081-1101).
local function IconScale(bar)
	local button = bar.actionButtons and bar.actionButtons[1]
	local container = button and button.container
	return container and container:GetScale() or 1
end

-- Whether Blizzard would draw dividers on this bar if it were Bar 1 (MainActionBar.lua:126).
function BarArt.WantsDividers(numRows, padding, minPadding)
	return (numRows or 1) <= 1 and (padding or 0) <= (minPadding or 0)
end

-- Our art frames, one per bar: art.Border, art.dividers (a pool), art.bar.
local arts = {}

local function NewArt(bar)
	local art = CreateFrame("Frame", nil, UIParent)
	art.bar = bar
	art.Border = art:CreateTexture(nil, "BACKGROUND", nil, -3)
	art.Border:SetAtlas("UI-HUD-ActionBar-Frame")
	art.dividers = {}
	art:Hide()
	-- Visibility follows the bar (shown, hidden, faded by Blizzard's visibility settings).
	bar:HookScript("OnShow", function() BarArt.Update(bar) end)
	bar:HookScript("OnHide", function() BarArt.Update(bar) end)
	-- Icon Size, padding, rows, orientation and the number of buttons all end in the bar's Layout().
	hooksecurefunc(bar, "Layout", function() BarArt.Update(bar) end)
	arts[bar] = art
	return art
end

local function Divider(art, index, horizontal)
	local key = horizontal and "h" or "v"
	art.dividers[key] = art.dividers[key] or {}
	local list = art.dividers[key]
	if not list[index] then
		list[index] = CreateFrame("Frame", nil, art, horizontal and "HorizontalDividerTemplate" or "VerticalDividerTemplate")
	end
	return list[index]
end

local function HideDividers(art)
	for _, list in pairs(art.dividers) do
		for _, divider in ipairs(list) do divider:Hide() end
	end
end

-- Puts the dividers between the bar's shown buttons, as Bar 1's UpdateDividers does.
local function PlaceDividers(art, bar, iconScale)
	HideDividers(art)
	if not BarArt.WantsDividers(bar.numRows, bar.buttonPadding, bar.minButtonPadding) then
		return
	end
	local horizontal = bar.isHorizontal ~= false
	local count, wasShown = 0, false
	for _, button in ipairs(bar.actionButtons or {}) do
		if button:IsShown() then
			if wasShown then
				count = count + 1
				local divider = Divider(art, count, horizontal)
				-- Bar 1's dividers are in the bar's units, not scaled with Icon Size: undo our frame's.
				divider:SetScale(1 / iconScale)
				divider:ClearAllPoints()
				if horizontal then
					divider:SetPoint("TOP", button, "TOP", 0, 0)
					divider:SetPoint("BOTTOM", button, "BOTTOM", 0, 0)
					divider:SetPoint("RIGHT", button, "LEFT", DIVIDER_OVERLAP, 0)
				else
					divider:SetPoint("LEFT", button, "LEFT", 0, 0)
					divider:SetPoint("RIGHT", button, "RIGHT", 0, 0)
					divider:SetPoint("BOTTOM", button, "TOP", 0, -DIVIDER_OVERLAP)
				end
				divider:Show()
			end
			wasShown = true
		else
			wasShown = false
		end
	end
end

-- Bar 1's button look on one button (ActionButtonOverrides.lua:1-35, the "bar art shown" branch; small
-- buttons keep their 35 x 35 frame, ActionButton.lua:1838-1844).
local function SlotLook(button)
	if not button.SlotArt or not button.SlotBackground then
		return
	end
	local parent = button:GetParent()
	button.SlotArt:SetAtlas("ui-hud-actionbar-iconframe-slot")
	button.SlotArt:ClearAllPoints()
	button.SlotArt:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
	button.SlotArt:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
	button.SlotArt:Show()
	button.SlotBackground:Hide()
	-- Stance, Pet and Possess buttons are the small ones (30 x 30, SmallActionButtonTemplate).
	local small = button:GetWidth() < 40
	local w, h = small and 35 or 46, small and 35 or 45
	button:SetNormalAtlas("UI-HUD-ActionBar-IconFrame")
	button.NormalTexture:SetDrawLayer("OVERLAY")
	button.NormalTexture:SetSize(w, h)
	button:SetPushedAtlas("UI-HUD-ActionBar-IconFrame-Down")
	button.PushedTexture:SetDrawLayer("OVERLAY")
	button.PushedTexture:SetSize(w, h)
end

-- Which bars' buttons we have changed (so turning it off puts Blizzard's back, and only there).
local slotted = {}
local hookedButtons = {}

local function UpdateButtons(bar, on)
	-- Already as asked (Blizzard's own redraws are caught by the UpdateButtonArt hooks).
	if (on and slotted[bar]) or (not on and not slotted[bar]) then
		return
	end
	XpieUI:RunOutOfCombat(function()
		-- First, so our UpdateButtonArt hook doesn't put ours back while Blizzard's is restored.
		slotted[bar] = on or nil
		for _, button in ipairs(bar.actionButtons or {}) do
			if on then
				if not hookedButtons[button] and button.UpdateButtonArt then
					hookedButtons[button] = true
					-- Blizzard redoes a button's art on its own (Hide Bar Art, button changes): ours after.
					hooksecurefunc(button, "UpdateButtonArt", function(b)
						if slotted[b.bar or bar] then
							XpieUI:RunOutOfCombat(function() SlotLook(b) end)
						end
					end)
				end
				SlotLook(button)
			elseif button.UpdateButtonArt then
				button:UpdateButtonArt() -- Blizzard's own look back
			end
		end
	end, "editmode.barart." .. Strata.SystemKey(bar))
end

-- Shows, places and layers one bar's art as the active layout says.
function BarArt.Update(bar)
	local on = BarArt.Applies(bar) and BarArt.IsOn(bar)
	local art = arts[bar]
	if not on and not art then
		UpdateButtons(bar, false)
		return
	end
	art = art or NewArt(bar)
	UpdateButtons(bar, on)
	if not on or not bar:IsVisible() then
		art:Hide()
		return
	end
	local iconScale = IconScale(bar)
	-- Our frame's units match the bar's border: the bar's own scale times Icon Size.
	art:SetScale(bar:GetEffectiveScale() / UIParent:GetEffectiveScale() * iconScale)
	art:SetFrameStrata(bar:GetFrameStrata())
	art:SetFrameLevel(bar:GetFrameLevel())
	art:SetAlpha(bar:GetEffectiveAlpha() / UIParent:GetEffectiveAlpha())
	art.Border:ClearAllPoints()
	art.Border:SetPoint("TOPLEFT", bar, "TOPLEFT", BORDER.left, BORDER.top)
	art.Border:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", BORDER.right, BORDER.bottom)
	PlaceDividers(art, bar, iconScale)
	art:Show()
end

-- The bar's alpha changed (Show on Mouseover, BarFade.lua): our art fades with it.
function BarArt.SyncAlpha(bar)
	local art = arts[bar]
	if art and art:IsShown() then
		art:SetAlpha(bar:GetEffectiveAlpha() / UIParent:GetEffectiveAlpha())
	end
end

function BarArt.UpdateAll(bars)
	for _, bar in ipairs(bars or Strata.Bars()) do
		BarArt.Update(bar)
	end
end

-- After every apply of the active layout's bar settings (login, layout switch, a change, Blizzard's
-- strata reset): Strata.lua fires this.
EM:On("LAYOUT_APPLIED", function(_, bars) BarArt.UpdateAll(bars) end)

-- The row: a checkbox, like Edit Mode's own checkbox rows.
Dialog:AddRow({
	label = L["Show Bar Art"],
	shown = BarArt.Applies,
	blocked = function()
		local _, isPreset = Strata.Active()
		return isPreset and L["Copy this layout to change these settings."] or nil
	end,
	build = function(row)
		BarArt.checkbox = Dialog.AddCheckbox(row, function(checked)
			local frame = Dialog:GetSystemFrame()
			if frame then Strata.Set(frame, "barArt", checked and true or nil) end
		end)
	end,
	update = function(_, frame)
		BarArt.checkbox:SetChecked(BarArt.IsOn(frame))
		BarArt.checkbox:SetEnabled(Strata.CanEdit())
	end,
})
