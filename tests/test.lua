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
end

do
	local EM = H.EM
	local dialog = MakeEditModeDialog()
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
	check(D.anchorRow.Value:GetText() == "" and D.positionRow.Value:GetText() == "", "blank while nothing is selected")

	-- Selecting a frame: anchor and screen pixels (UI scale 0.64 at 1080p, so 1 unit = 0.9 px).
	local bar = MakeSystemFrame({ point = "TOPLEFT", rel = UIParent, relPoint = "TOPLEFT", x = 100, y = -50, scale = 0.64 })
	dialog:AttachToSystemFrame(bar)
	check(dialog.updates == 1, "Blizzard's own dialog update still runs")
	check(D.anchorRow.Value:GetText() == "Screen, top left", "names the anchor: " .. D.anchorRow.Value:GetText())
	check(D.positionRow.Value:GetText() == "X 90   Y -45", "shows screen pixels: " .. D.positionRow.Value:GetText())

	-- A move (drag, arrow key, reset) updates the dialog for the attached frame: so do our rows.
	bar.o.x = 110
	dialog:UpdateDialog(MakeSystemFrame({ point = "CENTER", x = 0, y = 0, scale = 1 }))
	check(D.positionRow.Value:GetText() == "X 90   Y -45", "an update for another frame leaves our rows alone")
	dialog:UpdateDialog(bar)
	check(D.positionRow.Value:GetText() == "X 99   Y -45", "an update for the selected frame refreshes them")

	-- Anchored to another Edit Mode frame: its own name.
	local player = MakeSystemFrame({ point = "CENTER", x = 0, y = 0, scale = 1, name = "Player Frame" })
	local target = MakeSystemFrame({ point = "BOTTOMLEFT", rel = player, relPoint = "BOTTOMRIGHT", x = 10, y = 0, scale = 1 })
	dialog:AttachToSystemFrame(target)
	check(D.anchorRow.Value:GetText() == "Player Frame, bottom right", "names an Edit Mode anchor: " .. D.anchorRow.Value:GetText())
	check(D.positionRow.Value:GetText() == "X 14   Y 0", "1.0 at 1080p: 10 units is 14 px")

	-- In one of Blizzard's containers (default position): said so, not the container's name.
	local container = CreateFrame("Frame", "UIParentBottomManagedFrameContainer")
	local managed = MakeSystemFrame({ point = "BOTTOM", relPoint = "BOTTOM", x = 0, y = 0, scale = 1,
		parent = container, default = true })
	dialog:AttachToSystemFrame(managed)
	check(D.anchorRow.Value:GetText() == "Default position, bottom", "a managed frame: " .. D.anchorRow.Value:GetText())

	-- The game refusing to say where a frame is: blank rows, no Lua error.
	local refuses = MakeSystemFrame({ fails = true, scale = 1 })
	local ok, err = pcall(dialog.AttachToSystemFrame, dialog, refuses)
	check(ok and D.positionRow.Value:GetText() == "", "a frame that won't give its position: blank rows: " .. tostring(err))

	-- Closing the dialog (deselect, leaving Edit Mode) blanks them.
	dialog:AttachToSystemFrame(bar)
	dialog:Hide()
	check(D.anchorRow.Value:GetText() == "" and D.positionRow.Value:GetText() == "", "blank once the dialog closes")
	check(rawget(dialog, "attachedToSystem") == nil, "Blizzard's own OnHide still runs")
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
