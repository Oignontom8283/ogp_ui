-- Rectangles: moving and resizing a window or an overlay within limits, on a screen. Pure calculation, no panels.
-- A rect is { x, y, w, h } in pixels. `limits` is { minW, minH, maxW, maxH }, all optional.

OGP.UI = OGP.UI or {}
OGP.UI.Geometry = OGP.UI.Geometry or {}
local Geometry = OGP.UI.Geometry

local function clamp(v, lo, hi)
    if hi < lo then hi = lo end
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end
Geometry.Clamp = clamp

-- A width and height inside the limits (and not bigger than the screen when its size is given).
function Geometry.ClampSize(w, h, limits, sw, sh)
    limits = limits or {}
    local minW, minH = limits.minW or 1, limits.minH or 1
    local maxW, maxH = limits.maxW or sw or math.huge, limits.maxH or sh or math.huge
    if sw then maxW = math.min(maxW, sw) end
    if sh then maxH = math.min(maxH, sh) end
    return clamp(w, minW, maxW), clamp(h, minH, maxH)
end

-- The same rect, moved so that it is entirely on the screen.
function Geometry.ClampToScreen(rect, sw, sh)
    local w, h = math.min(rect.w, sw), math.min(rect.h, sh)
    return { x = clamp(rect.x, 0, sw - w), y = clamp(rect.y, 0, sh - h), w = w, h = h }
end

-- The rect moved by (dx, dy), kept on the screen.
function Geometry.Move(rect, dx, dy, sw, sh)
    return Geometry.ClampToScreen({ x = rect.x + dx, y = rect.y + dy, w = rect.w, h = rect.h }, sw, sh)
end

-- The rect with an edge or a corner dragged by (dx, dy). `edge` is "n", "s", "e", "w", "ne", "nw", "se" or "sw".
-- The opposite side stays where it is; the size stays inside the limits and the rect stays on the screen.
function Geometry.Resize(rect, edge, dx, dy, limits, sw, sh)
    limits = limits or {}
    local minW, minH = limits.minW or 1, limits.minH or 1
    local maxW, maxH = limits.maxW or sw, limits.maxH or sh
    local x1, y1, x2, y2 = rect.x, rect.y, rect.x + rect.w, rect.y + rect.h

    if string.find(edge, "e", 1, true) then
        local w = clamp(x2 + dx - x1, minW, math.min(maxW, sw - x1))
        x2 = x1 + w
    elseif string.find(edge, "w", 1, true) then
        local w = clamp(x2 - (x1 + dx), minW, math.min(maxW, x2))
        x1 = x2 - w
    end
    if string.find(edge, "s", 1, true) then
        local h = clamp(y2 + dy - y1, minH, math.min(maxH, sh - y1))
        y2 = y1 + h
    elseif string.find(edge, "n", 1, true) then
        local h = clamp(y2 - (y1 + dy), minH, math.min(maxH, y2))
        y1 = y2 - h
    end
    return { x = x1, y = y1, w = x2 - x1, h = y2 - y1 }
end

-- Which edge or corner of a w x h rect is under the point (px, py), given in the rect's own coordinates? nil if none.
function Geometry.EdgeAt(w, h, px, py, handle)
    if px < 0 or py < 0 or px >= w or py >= h then return nil end
    local vertical = (py < handle and "n") or (py >= h - handle and "s") or ""
    local horizontal = (px < handle and "w") or (px >= w - handle and "e") or ""
    local edge = vertical .. horizontal
    return edge ~= "" and edge or nil
end

-- Fractions of the screen <-> pixels, so that a position survives a change of resolution.
function Geometry.ToFractions(rect, sw, sh)
    return { x = rect.x / sw, y = rect.y / sh, w = rect.w / sw, h = rect.h / sh }
end

function Geometry.ToPixels(frac, sw, sh)
    return { x = math.floor(frac.x * sw + 0.5), y = math.floor(frac.y * sh + 0.5), w = math.floor(frac.w * sw + 0.5), h = math.floor(frac.h * sh + 0.5) }
end

function Geometry.Copy(rect) return { x = rect.x, y = rect.y, w = rect.w, h = rect.h } end
