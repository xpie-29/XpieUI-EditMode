-- Our rows at the bottom of Edit Mode's own settings dialog (EditModeSystemSettingsDialog), for whichever
-- frame is selected (DESIGN.md §7.3): where it sits, in screen pixels (Anchor, Position), and moving it
-- (typed X/Y, Nudge, Center; Position.lua does the moving, through Edit Mode's own path). Other files add
-- rows of their own with Dialog:AddRow (Strata.lua: the action bars' strata and level).
--
-- Rows that don't apply to the selected frame are hidden, and the rest close up. When our height changes
-- after Blizzard's Layout() has run, we resize the dialog by the difference (SetHeight, a C-side size
-- call with no Lua fields written; DEV.md §1, "Timing"), so Blizzard's next Layout() gives the same size.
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
local CONTROL_WIDTH = WIDTH - LABEL_WIDTH - GAP
local NUDGE_SHIFT = 10 -- Shift-click, as Shift does for Blizzard's arrow keys
-- Blizzard's slider steppers (MinimalSlider.lua, STEPPER_DISABLED_ALPHA).
local DISABLED_ALPHA = STEPPER_DISABLED_ALPHA or 0.5
local CLICK_SOUND = SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON
Dialog.CONTROL_WIDTH = CONTROL_WIDTH

-- Row specs, in display order (Dialog:AddRow), and the rows built from them.
Dialog.specs = {}
Dialog.rows = {}

local function ShowTooltip(owner, text, extra)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if text then
		GameTooltip:SetText(text, 1, 1, 1, 1, true)
	end
	if extra then
		local red = RED_FONT_COLOR
		local r, g, b = red and red.r or 1, red and red.g or 0.1, red and red.b or 0.1
		-- The two differ: SetText(text, r, g, b, alpha, wrap), AddLine(text, r, g, b, wrap).
		if text then
			GameTooltip:AddLine(extra, r, g, b, true)
		else
			GameTooltip:SetText(extra, r, g, b, 1, true)
		end
	end
	GameTooltip:Show()
end

-- Adds a row, shown under the ones before it. spec:
--   label            the text in Blizzard's label column
--   tooltip          shown on hover over the row (hover only: clicks fall through to the dialog)
--   build(row)       adds the row's controls (helpers below), once, when the dialog is first there
--   shown(frame)     whether the row applies to the selected Edit Mode frame (default: always)
--   update(row, frame)  refreshes it; frame is nil when nothing is selected
--   blocked(frame)   why its controls are off right now, for the tooltip (nil if they aren't)
--   last             stays below every row added after it (a note under a group of rows)
-- Rows must be added before the dialog is built (when this addon's files load).
function Dialog:AddRow(spec)
	local at = #self.specs + 1
	if not spec.last then
		while at > 1 and self.specs[at - 1].last do at = at - 1 end
	end
	table.insert(self.specs, at, spec)
	if self.frame then
		self:BuildRow(spec)
		self:Refresh()
	end
end

function Dialog:BuildRow(spec)
	local row = CreateFrame("Frame", nil, self.frame)
	row:SetSize(WIDTH, ROW_HEIGHT)
	row.spec = spec
	row.Label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
	row.Label:SetSize(LABEL_WIDTH, ROW_HEIGHT)
	row.Label:SetPoint("LEFT")
	row.Label:SetJustifyH("LEFT")
	row.Label:SetText(spec.label or "")
	row:SetMouseMotionEnabled(true)
	row:SetScript("OnEnter", function(r)
		local blocked = spec.blocked and spec.blocked(Dialog:GetSystemFrame())
		if spec.tooltip or blocked then
			ShowTooltip(r, spec.tooltip, blocked)
		end
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
	if spec.build then
		spec.build(row)
	end
	self.rows[#self.rows + 1] = row
	return row
end

-- Controls for rows ---------------------------------------------------------------------------------

-- A read-only value beside the label (row.Value).
function Dialog.AddValue(row)
	row.Value = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
	row.Value:SetSize(CONTROL_WIDTH, ROW_HEIGHT)
	row.Value:SetPoint("LEFT", row.Label, "RIGHT", GAP, 0)
	row.Value:SetJustifyH("LEFT")
	row.Value:SetWordWrap(false)
	return row.Value
end

-- A number box in Blizzard's InputBoxTemplate after `after`, with an optional short label before it
-- ("X"). Enter calls onEnter(number) if the text is a number; the row refreshes either way.
-- onEnter(number); with allowEmpty, an emptied box calls onEnter(nil).
function Dialog.AddBox(row, after, label, onEnter, allowEmpty)
	local anchor = after
	if label then
		local text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
		text:SetPoint("LEFT", after, "RIGHT", after == row.Label and GAP or 14, 0)
		text:SetText(label)
		anchor = text
	end
	local box = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
	box:SetSize(64, 20)
	-- InputBoxTemplate's left art sits outside the box.
	box:SetPoint("LEFT", anchor, "RIGHT", (label or anchor ~= row.Label) and 10 or GAP + 6, 0)
	box:SetAutoFocus(false)
	box:SetMaxLetters(7)
	box:SetScript("OnEnterPressed", function(self)
		local text = self:GetText()
		local value = tonumber(text)
		self:ClearFocus()
		if value then
			onEnter(value)
		elseif allowEmpty and text:match("^%s*$") then
			onEnter(nil)
		end
		Dialog:Refresh()
	end)
	box:HookScript("OnEditFocusLost", function() Dialog:Refresh() end)
	return box
end

-- Shows `value` in a box (unless the player is typing in it) and turns it on or off.
function Dialog.SetBox(box, value, enabled)
	if not box:HasFocus() then
		box:SetText(value and tostring(value) or "")
		box:SetCursorPosition(0)
	end
	box:SetEnabled(enabled)
	if not enabled then
		box:ClearFocus()
	end
end

-- One of Blizzard's slider stepper arrows (MinimalSlider.xml:43-64), turned to face `direction`.
function Dialog.AddArrow(row, after, direction, onClick)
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
		if CLICK_SOUND then PlaySound(CLICK_SOUND) end
		onClick()
	end)
	return button
end

function Dialog.SetArrowEnabled(button, enabled)
	button:SetEnabled(enabled)
	button:SetAlpha(enabled and 1 or DISABLED_ALPHA)
	button:DesaturateHierarchy(enabled and 0 or 1)
end

-- A checkbox at the start of the row with the row's label beside it, as Edit Mode's own checkbox rows
-- are laid out (EditModeTemplates.xml:134-170). onClick(checked).
function Dialog.AddCheckbox(row, onClick)
	local box = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
	box:SetSize(32, 32)
	box:SetPoint("LEFT", -5, 0)
	row.Label:ClearAllPoints()
	row.Label:SetPoint("LEFT", box, "RIGHT", 5, 0)
	row.Label:SetWidth(300)
	box:SetScript("OnClick", function(self)
		if CLICK_SOUND then PlaySound(CLICK_SOUND) end
		onClick(self:GetChecked())
		Dialog:Refresh()
	end)
	return box
end

-- A button in Blizzard's UIPanelButtonTemplate.
function Dialog.AddButton(row, after, text, width, onClick)
	local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	button:SetSize(width, 22)
	button:SetPoint("LEFT", after, "RIGHT", after == row.Label and GAP or 4, 0)
	button:SetText(text)
	button:SetScript("OnClick", function() onClick() end)
	return button
end

-- A dropdown in Blizzard's WowStyle1DropdownTemplate (the one inside Edit Mode's own dropdown rows,
-- EditModeTemplates.xml:96), with one radio entry per choice: choices = { { value, text }, ... }.
-- get() gives the chosen value; set(value) is called when the player picks one.
function Dialog.AddDropdown(row, choices, get, set)
	local dropdown = CreateFrame("DropdownButton", nil, row, "WowStyle1DropdownTemplate")
	dropdown:SetWidth(CONTROL_WIDTH - 5)
	dropdown:SetPoint("LEFT", row.Label, "RIGHT", GAP, 0)
	dropdown:SetupMenu(function(_, root)
		for _, choice in ipairs(choices) do
			root:CreateRadio(choice[2], function() return get() == choice[1] end, function()
				set(choice[1])
				Dialog:Refresh()
			end)
		end
	end)
	return dropdown
end

-- Our container ---------------------------------------------------------------------------------------

function Dialog:Build(dialog)
	if self.frame then
		return
	end
	local frame = CreateFrame("Frame", nil, dialog)
	frame:SetPoint("TOPLEFT", dialog.Buttons, "BOTTOMLEFT", 0, -ROW_SPACING)
	frame:SetWidth(WIDTH)
	-- The same divider Blizzard puts between its settings and its buttons.
	local divider = frame:CreateTexture(nil, "ARTWORK")
	divider:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-OnlineDivider")
	divider:SetSize(WIDTH, DIVIDER_HEIGHT)
	divider:SetPoint("TOPLEFT")
	frame:Show()
	self.frame, self.dialog = frame, dialog
	for _, spec in ipairs(self.specs) do
		self:BuildRow(spec)
	end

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

-- In combat, or about to be: InCombatLockdown is still false while PLAYER_REGEN_DISABLED runs.
function Dialog:InCombat()
	return self.combat or InCombatLockdown()
end

-- Our height. While the dialog is open, it grows or shrinks with us (see the top of this file).
function Dialog:SetHeight(height)
	local old = self.height
	self.height = height
	self.frame:SetHeight(height)
	if old and old ~= height and self.dialog:IsShown() then
		self.dialog:SetHeight(self.dialog:GetHeight() + height - old)
	end
end

function Dialog:Refresh()
	if not self.frame then
		return
	end
	local systemFrame = self:GetSystemFrame()
	local top = DIVIDER_HEIGHT
	for _, row in ipairs(self.rows) do
		local spec = row.spec
		-- With nothing selected only the rows for every frame stay (blank), so the dialog's next first
		-- Layout() measures the common case.
		local shown = not spec.shown or (systemFrame ~= nil and spec.shown(systemFrame) and true or false)
		row:SetShown(shown)
		if shown then
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -top)
			top = top + ROW_HEIGHT + ROW_SPACING
			if spec.update then
				spec.update(row, systemFrame)
			end
		end
	end
	self:SetHeight(top - ROW_SPACING)
end

-- Built once our saved data is ready (every file has added its rows by then), or when Blizzard_EditMode
-- loads, if that is ever later.
local function TryBuild()
	if EditModeSystemSettingsDialog then
		Dialog:Build(EditModeSystemSettingsDialog)
		EM:Fire("DIALOG_READY")
	end
end
EM:On("DB_READY", TryBuild)
EM:On("ADDON_LOADED", function(_, name)
	if name == "Blizzard_EditMode" then
		TryBuild()
	end
end)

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

-- Position rows (every frame) ----------------------------------------------------------------------

-- The selected frame, if it may be moved now (never in combat; Position.lua checks too).
function Dialog:GetMovableFrame()
	if not self:InCombat() then
		return self:GetSystemFrame()
	end
end

-- Whether our move controls are on for `systemFrame`. Not Position.CanMove: Blizzard attaches the dialog
-- before it marks the frame selected (SelectSystem, EditModeSystemTemplates.lua:852-860), so CanBeMoved
-- is still false on the first refresh. The frame in the dialog is the selected one; only a lock stops
-- it. Each move checks CanBeMoved itself when it runs.
function Dialog:CanMove(systemFrame)
	return systemFrame ~= nil and not self:InCombat() and not systemFrame.isLocked
end

local function InCombatNote()
	return Dialog:InCombat() and ERR_NOT_IN_COMBAT or nil
end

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

function Dialog:ToEdge(side)
	local systemFrame = self:GetMovableFrame()
	if systemFrame then Position.ToEdge(systemFrame, side) end
end

Dialog:AddRow({
	label = L["Anchor"],
	build = function(row)
		Dialog.AddValue(row)
		Dialog.anchorRow = row
	end,
	update = function(row, systemFrame)
		local where = systemFrame and Position.Read(systemFrame)
		row.Value:SetText(where and L["%s, %s"]:format(where.anchor, where.point) or "")
	end,
})

Dialog:AddRow({
	label = L["Position"],
	tooltip = L["Screen pixels from the frame's anchor"],
	blocked = InCombatNote,
	build = function(row)
		Dialog.xBox = Dialog.AddBox(row, row.Label, L["X"], function(v) Dialog:MoveAxis("x", v) end)
		Dialog.yBox = Dialog.AddBox(row, Dialog.xBox, L["Y"], function(v) Dialog:MoveAxis("y", v) end)
		Dialog.xBox:SetScript("OnTabPressed", function() Dialog.yBox:SetFocus() end)
		Dialog.yBox:SetScript("OnTabPressed", function() Dialog.xBox:SetFocus() end)
		Dialog.positionRow = row
	end,
	update = function(_, systemFrame)
		local where = systemFrame and Position.Read(systemFrame)
		local on = where and Dialog:CanMove(systemFrame) or false
		Dialog.SetBox(Dialog.xBox, where and where.x, on)
		Dialog.SetBox(Dialog.yBox, where and where.y, on)
	end,
})

Dialog:AddRow({
	label = L["Nudge"],
	blocked = InCombatNote,
	build = function(row)
		local function Nudge(dx, dy)
			return function()
				local step = IsShiftKeyDown() and NUDGE_SHIFT or 1
				Dialog:Nudge(dx * step, dy * step)
			end
		end
		local left = Dialog.AddArrow(row, row.Label, "left", Nudge(-1, 0))
		local up = Dialog.AddArrow(row, left, "up", Nudge(0, 1))
		local down = Dialog.AddArrow(row, up, "down", Nudge(0, -1))
		local right = Dialog.AddArrow(row, down, "right", Nudge(1, 0))
		Dialog.arrows = { left = left, up = up, down = down, right = right }
	end,
	update = function(_, systemFrame)
		local on = systemFrame and Position.Read(systemFrame) and Dialog:CanMove(systemFrame) or false
		for _, arrow in pairs(Dialog.arrows) do
			Dialog.SetArrowEnabled(arrow, on)
		end
	end,
})

Dialog:AddRow({
	label = L["Center"],
	blocked = InCombatNote,
	build = function(row)
		local function Center(h, v) return function() Dialog:Center(h, v) end end
		local across = Dialog.AddButton(row, row.Label, L["Horizontal"], 72, Center(true, false))
		local upDown = Dialog.AddButton(row, across, L["Vertical"], 72, Center(false, true))
		local both = Dialog.AddButton(row, upDown, L["Both"], 72, Center(true, true))
		Dialog.centerButtons = { horizontal = across, vertical = upDown, both = both }
	end,
	update = function(_, systemFrame)
		local on = systemFrame and Position.Read(systemFrame) and Dialog:CanMove(systemFrame) or false
		for _, button in pairs(Dialog.centerButtons) do
			button:SetEnabled(on)
		end
	end,
})

-- Flush to a screen edge (DESIGN.md §8.15; idea: PrecisionEdit, README Credits).
Dialog:AddRow({
	label = L["Screen Edge"],
	blocked = InCombatNote,
	build = function(row)
		local function Edge(side) return function() Dialog:ToEdge(side) end end
		local left = Dialog.AddButton(row, row.Label, L["Left"], 54, Edge("left"))
		local right = Dialog.AddButton(row, left, L["Right"], 54, Edge("right"))
		local top = Dialog.AddButton(row, right, L["Top"], 54, Edge("top"))
		local bottom = Dialog.AddButton(row, top, L["Bottom"], 54, Edge("bottom"))
		Dialog.edgeButtons = { left = left, right = right, top = top, bottom = bottom }
	end,
	update = function(_, systemFrame)
		local on = systemFrame and Position.Read(systemFrame) and Dialog:CanMove(systemFrame) or false
		for _, button in pairs(Dialog.edgeButtons) do
			button:SetEnabled(on)
		end
	end,
})
