-- The buttons around the chat frame, each shown or hidden, and the chat frame allowed partly off screen
-- while they're all hidden (DESIGN.md §4; build step 4). Rows in the Chat Frame's Edit Mode dialog.
-- Account-wide (the same on every layout and character):
--   XpieUI_EditModeDB.chat.hide[key] = true   that button is hidden
--   XpieUI_EditModeDB.chat.unclamped          ChatFrame1 may sit partly off screen
--
-- None of these frames is protected (DEV.md §5). Hiding is visual only: the slash commands and key
-- bindings keep working. Some buttons show themselves again on their own events (voice when you log in
-- to voice chat, text to speech when its option changes; PropertyBindingMixin.lua:107-124), so a hidden
-- one is hidden again from its OnShow (HookScript). Showing one again hands it back to Blizzard: its own
-- visibility update where it has one, otherwise Show().
--
-- Clamping: Blizzard sets ChatFrame1 clamped to the screen in XML and never changes that from Lua; Edit
-- Mode re-applies only the clamp insets (DEV.md §5, "Clamping"). We call SetClampedToScreen only.
local _, ns = ...
local EM = ns.EM
if not EM then return end -- XpieUI: Core too old (Core.lua)
local L = EM.L
local Dialog = EM.Dialog

local Chat = {}
EM.Chat = Chat

-- Each toggle: its key in the saved data, its label, and the frames it hides (by global name).
-- The button column holds the menu and channel buttons, so hiding it hides those too.
Chat.BUTTONS = {
	{ key = "menu", label = L["Hide Chat Menu Button"], frames = { "ChatFrameMenuButton" } },
	{ key = "channels", label = L["Hide Channels Button"], frames = { "ChatFrameChannelButton" } },
	{ key = "social", label = L["Hide Social Button"], frames = { "QuickJoinToastButton" } },
	{ key = "voice", label = L["Hide Voice Chat Buttons"],
		frames = { "ChatFrameToggleVoiceDeafenButton", "ChatFrameToggleVoiceMuteButton" } },
	{ key = "tts", label = L["Hide Text to Speech Button"], frames = { "TextToSpeechButtonFrame" } },
	{ key = "column", label = L["Hide Button Column"], frames = { "ChatFrame1ButtonFrame" } },
}

local function DB()
	return EM.db and EM.db.chat
end

function Chat.IsHidden(key)
	local db = DB()
	return db ~= nil and db.hide[key] == true
end

-- Every button hidden: the chat frame may then go off screen.
function Chat.AllHidden()
	for _, button in ipairs(Chat.BUTTONS) do
		if not Chat.IsHidden(button.key) then return false end
	end
	return true
end

function Chat.IsUnclamped()
	local db = DB()
	return db ~= nil and db.unclamped == true and Chat.AllHidden()
end

-- Applying -----------------------------------------------------------------------------------------

-- Frames we have hidden (only those are handed back to Blizzard when shown again), and frames hooked.
local hiddenByUs = {}
local hooked = {}

local function HideFrame(frame)
	if not hooked[frame] then
		hooked[frame] = true
		frame:HookScript("OnShow", function(self)
			if hiddenByUs[self] then self:Hide() end
		end)
	end
	hiddenByUs[frame] = true
	frame:Hide()
end

local function ShowFrame(frame)
	if not hiddenByUs[frame] then
		return
	end
	hiddenByUs[frame] = nil
	-- Blizzard's own rule for buttons that decide for themselves (voice, channels: PropertyButton).
	if frame.UpdateVisibleState then
		frame:UpdateVisibleState()
	else
		frame:Show()
	end
end

-- Puts every button and the clamp as the saved data says. Frames not created yet are skipped and
-- picked up when their Blizzard addon loads.
function Chat.Apply()
	if not DB() then
		return
	end
	for _, button in ipairs(Chat.BUTTONS) do
		local hide = Chat.IsHidden(button.key)
		for _, name in ipairs(button.frames) do
			local frame = _G[name]
			if frame then
				if hide then HideFrame(frame) else ShowFrame(frame) end
			end
		end
	end
	local chat = ChatFrame1
	if chat then
		local clamp = not Chat.IsUnclamped()
		if chat:IsClampedToScreen() ~= clamp then
			chat:SetClampedToScreen(clamp)
		end
	end
end

-- Changing them ---------------------------------------------------------------------------------------

function Chat.SetHidden(key, hide)
	local db = DB()
	if not db or not EM.dbWritable then return false end
	db.hide[key] = hide and true or nil
	-- Showing a button again puts the chat back on screen (DESIGN.md §4).
	if not hide then db.unclamped = false end
	Chat.Apply()
	return true
end

-- Off screen only while every button is hidden.
function Chat.SetUnclamped(on)
	local db = DB()
	if not db or not EM.dbWritable or (on and not Chat.AllHidden()) then return false end
	db.unclamped = on and true or false
	Chat.Apply()
	return true
end

EM:On("DB_READY", Chat.Apply)
EM:On("ADDON_LOADED", function(_, name)
	if name == "Blizzard_QuickJoin" or name == "Blizzard_ChatFrame" or name == "Blizzard_VoiceToggleButton" then
		Chat.Apply()
	end
end)
-- Login and every loading screen: some buttons are made or re-shown then.
EM:On("ENTERING_WORLD", Chat.Apply)

-- Rows ---------------------------------------------------------------------------------------------

function Chat.IsChatFrame(frame)
	return frame ~= nil and Enum and Enum.EditModeSystem and frame.system == Enum.EditModeSystem.ChatFrame
end

for _, button in ipairs(Chat.BUTTONS) do
	Dialog:AddRow({
		label = button.label,
		shown = Chat.IsChatFrame,
		build = function(row)
			row.check = Dialog.AddCheckbox(row, function(checked) Chat.SetHidden(button.key, checked) end)
		end,
		update = function(row)
			row.check:SetChecked(Chat.IsHidden(button.key))
			row.check:SetEnabled(EM.dbWritable)
		end,
	})
end

Dialog:AddRow({
	label = L["Allow Off Screen"],
	shown = Chat.IsChatFrame,
	blocked = function()
		if not Chat.AllHidden() then
			return L["Hide every button above first."]
		end
	end,
	build = function(row)
		Chat.unclampCheck = Dialog.AddCheckbox(row, function(checked) Chat.SetUnclamped(checked) end)
	end,
	update = function()
		Chat.unclampCheck:SetChecked(Chat.IsUnclamped())
		Chat.unclampCheck:SetEnabled(EM.dbWritable and Chat.AllHidden())
	end,
})
