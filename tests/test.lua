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
