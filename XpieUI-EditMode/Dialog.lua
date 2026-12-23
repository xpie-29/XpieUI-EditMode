-- Our rows at the bottom of Edit Mode's own settings dialog (EditModeSystemSettingsDialog), for whichever
-- frame is selected (DESIGN.md §7.3): where it sits, in screen pixels (Anchor, Position), and moving it
-- (typed X/Y, Nudge, Center; Position.lua does the moving, through Edit Mode's own path).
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
local ROWS = 4
local NUDGE_SHIFT = 10 -- Shift-click, as Shift does for Blizzard's arrow keys
-- Blizzard's slider steppers (MinimalSlider.lua, STEPPER_DISABLED_ALPHA).
local DISABLED_ALPHA = STEPPER_DISABLED_ALPHA or 0.5
local CLICK_SOUND = SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON

local function ShowTooltip(owner, text, inCombat)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(text, 1, 1, 1, 1, true)
	if inCombat then
		local red = RED_FONT_COLOR
		GameTooltip:AddLine(ERR_NOT_IN_COMBAT, red and red.r or 1, red and red.g or 0.1, red and red.b or 0.1, true)
	end
	GameTooltip:Show()
end

-- A row: a label in Blizzard's label column, like Edit Mode's own settings, `index` rows down. Hovering
-- it shows `tooltip`, and in combat why its controls are off. Hover only: clicks fall through, so the
-- dialog can still be dragged by the row.
local function MakeRow(parent, index, label, tooltip)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(WIDTH, ROW_HEIGHT)
	row:SetPoint("TOPLEFT", 0, -(DIVIDER_HEIGHT + (index - 1) * (ROW_HEIGHT + ROW_SPACING)))
	row.Label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
	row.Label:SetSize(LABEL_WIDTH, ROW_HEIGHT)
	row.Label:SetPoint("LEFT")
	row.Label:SetJustifyH("LEFT")
	row.Label:SetText(label)
	row:SetMouseMotionEnabled(true)
	row:SetScript("OnEnter", function(self)
		local inCombat = index > 1 and Dialog:InCombat()
		if tooltip then
			ShowTooltip(self, tooltip, inCombat)
		elseif inCombat then
			ShowTooltip(self, ERR_NOT_IN_COMBAT)
		end
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
	return row
end

-- A read-only value beside the label.
local function AddValue(row)
	row.Value = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
	row.Value:SetSize(WIDTH - LABEL_WIDTH - GAP, ROW_HEIGHT)
	row.Value:SetPoint("LEFT", row.Label, "RIGHT", GAP, 0)
	row.Value:SetJustifyH("LEFT")
	row.Value:SetWordWrap(false)
end

-- "X [   ]": a number box in Blizzard's InputBoxTemplate. Enter moves the frame on that axis only.
local function AddBox(row, after, axis)
	local label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
	label:SetPoint("LEFT", after, "RIGHT", after == row.Label and GAP or 14, 0)
	label:SetText(axis == "x" and L["X"] or L["Y"])
	local box = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
	box:SetSize(64, 20)
	box:SetPoint("LEFT", label, "RIGHT", 10, 0) -- InputBoxTemplate's left art sits outside the box
	box:SetAutoFocus(false)
	box:SetMaxLetters(7)
	box:SetScript("OnEnterPressed", function(self)
		local value = tonumber(self:GetText())
		self:ClearFocus()
		if value then
			Dialog:MoveAxis(axis, value)
		end
		Dialog:Refresh()
	end)
	box:HookScript("OnEditFocusLost", function() Dialog:Refresh() end)
	return box
end

-- One of Blizzard's slider stepper arrows (MinimalSlider.xml:43-64), turned to face `direction`.
local function AddArrow(row, after, direction, dx, dy)
	local button = CreateFrame("Button", nil, row)
	local vertical = direction == "up" or direction == "down"
	button:SetSize(vertical and 19 or 11, vertical and 11 or 19)
	button:SetPoint("LEFT", after, "RIGHT", after == row.Label and GAP + 4 or 12, 0)
	local art = button:CreateTexture(nil, "BACKGROUND")
	art:SetAtlas(direction == "left" and "Minimal_SliderBar_Button_Left" or "Minimal_SliderBar_Button_Right", true)
	art:SetPoint("CENTER")
	if vertical then
		art:SetRotation(direction == "up" and math.pi / 2 or -math.pi / 2)
	end
	button:SetScript("OnClick", function()
		local step = IsShiftKeyDown() and NUDGE_SHIFT or 1
		if CLICK_SOUND then PlaySound(CLICK_SOUND) end
		Dialog:Nudge(dx * step, dy * step)
	end)
	return button
end

local function AddButton(row, after, text, horizontal, vertical)
	local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	button:SetSize(72, 22)
	button:SetPoint("LEFT", after, "RIGHT", after == row.Label and GAP or 4, 0)
	button:SetText(text)
	button:SetScript("OnClick", function() Dialog:Center(horizontal, vertical) end)
	return button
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

	self.anchorRow = MakeRow(frame, 1, L["Anchor"])
	AddValue(self.anchorRow)

	local position = MakeRow(frame, 2, L["Position"], L["Screen pixels from the frame's anchor"])
	self.xBox = AddBox(position, position.Label, "x")
	self.yBox = AddBox(position, self.xBox, "y")
	self.xBox:SetScript("OnTabPressed", function() self.yBox:SetFocus() end)
	self.yBox:SetScript("OnTabPressed", function() self.xBox:SetFocus() end)
	self.positionRow = position

	local nudge = MakeRow(frame, 3, L["Nudge"])
	local left = AddArrow(nudge, nudge.Label, "left", -1, 0)
	local up = AddArrow(nudge, left, "up", 0, 1)
	local down = AddArrow(nudge, up, "down", 0, -1)
	local right = AddArrow(nudge, down, "right", 1, 0)
	self.arrows = { left = left, up = up, down = down, right = right }
	self.nudgeRow = nudge

	local center = MakeRow(frame, 4, L["Center"])
	local across = AddButton(center, center.Label, L["Horizontal"], true, false)
	local upDown = AddButton(center, across, L["Vertical"], false, true)
	local both = AddButton(center, upDown, L["Both"], true, true)
	self.centerButtons = { horizontal = across, vertical = upDown, both = both }
	self.centerRow = center

	frame:SetSize(WIDTH, DIVIDER_HEIGHT + ROWS * ROW_HEIGHT + (ROWS - 1) * ROW_SPACING)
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

-- The selected frame, if it may be moved now (never in combat; Position.lua checks too).
function Dialog:GetMovableFrame()
	if not self:InCombat() then
		return self:GetSystemFrame()
	end
end

-- In combat, or about to be: InCombatLockdown is still false while PLAYER_REGEN_DISABLED runs.
function Dialog:InCombat()
	return self.combat or InCombatLockdown()
end

-- Moves the selected frame (Position.lua refuses in combat). Our rows refresh from Blizzard's own
-- UpdateDialog, which the move runs.
function Dialog:Nudge(dx, dy)
	local systemFrame = self:GetMovableFrame()
	if systemFrame then Position.Nudge(systemFrame, dx, dy) end
end

function Dialog:MoveAxis(axis, value)
	local systemFrame = self:GetMovableFrame()
	if not systemFrame then return end
	if axis == "x" then
		Position.SetXY(systemFrame, value, nil)
	else
		Position.SetXY(systemFrame, nil, value)
	end
end

function Dialog:Center(horizontal, vertical)
	local systemFrame = self:GetMovableFrame()
	if systemFrame then Position.Center(systemFrame, horizontal, vertical) end
end

local function SetArrowEnabled(button, enabled)
	button:SetEnabled(enabled)
	button:SetAlpha(enabled and 1 or DISABLED_ALPHA)
	button:DesaturateHierarchy(enabled and 0 or 1)
end

local function SetBox(box, value, enabled)
	if not box:HasFocus() then
		box:SetText(value and tostring(value) or "")
		box:SetCursorPosition(0)
	end
	box:SetEnabled(enabled)
end

function Dialog:Refresh()
	if not self.frame then
		return
	end
	local systemFrame = self:GetSystemFrame()
	local where = systemFrame and Position.Read(systemFrame)
	-- Not Position.CanMove: Blizzard attaches the dialog before it marks the frame selected
	-- (SelectSystem, EditModeSystemTemplates.lua:852-860), so CanBeMoved is still false on this first
	-- refresh. The frame in the dialog is the selected one; only a lock stops it. Each move checks
	-- CanBeMoved itself when it runs.
	local canMove = where and not self:InCombat() and not systemFrame.isLocked or false
	if where then
		self.anchorRow.Value:SetText(L["%s, %s"]:format(where.anchor, where.point))
	else
		self.anchorRow.Value:SetText("")
	end
	SetBox(self.xBox, where and where.x, canMove)
	SetBox(self.yBox, where and where.y, canMove)
	if not canMove then
		self.xBox:ClearFocus()
		self.yBox:ClearFocus()
	end
	for _, arrow in pairs(self.arrows) do
		SetArrowEnabled(arrow, canMove)
	end
	for _, button in pairs(self.centerButtons) do
		button:SetEnabled(canMove)
	end
end

function EM:PLAYER_REGEN_DISABLED()
	Dialog.combat = true
	Dialog:Refresh()
end

function EM:PLAYER_REGEN_ENABLED()
	Dialog.combat = false
	Dialog:Refresh()
end
EM:RegisterEvent("PLAYER_REGEN_DISABLED")
EM:RegisterEvent("PLAYER_REGEN_ENABLED")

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
