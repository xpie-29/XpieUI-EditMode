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
