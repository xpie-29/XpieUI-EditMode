-- Screen-pixel positions for Edit Mode frames (DESIGN.md §3, §7.2; the math is in DEV.md §3).
-- Step 1 reads only: where the selected frame sits, in screen pixels from its anchor. Moving (typed X/Y,
-- nudge, center) arrives with build step 2, through Edit Mode's own save path.
--
-- Units: a frame's SetPoint offsets are in its own units. One unit is effectiveScale * H / 768 screen
-- pixels, where H is the physical screen height (PixelUtil.lua:3-14). Edit Mode stores offset * GetScale(),
-- so stored * parentScale gives the same pixels: whichever we read, use the matching scale.
local _, ns = ...
local EM = ns.EM
if not EM then return end -- XpieUI: Core too old (Core.lua)
local L = EM.L

local Position = {}
EM.Position = Position

-- Screen pixels for `units` of a frame whose effective scale is `scale`, on a screen `height` pixels tall.
function Position.ToPixels(units, scale, height)
	return units * scale * height / 768
end

-- The other way: frame units for `px` screen pixels.
function Position.ToUnits(px, scale, height)
	return px * 768 / (scale * height)
end

-- Nearest whole number, halves away from zero, and never -0 (it would show as "-0").
function Position.Round(v)
	local r = v >= 0 and math.floor(v + 0.5) or -math.floor(-v + 0.5)
	return r == 0 and 0 or r
end

-- Anchor points as a player reads them, after the anchor's name ("Screen, top left").
local POINT_NAMES = {
	TOPLEFT = L["top left"], TOP = L["top"], TOPRIGHT = L["top right"],
	LEFT = L["left"], CENTER = L["center"], RIGHT = L["right"],
	BOTTOMLEFT = L["bottom left"], BOTTOM = L["bottom"], BOTTOMRIGHT = L["bottom right"],
}
function Position.PointName(point)
	return POINT_NAMES[point] or point
end

-- What the frame is anchored to, by the name the player sees: "Screen" for UIParent, an Edit Mode
-- frame's own name (Player Frame, Action Bar 2), or "Default position" for a frame Blizzard places in one
-- of its containers.
function Position.AnchorName(frame, relativeTo)
	if relativeTo == nil or relativeTo == UIParent then
		return L["Screen"]
	end
	if relativeTo.GetSystemName then
		local ok, name = pcall(relativeTo.GetSystemName, relativeTo)
		if ok and type(name) == "string" and name ~= "" then
			return name
		end
	end
	if frame.IsInDefaultPosition then
		local ok, isDefault = pcall(frame.IsInDefaultPosition, frame)
		if ok and isDefault then
			return L["Default position"]
		end
	end
	return L["Another frame"]
end

-- Where `frame` sits now: { anchor = name, point = its first anchor point's name, x, y = whole screen
-- pixels from that point }. Nil if the game won't say. Reads only (GetPoint and getters): never writes
-- to the frame or its Edit Mode data (CLAUDE.md, taint first).
function Position.Read(frame)
	local ok, point, relativeTo, relativePoint, x, y = pcall(frame.GetPoint, frame, 1)
	if not ok or not point then
		return nil
	end
	local scaleOk, scale = pcall(frame.GetEffectiveScale, frame)
	local height = select(2, GetPhysicalScreenSize())
	if not scaleOk or not scale or scale <= 0 or not height or height <= 0 then
		return nil
	end
	return {
		anchor = Position.AnchorName(frame, relativeTo or frame:GetParent()),
		point = Position.PointName(relativePoint or point),
		x = Position.Round(Position.ToPixels(x or 0, scale, height)),
		y = Position.Round(Position.ToPixels(y or 0, scale, height)),
	}
end
