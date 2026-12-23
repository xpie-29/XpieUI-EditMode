-- Screen-pixel positions for Edit Mode frames (DESIGN.md §3, §7.2; the math is in DEV.md §3).
-- Reading: where the selected frame sits, in screen pixels from its anchor. Moving (typed X/Y, nudge,
-- center): below, through Edit Mode's own save path.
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

-- Moving (build step 2) ------------------------------------------------------------------------------
-- Every move goes through Edit Mode's own path, exactly as its arrow keys do (ProcessMovementKey,
-- EditModeSystemTemplates.lua:49-78): BreakFrameSnap re-pins the frame to the screen's top left (top right
-- or top middle for a few frames) and calls OnSystemPositionChange, so the change lives in the player's
-- layout, enables Save and Revert, and is undone by leaving without saving. We never write Edit Mode's data.
-- Taint (DEV.md §2, DESIGN.md §7.4): never in combat.

-- Where BreakFrameSnap pins the frame and its offsets from there now, in frame units, worked out as
-- Blizzard does (EditModeSystemTemplates.lua:737-768), so the delta we pass lands exactly where we mean.
-- Reads only. Returns point, x, y, or nil if the frame has no position yet.
function Position.Pinned(frame)
	local top = frame:GetTop()
	if not top then
		return nil
	end
	local scale = frame:GetScale()
	local y = -((UIParent:GetHeight() - top * scale) / scale)
	if frame.alwaysUseTopRightAnchor then
		return "TOPRIGHT", -((UIParent:GetWidth() - frame:GetRight() * scale) / scale), y
	elseif frame.alwaysUseTopCenterAnchor then
		local centerX = (frame:GetLeft() + frame:GetRight()) / 2
		return "TOP", (centerX * scale - UIParent:GetWidth() / 2) / scale, y
	end
	return "TOPLEFT", frame:GetLeft(), y
end

-- The pinned X offset (frame units) that centers a frame `width` wide across a screen `screenWidth` wide
-- (both in frame units), for each pin point.
function Position.CenterX(point, screenWidth, width)
	if point == "TOP" then
		return 0
	end
	local x = (screenWidth - width) / 2
	return point == "TOPRIGHT" and -x or x
end

-- The pinned Y offset (frame units) that centers a frame `height` tall on a screen `screenHeight` tall.
function Position.CenterY(screenHeight, height)
	return -(screenHeight - height) / 2
end

-- The pinned X offset (frame units) that puts a frame `width` wide flush to the screen's left or right
-- edge (side "left" or "right"), for each pin point; screenWidth is in frame units too (§8.15).
function Position.EdgeX(point, screenWidth, width, side)
	local left = side == "right" and screenWidth - width or 0
	if point == "TOPRIGHT" then
		return left + width - screenWidth
	elseif point == "TOP" then
		return left + width / 2 - screenWidth / 2
	end
	return left
end

-- The pinned Y offset (frame units) that puts a frame `height` tall flush to the top or bottom edge.
function Position.EdgeY(screenHeight, height, side)
	return side == "bottom" and -(screenHeight - height) or 0
end

-- Whether the player can move `frame` now. False, with the game's own message, in combat.
function Position.CanMove(frame)
	if InCombatLockdown() then
		return false, ERR_NOT_IN_COMBAT
	end
	if not frame or (frame.CanBeMoved and not frame:CanBeMoved()) then
		return false
	end
	return true
end

-- Moves `frame` to the whole-pixel spot `target` picks:
--   target(x, y, point, frame) -> tx, ty   x, y: where it is now, in screen pixels from its pin point;
--                                          tx, ty: where it goes (nil leaves that axis as it is).
-- The steps mirror ProcessMovementKey. Returns true if the frame was moved.
function Position.Move(frame, target)
	if not Position.CanMove(frame) then
		return false
	end
	if frame.isManagedFrame and frame:IsInDefaultPosition() then
		frame:BreakFromFrameManager()
	end
	if frame == PlayerCastingBarFrame then
		EditModeManagerFrame:OnSystemSettingChange(frame, Enum.EditModeCastBarSetting.LockToPlayerFrame, 0)
	end
	frame:ClearFrameSnap()
	frame:StopMovingOrSizing()
	-- Measured after leaving Blizzard's container, which can change the frame's parent and scale.
	local point, x, y = Position.Pinned(frame)
	local height = select(2, GetPhysicalScreenSize())
	local scale = frame:GetEffectiveScale()
	if not point or not height or not scale or scale <= 0 then
		return false
	end
	local tx, ty = target(Position.ToPixels(x, scale, height), Position.ToPixels(y, scale, height), point, frame)
	local dx = tx and Position.ToUnits(tx, scale, height) - x or 0
	local dy = ty and Position.ToUnits(ty, scale, height) - y or 0
	frame:BreakFrameSnap(dx, dy)
	return true
end

-- Nudges by whole screen pixels. A frame between pixels (Blizzard's arrow keys move in frame units) first
-- lands on the nearest one, so one click is always exactly one pixel on the screen from a whole pixel.
function Position.Nudge(frame, dxPixels, dyPixels)
	return Position.Move(frame, function(x, y)
		return dxPixels ~= 0 and Position.Round(x) + dxPixels or nil,
			dyPixels ~= 0 and Position.Round(y) + dyPixels or nil
	end)
end

-- Puts the frame at x, y screen pixels from its pin point (the screen's top left for most frames,
-- DESIGN.md §7.6). Nil leaves that axis where it is.
function Position.SetXY(frame, x, y)
	return Position.Move(frame, function()
		return x and Position.Round(x) or nil, y and Position.Round(y) or nil
	end)
end

-- Centers the frame on the screen: horizontal, vertical or both, to the nearest whole pixel.
function Position.Center(frame, horizontal, vertical)
	return Position.Move(frame, function(_, _, point)
		local scale = frame:GetScale()
		local height = select(2, GetPhysicalScreenSize())
		local effective = frame:GetEffectiveScale()
		local tx = horizontal and Position.Round(Position.ToPixels(
			Position.CenterX(point, UIParent:GetWidth() / scale, frame:GetWidth()), effective, height)) or nil
		local ty = vertical and Position.Round(Position.ToPixels(
			Position.CenterY(UIParent:GetHeight() / scale, frame:GetHeight()), effective, height)) or nil
		return tx, ty
	end)
end

-- Moves the frame flush to a screen edge ("left", "right", "top" or "bottom"), measured from its own
-- edges at its own scale, to the nearest whole pixel (DESIGN.md §8.15).
function Position.ToEdge(frame, side)
	return Position.Move(frame, function(_, _, point)
		local scale = frame:GetScale()
		local height = select(2, GetPhysicalScreenSize())
		local effective = frame:GetEffectiveScale()
		local tx, ty
		if side == "left" or side == "right" then
			tx = Position.Round(Position.ToPixels(
				Position.EdgeX(point, UIParent:GetWidth() / scale, frame:GetWidth(), side), effective, height))
		else
			ty = Position.Round(Position.ToPixels(
				Position.EdgeY(UIParent:GetHeight() / scale, frame:GetHeight(), side), effective, height))
		end
		return tx, ty
	end)
end
