-- The layout library (DESIGN.md §8.16): saved layouts beyond Blizzard's 5 account and 5 character
-- slots, account-wide, so any character can load any of them. Its controls are on our Options > AddOns
-- page (Options.lua); naming, deleting and copying use a small dialog of our own built like Edit Mode's
-- layout dialogs (EditModeDialogs.xml:28-63: DialogBorderTemplate, a 260 x 32 InputBoxTemplate, two
-- 130 x 22 UIPanelButtonTemplate buttons).
--
--   XpieUI_EditModeDB.library[i] = { name = "Raid", layout = "<Blizzard's export string>", extras = { ... } }
--     layout: C_EditMode.ConvertLayoutInfoToString of the active layout, as Blizzard's own "Copy to
--             Clipboard" makes it (EditModeManager.lua:1618-1622).
--     extras: a copy of XpieUI_EditModeDB.layouts[that layout's key] (strata, gryphons, bar art, chat
--             width, hidden frames, mouseover), or nil if it had none.
--
-- Reading is ours; writing a layout is Blizzard's and the player's (DEV.md §9). We never call Blizzard's
-- import, never fill its Import dialog, never write Edit Mode's saved data. "Load" shows the entry's
-- string ready to copy; the player opens Edit Mode's own Import, pastes it and names it. Blizzard's
-- ImportLayout then makes the new layout, and our post-hook on it sees the pasted text: if it is a library
-- entry's, that entry's extras go under the new layout's key (Strata.LayoutKey) and are applied.
local _, ns = ...
local EM = ns.EM
if not EM then return end -- XpieUI: Core too old (Core.lua)
local L = EM.L
local Strata = EM.Strata
local S = XpieUI:Lib("Settings", 2)

local Library = {}
EM.Library = Library

Library.MAX_NAME = 30 -- as Blizzard's layout names (EditModeDialogs.xml:12)

local function Trim(text)
	return (tostring(text or ""):match("^%s*(.-)%s*$"))
end

-- Entries -------------------------------------------------------------------------------------------

function Library.Entries()
	return EM.db and EM.db.library or {}
end

function Library.Find(name)
	for index, entry in ipairs(Library.Entries()) do
		if entry.name == name then return entry, index end
	end
end

-- Names in order, for the dropdown.
function Library.Names()
	local names = {}
	for _, entry in ipairs(Library.Entries()) do names[#names + 1] = entry.name end
	table.sort(names, function(a, b) return a:lower() < b:lower() end)
	return names
end

-- Why `name` can't be used (nil when it can). `except`: the entry being renamed.
function Library.NameProblem(name, except)
	name = Trim(name)
	if name == "" then
		return HUD_EDIT_MODE_ERROR_ENTER_NAME or L["Enter a name."]
	end
	local found = Library.Find(name)
	if found and found.name ~= except then
		return HUD_EDIT_MODE_ERROR_DUPLICATE_NAME or L["That name is already used."]
	end
end

-- The active layout as Blizzard exports it, and its info. Reading only: GetActiveLayoutInfo is a getter
-- (EditModeManager.lua:1527-1533) and the export is the C function Blizzard's own Copy to Clipboard uses.
function Library.ExportActive()
	local manager = EditModeManagerFrame
	local info = manager and manager.GetActiveLayoutInfo and manager:GetActiveLayoutInfo()
	if not info or not C_EditMode or not C_EditMode.ConvertLayoutInfoToString then
		return nil
	end
	local ok, text = pcall(C_EditMode.ConvertLayoutInfoToString, info)
	if ok and type(text) == "string" and text ~= "" then
		return text, info
	end
end

-- Why the current layout can't be saved now (nil when it can).
function Library.SaveProblem()
	if not EM.dbWritable then
		return L["Settings can't be saved right now."]
	end
	local manager = EditModeManagerFrame
	if not manager then
		return L["Edit Mode isn't available."]
	end
	-- Unsaved Edit Mode changes would go into the library but not into the layout (Blizzard disables New
	-- Layout the same way, EditModeLayoutManagerUtil.lua:10-20).
	if manager.HasActiveChanges and manager:HasActiveChanges() then
		return HUD_EDIT_MODE_UNSAVED_CHANGES or L["You have unsaved changes."]
	end
	if not Library.ExportActive() then
		return L["This layout can't be saved."]
	end
end

-- Saves the active layout, with our settings for it, as `name`. Returns the entry, or nil and why not.
function Library.Save(name)
	name = Trim(name)
	local problem = Library.NameProblem(name) or Library.SaveProblem()
	if problem then
		return nil, problem
	end
	local text, info = Library.ExportActive()
	local extras = EM.db.layouts[Strata.LayoutKey(info)]
	local entry = { name = name, layout = text, extras = extras and next(extras) and CopyTable(extras) or nil }
	table.insert(EM.db.library, entry)
	return entry
end

function Library.Rename(old, new)
	new = Trim(new)
	local entry = Library.Find(old)
	if not entry or not EM.dbWritable then
		return nil
	end
	local problem = Library.NameProblem(new, old)
	if problem then
		return nil, problem
	end
	entry.name = new
	if Library.pending == old then Library.pending = new end
	return entry
end

function Library.Delete(name)
	local entry, index = Library.Find(name)
	if not entry or not EM.dbWritable then
		return false
	end
	table.remove(EM.db.library, index)
	if Library.pending == name then Library.pending = nil end
	return true
end

-- The entry whose export string is `text` (the one last opened with Load first, if two match).
function Library.Match(text)
	text = Trim(text)
	if text == "" then
		return nil
	end
	local pending = Library.pending and Library.Find(Library.pending)
	if pending and Trim(pending.layout) == text then
		return pending
	end
	for _, entry in ipairs(Library.Entries()) do
		if Trim(entry.layout) == text then return entry end
	end
end

-- Loading: after Blizzard's import ----------------------------------------------------------------

-- What the player pasted into Blizzard's Import dialog (a read of its edit box: EditModeDialogs.xml:96-105,
-- EditModeDialogs.lua:283-285).
local function PastedText()
	local dialog = EditModeImportLayoutDialog
	local box = dialog and rawget(dialog, "ImportBox")
	box = box and rawget(box, "EditBox")
	return box and box:GetText()
end

local function LayoutExists(key)
	local info = EditModeManagerFrame and EditModeManagerFrame.layoutInfo
	for _, layout in ipairs(info and info.layouts or {}) do
		if Strata.LayoutKey(layout) == key then return true end
	end
	return false
end

-- Post-hook of EditModeManagerFrame:ImportLayout(newLayoutInfo, layoutType, layoutName)
-- (EditModeManager.lua:1642-1645), called from the Import dialog's accept (:1266-1268). Blizzard has made
-- and saved the layout by now (MakeNewLayout, :1567-1589).
function Library.OnImport(_, _, layoutType, layoutName)
	local entry = Library.Match(PastedText())
	if not entry or not EM.dbWritable then
		return
	end
	local key = Strata.LayoutKey({ layoutName = layoutName, layoutType = layoutType })
	if not key or not LayoutExists(key) then
		return -- Blizzard refused it (an invalid name)
	end
	EM.db.layouts[key] = entry.extras and CopyTable(entry.extras) or nil
	Library.pending = nil
	Strata.ApplyAll()
end

function Library.Init()
	if Library.ready or not EditModeManagerFrame or not EditModeManagerFrame.ImportLayout then
		return
	end
	Library.ready = true
	hooksecurefunc(EditModeManagerFrame, "ImportLayout", Library.OnImport)
end

EM:On("DIALOG_READY", Library.Init)
EM:On("ENTERING_WORLD", Library.Init)
EM:On("ADDON_LOADED", function(_, name)
	if name == "Blizzard_EditMode" then Library.Init() end
end)

-- Our dialog ------------------------------------------------------------------------------------------

local MODES = {
	save = { title = L["Save Layout"], accept = SAVE or L["Save"], cancel = CANCEL or L["Cancel"], box = true, height = 150 },
	rename = { title = L["Rename Saved Layout"], accept = SAVE or L["Save"], cancel = CANCEL or L["Cancel"], box = true, height = 150 },
	delete = { title = L['Delete the saved layout "%s"?'], accept = YES or L["Yes"], cancel = NO or L["No"], height = 120 },
	load = {
		title = L["Load \"%s\""], accept = OKAY or L["Okay"], box = true, height = 190, readOnly = true,
		note = L["Press Ctrl+C to copy it. Then, in Edit Mode, choose Import from the Layout menu, paste it and name the new layout. Its settings come with it."],
	},
}
Library.MODES = MODES

-- What the dialog shows: mode, entry (its name), text (the box's starting text), problem (why not).
-- Kept here, not on the frame.
local state = {}
Library.state = state

local function Build()
	local f = CreateFrame("Frame", nil, UIParent)
	f:SetSize(320, 150)
	f:SetPoint("CENTER")
	f:SetFrameStrata("DIALOG") -- above Options (SettingsPanel is HIGH, Blizzard_SettingsPanel.xml:4)
	f:SetFrameLevel(100)
	f:EnableMouse(true)
	f:Hide()
	f.border = CreateFrame("Frame", nil, f, "DialogBorderTemplate")
	f.title = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	f.title:SetWidth(250)
	f.title:SetPoint("TOP", 0, -20)
	f.box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	f.box:SetSize(260, 32)
	f.box:SetPoint("TOP", 0, -40)
	f.box:SetAutoFocus(false)
	f.box:SetFontObject("ChatFontNormal")
	f.note = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	f.note:SetWidth(270)
	f.note:SetPoint("TOP", f.box, "BOTTOM", 0, -4)
	f.note:SetJustifyH("LEFT")
	f.note:SetWordWrap(true)
	f.accept = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	f.accept:SetSize(130, 22)
	f.accept:SetPoint("BOTTOMLEFT", 25, 25)
	f.cancel = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	f.cancel:SetSize(130, 22)
	f.cancel:SetPoint("BOTTOMRIGHT", -25, 25)

	f.accept:SetScript("OnClick", function() Library.Accept() end)
	f.cancel:SetScript("OnClick", function() f:Hide() end)
	f.box:SetScript("OnEnterPressed", function() Library.Accept() end)
	f.box:SetScript("OnEscapePressed", function() f:Hide() end)
	f.box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
	f.box:SetScript("OnTextChanged", function(self, userInput)
		local mode = MODES[state.mode]
		if mode and mode.readOnly and userInput then
			-- Copy only: put the text back as it was.
			self:SetText(state.text or "")
			self:HighlightText()
			return
		end
		Library.UpdateDialog()
	end)
	return f
end

-- Opens the dialog: mode "save", "rename", "delete" or "load", for the entry named `name` (not for save).
function Library.ShowDialog(mode, name)
	local spec = MODES[mode]
	local entry = name and Library.Find(name)
	if not spec or (mode ~= "save" and not entry) then
		return nil
	end
	Library.dialog = Library.dialog or Build()
	local f = Library.dialog
	state.mode, state.entry, state.problem = mode, name, nil
	f.title:SetText(spec.title:find("%s", 1, true) and spec.title:format(name) or spec.title)
	f.accept:SetText(spec.accept)
	f.cancel:SetText(spec.cancel or "")
	f.cancel:SetShown(spec.cancel ~= nil)
	f.accept:ClearAllPoints()
	if spec.cancel then
		f.accept:SetPoint("BOTTOMLEFT", 25, 25)
	else
		f.accept:SetPoint("BOTTOM", 0, 25)
	end
	f.box:SetShown(spec.box == true)
	f.box:SetMaxLetters(spec.readOnly and 0 or Library.MAX_NAME)
	if mode == "save" then
		local _, info = Library.ExportActive()
		state.text = info and info.layoutName or ""
	elseif mode == "rename" then
		state.text = entry.name
	elseif mode == "load" then
		state.text = entry.layout
		Library.pending = entry.name -- matched first when Blizzard imports it
	else
		state.text = ""
	end
	f:SetHeight(spec.height)
	f:Show()
	f.box:SetText(state.text)
	if spec.box then
		f.box:SetFocus()
		f.box:HighlightText()
	end
	Library.UpdateDialog()
	return f
end

-- The note line and the accept button: a red reason while the name can't be used.
function Library.UpdateDialog()
	local f = Library.dialog
	if not f or not state.mode then
		return
	end
	local spec = MODES[state.mode]
	local problem
	if state.mode == "save" then
		problem = Library.NameProblem(f.box:GetText()) or Library.SaveProblem()
	elseif state.mode == "rename" then
		problem = Library.NameProblem(f.box:GetText(), state.entry)
	end
	if problem then
		f.note:SetText(problem)
		f.note:SetTextColor(1, 0.125, 0.125) -- RED_FONT_COLOR
	else
		f.note:SetText(spec.note or "")
		f.note:SetTextColor(1, 1, 1)
	end
	state.problem = problem
	f.accept:SetEnabled(problem == nil)
end

function Library.Accept()
	local f = Library.dialog
	if not f or not state.mode or state.problem then
		return
	end
	local mode, name = state.mode, state.entry
	if mode == "save" then
		local entry = Library.Save(f.box:GetText())
		if not entry then return end
		Library.Select(entry.name)
	elseif mode == "rename" then
		local entry = Library.Rename(name, f.box:GetText())
		if not entry then return end
		Library.Select(entry.name)
	elseif mode == "delete" then
		Library.Delete(name)
		Library.Select(nil)
	end
	f:Hide()
end

-- Options > AddOns ------------------------------------------------------------------------------------

-- The entry picked in the dropdown (not saved: it's only which one the buttons act on).
function Library.Selected()
	return Library.selected and Library.Find(Library.selected) and Library.selected or nil
end

function Library.Select(name)
	Library.selected = name
	local setting = Library.setting
	if type(setting) == "table" and setting.SetValue then
		setting:SetValue(name or "")
	end
end

-- Adds the section to our page (called by Options.lua once the page exists).
function Library.AddToPage(category, layout)
	if not category or not layout then
		return
	end
	S:Header(layout, L["Saved Layouts"])
	local _, setting = S:Dropdown(EM, category, "LIBRARY_LAYOUT", L["Saved Layout"], "",
		function() return Library.Selected() or "" end,
		function(value) Library.selected = value ~= "" and value or nil end,
		function()
			local names = Library.Names()
			if #names == 0 then
				return { { "", NONE or L["None"] } }
			end
			local choices = {}
			for _, name in ipairs(names) do choices[#choices + 1] = { name, name } end
			return choices
		end,
		L["Layouts saved here can be loaded on any of your characters, beyond Edit Mode's own limit."])
	Library.setting = setting
	S:Button(layout, L["Save Current Layout"], SAVE or L["Save"], function()
		Library.ShowDialog("save")
	end, L["Saves the layout you're using, with all its settings."])
	S:Button(layout, L["Load Saved Layout"], L["Load"], function()
		local name = Library.Selected()
		if name then Library.ShowDialog("load", name) end
	end, L["Shows the saved layout ready to copy into Edit Mode's Import, as a new layout."])
	S:Button(layout, L["Rename Saved Layout"], L["Rename"], function()
		local name = Library.Selected()
		if name then Library.ShowDialog("rename", name) end
	end)
	S:Button(layout, L["Delete Saved Layout"], DELETE or L["Delete"], function()
		local name = Library.Selected()
		if name then Library.ShowDialog("delete", name) end
	end)
end
