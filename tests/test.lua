-- Behavior tests on the XpieUI family's fake WoW API (XpieUI-Core's tools/test/harness.lua), which
-- loads XpieUI-Core first, then this addon, like the game.
-- From the repo root: luajit tests/test.lua
-- The core is found next to this repo (..\XpieUI-Core), or at XPIEUI_CORE (a core worktree, say).
local root = arg[1] or "XpieUI-EditMode"
local coreEnv = os.getenv("XPIEUI_CORE")
local corePath = coreEnv and coreEnv ~= "" and (coreEnv:gsub("\\", "/") .. "/tools/core-path.lua")
	or "../XpieUI-Core/tools/core-path.lua"
local core = dofile(corePath)(".")
local H = dofile(core .. "/tools/test/harness.lua")
local MAIN = { dir = root }
local mainToc = root .. "/XpieUI-EditMode.toc"

-- Load(): a login or /reload (saved variables kept). Returns the addon object.
local function Load()
	local ns = H.Load({ MAIN })
	H.EM = ns["XpieUI-EditMode"].EM
	return H.EM
end

local passed = 0
local function check(cond, msg)
	if not cond then error("FAIL: " .. msg, 2) end
	passed = passed + 1
end

-- Step 0: loads with Core ------------------------------------------------------------------------
do
	XpieUI_EditModeDB = nil
	local EM = Load()
	check(EM ~= nil and XpieUI:GetAddon("editmode") == EM, "the addon registers with Core as 'editmode'")
	check(EM.dbWritable, "its saved data is writable")
	check(XpieUI_EditModeDB.schemaVersion == 1, "new saved data starts at schema 1")
	check(type(XpieUI_EditModeDB.layouts) == "table", "per-layout table is there")
	check(XpieUI_EditModeDB.chat.unclamped == false and next(XpieUI_EditModeDB.chat.hide) == nil,
		"chat starts clamped with every button shown")
end

-- Its page sits under XpieUI in Options > AddOns, named without "XpieUI: ", and /xui editmode opens it.
do
	local EM = H.EM
	check(EM.settingsCategory and EM.settingsCategory.name == "Edit Mode", "page named Edit Mode")
	check(EM.settingsCategory.parent == XpieUI:Lib("Settings", 2):GetRoot(), "page is under the XpieUI page")
	H.openedCategory = nil
	H.Xui("editmode")
	check(H.openedCategory == EM.settingsCategory:GetID(), "/xui editmode opens the page")
end

-- Saved data survives a /reload.
do
	XpieUI_EditModeDB.layouts["Mine"] = { ["1-1"] = { strata = "HIGH" } }
	Load()
	check(XpieUI_EditModeDB.layouts.Mine["1-1"].strata == "HIGH", "per-layout data survives a reload")
end

-- Step 1: our rows in Edit Mode's settings dialog ------------------------------------------------
-- Edit Mode isn't in Core's harness: a stand-in with what Dialog.lua touches (EditModeDialogs.lua:504-509,
-- 537-543). Our build waits for Blizzard_EditMode when the dialog isn't there at load, which is how the
-- stand-in arrives here (H.Load clears every fake frame).
H.screenHeight = 1080
_G.GetPhysicalScreenSize = function() return H.screenHeight * 16 / 9, H.screenHeight end

local function MakeEditModeDialog()
	local dialog = CreateFrame("Frame", "EditModeSystemSettingsDialog")
	dialog.Buttons = CreateFrame("Frame", nil, dialog)
	dialog:Hide()
	dialog.updates = 0
	function dialog:UpdateDialog(systemFrame)
		if systemFrame == self.attachedToSystem then self.updates = self.updates + 1 end
	end
	function dialog:AttachToSystemFrame(systemFrame)
		self.attachedToSystem = systemFrame
		self:UpdateDialog(systemFrame)
		self:Show()
	end
	dialog:SetScript("OnHide", function(self) self.attachedToSystem = nil end)
	return dialog
end

-- An Edit Mode frame: o.point, o.rel, o.relPoint, o.x, o.y (GetPoint, in its own units), o.scale (its
-- effective scale), o.name (GetSystemName), o.default (IsInDefaultPosition), o.parent.
local function MakeSystemFrame(o)
	return {
		o = o,
		GetPoint = function(self)
			if self.o.fails then error("GetPoint refused") end
			return self.o.point, self.o.rel, self.o.relPoint, self.o.x, self.o.y
		end,
		GetEffectiveScale = function(self) return self.o.scale end,
		GetParent = function(self) return self.o.parent or UIParent end,
		GetSystemName = o.name and function(self) return self.o.name end or nil,
		IsInDefaultPosition = function(self) return self.o.default == true end,
	}
end

-- The screen: UI scale 0.64 at 1080p, so UIParent is 1200 units tall and 1 unit of a frame at scale 1 is
-- 0.9 px.
UIParent.GetHeight = function() return 1200 end
UIParent.GetWidth = function() return 1200 * 16 / 9 end

-- An Edit Mode frame that can move, with the parts of Blizzard's EditModeSystemMixin our moves call.
-- o.left, o.top, o.width, o.height: its edges in its own units; o.ownScale: GetScale (1 by default).
-- BreakFrameSnap is Blizzard's own (EditModeSystemTemplates.lua:737-768). frame.calls lists the
-- Blizzard methods called, in order.
local function MakeMovable(o, dialog)
	o.ownScale = o.ownScale or 1
	local frame = MakeSystemFrame(o)
	frame.calls = {}
	local function log(name) frame.calls[#frame.calls + 1] = name end
	frame.GetScale = function(self) return self.o.ownScale end
	frame.GetLeft = function(self) return self.o.left end
	frame.GetRight = function(self) return self.o.left + self.o.width end
	frame.GetTop = function(self) return self.o.top end
	frame.GetWidth = function(self) return self.o.width end
	frame.GetHeight = function(self) return self.o.height end
	frame.CanBeMoved = function(self) return self.isSelected and not self.isLocked end
	frame.ClearFrameSnap = function() log("ClearFrameSnap") end
	frame.StopMovingOrSizing = function() log("StopMovingOrSizing") end
	frame.BreakFromFrameManager = function(self)
		log("BreakFromFrameManager")
		self.o.parent, self.o.default = nil, false
	end
	frame.ClearAllPoints = function() end
	-- Where SetPoint puts its edges (relative to UIParent).
	frame.SetPoint = function(self, point, rel, relPoint, x, y)
		local s, w = self.o.ownScale, UIParent:GetWidth()
		self.o.point, self.o.rel, self.o.relPoint, self.o.x, self.o.y = point, rel, relPoint, x, y
		self.o.top = UIParent:GetHeight() / s + y
		if point == "TOPRIGHT" then
			self.o.left = w / s + x - self.o.width
		elseif point == "TOP" then
			self.o.left = w / (2 * s) + x - self.o.width / 2
		else
			self.o.left = x
		end
	end
	frame.OnSystemPositionChange = function(self)
		log("OnSystemPositionChange")
		dialog:UpdateDialog(self)
	end
	-- Blizzard's, as is.
	function frame:BreakFrameSnap(deltaX, deltaY)
		log("BreakFrameSnap")
		local top = self:GetTop()
		if top then
			local scale = self:GetScale()
			local offsetY = -((UIParent:GetHeight() - top * scale) / scale)
			local offsetX, anchorPoint
			if self.alwaysUseTopRightAnchor then
				offsetX = -((UIParent:GetWidth() - self:GetRight() * scale) / scale)
				anchorPoint = "TOPRIGHT"
			elseif self.alwaysUseTopCenterAnchor then
				local centerX = (self:GetLeft() + self:GetRight()) / 2
				offsetX = (centerX * scale - UIParent:GetWidth() / 2) / scale
				anchorPoint = "TOP"
			else
				offsetX = self:GetLeft()
				anchorPoint = "TOPLEFT"
			end
			if deltaX then offsetX = offsetX + deltaX end
			if deltaY then offsetY = offsetY + deltaY end
			self:ClearAllPoints()
			self:SetPoint(anchorPoint, UIParent, anchorPoint, offsetX, offsetY)
			self:OnSystemPositionChange()
		end
	end
	return frame
end

-- Screen-pixel math at the UI scales in HANDOFF §6.
do
	local P = H.EM.Position
	check(P.ToPixels(1, 0.64, 1080) == 0.9, "0.64 at 1080p: 1 unit is 0.9 px")
	check(math.abs(P.ToPixels(1, 0.71, 1440) - 1.33125) < 1e-9, "0.71 at 1440p: 1 unit is 1.33125 px")
	check(P.ToPixels(1, 1.0, 1080) == 1.40625, "1.0 at 1080p: 1 unit is 1.40625 px")
	for _, case in ipairs({ { 0.64, 1080 }, { 0.71, 1440 }, { 1.0, 1080 } }) do
		local scale, height = case[1], case[2]
		check(math.abs(P.ToUnits(P.ToPixels(123.5, scale, height), scale, height) - 123.5) < 1e-9,
			("units and pixels convert back and forth at %s, %dp"):format(scale, height))
	end
	check(P.Round(2.5) == 3 and P.Round(-2.5) == -3 and P.Round(2.4) == 2, "rounds halves away from zero")
	check(tostring(P.Round(-0.4)) == "0", "a tiny negative offset shows as 0, not -0")
	-- Centering math (HANDOFF §6), in frame units.
	check(P.CenterX("TOPLEFT", 1000, 200) == 400, "centered across: left edge at half the spare width")
	check(P.CenterX("TOPRIGHT", 1000, 200) == -400, "centered across, pinned top right: the same, from the right")
	check(P.CenterX("TOP", 1000, 200) == 0, "centered across, pinned top middle: no offset")
	check(P.CenterY(1000, 100) == -450, "centered up and down: top edge half the spare height down")
end

local dialog -- Edit Mode's settings dialog (the stand-in), from here on
local function XY(D)
	return rawget(D.xBox, "buttonText"), rawget(D.yBox, "buttonText")
end

-- Step 1: where the selected frame sits.
do
	local EM = H.EM
	dialog = MakeEditModeDialog()
	H.Event("ADDON_LOADED", "Blizzard_EditMode")
	local D = EM.Dialog
	check(D.frame and D.frame:GetParent() == dialog, "our rows are built inside Edit Mode's settings dialog")
	check(D.frame:IsShown(), "our container is shown from the start, so the dialog's first Layout counts it")
	local built = D.frame
	H.Event("ADDON_LOADED", "Blizzard_EditMode")
	check(D.frame == built, "built once")
	-- None of the keys Blizzard's Layout() reads on the dialog's children (DEV.md §1, hazard 2).
	local written = {}
	for _, key in ipairs({ "layoutIndex", "ignoreInLayout", "includeInLayout", "includeAsLayoutChildWhenHidden",
		"IsLayoutFrame", "expand", "align", "topPadding", "bottomPadding", "leftPadding", "rightPadding" }) do
		if rawget(D.frame, key) ~= nil then written[#written + 1] = key end
	end
	check(#written == 0, "our container carries none of Blizzard's layout keys: " .. table.concat(written, ", "))
	local x, y = XY(D)
	check(D.anchorRow.Value:GetText() == "" and x == "" and y == "", "blank while nothing is selected")

	-- Selecting a frame: anchor and screen pixels (1 unit = 0.9 px).
	local bar = MakeSystemFrame({ point = "TOPLEFT", rel = UIParent, relPoint = "TOPLEFT", x = 100, y = -50, scale = 0.64 })
	dialog:AttachToSystemFrame(bar)
	check(dialog.updates == 1, "Blizzard's own dialog update still runs")
	check(D.anchorRow.Value:GetText() == "Screen, top left", "names the anchor: " .. D.anchorRow.Value:GetText())
	x, y = XY(D)
	check(x == "90" and y == "-45", ("shows screen pixels: %s, %s"):format(x, y))

	-- A move (drag, arrow key, reset) updates the dialog for the attached frame: so do our rows.
	bar.o.x = 110
	dialog:UpdateDialog(MakeSystemFrame({ point = "CENTER", x = 0, y = 0, scale = 1 }))
	check(XY(D) == "90", "an update for another frame leaves our rows alone")
	dialog:UpdateDialog(bar)
	check(XY(D) == "99", "an update for the selected frame refreshes them")

	-- Anchored to another Edit Mode frame: its own name.
	local player = MakeSystemFrame({ point = "CENTER", x = 0, y = 0, scale = 1, name = "Player Frame" })
	local target = MakeSystemFrame({ point = "BOTTOMLEFT", rel = player, relPoint = "BOTTOMRIGHT", x = 10, y = 0, scale = 1 })
	dialog:AttachToSystemFrame(target)
	check(D.anchorRow.Value:GetText() == "Player Frame, bottom right", "names an Edit Mode anchor: " .. D.anchorRow.Value:GetText())
	x, y = XY(D)
	check(x == "14" and y == "0", "1.0 at 1080p: 10 units is 14 px")

	-- In one of Blizzard's containers (default position): said so, not the container's name.
	local container = CreateFrame("Frame", "UIParentBottomManagedFrameContainer")
	local managed = MakeSystemFrame({ point = "BOTTOM", relPoint = "BOTTOM", x = 0, y = 0, scale = 1,
		parent = container, default = true })
	dialog:AttachToSystemFrame(managed)
	check(D.anchorRow.Value:GetText() == "Default position, bottom", "a managed frame: " .. D.anchorRow.Value:GetText())

	-- The game refusing to say where a frame is: blank rows, no Lua error.
	local refuses = MakeSystemFrame({ fails = true, scale = 1 })
	local ok, err = pcall(dialog.AttachToSystemFrame, dialog, refuses)
	check(ok and XY(D) == "", "a frame that won't give its position: blank rows: " .. tostring(err))

	-- Closing the dialog (deselect, leaving Edit Mode) blanks them.
	dialog:AttachToSystemFrame(bar)
	dialog:Hide()
	check(D.anchorRow.Value:GetText() == "" and XY(D) == "", "blank once the dialog closes")
	check(rawget(dialog, "attachedToSystem") == nil, "Blizzard's own OnHide still runs")
end

-- Step 2: moving it -------------------------------------------------------------------------------
_G.IsShiftKeyDown = function() return H.shift == true end
local function Click(button) button.scripts.OnClick(button, "LeftButton") end
local function Type(box, text)
	box.GetText = function() return text end
	box.scripts.OnEnterPressed(box)
end
-- A frame pinned to the screen's top left at 100, -50 units (90, -45 px), 200 x 100 units (180 x 90 px).
local function NewBar(extra)
	local o = { point = "TOPLEFT", rel = UIParent, relPoint = "TOPLEFT", x = 100, y = -50, scale = 0.64,
		left = 100, top = 1150, width = 200, height = 100 }
	for k, v in pairs(extra or {}) do o[k] = v end
	local frame = MakeMovable(o, dialog)
	frame.isLocked = extra and extra.locked
	-- As Blizzard's SelectSystem does: the dialog first, then the frame is marked selected.
	dialog:AttachToSystemFrame(frame)
	frame.isSelected = true
	return frame
end
local function Pixels(units) return units * 0.9 end
local function Near(a, b) return math.abs(a - b) < 1e-6 end

do
	local D = H.EM.Dialog
	-- Which of our controls are on (the harness's frames don't keep it).
	local controls = { D.xBox, D.yBox, D.arrows.left, D.arrows.up, D.arrows.down, D.arrows.right,
		D.centerButtons.horizontal, D.centerButtons.vertical, D.centerButtons.both }
	for _, c in ipairs(controls) do c.SetEnabled = function(self, on) self.enabled = on end end
	function H.ControlsOn()
		for _, c in ipairs(controls) do if not c.enabled then return false end end
		return true
	end
	local bar = NewBar()
	check(H.ControlsOn(), "the controls are on as soon as a frame is selected (before Blizzard marks it selected)")
	Click(D.arrows.right)
	local x, y = XY(D)
	check(x == "91" and y == "-45", ("right arrow: 1 px right (%s, %s)"):format(x, y))
	check(Near(Pixels(bar.o.x), 91), "exactly one screen pixel")
	check(table.concat(bar.calls, ",") == "ClearFrameSnap,StopMovingOrSizing,BreakFrameSnap,OnSystemPositionChange",
		"the move goes through Edit Mode's own steps, as its arrow keys do: " .. table.concat(bar.calls, ","))
	H.shift = true
	Click(D.arrows.up)
	H.shift = false
	x, y = XY(D)
	check(x == "91" and y == "-35", ("Shift-click up: 10 px up (%s, %s)"):format(x, y))
	Click(D.arrows.left)
	Click(D.arrows.down)
	x, y = XY(D)
	check(x == "90" and y == "-36", ("left and down: 1 px each (%s, %s)"):format(x, y))

	-- Blizzard's arrow key moves 1 frame unit (0.9 px here): our next click lands on a whole pixel.
	bar:BreakFrameSnap(1, 0)
	check(Near(Pixels(bar.o.x), 90.9), "an arrow key leaves the frame between pixels")
	Click(D.arrows.right)
	check(Near(Pixels(bar.o.x), 92), "a click from there: the nearest pixel, plus one")

	-- Typed X, then Y: only that axis moves.
	Type(D.xBox, "500")
	x, y = XY(D)
	check(x == "500" and y == "-36", ("typed X: %s, %s"):format(x, y))
	check(Near(Pixels(bar.o.x), 500), "typed X is exact")
	Type(D.yBox, "-300")
	x, y = XY(D)
	check(x == "500" and y == "-300", ("typed Y: %s, %s"):format(x, y))
	local before = #bar.calls
	Type(D.xBox, "abc")
	check(#bar.calls == before and XY(D) == "500", "not a number: nothing moves and the box shows where it is")

	-- Center: 1920 x 1080 px screen, 180 x 90 px frame.
	Click(D.centerButtons.horizontal)
	x, y = XY(D)
	check(x == "870" and y == "-300", ("centered across: %s, %s"):format(x, y))
	Click(D.centerButtons.vertical)
	x, y = XY(D)
	check(x == "870" and y == "-495", ("centered up and down: %s, %s"):format(x, y))
	Type(D.xBox, "0")
	Type(D.yBox, "0")
	Click(D.centerButtons.both)
	x, y = XY(D)
	check(x == "870" and y == "-495", ("centered both: %s, %s"):format(x, y))

	-- We never write onto Blizzard's frame ourselves (only its own methods change it).
	local keys = {}
	for k in pairs(bar) do keys[k] = true end
	Click(D.arrows.right)
	local added = {}
	for k in pairs(bar) do if not keys[k] then added[#added + 1] = tostring(k) end end
	check(#added == 0, "no fields of ours on the frame: " .. table.concat(added, ", "))
end

-- Frames Blizzard pins top right (Arena) or top middle: same math, from there.
do
	local D = H.EM.Dialog
	local arena = NewBar({ left = 1833.33 - 200, x = 0 })
	arena.alwaysUseTopRightAnchor = true
	Click(D.centerButtons.horizontal)
	check(D.anchorRow.Value:GetText() == "Screen, top right", "pinned top right: " .. D.anchorRow.Value:GetText())
	check(XY(D) == "-870", "centered across, from the right: " .. tostring(XY(D)))
	local top = NewBar()
	top.alwaysUseTopCenterAnchor = true
	Click(D.centerButtons.horizontal)
	check(XY(D) == "0", "centered across, from the top middle: " .. tostring(XY(D)))
	Click(D.arrows.left)
	check(XY(D) == "-1", "then 1 px left: " .. tostring(XY(D)))
end

-- Frames in Blizzard's containers leave them first; the cast bar unlocks from the Player Frame first.
do
	local D = H.EM.Dialog
	local managed = NewBar({ default = true, parent = CreateFrame("Frame") })
	managed.isManagedFrame = true
	Click(D.arrows.right)
	check(managed.calls[1] == "BreakFromFrameManager" and managed.calls[4] == "BreakFrameSnap",
		"a frame in its default container leaves it before the move: " .. table.concat(managed.calls, ","))

	local settings = {}
	_G.Enum = _G.Enum or {}
	Enum.EditModeCastBarSetting = { LockToPlayerFrame = 2 }
	_G.EditModeManagerFrame = { OnSystemSettingChange = function(_, frame, setting, value)
		settings[#settings + 1] = { frame, setting, value }
	end }
	local castBar = NewBar()
	_G.PlayerCastingBarFrame = castBar
	Click(D.arrows.right)
	check(#settings == 1 and settings[1][1] == castBar and settings[1][2] == 2 and settings[1][3] == 0,
		"moving the cast bar turns off Lock to Player Frame, as Blizzard's arrow keys do")
	_G.PlayerCastingBarFrame, _G.EditModeManagerFrame = nil, nil

	local locked = NewBar({ locked = true })
	Click(D.arrows.right)
	check(#locked.calls == 0 and XY(D) == "90", "a frame Edit Mode won't move: nothing happens")
	check(not H.ControlsOn(), "and its controls are off")
end

-- Combat: never moves (DESIGN.md §7.4); the controls come back after.
do
	local D = H.EM.Dialog
	local bar = NewBar()
	H.Event("PLAYER_REGEN_DISABLED") -- InCombatLockdown is still false here, as in game
	check(D:InCombat() and not H.ControlsOn(), "combat starting turns the controls off")
	Click(D.arrows.right)
	Type(D.xBox, "300")
	Click(D.centerButtons.both)
	check(#bar.calls == 0 and XY(D) == "90", "nothing moves in combat")
	H.combat = true
	check(not H.EM.Position.Nudge(bar, 1, 0) and #bar.calls == 0, "Position refuses in combat too")
	H.combat = false
	H.Event("PLAYER_REGEN_ENABLED")
	Click(D.arrows.right)
	check(H.ControlsOn() and XY(D) == "91", "after combat the controls are back and it moves again")
	dialog:Hide()
end

-- Step 3: the action bars' strata and level, and the gryphons -----------------------------------
_G.Enum = _G.Enum or {}
Enum.EditModeSystem = { ActionBar = 0, UnitFrame = 3, ChatFrame = 6, MicroMenu = 15, Bags = 16, Minimap = 7, ObjectiveTracker = 12 }
Enum.EditModeLayoutType = { Preset = 0, Account = 1, Character = 2, Override = 3 }
_G.UnitName = function() return "Xpie" end
_G.GetNormalizedRealmName = function() return "Realm" end
_G.CopyTable = function(t)
	local copy = {}
	for k, v in pairs(t) do copy[k] = type(v) == "table" and CopyTable(v) or v end
	return copy
end

-- An action bar: index (Enum.EditModeActionBarSystemIndices), Blizzard's strata MEDIUM and the level
-- given. UpdateFrameStrata is Blizzard's (ActionBar.lua:198-200): TOOLTIP while a spell is dragged.
local function MakeBar(index, level)
	local bar = { system = 0, systemIndex = index, strata = "MEDIUM", level = level or 1, sets = 0 }
	function bar:GetFrameStrata() return self.strata end
	function bar:SetFrameStrata(s) self.strata = s; self.sets = self.sets + 1 end
	function bar:GetFrameLevel() return self.level end
	function bar:SetFrameLevel(n) self.level = n; self.sets = self.sets + 1 end
	function bar:UpdateFrameStrata(dragging) self:SetFrameStrata(dragging and "TOOLTIP" or "MEDIUM") end
	-- For the bar art (BarArt.lua): Blizzard's layout fields, the bar's look, its buttons.
	bar.numRows, bar.buttonPadding, bar.minButtonPadding, bar.isHorizontal, bar.visible = 1, 2, 2, true, true
	bar.scripts = {}
	function bar:HookScript(name, fn) self.scripts[name] = fn end
	function bar:Layout() end
	function bar:IsVisible() return self.visible end
	function bar:GetEffectiveScale() return 0.64 end
	bar.alpha = 1
	function bar:SetAlpha(v) self.alpha = v end
	function bar:GetAlpha() return self.alpha end
	function bar:GetEffectiveAlpha() return self.alpha end
	bar.actionButtons = {}
	local small = index and index >= 11
	for i = 1, (small and 10 or 12) do
		local button = { bar = bar, shown = i <= 10, container = { GetScale = function() return 1 end } }
		button.SlotArt = CreateFrame("Frame")
		button.SlotBackground = CreateFrame("Frame")
		button.NormalTexture, button.PushedTexture = CreateFrame("Frame"), CreateFrame("Frame")
		function button:IsShown() return self.shown end
		function button:GetParent() return self.container end
		function button:GetWidth() return small and 30 or 45 end
		function button:SetNormalAtlas(a) self.normal = a end
		function button:SetPushedAtlas(a) self.pushed = a end
		-- Blizzard's: the look of a bar without art (MultiBar buttons, before ours).
		function button:UpdateButtonArt()
			self.SlotArt:Hide(); self.SlotBackground:Show(); self.normal = "UI-HUD-ActionBar-IconFrame-AddRow"
		end
		button:UpdateButtonArt()
		bar.actionButtons[i] = button
	end
	return bar
end

-- Fresh stand-ins for Edit Mode's action bars and layout manager. Each test section takes new ones:
-- hooks from an addon loaded by an earlier section must not reach them (in game there is only one).
local bars, caps, manager
local function NewEditMode()
	bars = {}
	for _, index in ipairs({ 1, 2, 3, 4, 5, 6, 7, 8, 11, 12, 13 }) do bars[index] = MakeBar(index, index == 1 and 50 or 1) end
	caps = MakeBar(nil, 100)
	caps.system, caps.systemIndex = nil, nil
	bars[1].EndCaps = caps

	-- Edit Mode's manager (the stand-in): the layouts and what our hooks follow (EditModeManager.lua).
	manager = { layoutInfo = { activeLayout = 4, layouts = {
		{ layoutName = "Modern", layoutType = 0 }, { layoutName = "Classic", layoutType = 0 },
		{ layoutName = "Gamepad", layoutType = 0 }, { layoutName = "Mine", layoutType = 1 },
		{ layoutName = "Other", layoutType = 1 }, { layoutName = "Mine", layoutType = 2 },
	} } }
	function manager:GetActiveLayoutInfo() return self.layoutInfo.layouts[self.layoutInfo.activeLayout] end
	function manager:GetRegisteredSystemFrame(system, index) return system == 0 and bars[index] or nil end
	function manager:UpdateLayoutInfo(info) self.layoutInfo = info end
	function manager:RenameLayout(index, name) self.layoutInfo.layouts[index].layoutName = name end
	function manager:DeleteLayout(index) table.remove(self.layoutInfo.layouts, index) end
	function manager:CreateNewLayoutFromDialog(d)
		local info = CopyTable(d:GetLayoutInfo())
		info.layoutName, info.layoutType = d:GetEditBoxText(), d:GetDesiredLayoutType()
		table.insert(self.layoutInfo.layouts, info)
	end
	-- Picking a layout: Blizzard reloads layouts, which comes through UpdateLayoutInfo.
	function manager:Switch(index)
		self.layoutInfo.activeLayout = index
		self:UpdateLayoutInfo(self.layoutInfo)
	end
end
NewEditMode()

do
	local EM, D, S = H.EM, H.EM.Dialog, H.EM.Strata
	for k in pairs(XpieUI_EditModeDB.layouts) do XpieUI_EditModeDB.layouts[k] = nil end -- step 0's sample
	_G.EditModeManagerFrame = manager
	H.Event("ADDON_LOADED", "Blizzard_EditMode")
	check(S.ready, "hooked into Edit Mode's layouts")
	-- Which controls are on (the harness's frames don't keep it).
	for _, c in ipairs({ S.strataDropdown, S.levelBox, S.restoreButton, S.gryphonDropdown }) do
		c.SetEnabled = function(self, on) self.enabled = on end
	end
	-- Picks `text` in a dropdown's menu, as the player would.
	local function Pick(dropdown, text)
		local radios = {}
		dropdown.menu(dropdown, { CreateRadio = function(_, t, isSelected, setSelected)
			radios[t] = { isSelected = isSelected, set = setSelected }
		end })
		assert(radios[text], "no menu entry " .. text)
		radios[text].set()
		return radios
	end
	local function Shown(row) return row:IsShown() end
	local strataRow, levelRow, gryphonRow, noteRow
	for _, row in ipairs(D.rows) do
		if row.spec.label == "Strata" then strataRow = row
		elseif row.spec.label == "Frame Level" then levelRow = row
		elseif row.spec.label == "Gryphons" then gryphonRow = row
		elseif row.spec.label == nil then noteRow = row end
	end

	-- Only the action bars get these rows.
	dialog:AttachToSystemFrame(MakeSystemFrame({ point = "CENTER", x = 0, y = 0, scale = 1 }))
	local small = D.height
	check(not Shown(strataRow) and not Shown(levelRow) and not Shown(gryphonRow), "not on other frames")
	local bar2 = bars[2]
	dialog:AttachToSystemFrame(bar2)
	check(Shown(strataRow) and Shown(levelRow) and not Shown(gryphonRow) and not Shown(noteRow),
		"Action Bar 2: strata and level, no gryphons")
	check(D.height == small + 4 * 34, "our rows grow by four (with Show Bar Art, Show on Mouseover): " .. tostring(D.height - small))
	check(S.strataDropdown.enabled and S.levelBox.enabled, "on in an account layout")
	check(bar2.sets == 0, "a bar with no setting of ours is never touched")

	-- Strata and level, saved for this layout and bar.
	local radios = Pick(S.strataDropdown, "High")
	check(bar2.strata == "HIGH", "picking High puts the bar in HIGH")
	check(XpieUI_EditModeDB.layouts.Mine["0:2"].strata == "HIGH", "saved under the layout and the bar's key")
	check(radios.High.isSelected() and not radios.Default.isSelected(), "the menu shows High as chosen")
	Type(S.levelBox, "30")
	check(bar2.level == 30 and XpieUI_EditModeDB.layouts.Mine["0:2"].level == 30, "typed frame level 30")
	check(S.restoreButton.enabled, "Restore default is on once something is set")

	-- Blizzard's spell-grid reset: the drag raise is left alone, ours comes back after.
	bar2:UpdateFrameStrata(true)
	check(bar2.strata == "TOOLTIP", "Blizzard's raise while a spell is dragged is left alone")
	bar2:UpdateFrameStrata(false)
	check(bar2.strata == "HIGH", "when Blizzard drops it to MEDIUM, ours comes back")

	-- Another layout: Blizzard's own; back again: ours.
	manager:Switch(5)
	check(bar2.strata == "MEDIUM" and bar2.level == 1, "another layout: Blizzard's strata and level")
	manager:Switch(4)
	check(bar2.strata == "HIGH" and bar2.level == 30, "back to the layout: ours again")

	-- A character layout with the same name keeps its own settings.
	manager:Switch(6)
	check(bar2.strata == "MEDIUM", "a character layout named like an account one starts on Blizzard's")
	Pick(S.strataDropdown, "Low")
	check(XpieUI_EditModeDB.layouts["char:Xpie-Realm:Mine"]["0:2"].strata == "LOW"
		and XpieUI_EditModeDB.layouts.Mine["0:2"].strata == "HIGH", "saved under char:<Name-Realm>:<layout>")
	manager:Switch(4)

	-- Restore default: strata and level only.
	S.restoreButton.scripts.OnClick(S.restoreButton)
	check(bar2.strata == "MEDIUM" and bar2.level == 1, "Restore default: Blizzard's strata and level")
	check(XpieUI_EditModeDB.layouts.Mine == nil, "and nothing left saved for it")
	Pick(S.strataDropdown, "High")

	-- Presets: off, with the note.
	manager:Switch(1)
	dialog:AttachToSystemFrame(bar2)
	check(not S.strataDropdown.enabled and not S.levelBox.enabled, "off on a preset layout")
	check(Shown(noteRow) and noteRow.Label:GetText() == "Copy this layout to change these settings.", "with the note")
	check(not S.Set(bar2, "strata", "LOW") and XpieUI_EditModeDB.layouts.Modern == nil, "and nothing saved there")
	manager:Switch(4)
	check(not Shown(noteRow), "no note on an account layout")

	-- Combat: saved now, applied when it ends, and said so.
	H.combat = true
	H.Event("PLAYER_REGEN_DISABLED")
	Pick(S.strataDropdown, "Dialog")
	check(XpieUI_EditModeDB.layouts.Mine["0:2"].strata == "DIALOG" and bar2.strata == "HIGH", "in combat: saved, not applied")
	check(Shown(noteRow) and noteRow.Label:GetText() == "Applies after combat", "says it applies after combat")
	H.combat = false
	H.Event("PLAYER_REGEN_ENABLED")
	check(bar2.strata == "DIALOG", "applied once combat ends")
	check(not Shown(noteRow), "and the note goes")

	-- The gryphons: Action Bar 1 only; behind = one strata below the lowest bar.
	dialog:AttachToSystemFrame(bars[1])
	check(Shown(gryphonRow), "Action Bar 1 has the gryphon row")
	check(caps.sets == 0, "the gryphons are never touched until asked")
	Pick(S.gryphonDropdown, "Behind other bars")
	check(caps.strata == "LOW", "behind: one below MEDIUM, the lowest bar")
	Pick(S.strataDropdown, "Background")
	check(bars[1].strata == "BACKGROUND" and caps.strata == "BACKGROUND", "Bar 1 at the bottom: as low as it goes")
	Pick(S.strataDropdown, "Default")
	check(caps.strata == "LOW", "Bar 1 back to MEDIUM: the gryphons follow")
	Pick(S.gryphonDropdown, "In front")
	check(caps.strata == "MEDIUM", "in front: with their bar again")
	check(S.Below("BACKGROUND") == "BACKGROUND" and S.Below("HIGH") == "MEDIUM", "one below")

	-- Following Blizzard's layouts: rename, copy, delete (DESIGN §7.8).
	manager:RenameLayout(4, "Renamed")
	check(XpieUI_EditModeDB.layouts.Renamed["0:2"].strata == "DIALOG" and XpieUI_EditModeDB.layouts.Mine == nil,
		"rename: the settings follow")
	local copyDialog = {
		GetLayoutInfo = function() return manager.layoutInfo.layouts[4] end,
		GetEditBoxText = function() return "Copy" end,
		GetDesiredLayoutType = function() return 1 end,
	}
	manager:CreateNewLayoutFromDialog(copyDialog)
	check(XpieUI_EditModeDB.layouts.Copy["0:2"].strata == "DIALOG", "copy: the copy gets them too")
	XpieUI_EditModeDB.layouts.Copy["0:2"].strata = "LOW"
	check(XpieUI_EditModeDB.layouts.Renamed["0:2"].strata == "DIALOG", "a copy, not the same table")
	manager:UpdateLayoutInfo(manager.layoutInfo)
	manager:DeleteLayout(7)
	check(XpieUI_EditModeDB.layouts.Copy == nil and XpieUI_EditModeDB.layouts.Renamed ~= nil, "delete: its settings go")

	dialog:Hide()

	-- A /reload: the bars start as Blizzard made them, and ours is put back at login.
	S.Set(bars[2], "level", nil)
	for _, bar in pairs(bars) do bar.strata, bar.sets = "MEDIUM", 0 end
	Load()
	check(H.EM.Strata.ready and bars[2].strata == "DIALOG", "after a reload, the bar is put back from saved data")
	check(bars[3].sets == 0, "and bars with no setting are still untouched")
	_G.EditModeManagerFrame = nil
end

-- Step 6a: Action Bar 1's look on other bars -----------------------------------------------------
UIParent.GetEffectiveScale = function() return 0.64 end
UIParent.GetEffectiveAlpha = function() return 1 end
do
	NewEditMode()
	for k in pairs(XpieUI_EditModeDB.layouts) do XpieUI_EditModeDB.layouts[k] = nil end
	manager.layoutInfo.layouts[4].layoutName = "Renamed"
	Load()
	_G.EditModeManagerFrame = manager
	dialog = MakeEditModeDialog()
	H.Event("ADDON_LOADED", "Blizzard_EditMode")
	local D, S, A = H.EM.Dialog, H.EM.Strata, H.EM.BarArt
	local artRow
	for _, row in ipairs(D.rows) do if row.spec.label == "Show Bar Art" then artRow = row end end

	dialog:AttachToSystemFrame(bars[1])
	check(not artRow:IsShown(), "not on Action Bar 1 (it has its own)")
	local bar = bars[3]
	dialog:AttachToSystemFrame(bar)
	check(artRow:IsShown(), "on the other bars")
	check(D.rows[#D.rows].spec.last, "the note stays below every other row")
	local button = bar.actionButtons[1]
	check(button.SlotBackground:IsShown() and button.normal == "UI-HUD-ActionBar-IconFrame-AddRow", "Blizzard's look to start")

	A.checkbox.checked = true
	A.checkbox.scripts.OnClick(A.checkbox)
	check(XpieUI_EditModeDB.layouts.Renamed["0:3"].barArt == true, "saved for the layout and bar")
	check(not button.SlotBackground:IsShown() and button.SlotArt:IsShown() and button.normal == "UI-HUD-ActionBar-IconFrame",
		"buttons get Bar 1's slots and frame")
	local small = bars[11].actionButtons[1]
	-- Our art frame: shown, at the bar's strata and level, never on the bar itself.
	local ours
	for _, f in ipairs(H.frames) do if rawget(f, "bar") == bar then ours = f end end
	check(ours and ours:IsShown() and ours:GetParent() == UIParent, "our own frame beside the bar, shown")
	check(ours:GetFrameStrata() == bar:GetFrameStrata() and ours.level == bar:GetFrameLevel(), "at the bar's strata and level")
	local dividers = 0
	for _, list in pairs(ours.dividers) do for _, d in ipairs(list) do if d:IsShown() then dividers = dividers + 1 end end end
	check(dividers == 9, "dividers between the 10 shown buttons: " .. dividers)
	check(A.WantsDividers(1, 2, 2) and not A.WantsDividers(2, 2, 2) and not A.WantsDividers(1, 4, 2),
		"dividers only with one row at the smallest padding, as on Bar 1")

	-- Blizzard redoing a button's art: ours comes back.
	button:UpdateButtonArt()
	check(button.normal == "UI-HUD-ActionBar-IconFrame", "after Blizzard's UpdateButtonArt, ours again")
	-- The bar hidden: so is the art.
	bar.visible = false
	bar.scripts.OnHide()
	check(not ours:IsShown(), "hidden with the bar")
	bar.visible = true
	bar.scripts.OnShow()
	check(ours:IsShown(), "back with it")
	-- Strata from step 3: the art follows.
	S.Set(bar, "strata", "HIGH")
	check(ours:GetFrameStrata() == "HIGH", "follows the bar's strata")
	-- Another layout: off there.
	manager:Switch(5)
	check(not ours:IsShown() and button.SlotBackground:IsShown() and button.normal == "UI-HUD-ActionBar-IconFrame-AddRow",
		"another layout: Blizzard's look back")
	manager:Switch(4)
	check(ours:IsShown() and button.normal == "UI-HUD-ActionBar-IconFrame", "back again: ours")
	-- Small buttons (Stance, Pet, Possess) keep their size.
	dialog:AttachToSystemFrame(bars[11])
	A.checkbox.checked = true
	A.checkbox.scripts.OnClick(A.checkbox)
	check(small.normal == "UI-HUD-ActionBar-IconFrame", "the Stance Bar too")
	-- Combat: waits.
	dialog:AttachToSystemFrame(bar)
	H.combat = true
	H.Event("PLAYER_REGEN_DISABLED")
	A.checkbox.checked = false
	A.checkbox.scripts.OnClick(A.checkbox)
	check(button.normal == "UI-HUD-ActionBar-IconFrame", "in combat: the buttons wait")
	H.combat = false
	H.Event("PLAYER_REGEN_ENABLED")
	check(button.normal == "UI-HUD-ActionBar-IconFrame-AddRow" and not ours:IsShown(), "turned off after combat: Blizzard's look")
	dialog:Hide()
	_G.EditModeManagerFrame = nil
end

-- Step 4: the chat frame's buttons and clamp ------------------------------------------------------
do
	NewEditMode()
	Load()
	-- Stand-ins for Blizzard's chat buttons (DEV.md §5). The harness's Show doesn't run OnShow hooks:
	-- these do, as in game. voice: a PropertyButton that decides for itself (UpdateVisibleState).
	local names = { "ChatFrameMenuButton", "ChatFrameChannelButton", "QuickJoinToastButton",
		"ChatFrameToggleVoiceDeafenButton", "ChatFrameToggleVoiceMuteButton", "TextToSpeechButtonFrame",
		"ChatFrame1ButtonFrame" }
	for _, name in ipairs(names) do
		local f = CreateFrame("Frame", name)
		local hide = f.Hide
		function f:Show()
			self.shown = true
			if self.hooks.OnShow then self.hooks.OnShow(self) end
		end
		f.Hide = hide
		f.UpdateVisibleState = false -- only the PropertyButtons have it (set below)
		_G[name] = f
	end
	local voiceOn = false
	function ChatFrameToggleVoiceDeafenButton:UpdateVisibleState() self:SetShown(voiceOn) end
	ChatFrameToggleVoiceDeafenButton:Hide()
	local chat = CreateFrame("Frame", "ChatFrame1")
	chat.system, chat.clamped = Enum.EditModeSystem.ChatFrame, true
	function chat:SetClampedToScreen(v) self.clamped = v end
	function chat:IsClampedToScreen() return self.clamped end
	_G.ChatFrame1 = chat
	_G.EditModeManagerFrame = manager
	dialog = MakeEditModeDialog()
	H.Event("ADDON_LOADED", "Blizzard_EditMode")
	H.Event("PLAYER_ENTERING_WORLD")
	local D, C = H.EM.Dialog, H.EM.Chat
	C.unclampCheck.SetEnabled = function(self, on) self.enabled = on end
	C.unclampCheck.IsEnabled = function(self) return self.enabled end
	local function Row(label)
		for _, row in ipairs(D.rows) do if row.spec.label == label then return row end end
	end
	local function Click(label, on)
		local box = rawget(Row(label), "check") or C.unclampCheck
		box.checked = on
		box.scripts.OnClick(box)
	end

	check(ChatFrameMenuButton:IsShown() and chat.clamped, "nothing changed until asked")
	dialog:AttachToSystemFrame(bars[2])
	check(not Row("Hide Chat Menu Button"):IsShown(), "chat rows only on the chat frame")
	dialog:AttachToSystemFrame(chat)
	check(Row("Hide Chat Menu Button"):IsShown() and Row("Allow Off Screen"):IsShown(), "on the chat frame: the rows")
	check(not Row("Show Bar Art"):IsShown(), "and not the bar rows")
	check(not C.unclampCheck:IsEnabled(), "off screen: not while a button shows")
	-- Hover: the reason in red, as the tooltip's only line. GameTooltip's SetText takes alpha before wrap
	-- (the game errors on a boolean alpha; the harness fake doesn't check, so this does).
	local setText = GameTooltip.SetText
	local badAlpha
	GameTooltip.SetText = function(tip, text, r, g, b, alpha, wrap)
		if alpha ~= nil and type(alpha) ~= "number" then badAlpha = alpha end
		return setText(tip, text)
	end
	local offRow = Row("Allow Off Screen")
	offRow.scripts.OnEnter(offRow)
	GameTooltip.SetText = setText
	check(badAlpha == nil and H.tooltip[1] == "Hide every button above first.", "reason tooltip: right arguments")

	Click("Hide Chat Menu Button", true)
	check(not ChatFrameMenuButton:IsShown() and XpieUI_EditModeDB.chat.hide.menu, "the menu button hidden, saved")
	ChatFrameMenuButton:Show()
	check(not ChatFrameMenuButton:IsShown(), "Blizzard showing it again: hidden again")
	check(C.SetUnclamped(true) == false and chat.clamped, "can't go off screen with buttons showing")

	Click("Hide Voice Chat Buttons", true)
	voiceOn = true
	ChatFrameToggleVoiceDeafenButton:UpdateVisibleState() -- logging in to voice chat
	check(not ChatFrameToggleVoiceDeafenButton:IsShown() and not ChatFrameToggleVoiceMuteButton:IsShown(),
		"voice buttons stay hidden when voice chat comes on")
	for _, label in ipairs({ "Hide Channels Button", "Hide Social Button", "Hide Text to Speech Button", "Hide Button Column" }) do
		Click(label, true)
	end
	check(not ChatFrame1ButtonFrame:IsShown() and not TextToSpeechButtonFrame:IsShown(), "every button hidden")
	check(C.unclampCheck:IsEnabled(), "now it may go off screen")
	Click("Allow Off Screen", true)
	check(not chat.clamped and XpieUI_EditModeDB.chat.unclamped, "unclamped, saved")

	-- After a /reload: put back from the saved data.
	chat.clamped = true
	ChatFrameMenuButton.shown = true
	H.Event("PLAYER_ENTERING_WORLD")
	check(not chat.clamped and not ChatFrameMenuButton:IsShown(), "after a reload: still hidden and off screen")

	-- A button shown again: the chat comes back on screen.
	Click("Hide Voice Chat Buttons", false)
	check(ChatFrameToggleVoiceDeafenButton:IsShown(), "voice back by Blizzard's own rule (voice chat is on)")
	check(chat.clamped and XpieUI_EditModeDB.chat.unclamped == false, "a button back: clamped again")
	voiceOn = false
	Click("Hide Voice Chat Buttons", true)
	Click("Hide Voice Chat Buttons", false)
	check(not ChatFrameToggleVoiceDeafenButton:IsShown(), "voice not forced on when voice chat is off")
	Click("Hide Chat Menu Button", false)
	check(ChatFrameMenuButton:IsShown(), "the menu button back")
	check(not C.unclampCheck:IsEnabled(), "off screen off again while buttons show")
	dialog:Hide()
	_G.EditModeManagerFrame = nil
end

-- Step 4b: more chat rows (DESIGN §7.12) -----------------------------------------------------------
do
	NewEditMode()
	for k in pairs(XpieUI_EditModeDB.layouts) do XpieUI_EditModeDB.layouts[k] = nil end
	manager.layoutInfo.layouts[4].layoutName = "Renamed"
	Load()
	-- The chat frame: Edit Mode's system, its width (Blizzard's UpdateSystemSettingWidth sets it from the
	-- layout), its resize limits, its edit box and scroll bar; a whisper window opened later.
	local function MakeChat(name)
		local f = CreateFrame("Frame", name)
		f.width = 430
		function f:GetWidth() return self.width end
		function f:SetWidth(w) self.width = w end
		f.bounds = { 250, 120, 800, 800 }
		function f:GetResizeBounds() return unpack(self.bounds) end
		function f:SetResizeBounds(...) self.bounds = { ... } end
		f.ScrollBar = CreateFrame("Frame")
		local box = CreateFrame("Frame")
		box.points = {}
		function box:ClearAllPoints() self.points = {} end
		function box:SetPoint(point, rel, relPoint, x, y) self.points[point] = { rel, relPoint, x, y } end
		box:SetPoint("TOPLEFT", f, "BOTTOMLEFT", -5, -2)
		box:SetPoint("RIGHT", f.ScrollBar, "RIGHT", 8, 0)
		f.editBox = box
		_G[name] = f
		return f
	end
	local chat = MakeChat("ChatFrame1")
	chat.system, chat.systemIndex = Enum.EditModeSystem.ChatFrame, false -- nil in game (false: no fake method)
	chat.layoutWidth = 430
	function chat:UpdateSystemSettingWidth() self.width = self.layoutWidth end
	_G.CHAT_FRAMES = { "ChatFrame1" }
	_G.FCF_OpenTemporaryWindow = function()
		MakeChat("ChatFrame11")
		CHAT_FRAMES[#CHAT_FRAMES + 1] = "ChatFrame11"
	end
	H.cvars.chatClassColorOverride = "2"
	H.cvars.showTimestamps = "none"
	_G.TIMESTAMP_FORMAT_NONE = "None"
	_G.TIMESTAMP_FORMAT_HHMM = "%I:%M "
	_G.EditModeManagerFrame = manager
	dialog = MakeEditModeDialog()
	H.Event("ADDON_LOADED", "Blizzard_EditMode")
	H.Event("PLAYER_ENTERING_WORLD")
	local D, X = H.EM.Dialog, H.EM.ChatExtras
	local function Row(label)
		for _, row in ipairs(D.rows) do if row.spec.label == label then return row end end
	end
	local function Click(box, on)
		box.checked = on
		box.scripts.OnClick(box)
	end
	local box = X.widthBox
	box.SetEnabled = function(self, on) self.enabled = on end
	box.SetText = function(self, t) self.text = t end
	box.GetText = function(self) return self.text end
	local function Type(text)
		box.text = text
		box.scripts.OnEnterPressed(box)
		if box.hooks.OnEnterPressed then box.hooks.OnEnterPressed(box) end
	end

	check(X.CleanWidth(180) == 200 and X.CleanWidth(224.6) == 225 and X.CleanWidth(250) == nil and X.CleanWidth("x") == nil,
		"widths: 200 to 249, whole numbers")
	dialog:AttachToSystemFrame(chat)
	for _, label in ipairs({ "Narrow Width", "Edit Box at Top", "Color Names by Class", "Timestamps" }) do
		check(Row(label) and Row(label):IsShown(), label .. ": on the chat dialog")
	end
	check(chat.width == 430 and not box.enabled, "Width above 250: ours is off")
	-- Blizzard's slider to 250, then ours.
	chat.layoutWidth = 250
	chat:UpdateSystemSettingWidth()
	D:Refresh()
	check(box.enabled, "Width at 250: ours is on")
	Type("220")
	check(chat.width == 220 and chat.bounds[1] == 200, "narrowed to 220, the frame's own limit lowered")
	check(XpieUI_EditModeDB.layouts.Renamed[("%d:0"):format(Enum.EditModeSystem.ChatFrame)].width == 220, "saved per layout")
	-- Edit Mode re-applying the layout (a reload, a setting change): ours again on top.
	chat:UpdateSystemSettingWidth()
	check(chat.width == 220, "kept after Edit Mode sets the width")
	-- Another layout: Blizzard's width there.
	manager:Switch(5)
	check(chat.width == 250 and chat.bounds[1] == 250, "another layout: Blizzard's width and limit")
	manager:Switch(4)
	check(chat.width == 220, "back: ours")
	-- Blizzard's slider moved up: Blizzard's width wins.
	chat.layoutWidth = 300
	chat:UpdateSystemSettingWidth()
	check(chat.width == 300 and chat.bounds[1] == 250, "Width moved up: Blizzard's")
	chat.layoutWidth = 250
	chat:UpdateSystemSettingWidth()
	Type("")
	check(chat.width == 250 and XpieUI_EditModeDB.layouts.Renamed == nil, "an empty box clears ours")

	-- Edit box at the top, on every chat window (a whisper window opened later too).
	Click(X.editBoxCheck, true)
	local p = chat.editBox.points
	check(p.BOTTOMLEFT and p.BOTTOMLEFT[1] == chat and p.BOTTOMLEFT[2] == "TOPLEFT" and not p.TOPLEFT and p.RIGHT,
		"edit box above the chat")
	FCF_OpenTemporaryWindow()
	check(ChatFrame11.editBox.points.BOTTOMLEFT, "a whisper window opened later: above too")
	Click(X.editBoxCheck, false)
	p = chat.editBox.points
	check(p.TOPLEFT and p.TOPLEFT[2] == "BOTTOMLEFT" and p.TOPLEFT[4] == -2 and not p.BOTTOMLEFT, "back below, where Blizzard had it")

	-- Class colors and timestamps: the game's own settings.
	Click(X.classCheck, true)
	check(H.cvars.chatClassColorOverride == "0", "class colors: every channel")
	Click(X.classCheck, false)
	check(H.cvars.chatClassColorOverride == "2", "unticked: each channel's own setting")
	check(#X.TimestampChoices() >= 2 and X.TimestampChoices()[1][1] == "none", "timestamps: None first, then formats")
	X.SetTimestamp(TIMESTAMP_FORMAT_HHMM)
	check(H.cvars.showTimestamps == "%I:%M " and X.GetTimestamp() == "%I:%M ", "timestamps: the game's setting")
	dialog:Hide()
	_G.EditModeManagerFrame = nil
end

-- Step 4c: hide the Micro Menu and the Bag Bar ------------------------------------------------------
do
	NewEditMode()
	for k in pairs(XpieUI_EditModeDB.layouts) do XpieUI_EditModeDB.layouts[k] = nil end
	manager.layoutInfo.layouts[4].layoutName = "Renamed"
	function manager:EnterEditMode() self.editModeActive = true end
	function manager:ExitEditMode() self.editModeActive = false end
	Load()
	local function MakeSystem(name, system)
		local f = CreateFrame("Frame", name)
		f.system, f.systemIndex, f.alpha = system, false, 1
		function f:Show()
			self.shown = true
			if self.hooks.OnShow then self.hooks.OnShow(self) end
		end
		function f:SetAlpha(a) self.alpha = a end
		function f:IsProtected() return false end
		_G[name] = f
		return f
	end
	local micro = MakeSystem("MicroMenuContainer", Enum.EditModeSystem.MicroMenu)
	local bags = MakeSystem("BagsBar", Enum.EditModeSystem.Bags)
	_G.EditModeManagerFrame = manager
	dialog = MakeEditModeDialog()
	H.Event("ADDON_LOADED", "Blizzard_EditMode")
	H.Event("PLAYER_ENTERING_WORLD")
	local D, HB = H.EM.Dialog, H.EM.HideBars
	local function Row(label)
		for _, row in ipairs(D.rows) do if row.spec.label == label then return row end end
	end
	local function Click(label, on)
		local box = rawget(Row(label), "check")
		box.checked = on
		box.scripts.OnClick(box)
	end

	check(micro:IsShown() and bags:IsShown(), "nothing hidden until asked")
	manager:EnterEditMode()
	dialog:AttachToSystemFrame(micro)
	check(Row("Hide Micro Menu"):IsShown() and not Row("Hide Bag Bar"):IsShown(), "each row on its own frame")
	Click("Hide Micro Menu", true)
	check(micro:IsShown() and micro.alpha == HB.FADED, "in Edit Mode: shown faded, so it can be selected")
	check(XpieUI_EditModeDB.layouts.Renamed[("%d:0"):format(Enum.EditModeSystem.MicroMenu)].hidden, "saved per layout")
	manager:ExitEditMode()
	check(not micro:IsShown() and micro.alpha == 1, "Edit Mode closed: hidden")
	micro:Show() -- Blizzard showing it again (gamepad mode off, for example)
	check(not micro:IsShown(), "Blizzard showing it: hidden again")
	check(bags:IsShown(), "the Bag Bar untouched")
	manager:Switch(5)
	check(micro:IsShown(), "another layout: shown")
	manager:Switch(4)
	check(not micro:IsShown(), "back: hidden")
	H.Event("PLAYER_ENTERING_WORLD")
	check(not micro:IsShown(), "after a reload: hidden")
	manager:EnterEditMode()
	dialog:AttachToSystemFrame(bags)
	Click("Hide Bag Bar", true)
	dialog:AttachToSystemFrame(micro)
	Click("Hide Micro Menu", false)
	manager:ExitEditMode()
	check(micro:IsShown() and micro.alpha == 1 and not bags:IsShown(), "unticked: back; the Bag Bar hidden")
	-- Protected in combat (if Blizzard ever makes it so): waits.
	function bags:IsProtected() return true end
	manager:EnterEditMode()
	H.combat = true
	H.Event("PLAYER_REGEN_DISABLED")
	dialog:AttachToSystemFrame(bags)
	Click("Hide Bag Bar", false)
	check(bags.alpha == HB.FADED, "protected, in combat: waits")
	H.combat = false
	H.Event("PLAYER_REGEN_ENABLED")
	check(bags:IsShown() and bags.alpha == 1, "after combat: shown")
	manager:ExitEditMode()
	dialog:Hide()
	_G.EditModeManagerFrame = nil
end

-- Step 4e: Show on Mouseover for action bars ----------------------------------------------------
do
	NewEditMode()
	for k in pairs(XpieUI_EditModeDB.layouts) do XpieUI_EditModeDB.layouts[k] = nil end
	manager.layoutInfo.layouts[4].layoutName = "Renamed"
	function manager:EnterEditMode() self.editModeActive = true end
	function manager:ExitEditMode() self.editModeActive = false end
	Load()
	local over, cursor = nil, nil
	-- 12.x has no global MouseIsOver (it errored in game): only the frame method.
	_G.MouseIsOver = nil
	for _, b in pairs(bars) do b.IsMouseOver = function(self) return self == over end end
	_G.GetCursorInfo = function() return cursor end
	_G.EditModeManagerFrame = manager
	dialog = MakeEditModeDialog()
	H.Event("ADDON_LOADED", "Blizzard_EditMode")
	H.Event("PLAYER_ENTERING_WORLD")
	local D, F = H.EM.Dialog, H.EM.BarFade
	local function Row(label)
		for _, row in ipairs(D.rows) do if row.spec.label == label then return row end end
	end
	local bar = bars[2]
	local box = F.opacityBox
	box.SetText = function(self, t) self.text = t end
	box.GetText = function(self) return self.text end
	F.checkbox.SetEnabled = function(self, on) self.enabled = on end

	check(F.CleanOpacity(-5) == 0 and F.CleanOpacity(140) == 100 and F.CleanOpacity(33.4) == 33 and F.CleanOpacity("x") == nil,
		"faded opacity: whole percent, 0 to 100")
	dialog:AttachToSystemFrame(bar)
	check(Row("Show on Mouseover"):IsShown() and not Row("Faded Opacity"):IsShown(), "the checkbox; opacity once it's on")
	F.checkbox.checked = true
	F.checkbox.scripts.OnClick(F.checkbox)
	check(Row("Faded Opacity"):IsShown(), "on: Faded Opacity shows")
	check(bar.alpha == 0, "faded straight away (0 by default)")
	box.text = "40"
	box.scripts.OnEnterPressed(box)
	check(bar.alpha == 0.4 and XpieUI_EditModeDB.layouts.Renamed["0:2"].fadedOpacity == 40, "Faded Opacity 40: saved, applied")
	-- The mouse over it: fades in over FADE_TIME.
	over = bar
	F.Step(F.FADE_TIME / 2)
	check(bar.alpha > 0.4 and bar.alpha < 1, "fading in")
	F.Step(F.FADE_TIME)
	check(bar.alpha == 1, "shown while the mouse is over it")
	over = nil
	F.Step(F.FADE_TIME)
	check(math.abs(bar.alpha - 0.4) < 1e-9, "faded again after")
	cursor = "spell"
	F.Step(nil)
	check(bar.alpha == 1, "a spell on the cursor: shown, to place it")
	cursor = nil
	F.Step(nil)
	-- Its flyout open.
	local button = bar.actionButtons[1]
	_G.SpellFlyout = { IsShown = function() return true end, GetParent = function() return button end }
	F.Step(nil)
	check(bar.alpha == 1, "its flyout open: shown")
	_G.SpellFlyout = nil
	F.Step(nil)
	check(bars[3].alpha == 1, "other bars untouched")
	-- Edit Mode: fully shown.
	manager:EnterEditMode()
	check(bar.alpha == 1, "Edit Mode: shown")
	manager:ExitEditMode()
	check(math.abs(bar.alpha - 0.4) < 1e-9, "Edit Mode closed: faded")
	-- In combat: still works (alpha only).
	H.combat = true
	H.Event("PLAYER_REGEN_DISABLED")
	over = bar
	F.Step(nil)
	check(bar.alpha == 1, "in combat too")
	over = nil
	H.combat = false
	H.Event("PLAYER_REGEN_ENABLED")
	-- Another layout: not on there.
	manager:Switch(5)
	check(bar.alpha == 1, "another layout: Blizzard's (full)")
	manager:Switch(4)
	check(math.abs(bar.alpha - 0.4) < 1e-9, "back: faded")
	-- The minimap and the quest tracker: the same rows, mouseover only (no flyout or cursor).
	local function MakeOther(name, system)
		local f = CreateFrame("Frame", name)
		f.system, f.systemIndex, f.alpha = system, false, 1
		function f:SetAlpha(v) self.alpha = v end
		function f:GetAlpha() return self.alpha end
		function f:IsMouseOver() return self == over end
		_G[name] = f
		return f
	end
	local minimap = MakeOther("MinimapCluster", Enum.EditModeSystem.Minimap)
	-- Its inner map: the game draws the icons on it, and they ignore alpha (in game).
	minimap.Minimap = CreateFrame("Frame")
	local tracker = MakeOther("ObjectiveTrackerFrame", Enum.EditModeSystem.ObjectiveTracker)
	local micro = MakeOther("MicroMenuContainer", Enum.EditModeSystem.MicroMenu)
	local bagsBar = MakeOther("BagsBar", Enum.EditModeSystem.Bags)
	-- The minimap's icons: gone once it has faded, back as it fades in.
	dialog:AttachToSystemFrame(minimap)
	F.checkbox.checked = true
	F.checkbox.scripts.OnClick(F.checkbox)
	check(minimap.alpha == 0 and not minimap.Minimap:IsShown(), "minimap faded: its icons hidden with the inner map")
	over = minimap
	F.Step(F.FADE_TIME / 2)
	check(minimap.Minimap:IsShown(), "fading in: icons back at once")
	F.Step(F.FADE_TIME)
	over = nil
	F.Step(F.FADE_TIME / 2)
	check(minimap.Minimap:IsShown(), "fading out: icons stay until it's faded")
	F.Step(F.FADE_TIME)
	check(not minimap.Minimap:IsShown(), "faded: hidden again")
	F.checkbox.checked = false
	F.checkbox.scripts.OnClick(F.checkbox)
	check(minimap.Minimap:IsShown() and minimap.alpha == 1, "off: map and icons back")
	-- Hidden by the player (Toggle Minimap binding): we never show it.
	minimap.Minimap:Hide()
	F.checkbox.checked = true
	F.checkbox.scripts.OnClick(F.checkbox)
	over = minimap
	F.Step(nil)
	check(not minimap.Minimap:IsShown(), "a map the player hid stays hidden")
	over = nil
	F.checkbox.checked = false
	F.checkbox.scripts.OnClick(F.checkbox)
	minimap.Minimap:Show()

	for _, f in ipairs({ minimap, tracker, micro, bagsBar }) do
		dialog:AttachToSystemFrame(f)
		check(Row("Show on Mouseover"):IsShown(), f:GetName() .. ": the row")
		F.checkbox.checked = true
		F.checkbox.scripts.OnClick(F.checkbox)
		check(f.alpha == 0, f:GetName() .. ": faded")
		over = f
		F.Step(nil)
		check(f.alpha == 1, f:GetName() .. ": shown under the mouse")
		over = nil
		cursor = "spell"
		F.Step(nil)
		check(f.alpha == 0, f:GetName() .. ": a spell on the cursor doesn't show it")
		cursor = nil
		F.checkbox.checked = false
		F.checkbox.scripts.OnClick(F.checkbox)
		check(f.alpha == 1, f:GetName() .. ": off, shown")
	end

	-- Hide wins over Show on Mouseover (Micro Menu, Bag Bar, Minimap), and the fade gives way cleanly.
	for _, f in ipairs({ minimap, micro }) do
		function f:Show()
			self.shown = true
			if self.hooks.OnShow then self.hooks.OnShow(self) end
		end
		function f:IsProtected() return false end
	end
	local HB = H.EM.HideBars
	dialog:AttachToSystemFrame(minimap)
	check(Row("Hide Minimap"):IsShown(), "Hide Minimap: on the minimap's dialog")
	F.checkbox.checked = true
	F.checkbox.scripts.OnClick(F.checkbox)
	box.text = "30"
	box.scripts.OnEnterPressed(box)
	check(math.abs(minimap.alpha - 0.3) < 1e-9, "minimap faded to 30%")
	local hideBox = rawget(Row("Hide Minimap"), "check")
	hideBox.checked = true
	hideBox.scripts.OnClick(hideBox)
	check(not minimap:IsShown(), "Hide Minimap: hidden")
	check(not F.Get(minimap) and not F.checkbox.enabled, "while hidden: mouseover off and greyed out")
	manager:EnterEditMode()
	check(minimap:IsShown() and minimap.alpha == HB.FADED, "Edit Mode: shown at Hide's faded look, not the fade's")
	manager:ExitEditMode()
	hideBox.checked = false
	hideBox.scripts.OnClick(hideBox)
	F.Step(nil)
	check(minimap:IsShown() and math.abs(minimap.alpha - 0.3) < 1e-9, "unhidden: back to its mouseover fade")
	F.checkbox.checked = false
	F.checkbox.scripts.OnClick(F.checkbox)
	check(minimap.alpha == 1, "mouseover off: full")
	_G.MinimapCluster, _G.ObjectiveTrackerFrame, _G.MicroMenuContainer, _G.BagsBar = nil, nil, nil, nil

	-- Off: full again, and its opacity cleared with it.
	dialog:AttachToSystemFrame(bar)
	F.checkbox.checked = false
	F.checkbox.scripts.OnClick(F.checkbox)
	check(bar.alpha == 1 and XpieUI_EditModeDB.layouts.Renamed == nil, "off: shown, nothing left saved")
	check(not F.ticker:IsShown(), "no bar to watch: the check stops")
	dialog:Hide()
	_G.EditModeManagerFrame = nil
	_G.GetCursorInfo = nil
end

-- Step 8.16: the layout library (DESIGN §8.16) -----------------------------------------------------
-- Blizzard's export is faked as a string naming the layout; Blizzard's Import dialog as its edit box
-- (EditModeDialogs.xml:96-105); ImportLayout as MakeNewLayout (EditModeManager.lua:1567-1589, 1642-1645):
-- it refuses an empty name, adds the layout, makes it active, and the layouts reload.
do
	local VAR = "XPIEUI_EDITMODE_LIBRARY_LAYOUT"
	local importDialog, f
	-- A login (or /reload) as `name`, with fresh Edit Mode stand-ins.
	local function Login(name)
		_G.UnitName = function() return name end
		_G.EditModeManagerFrame = nil -- Blizzard_EditMode arrives after us (ADDON_LOADED below)
		NewEditMode()
		-- Show on Mouseover is among the settings carried (BarFade.lua asks the bar).
		for _, bar in pairs(bars) do bar.IsMouseOver = function() return false end end
		Load()
		_G.C_EditMode = { ConvertLayoutInfoToString = function(info)
			return ("EXPORT[%s/%d]"):format(info.layoutName, info.layoutType)
		end }
		function manager:HasActiveChanges() return self.hasActiveChanges == true end
		function manager:ImportLayout(info, layoutType, layoutName)
			if layoutName == "" then return end
			info.layoutName, info.layoutType = layoutName, layoutType
			table.insert(self.layoutInfo.layouts, info)
			self:Switch(#self.layoutInfo.layouts)
		end
		importDialog = CreateFrame("Frame", "EditModeImportLayoutDialog")
		importDialog.ImportBox = CreateFrame("Frame", nil, importDialog)
		importDialog.ImportBox.EditBox = { GetText = function(self) return self.text end }
		_G.EditModeManagerFrame = manager
		dialog = MakeEditModeDialog()
		H.Event("ADDON_LOADED", "Blizzard_EditMode")
		H.Event("PLAYER_ENTERING_WORLD")
		f = nil
	end
	-- The player pastes `text` into Blizzard's Import dialog and imports it as `layoutName`.
	local function Import(text, layoutType, layoutName)
		importDialog.ImportBox.EditBox.text = text
		manager:ImportLayout({ systems = {} }, layoutType, layoutName)
	end
	local LB
	-- Our dialog, with the parts the harness's frames don't keep (text, enabled).
	local function Dialog(mode, name)
		if mode then
			H.settingsButtons[mode](nil)
		end
		f = LB.dialog
		if not rawget(f.box, "tracked") then
			f.box.tracked = true
			f.box.GetText = function(self) return self.buttonText end
			f.accept.SetEnabled = function(self, on) self.enabled = on end
			f.note.SetTextColor = function(self, r) self.red = r == 1 and true or false end
			LB.UpdateDialog()
		end
		return f
	end
	local function TypeName(text)
		f.box:SetText(text)
		f.box.scripts.OnTextChanged(f.box, true)
	end
	local function Accept() f.accept.scripts.OnClick(f.accept) end
	local function Pick(name) H.settings[VAR].set(name) end
	local function Entry(name)
		for _, e in ipairs(XpieUI_EditModeDB.library) do if e.name == name then return e end end
	end

	XpieUI_EditModeDB.library = nil
	for k in pairs(XpieUI_EditModeDB.layouts) do XpieUI_EditModeDB.layouts[k] = nil end
	Login("Xpie")
	LB = H.EM.Library
	check(LB and LB.ready, "hooked Blizzard's ImportLayout")
	check(type(XpieUI_EditModeDB.library) == "table" and #XpieUI_EditModeDB.library == 0, "the library starts empty")
	local choices = H.settingsChoices[VAR]()
	check(#choices == 1 and choices[1].value == "" and choices[1].label == "None", "the dropdown says None")
	for _, label in ipairs({ "Save Current Layout", "Load Saved Layout", "Rename Saved Layout", "Delete Saved Layout" }) do
		check(H.settingsButtons[label] ~= nil, "a button on our page: " .. label)
	end
	-- The buttons by mode, for Dialog(mode).
	H.settingsButtons.save = H.settingsButtons["Save Current Layout"]
	H.settingsButtons.load = H.settingsButtons["Load Saved Layout"]
	H.settingsButtons.rename = H.settingsButtons["Rename Saved Layout"]
	H.settingsButtons.delete = H.settingsButtons["Delete Saved Layout"]

	-- Our settings in the account layout "Mine" (active): strata and mouseover on Action Bar 2.
	H.EM.Strata.Set(bars[2], "strata", "HIGH")
	XpieUI_EditModeDB.layouts.Mine["0:2"].mouseover = true

	-- Save: named after the layout to start with; Blizzard's string and our settings are kept.
	Dialog("save")
	check(f:IsShown() and LB.state.mode == "save" and f.box:GetText() == "Mine", "Save opens our dialog, named after the layout")
	check(f.accept.enabled, "a new name can be saved")
	TypeName("Raid")
	Accept()
	local raid = Entry("Raid")
	check(raid and raid.layout == "EXPORT[Mine/1]", "saved with Blizzard's export string")
	check(raid.extras["0:2"].strata == "HIGH" and raid.extras["0:2"].mouseover == true, "and our settings for that layout")
	XpieUI_EditModeDB.layouts.Mine["0:2"].strata = "LOW"
	check(raid.extras["0:2"].strata == "HIGH", "a copy, not the layout's own table")
	XpieUI_EditModeDB.layouts.Mine["0:2"].strata = "HIGH"
	check(not f:IsShown() and H.settings[VAR].get() == "Raid", "the dialog closes and the dropdown shows it")
	choices = H.settingsChoices[VAR]()
	check(#choices == 1 and choices[1].value == "Raid", "the dropdown lists it")

	-- Names: not empty, not taken.
	Dialog("save")
	TypeName("Raid")
	check(not f.accept.enabled and f.note.red and LB.state.problem ~= nil, "a used name: Save is off, with a red reason")
	Accept()
	check(#XpieUI_EditModeDB.library == 1, "and nothing is saved")
	TypeName("   ")
	check(not f.accept.enabled, "an empty name: off")
	f.box.scripts.OnEscapePressed(f.box)
	check(not f:IsShown(), "Escape closes it")
	check(select(2, LB.Save("Raid")) ~= nil and #XpieUI_EditModeDB.library == 1, "Save refuses a used name")

	-- Unsaved Edit Mode changes: refused, as Blizzard refuses New Layout then.
	manager.hasActiveChanges = true
	check(LB.SaveProblem() ~= nil and LB.Save("Unsaved") == nil, "unsaved changes: not saved")
	Dialog("save")
	TypeName("Unsaved")
	check(not f.accept.enabled, "and the dialog's Save is off")
	f:Hide()
	manager.hasActiveChanges = false

	-- A character layout: its settings come from char:<Name-Realm>:<layout>.
	manager:Switch(6)
	H.EM.Strata.Set(bars[3], "level", 40)
	Dialog("save")
	TypeName("Alt")
	Accept()
	local alt = Entry("Alt")
	check(alt.layout == "EXPORT[Mine/2]" and alt.extras["0:3"].level == 40 and alt.extras["0:2"] == nil,
		"a character layout: saved with that character's settings for it")
	-- A preset: no settings of ours.
	manager:Switch(1)
	Dialog("save")
	TypeName("Plain")
	Accept()
	check(Entry("Plain").layout == "EXPORT[Modern/0]" and Entry("Plain").extras == nil, "a preset: Blizzard's string only")
	manager:Switch(4)

	-- Rename.
	Pick("Raid")
	Dialog("rename")
	check(LB.state.mode == "rename" and f.box:GetText() == "Raid" and f.accept.enabled, "Rename starts from its name")
	TypeName("Alt")
	check(not f.accept.enabled, "not to a name in use")
	TypeName("Raid Night")
	Accept()
	check(Entry("Raid Night") == raid and Entry("Raid") == nil, "renamed")
	check(H.settings[VAR].get() == "Raid Night", "the dropdown follows")

	-- Delete.
	Pick("Alt")
	Dialog("delete")
	check(LB.state.mode == "delete" and not f.box:IsShown() and f.title:GetText():find("Alt", 1, true), "Delete asks first")
	f.cancel.scripts.OnClick(f.cancel)
	check(Entry("Alt") ~= nil, "No keeps it")
	Dialog("delete")
	Accept()
	check(Entry("Alt") == nil and #XpieUI_EditModeDB.library == 2, "Yes deletes it")
	check(H.settings[VAR].get() == "", "and nothing is picked")
	H.settingsButtons.load(nil)
	check(not LB.dialog:IsShown(), "Load with nothing picked does nothing")

	-- Another character: the library is account-wide.
	Login("Other")
	LB = H.EM.Library
	check(#XpieUI_EditModeDB.library == 2, "the library survives a reload and is there for another character")
	H.settingsButtons.load = H.settingsButtons["Load Saved Layout"]
	H.settingsButtons.save = H.settingsButtons["Save Current Layout"]
	Pick("Raid Night")
	Dialog("load")
	check(LB.state.mode == "load" and f.box:GetText() == "EXPORT[Mine/1]", "Load shows Blizzard's string, ready to copy")
	check(f.note:GetText():find("Ctrl+C", 1, true) and f.accept.enabled and not f.cancel:IsShown(), "with how to use it")
	f.box.buttonText = "typed over"
	f.box.scripts.OnTextChanged(f.box, true)
	check(f.box:GetText() == "EXPORT[Mine/1]", "it can't be typed over")
	Accept()
	check(not f:IsShown(), "Okay closes it")

	-- The player imports it with Blizzard's own dialog, as a character layout: our settings come back
	-- under this character's key, and apply.
	Import("EXPORT[Mine/1]\n", 2, "Raid")
	local key = "char:Other-Realm:Raid"
	check(XpieUI_EditModeDB.layouts[key] and XpieUI_EditModeDB.layouts[key]["0:2"].strata == "HIGH"
		and XpieUI_EditModeDB.layouts[key]["0:2"].mouseover == true, "imported: its settings come back under " .. key)
	check(bars[2].strata == "HIGH", "and apply, as the new layout is the active one")
	check(XpieUI_EditModeDB.layouts[key] ~= Entry("Raid Night").extras, "a copy of the library's")
	-- As an account layout, with no Load first (the string pasted from anywhere).
	Import("EXPORT[Mine/1]", 1, "Shared")
	check(XpieUI_EditModeDB.layouts.Shared["0:2"].strata == "HIGH", "an account layout: under its name")
	-- Not a library string: ours untouched.
	Import("EXPORT[Elsewhere/1]", 1, "Theirs")
	check(XpieUI_EditModeDB.layouts.Theirs == nil, "a string from elsewhere: nothing of ours added")
	-- Blizzard refused the import: nothing.
	Import("EXPORT[Mine/1]", 1, "")
	check(XpieUI_EditModeDB.layouts[""] == nil, "a refused import: nothing")
	-- An entry with no settings clears stale ones left under that name.
	XpieUI_EditModeDB.layouts.Fresh = { ["0:2"] = { strata = "LOW" } }
	Import("EXPORT[Modern/0]", 1, "Fresh")
	check(XpieUI_EditModeDB.layouts.Fresh == nil, "an entry with no settings: the new layout starts clean")

	-- The same string saved twice: the one last opened with Load wins.
	manager:Switch(4)
	XpieUI_EditModeDB.library[#XpieUI_EditModeDB.library + 1] =
		{ name = "Twin", layout = "EXPORT[Mine/1]", extras = { ["0:5"] = { level = 7 } } }
	Pick("Twin")
	Dialog("load")
	Accept()
	Import("EXPORT[Mine/1]", 1, "Twin Copy")
	check(XpieUI_EditModeDB.layouts["Twin Copy"]["0:5"].level == 7, "two entries, one string: the one loaded")

	importDialog:Hide()
	_G.UnitName = function() return "Xpie" end
	_G.EditModeManagerFrame, _G.C_EditMode, _G.EditModeImportLayoutDialog = nil, nil, nil
end

-- XpieUI: Core too old ----------------------------------------------------------------------------
-- Core.lua's libs list covers every XpieUI:Lib lookup, and every file after Core.lua stops (guard)
-- before its first lookup.
do
	local libs = H.EM.options.libs
	local afterCore, missing, unguarded = false, {}, {}
	for _, file in ipairs(H.ReadToc(mainToc)) do
		local f = assert(io.open(root .. "/" .. file, "rb"))
		local text = f:read("*a")
		f:close()
		for name, version in text:gmatch('XpieUI:Lib%("(%w+)", (%d+)%)') do
			if not libs[name] or libs[name] < tonumber(version) then
				missing[#missing + 1] = file .. ": " .. name .. " " .. version
			end
		end
		if afterCore then
			local guard = text:find("\nif not EM then return end", 1, true)
			local lookup = text:find("XpieUI:Lib(", 1, true)
			if not guard or (lookup and lookup < guard) then unguarded[#unguarded + 1] = file end
		end
		afterCore = afterCore or file == "Core.lua"
	end
	check(#missing == 0, "Core.lua's libs list covers every lib lookup: " .. table.concat(missing, ", "))
	check(#unguarded == 0, "files after Core.lua stop before their lib lookups when off: " .. table.concat(unguarded, ", "))
end

-- A core without one of those libs (here Settings): no Lua error, addon off, and only a debug line says why.
do
	local LoadAddon = H.LoadAddon
	H.LoadAddon = function(dir, name)
		local ns = LoadAddon(dir, name)
		if name == "XpieUI-Core" then XpieUI.libs.Settings = nil end
		return ns
	end
	for _, debug in ipairs({ false, true }) do
		XpieUI_CoreDB = { debug = debug }
		H.chat = {}
		local ok, err = pcall(H.Load, { MAIN })
		check(ok, "an old core loads with no Lua error: " .. tostring(err))
		check(H.ns["XpieUI-EditMode"].EM == nil and XpieUI:GetAddon("editmode") == nil, "Edit Mode stays off")
		local text = table.concat(H.chat, "\n")
		if debug then
			check(text:find("needs a newer XpieUI: Core", 1, true) and text:find("Settings", 1, true),
				"debug on: debug lines say it needs a newer XpieUI: Core, and which lib: " .. text)
		else
			check(#H.chat == 0, "debug off: nothing in chat (no addon name in game): " .. text)
		end
	end
	H.LoadAddon = LoadAddon
	XpieUI_CoreDB = nil
end

io.write(("ALL %d CHECKS PASS\n"):format(passed))
