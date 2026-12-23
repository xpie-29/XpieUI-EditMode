-- Guide lines (DESIGN.md §8.13). Account-wide, in XpieUI_EditModeDB.guides (Core.lua):
--   { shown = true, snap = true, list = { [slot] = { axis = "x" | "y", at = px, mirror = true } } }
-- A vertical guide ("x") sits `at` screen pixels from the screen's left edge, a horizontal one ("y") `at`
-- pixels from its top, negative going down: the same numbers as our Position row's X and Y (Position.lua),
-- so a frame typed to X 300 sits on a guide at 300. Mirror adds the matching line on the other side of the
-- screen's center. Up to Guides.MAX, in fixed slots (a deleted guide leaves its slot empty).
--
-- Where they're managed: the Edit Mode page in Options > AddOns (Core's Settings lib), not Edit Mode's main
-- window (DEV.md, "As built (§8.13 guides)": that window lays itself out with Blizzard's ResizeLayoutFrame
-- and bottom-anchored Save/Revert, and Xpie put the other global setting on our page for the same reason).
--
-- Drawing: thin lines on a frame of our own (a UIParent child, never registered with Edit Mode), only while
-- Edit Mode is open (post-hooks on EnterEditMode/ExitEditMode, as HideBars.lua does).
--
-- Snapping (DEV.md, "As built (§8.13 guides)"): guides can't join Edit Mode's own magnetism without taint.
-- Its snap lines live in EditModeMagnetismManager.magneticGridLines, which secure OnDragStop code reads
-- (EditModeUtil.lua:149-163, 245-297; EditModeSystemTemplates.lua:906-917), so adding ours means writing
-- Blizzard's table. Instead, after Blizzard's own drop (a HookScript on the frame's Selection OnDragStop,
-- which runs after Blizzard's handler), a frame within range of a guide is moved onto it through our own
-- Position.Move, the same path and combat rule as typed X/Y (DESIGN.md §7.4). Only while Edit Mode's own
-- Snap is on, and never when Blizzard snapped the frame to another frame (Edit Mode's snap wins).
local _, ns = ...
local EM = ns.EM
if not EM then return end -- XpieUI: Core too old (Core.lua)
local S = XpieUI:Lib("Settings", 2)
local L = EM.L
local Position = EM.Position

local Guides = {}
EM.Guides = Guides

Guides.MAX = 10
-- Edit Mode's own snap distance, in its scaled units (768 to the screen's height): EditModeUtil.lua:119,
-- compared as distance * UIParent:GetEffectiveScale() (EditModeUtil.lua:191-195).
Guides.MAGNETISM_RANGE = 8
Guides.COLOR = { 0.25, 0.75, 1, 0.8 }
-- A guide the dragged frame would snap to: the color of Edit Mode's own snap preview lines
-- (MagnetismPreviewLineTemplate, EditModeTemplates.xml:181-183).
Guides.SNAP_COLOR = { 1, 0, 0, 1 }

local function Saved()
	return EM.db and EM.db.guides
end

-- The math (pure) -----------------------------------------------------------------------------------

-- Edit Mode's snap distance in screen pixels on a screen `height` pixels tall.
function Guides.Range(height)
	return Guides.MAGNETISM_RANGE * height / 768
end

-- Where the mirror of a guide at `at` lies, on a screen `width` x `height` pixels.
function Guides.Mirror(axis, at, width, height)
	if axis == "x" then
		return width - at
	end
	return -height - at
end

-- Every line to draw or snap to: { axis, at, slot, mirror }, mirrors included, in slot order.
function Guides.Lines(list, width, height)
	local lines = {}
	for slot = 1, Guides.MAX do
		local guide = list and list[slot]
		if guide then
			lines[#lines + 1] = { axis = guide.axis, at = guide.at, slot = slot, mirror = false }
			if guide.mirror then
				lines[#lines + 1] = { axis = guide.axis, at = Guides.Mirror(guide.axis, guide.at, width, height),
					slot = slot, mirror = true }
			end
		end
	end
	return lines
end

-- The 1-pixel strip a line is drawn on, from the screen's top left: a vertical line the column after its
-- spot, a horizontal one the row below it; a mirror the other side, so the pair is symmetrical. Kept on
-- the screen.
function Guides.Strip(line, width, height)
	if line.axis == "x" then
		local col = line.mirror and line.at - 1 or line.at
		return math.max(0, math.min(width - 1, col))
	end
	local row = line.mirror and -line.at - 1 or -line.at
	return math.max(0, math.min(height - 1, row))
end

-- The nearest line on `axis` to any of `edges` (screen pixels, same convention as the guides), within
-- `range`. Returns how far to move so that edge lands on it, and the line; nil if none is in range.
function Guides.Nearest(lines, axis, edges, range)
	local best, bestLine, bestDistance
	for _, line in ipairs(lines) do
		if line.axis == axis then
			for _, edge in ipairs(edges) do
				local distance = math.abs(line.at - edge)
				if distance <= range and (not bestDistance or distance < bestDistance) then
					best, bestLine, bestDistance = line.at - edge, line, distance
				end
			end
		end
	end
	return best, bestLine
end

-- A frame's edges and middles in screen pixels from the screen's top left (Y negative going down), and the
-- screen's size, from the same reads Position.Pinned uses (BreakFrameSnap's own formulas). Reads only.
-- Returns xs = { left, center, right }, ys = { top, middle, bottom }, the screen's width and height in
-- pixels, and the physical screen height (for the snap range); nil if unknown.
function Guides.Edges(frame)
	local ok, point, _, top = pcall(Position.Pinned, frame)
	local height = select(2, GetPhysicalScreenSize())
	local scale, effective = frame:GetScale(), frame:GetEffectiveScale()
	if not ok or not point or not height or not scale or scale <= 0 or not effective or effective <= 0 then
		return nil
	end
	local function px(units) return Position.ToPixels(units, effective, height) end
	local left, right = px(frame:GetLeft()), px(frame:GetRight())
	local topPx = px(top)
	local bottom = topPx - px(frame:GetHeight())
	local xs = { left, (left + right) / 2, right }
	local ys = { topPx, (topPx + bottom) / 2, bottom }
	-- The screen in whole pixels, so mirrors land on whole pixels.
	return xs, ys, Position.Round(px(UIParent:GetWidth() / scale)), Position.Round(px(UIParent:GetHeight() / scale)), height
end

-- How far `frame` moves to sit on the nearest guides (screen pixels; nil on an axis with none in range),
-- and the lines it would snap to.
function Guides.Offsets(frame)
	local saved = Saved()
	if not saved then return nil end
	local xs, ys, width, height, screenHeight = Guides.Edges(frame)
	if not xs then return nil end
	local lines = Guides.Lines(saved.list, width, height)
	local range = Guides.Range(screenHeight)
	local dx, lineX = Guides.Nearest(lines, "x", xs, range)
	local dy, lineY = Guides.Nearest(lines, "y", ys, range)
	return dx, dy, lineX, lineY
end

-- Managing them -------------------------------------------------------------------------------------

-- The screen in pixels (the size the slider ranges and new guides use).
function Guides.ScreenSize()
	local width, height
	if GetPhysicalScreenSize then width, height = GetPhysicalScreenSize() end
	return width or 1920, height or 1080
end

function Guides.Get(slot)
	local saved = Saved()
	return saved and saved.list[slot]
end

-- A whole pixel on the screen for `axis`.
function Guides.Clean(axis, at)
	local width, height = Guides.ScreenSize()
	at = Position.Round(tonumber(at) or 0)
	if axis == "x" then
		return math.max(0, math.min(width, at))
	end
	return math.max(-height, math.min(0, at))
end

-- Adds a guide across the middle of the screen in the first empty slot. Returns the slot, or nil when
-- every slot is taken.
function Guides.Add(axis)
	local saved = Saved()
	if not saved then return nil end
	for slot = 1, Guides.MAX do
		if not saved.list[slot] then
			local width, height = Guides.ScreenSize()
			saved.list[slot] = { axis = axis, at = Guides.Clean(axis, axis == "x" and width / 2 or -height / 2) }
			Guides.Changed()
			return slot
		end
	end
end

function Guides.Delete(slot)
	local saved = Saved()
	if saved and saved.list[slot] then
		saved.list[slot] = nil
		Guides.Changed()
	end
end

-- Changes a guide: field "axis" (it moves to the middle of the screen the other way), "at" or "mirror".
-- An empty slot stays empty.
function Guides.Set(slot, field, value)
	local guide = Guides.Get(slot)
	if not guide then return end
	if field == "axis" then
		if guide.axis == value then return end
		local width, height = Guides.ScreenSize()
		guide.axis, guide.at = value, Guides.Clean(value, value == "x" and width / 2 or -height / 2)
	elseif field == "at" then
		guide.at = Guides.Clean(guide.axis, value)
	elseif field == "mirror" then
		guide.mirror = value and true or nil
	end
	Guides.Changed()
end

-- Drawing ---------------------------------------------------------------------------------------------

local function EditModeOpen()
	local manager = EditModeManagerFrame
	return manager ~= nil and manager.editModeActive == true
end

-- Our own frame over the whole screen, at the strata of Edit Mode's snap preview lines
-- (MagnetismPreviewLinesContainer, EditModeManager.xml:55). It takes no mouse.
local container = CreateFrame("Frame", nil, UIParent)
container:SetPoint("TOPLEFT", UIParent, "TOPLEFT")
container:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT")
container:SetFrameStrata("HIGH")
container:Hide()
Guides.container = container
Guides.textures = {}
-- What is drawn now: { axis, strip (pixel column or row), slot, mirror, texture }.
Guides.drawn = {}

-- drawn: an entry of Guides.drawn.
local function SetColor(drawn, color)
	drawn.color = color
	drawn.texture:SetColorTexture(color[1], color[2], color[3], color[4])
end

function Guides.Draw()
	local saved = Saved()
	for _, texture in ipairs(Guides.textures) do texture:Hide() end
	Guides.drawn = {}
	if not saved or not container:IsShown() then return end
	local height = select(2, GetPhysicalScreenSize())
	local scale = UIParent:GetEffectiveScale()
	if not height or not scale or scale <= 0 then return end
	local width = Position.Round(Position.ToPixels(UIParent:GetWidth(), scale, height))
	local screenHeight = Position.Round(Position.ToPixels(UIParent:GetHeight(), scale, height))
	local function units(px) return Position.ToUnits(px, scale, height) end
	for i, line in ipairs(Guides.Lines(saved.list, width, screenHeight)) do
		local texture = Guides.textures[i]
		if not texture then
			texture = container:CreateTexture(nil, "OVERLAY")
			Guides.textures[i] = texture
		end
		local strip = Guides.Strip(line, width, screenHeight)
		texture:ClearAllPoints()
		if line.axis == "x" then
			texture:SetPoint("TOPLEFT", container, "TOPLEFT", units(strip), 0)
			texture:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", units(strip), 0)
			texture:SetWidth(units(1))
		else
			texture:SetPoint("TOPLEFT", container, "TOPLEFT", 0, -units(strip))
			texture:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, -units(strip))
			texture:SetHeight(units(1))
		end
		local drawn = { axis = line.axis, strip = strip, slot = line.slot, mirror = line.mirror, texture = texture }
		SetColor(drawn, Guides.COLOR)
		texture:Show()
		Guides.drawn[i] = drawn
	end
end

-- Shown while Edit Mode is open and Show Guides is on; never otherwise.
function Guides.Refresh()
	local saved = Saved()
	local show = saved ~= nil and saved.shown and EditModeOpen() or false
	if show then
		container:Show()
	else
		container:Hide()
		Guides.StopDrag()
	end
	Guides.Draw()
end

function Guides.Changed()
	Guides.Refresh()
	-- The Options page shows a row per guide: have it show the new list (Blizzard's own inbound call for
	-- this, Blizzard_SettingsInbound.lua:156-159; it does nothing while the panel is closed).
	if SettingsInbound and SettingsInbound.RepairDisplay then
		SettingsInbound.RepairDisplay()
	end
end

container:RegisterEvent("UI_SCALE_CHANGED")
container:RegisterEvent("DISPLAY_SIZE_CHANGED")
container:SetScript("OnEvent", function() Guides.Draw() end)

-- Snapping ------------------------------------------------------------------------------------------

-- Whether a drop snaps to guides now: guides shown in Edit Mode, Snap to Guides on, and Edit Mode's own
-- Snap on (IsSnapEnabled, a getter: EditModeManager.lua:1099-1101).
function Guides.CanSnap()
	local saved = Saved()
	local manager = EditModeManagerFrame
	return saved ~= nil and saved.shown and saved.snap and EditModeOpen() and manager.IsSnapEnabled ~= nil
		and manager:IsSnapEnabled() and true or false
end

-- After Blizzard's drop: onto the nearest guide, through our own move path. Returns true if it moved.
function Guides.SnapFrame(frame)
	if not Guides.CanSnap() or not Position.CanMove(frame) then return false end
	-- Blizzard snapped it to another Edit Mode frame (SnapToFrame, EditModeSystemTemplates.lua:770-776):
	-- that stays.
	local ok, _, relativeTo = pcall(frame.GetPoint, frame, 1)
	if not ok or (relativeTo ~= nil and relativeTo ~= UIParent) then return false end
	local dx, dy = Guides.Offsets(frame)
	-- Already on it (to a hundredth of a pixel): nothing to do.
	if dx and math.abs(dx) < 0.01 then dx = nil end
	if dy and math.abs(dy) < 0.01 then dy = nil end
	if not dx and not dy then return false end
	return Position.Move(frame, function(x, y)
		return dx and Position.Round(x + dx) or nil, dy and Position.Round(y + dy) or nil
	end)
end

-- While a frame is dragged, the guides it would snap to turn the snap preview's red.
local function Preview()
	for _, drawn in ipairs(Guides.drawn) do SetColor(drawn, Guides.COLOR) end
	local frame = Guides.dragging
	if not frame or not Guides.CanSnap() then return end
	local _, _, lineX, lineY = Guides.Offsets(frame)
	local function Is(line, drawn)
		return line ~= nil and line.slot == drawn.slot and line.mirror == drawn.mirror and line.axis == drawn.axis
	end
	for _, drawn in ipairs(Guides.drawn) do
		if Is(lineX, drawn) or Is(lineY, drawn) then
			SetColor(drawn, Guides.SNAP_COLOR)
		end
	end
end
Guides.Preview = Preview

function Guides.StartDrag(frame)
	if not Guides.CanSnap() or not Position.CanMove(frame) then return end
	Guides.dragging = frame
	container:SetScript("OnUpdate", Preview)
end

function Guides.StopDrag()
	if not Guides.dragging then return end
	Guides.dragging = nil
	container:SetScript("OnUpdate", nil)
	for _, drawn in ipairs(Guides.drawn) do SetColor(drawn, Guides.COLOR) end
end

-- Script hooks on each Edit Mode frame's Selection (the part that's dragged: EditModeSystemTemplates.xml:
-- 11-29, which calls the frame's OnDragStart/OnDragStop, :3399-3405). HookScript runs after Blizzard's
-- handler and writes nothing of Blizzard's. Frames are read from the manager's list (EditModeManager.lua:
-- 220-222), on each entry to Edit Mode, so systems registered later are covered.
local hooked = {}
function Guides.HookFrames()
	local manager = EditModeManagerFrame
	local frames = manager and manager.registeredSystemFrames
	if type(frames) ~= "table" then return end
	for _, frame in ipairs(frames) do
		local selection = frame.Selection
		if selection and not hooked[selection] then
			hooked[selection] = true
			selection:HookScript("OnDragStart", function() Guides.StartDrag(frame) end)
			selection:HookScript("OnDragStop", function()
				Guides.StopDrag()
				Guides.SnapFrame(frame)
			end)
		end
	end
end

local hookedManager
EM:On("DIALOG_READY", function()
	local manager = EditModeManagerFrame
	if hookedManager or not manager then return end
	hookedManager = true
	hooksecurefunc(manager, "EnterEditMode", function()
		Guides.HookFrames()
		Guides.Refresh()
	end)
	hooksecurefunc(manager, "ExitEditMode", Guides.Refresh)
	Guides.Refresh()
end)

-- The Options page ----------------------------------------------------------------------------------
-- Under a Guides header: Show Guides, Snap to Guides, an Add row each way, then a group of rows for each
-- guide (shown only for slots in use; Blizzard's shown predicates and indented child rows,
-- Blizzard_Settings.lua:96-115, Blizzard_SettingControls.lua:139-150).

local function Shown(init, fn)
	if init and init.AddShownPredicate then init:AddShownPredicate(fn) end
end

local function Child(init, parent)
	if init and parent and init.SetParentInitializer then init:SetParentInitializer(parent) end
end

function Guides.BuildOptions(category, layout)
	if not category or not layout then return end
	local saved = Saved()
	if not saved then return end
	local width, height = Guides.ScreenSize()
	S:Header(layout, L["Guides"])
	S:Checkbox(EM, category, "GUIDES_SHOWN", L["Show Guides"], true,
		function() return Saved().shown end,
		function(v) Saved().shown = v and true or false; Guides.Refresh() end,
		L["Draws your guide lines while Edit Mode is open."])
	S:Checkbox(EM, category, "GUIDES_SNAP", L["Snap to Guides"], true,
		function() return Saved().snap end,
		function(v) Saved().snap = v and true or false end,
		L["While Edit Mode's Snap is on, a frame dropped near a guide lines up with it."])
	local addTip = L["Adds a guide across the middle of the screen. Up to %d guides."]:format(Guides.MAX)
	S:Button(layout, L["Add Vertical Guide"], L["Add"], function() Guides.Add("x") end, addTip)
	S:Button(layout, L["Add Horizontal Guide"], L["Add"], function() Guides.Add("y") end, addTip)

	local axes = { { "x", L["Vertical"] }, { "y", L["Horizontal"] } }
	for slot = 1, Guides.MAX do
		local function Used() return Guides.Get(slot) ~= nil end
		local function Axis(axis) return function() local g = Guides.Get(slot); return g ~= nil and g.axis == axis end end
		local function At(axis)
			return function()
				local g = Guides.Get(slot)
				return g and g.axis == axis and g.at or 0
			end
		end
		local key = ("GUIDE%d_"):format(slot)
		local guideRow = S:Dropdown(EM, category, key .. "AXIS", L["Guide %d"]:format(slot), "x",
			function() local g = Guides.Get(slot); return g and g.axis or "x" end,
			function(v) Guides.Set(slot, "axis", v) end, axes)
		Shown(guideRow, Used)
		local xRow = S:Slider(EM, category, key .. "X", L["Position"], 0, At("x"),
			function(v) Guides.Set(slot, "at", v) end, S:WholeNumbers(0, width),
			L["Screen pixels from the left edge of the screen"])
		Shown(xRow, Axis("x"))
		Child(xRow, guideRow)
		local yRow = S:Slider(EM, category, key .. "Y", L["Position"], 0, At("y"),
			function(v) Guides.Set(slot, "at", v) end, S:WholeNumbers(-height, 0),
			L["Screen pixels from the top of the screen"])
		Shown(yRow, Axis("y"))
		Child(yRow, guideRow)
		local mirrorRow = S:Checkbox(EM, category, key .. "MIRROR", L["Mirror"], false,
			function() local g = Guides.Get(slot); return g ~= nil and g.mirror == true end,
			function(v) Guides.Set(slot, "mirror", v) end,
			L["Adds the matching line on the other side of the screen's center."])
		Shown(mirrorRow, Used)
		Child(mirrorRow, guideRow)
		local deleteRow = S:Button(layout, L["Delete Guide %d"]:format(slot), L["Delete"],
			function() Guides.Delete(slot) end)
		Shown(deleteRow, Used)
		Child(deleteRow, guideRow)
	end
end

EM:On("OPTIONS_READY", function()
	Guides.BuildOptions(EM.settingsCategory, EM.settingsLayout)
end)
