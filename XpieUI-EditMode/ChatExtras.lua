-- More rows in the Chat Frame's Edit Mode dialog (DESIGN.md §7.12; build step 4b):
--   Narrow Width        the chat frame down to 200 wide (Edit Mode stops at 250). Per layout.
--   Edit Box at Top     every chat window's edit box above it, not below. Account-wide.
--   Color Names by Class  the game's own chatClassColorOverride setting ("0" = every channel).
--   Timestamps          the game's own showTimestamps setting (Options > Social > Chat Timestamps).
--
-- Taint (DEV.md §5, "As built", step 4b): the two game settings change through C_CVar only. Blizzard reads
-- them back from the game each time (ChatFrameUtil.lua:860-911; Blizzard_Setting.lua:279-282), never from a
-- Lua value we wrote, so chat messages (which carry secret values in 12.x) are never touched by our code.
-- The chat frame and its edit boxes aren't protected: we only call SetWidth, SetResizeBounds,
-- ClearAllPoints and SetPoint on them.
local _, ns = ...
local EM = ns.EM
if not EM then return end -- XpieUI: Core too old (Core.lua)
local L = EM.L
local Dialog = EM.Dialog
local Strata = EM.Strata
local Chat = EM.Chat

local Extras = {}
EM.ChatExtras = Extras

-- Narrow width --------------------------------------------------------------------------------------

-- Edit Mode's chat Width slider: 250 to 800 (EditModeSettingDisplayInfo.lua:584-597).
Extras.BLIZZARD_MIN_WIDTH = 250
Extras.MIN_WIDTH = 200

-- Our width, or nil: whole numbers from MIN_WIDTH up to (not including) Blizzard's minimum.
function Extras.CleanWidth(value)
	value = tonumber(value)
	if not value then return nil end
	value = math.floor(value + 0.5)
	if value >= Extras.BLIZZARD_MIN_WIDTH then return nil end
	return math.max(Extras.MIN_WIDTH, value)
end

-- The width Edit Mode last gave the chat frame, and the one we set on top of it (nil: none).
local blizzardWidth, ourWidth
local savedBounds

local function ChatFrame()
	local frame = ChatFrame1
	return Chat.IsChatFrame(frame) and frame or nil
end

function Extras.GetWidth(frame)
	local entry = Strata.Get(frame)
	return entry and entry.width
end

-- Blizzard's width, as Edit Mode set it (ours not counted).
function Extras.BlizzardWidth(frame)
	if not ourWidth or not blizzardWidth then
		blizzardWidth = math.floor(frame:GetWidth() + 0.5)
	end
	return blizzardWidth
end

-- Ours applies only while Blizzard's Width is at its minimum (DESIGN.md §7.12).
function Extras.CanNarrow(frame)
	return Extras.BlizzardWidth(frame) <= Extras.BLIZZARD_MIN_WIDTH
end

function Extras.ApplyWidth()
	local frame = ChatFrame()
	if not frame or not EM.db then return end
	local blizzard = Extras.BlizzardWidth(frame)
	local want = Extras.GetWidth(frame)
	if want and Extras.CanNarrow(frame) then
		-- The chat frame's own limit is also 250 (FloatingChatFrame.xml:450-457): lower it for ours.
		if not savedBounds then
			savedBounds = { frame:GetResizeBounds() }
		end
		local _, minH, maxW, maxH = unpack(savedBounds)
		frame:SetResizeBounds(Extras.MIN_WIDTH, minH or 120, maxW or 800, maxH or 800)
		frame:SetWidth(want)
		ourWidth = want
	else
		-- Edit Mode may already have put its own width back (UpdateSystemSettingWidth): only the limit then.
		if ourWidth then
			ourWidth = nil
			frame:SetWidth(blizzard)
		end
		if savedBounds then
			frame:SetResizeBounds(unpack(savedBounds))
			savedBounds = nil
		end
	end
end

function Extras.SetWidth(value)
	local frame = ChatFrame()
	if not frame or not Extras.CanNarrow(frame) then return false end
	local ok = Strata.Set(frame, "width", Extras.CleanWidth(value))
	Extras.ApplyWidth()
	return ok
end

-- Edit Mode sets the chat's width on every layout load and slider change; ours goes on top after.
local hookedWidth
local function HookWidth()
	local frame = ChatFrame()
	if hookedWidth or not frame or not frame.UpdateSystemSettingWidth then return end
	hookedWidth = true
	hooksecurefunc(frame, "UpdateSystemSettingWidth", function(self)
		ourWidth = nil
		blizzardWidth = math.floor(self:GetWidth() + 0.5)
		Extras.ApplyWidth()
	end)
end

-- Edit box at the top --------------------------------------------------------------------------------

-- Where the edit box goes: below the window, as Blizzard has it (FloatingChatFrame.xml:557-562), or over
-- the window's tabs (Xpie, in game). The tabs sit on the Background's top edge, 3 above the window
-- (FloatingChatFrame.xml:6-11; FloatingChatFrame.lua:1774), so the box's bottom goes there, mirroring
-- the 2 it hangs below the window. It covers the tabs only while typing: Blizzard raises it to DIALOG
-- strata then and drops it to LOW after (ChatFrameEditBox.xml:3; ChatFrameEditBox.lua:574), and the
-- tabs are MEDIUM (FloatingChatFrame.xml:324).
Extras.EDIT_BOX_TOP_Y = 2

function Extras.IsEditBoxTop()
	return EM.db ~= nil and EM.db.chat.editBoxTop == true
end

local movedBoxes = {}

local function PlaceEditBox(chatFrame, top)
	local box = chatFrame and chatFrame.editBox
	if not box or (not top and not movedBoxes[box]) then return end
	local right = chatFrame.ScrollBar or chatFrame
	box:ClearAllPoints()
	if top then
		box:SetPoint("BOTTOMLEFT", chatFrame, "TOPLEFT", -5, Extras.EDIT_BOX_TOP_Y)
		movedBoxes[box] = true
	else
		box:SetPoint("TOPLEFT", chatFrame, "BOTTOMLEFT", -5, -2)
		movedBoxes[box] = nil
	end
	box:SetPoint("RIGHT", right, "RIGHT", 8, 0)
end

-- Every chat window, including whisper windows opened later (CHAT_FRAMES: FloatingChatFrame.lua:66, 93, 366).
function Extras.ApplyEditBoxes()
	if not EM.db then return end
	local top = Extras.IsEditBoxTop()
	for _, name in ipairs(CHAT_FRAMES or {}) do
		PlaceEditBox(_G[name], top)
	end
end

function Extras.SetEditBoxTop(on)
	if not EM.db or not EM.dbWritable then return false end
	EM.db.chat.editBoxTop = on and true or false
	Extras.ApplyEditBoxes()
	return true
end

-- Class colors and timestamps: the game's own settings --------------------------------------------

-- chatClassColorOverride: "0" colors names in every channel, "1" in none; anything else leaves it to
-- each channel's own setting (ChatFrameUtil.lua:895-911). We only ever use "0" and "per channel".
local CLASS_CVAR = "chatClassColorOverride"
local PER_CHANNEL = "2"

function Extras.IsClassColored()
	return GetCVar(CLASS_CVAR) == "0"
end

function Extras.SetClassColored(on)
	local value = PER_CHANNEL
	if on then
		value = "0"
	else
		local default = C_CVar and C_CVar.GetCVarDefault and C_CVar.GetCVarDefault(CLASS_CVAR)
		if default and default ~= "0" and default ~= "1" then value = default end
	end
	C_CVar.SetCVar(CLASS_CVAR, value)
end

-- showTimestamps: "none" or a date format. The same choices as Options > Social > Chat Timestamps
-- (Blizzard_SettingsDefinitions_Frame/Social.lua:186-215), shown with the same sample time.
local TIME_CVAR = "showTimestamps"
local SAMPLE = { year = 2010, month = 12, day = 15, hour = 15, min = 27, sec = 32 }

function Extras.TimestampChoices()
	local choices = { { "none", TIMESTAMP_FORMAT_NONE or NONE or "None" } }
	for _, format in ipairs({ TIMESTAMP_FORMAT_HHMM, TIMESTAMP_FORMAT_HHMMSS, TIMESTAMP_FORMAT_HHMM_AMPM,
		TIMESTAMP_FORMAT_HHMMSS_AMPM, TIMESTAMP_FORMAT_HHMM_24HR, TIMESTAMP_FORMAT_HHMMSS_24HR }) do
		local label = TimeUtil and TimeUtil.BetterDate and TimeUtil.BetterDate(format, time(SAMPLE)) or format
		choices[#choices + 1] = { format, label }
	end
	return choices
end

function Extras.GetTimestamp()
	return GetCVar(TIME_CVAR) or "none"
end

function Extras.SetTimestamp(format)
	C_CVar.SetCVar(TIME_CVAR, format)
end

-- When to apply ------------------------------------------------------------------------------------

-- Whisper windows opened later (FloatingChatFrame.lua) get the edit box where the others have it.
local hookedTemporary
local function HookTemporary()
	if hookedTemporary or not FCF_OpenTemporaryWindow then return end
	hookedTemporary = true
	hooksecurefunc(_G, "FCF_OpenTemporaryWindow", function() Extras.ApplyEditBoxes() end)
end

local function ApplyAll()
	HookWidth()
	HookTemporary()
	Extras.ApplyWidth()
	Extras.ApplyEditBoxes()
end

EM:On("DB_READY", ApplyAll)
EM:On("ENTERING_WORLD", ApplyAll)
EM:On("DIALOG_READY", ApplyAll)
-- A layout switch, rename or change (Strata.lua): that layout's width.
EM:On("LAYOUT_APPLIED", function() Extras.ApplyWidth() end)

-- Rows ---------------------------------------------------------------------------------------------

Dialog:AddRow({
	label = L["Narrow Width"],
	tooltip = L["Narrower than Width allows: 200 to 249. Empty to use Width."],
	shown = Chat.IsChatFrame,
	blocked = function(frame)
		local _, isPreset = Strata.Active()
		if isPreset then return L["Copy this layout to change these settings."] end
		if not Extras.CanNarrow(frame) then return L["Set Width to 250 first."] end
	end,
	build = function(row)
		-- An emptied box clears ours.
		Extras.widthBox = Dialog.AddBox(row, row.Label, nil, function(value) Extras.SetWidth(value) end, true)
	end,
	update = function(_, frame)
		Dialog.SetBox(Extras.widthBox, Extras.GetWidth(frame), Strata.CanEdit() and Extras.CanNarrow(frame))
	end,
})

Dialog:AddRow({
	label = L["Edit Box at Top"],
	shown = Chat.IsChatFrame,
	build = function(row)
		Extras.editBoxCheck = Dialog.AddCheckbox(row, function(checked) Extras.SetEditBoxTop(checked) end)
	end,
	update = function()
		Extras.editBoxCheck:SetChecked(Extras.IsEditBoxTop())
		Extras.editBoxCheck:SetEnabled(EM.dbWritable)
	end,
})

Dialog:AddRow({
	label = L["Color Names by Class"],
	tooltip = L["Show player names in their class color in every chat channel."],
	shown = Chat.IsChatFrame,
	build = function(row)
		Extras.classCheck = Dialog.AddCheckbox(row, function(checked) Extras.SetClassColored(checked) end)
	end,
	update = function()
		Extras.classCheck:SetChecked(Extras.IsClassColored())
	end,
})

Dialog:AddRow({
	label = TIMESTAMPS_LABEL or L["Timestamps"],
	shown = Chat.IsChatFrame,
	build = function(row)
		Extras.timeDropdown = Dialog.AddDropdown(row, Extras.TimestampChoices(), Extras.GetTimestamp, Extras.SetTimestamp)
	end,
	update = function()
		-- Changed in Options too: show the game's current value.
		if Extras.timeDropdown.GenerateMenu then Extras.timeDropdown:GenerateMenu() end
	end,
})
