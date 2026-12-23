-- Hide the Micro Menu, the Bag Bar or the Minimap, per Edit Mode layout (DESIGN.md §7.12b; build step 4c). Saved in the
-- Strata-style entry as { hidden = true }.
--
-- What we hide is the Edit Mode system frame: MicroMenuContainer (Blizzard_MicroMenu/Mainline/
-- MicroMenuContainer.xml:11) and BagsBar (Blizzard_MainMenuBarBagButtons/Mainline/MainMenuBarBagButtons.xml:12).
-- On vehicle and pet battle bars Blizzard moves MicroMenu out of its container and back
-- (MicroMenuMixin:ResetMicroMenuPosition, Shared/MicroMenuContainer.lua:282-290), so it still shows there.
--
-- While Edit Mode is open a hidden one shows faded, so it can be selected and its box unticked. Blizzard
-- shows or hides these on its own (gamepad mode, MainActionBar.lua:40-50): a hidden one is hidden again
-- from its OnShow, and only frames we hid are ever shown again by us. If Blizzard ever makes one protected,
-- the change waits until combat ends (XpieUI:RunOutOfCombat).
local _, ns = ...
local EM = ns.EM
if not EM then return end -- XpieUI: Core too old (Core.lua)
local L = EM.L
local Dialog = EM.Dialog
local Strata = EM.Strata

local HideBars = {}
EM.HideBars = HideBars

HideBars.FADED = 0.5 -- how a hidden one looks while Edit Mode is open

-- The systems this applies to, and each row's label.
function HideBars.Systems()
	local systems = Enum and Enum.EditModeSystem
	if not systems then return {} end
	return {
		{ system = systems.MicroMenu, frame = "MicroMenuContainer", label = L["Hide Micro Menu"] },
		{ system = systems.Bags, frame = "BagsBar", label = L["Hide Bag Bar"] },
		-- MinimapCluster (Blizzard_Minimap/Mainline/Minimap.xml:3): only the new player tutorial shows or
		-- hides it (Blizzard_TutorialTutorials.lua:687-709), and our OnShow hook covers that.
		{ system = systems.Minimap, frame = "MinimapCluster", label = L["Hide Minimap"] },
	}
end

local function FrameFor(entry)
	local frame = _G[entry.frame]
	return frame and frame.system == entry.system and frame or nil
end

function HideBars.IsHidden(frame)
	local entry = Strata.Get(frame)
	return entry ~= nil and entry.hidden == true
end

local function EditModeOpen()
	local manager = EditModeManagerFrame
	return manager ~= nil and manager.editModeActive == true
end

-- Applying -----------------------------------------------------------------------------------------

local hiddenByUs, fadedByUs, hooked = {}, {}, {}

local function Run(frame, fn)
	if InCombatLockdown() and frame:IsProtected() then
		XpieUI:RunOutOfCombat(fn, "editmode.hide." .. Strata.SystemKey(frame))
	else
		fn()
	end
end

local function Hook(frame)
	if hooked[frame] then return end
	hooked[frame] = true
	frame:HookScript("OnShow", function(self)
		if hiddenByUs[self] and not EditModeOpen() then
			Run(self, function() if hiddenByUs[self] and not EditModeOpen() then self:Hide() end end)
		end
	end)
end

function HideBars.Apply(frame)
	local hide = HideBars.IsHidden(frame)
	local open = EditModeOpen()
	Run(frame, function()
		if hide and not open then
			Hook(frame)
			hiddenByUs[frame] = true
			if fadedByUs[frame] then frame:SetAlpha(1); fadedByUs[frame] = nil end
			frame:Hide()
		elseif hide and open then
			-- Selectable in Edit Mode, and plainly the one that's hidden.
			Hook(frame)
			if hiddenByUs[frame] then frame:Show() end
			hiddenByUs[frame] = true
			frame:SetAlpha(HideBars.FADED)
			fadedByUs[frame] = true
		elseif hiddenByUs[frame] then
			hiddenByUs[frame] = nil
			if fadedByUs[frame] then frame:SetAlpha(1); fadedByUs[frame] = nil end
			frame:Show()
		end
	end)
end

function HideBars.ApplyAll()
	if not EM.db then return end
	for _, entry in ipairs(HideBars.Systems()) do
		local frame = FrameFor(entry)
		if frame then HideBars.Apply(frame) end
	end
end

-- After every layout load, switch or change (Strata.lua), and on entering and leaving Edit Mode.
EM:On("LAYOUT_APPLIED", HideBars.ApplyAll)
EM:On("ENTERING_WORLD", HideBars.ApplyAll)
local hookedManager
local function HookManager()
	local manager = EditModeManagerFrame
	if hookedManager or not manager then return end
	hookedManager = true
	hooksecurefunc(manager, "EnterEditMode", HideBars.ApplyAll)
	hooksecurefunc(manager, "ExitEditMode", HideBars.ApplyAll)
end
EM:On("DIALOG_READY", function() HookManager(); HideBars.ApplyAll() end)

-- Rows ---------------------------------------------------------------------------------------------

for _, entry in ipairs(HideBars.Systems()) do
	Dialog:AddRow({
		label = entry.label,
		shown = function(frame) return frame ~= nil and frame.system == entry.system end,
		blocked = function()
			local _, isPreset = Strata.Active()
			return isPreset and L["Copy this layout to change these settings."] or nil
		end,
		build = function(r)
			r.check = Dialog.AddCheckbox(r, function(checked)
				local frame = Dialog:GetSystemFrame()
				if frame then
					Strata.Set(frame, "hidden", checked and true or nil)
					HideBars.Apply(frame)
				end
			end)
		end,
		update = function(r, frame)
			r.check:SetChecked(HideBars.IsHidden(frame))
			r.check:SetEnabled(Strata.CanEdit())
		end,
	})
end
