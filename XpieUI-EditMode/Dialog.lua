-- Our rows at the bottom of Edit Mode's own settings dialog (EditModeSystemSettingsDialog), for whichever
-- frame is selected (DESIGN.md §7.3). Step 1: where the frame sits, in screen pixels.
--
-- Taint first (DEV.md §1, "Verdict"):
--   - One container of our own, parented to the dialog and anchored under its Buttons. It isn't a layout
--     frame and carries none of the keys Blizzard's Layout() reads (layoutIndex, ignoreInLayout, ...).
--     Blizzard's ResizeLayoutFrame measures every shown child, so the dialog grows to fit us by itself.
--   - It is shown, at its final size, from the start (invisible while the dialog is hidden), so the
--     dialog's first Layout() already counts it.
--   - Post-hooks only (hooksecurefunc on the dialog, HookScript). We read attachedToSystem and call
--     getters; we never call the dialog's methods or write to it, the system frames or their data.
--   - Plain visual pieces (font objects, a texture), never the EditModeSetting*Template rows, whose
--     handlers write into the active layout.
local _, ns = ...
local EM = ns.EM
if not EM then return end -- XpieUI: Core too old (Core.lua)
local L = EM.L
local Position = EM.Position

local Dialog = {}
EM.Dialog = Dialog

-- Sizes from Blizzard's dialog (EditModeDialogs.xml:247-252, 311-316; EditModeTemplates.xml:109-125).
local WIDTH = 330 -- the dialog's extra buttons
local DIVIDER_HEIGHT = 16
local ROW_HEIGHT = 32
local ROW_SPACING = 2 -- the dialog's Settings and Buttons spacing
local LABEL_WIDTH = 100 -- the label column of Blizzard's own rows
local GAP = 5 -- between label and control in Blizzard's own rows

-- A row: a label in Blizzard's label column and a value beside it, like Edit Mode's own settings.
-- `top`: its distance from the top of our container.
local function MakeRow(parent, top, label, tooltip)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(WIDTH, ROW_HEIGHT)
	row:SetPoint("TOPLEFT", 0, -top)
	row.Label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
	row.Label:SetSize(LABEL_WIDTH, ROW_HEIGHT)
	row.Label:SetPoint("LEFT")
	row.Label:SetJustifyH("LEFT")
	row.Label:SetText(label)
	row.Value = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
	row.Value:SetSize(WIDTH - LABEL_WIDTH - GAP, ROW_HEIGHT)
	row.Value:SetPoint("LEFT", row.Label, "RIGHT", GAP, 0)
	row.Value:SetJustifyH("LEFT")
	row.Value:SetWordWrap(false)
	if tooltip then
		-- Hover only: clicks fall through, so the dialog can still be dragged by this row.
		row:SetMouseMotionEnabled(true)
		row:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(tooltip, 1, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", GameTooltip_Hide)
	end
	return row
end

function Dialog:Build(dialog)
	if self.frame then
		return
	end
	local frame = CreateFrame("Frame", nil, dialog)
	frame:SetPoint("TOPLEFT", dialog.Buttons, "BOTTOMLEFT", 0, -ROW_SPACING)
	-- The same divider Blizzard puts between its settings and its buttons.
	local divider = frame:CreateTexture(nil, "ARTWORK")
	divider:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-OnlineDivider")
	divider:SetSize(WIDTH, DIVIDER_HEIGHT)
	divider:SetPoint("TOPLEFT")
	self.anchorRow = MakeRow(frame, DIVIDER_HEIGHT, L["Anchor"])
	self.positionRow = MakeRow(frame, DIVIDER_HEIGHT + ROW_HEIGHT + ROW_SPACING, L["Position"],
		L["Screen pixels from the frame's anchor"])
	frame:SetSize(WIDTH, DIVIDER_HEIGHT + 2 * ROW_HEIGHT + ROW_SPACING)
	frame:Show()
	self.frame, self.dialog = frame, dialog

	hooksecurefunc(dialog, "AttachToSystemFrame", function() Dialog:Refresh() end)
	hooksecurefunc(dialog, "UpdateDialog", function(d, systemFrame)
		if systemFrame == d.attachedToSystem then
			Dialog:Refresh()
		end
	end)
	dialog:HookScript("OnHide", function() Dialog:Refresh() end)
	self:Refresh()
end

-- The selected frame (nil when the dialog is closed): Blizzard's own field, read only.
function Dialog:GetSystemFrame()
	local dialog = self.dialog
	if dialog and dialog:IsShown() then
		return dialog.attachedToSystem
	end
end

function Dialog:Refresh()
	if not self.frame then
		return
	end
	local systemFrame = self:GetSystemFrame()
	local where = systemFrame and Position.Read(systemFrame)
	if where then
		self.anchorRow.Value:SetText(L["%s, %s"]:format(where.anchor, where.point))
		self.positionRow.Value:SetText(L["X %d   Y %d"]:format(where.x, where.y))
	else
		self.anchorRow.Value:SetText("")
		self.positionRow.Value:SetText("")
	end
end

-- Blizzard_EditMode loads before any addon, so the dialog is normally here already. If it ever loads
-- later, build when it does.
if EditModeSystemSettingsDialog then
	Dialog:Build(EditModeSystemSettingsDialog)
else
	EM:On("ADDON_LOADED", function(_, name)
		if name == "Blizzard_EditMode" and EditModeSystemSettingsDialog then
			Dialog:Build(EditModeSystemSettingsDialog)
		end
	end)
end
