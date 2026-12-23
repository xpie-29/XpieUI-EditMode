-- Fade the settings dialog while a frame is dragged in Edit Mode, so what's under it shows (DESIGN.md §8.14;
-- a player's request on Blizzard's forums). Only the dialog's transparency changes: it's never hidden or
-- moved. Account-wide, on by default: XpieUI_EditModeDB.fadeDialog. The checkbox is on our Options page
-- (Options.lua; Xpie: Edit Mode's main window has no free room).
--
-- A drag starts and ends in EditModeSystemMixin:OnDragStart / OnDragStop, which call
-- EditModeManagerFrame:SetSnapPreviewFrame(self) and :ClearSnapPreviewFrame(), and nothing else calls
-- those (EditModeSystemTemplates.lua:894-914; EditModeManager.lua:1103-1110). OnDragStop also runs when a
-- dragged frame is deselected (EditModeSystemTemplates.lua:840-842). So we post-hook those two manager
-- methods: one place for every frame. Blizzard never sets the dialog's alpha (EditModeDialogs.lua), so
-- the value is ours; our rows are its children and fade with it.
local _, ns = ...
local EM = ns.EM
if not EM then return end -- XpieUI: Core too old (Core.lua)

local DialogFade = {}
EM.DialogFade = DialogFade

DialogFade.FADED = 0 -- the dialog's alpha while dragging
DialogFade.FADE_TIME = 0.15

function DialogFade.IsOn()
	return EM.db == nil or EM.db.fadeDialog ~= false
end

function DialogFade.SetOn(on)
	if not EM.db or not EM.dbWritable then return end
	EM.db.fadeDialog = on and true or false
	if not on then DialogFade.Stop() end
end

local function Dialog()
	return EditModeSystemSettingsDialog
end

-- Our own frame steps the dialog's alpha toward the target.
local target, touched = 1, false
local stepper = CreateFrame("Frame")
stepper:Hide()
DialogFade.stepper = stepper

function DialogFade.Step(elapsed)
	local dialog = Dialog()
	if not dialog then return false end
	local now = dialog:GetAlpha()
	if now == target then return false end
	local step = elapsed and (elapsed / DialogFade.FADE_TIME) or 1
	local nextAlpha = now < target and math.min(target, now + step) or math.max(target, now - step)
	dialog:SetAlpha(nextAlpha)
	return nextAlpha ~= target
end

stepper:SetScript("OnUpdate", function(self, elapsed)
	if not DialogFade.Step(elapsed) then self:Hide() end
end)

function DialogFade.Start()
	if not DialogFade.IsOn() or not Dialog() then return end
	target, touched = DialogFade.FADED, true
	stepper:Show()
end

-- Back to fully shown (only if we faded it).
function DialogFade.Stop()
	local dialog = Dialog()
	if not touched or not dialog then return end
	touched, target = false, 1
	if dialog:IsShown() then
		stepper:Show()
	else
		-- Hidden meanwhile: straight back, so it opens fully shown next time.
		dialog:SetAlpha(1)
		stepper:Hide()
	end
end

local hooked
local function Hook()
	local manager = EditModeManagerFrame
	if hooked or not manager or not manager.SetSnapPreviewFrame then return end
	hooked = true
	hooksecurefunc(manager, "SetSnapPreviewFrame", DialogFade.Start)
	hooksecurefunc(manager, "ClearSnapPreviewFrame", DialogFade.Stop)
	-- Leaving Edit Mode mid-drag: the dialog comes back fully shown next time.
	if manager.ExitEditMode then hooksecurefunc(manager, "ExitEditMode", DialogFade.Stop) end
end

EM:On("DIALOG_READY", Hook)
EM:On("ADDON_LOADED", function(_, name)
	if name == "Blizzard_EditMode" then Hook() end
end)
