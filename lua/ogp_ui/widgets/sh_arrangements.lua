-- Arrangements of the HUD: where each widget is and whether it is shown, saved under a name. The server has one (a file, made by a
-- player who has the right, that everyone who has no arrangement of their own gets), and every player can keep as many as they want
-- on their computer and choose one to load each time they play. What an addon gave its widgets is under all of them.
--
--   an arrangement = { widgets = { ["my_addon.ammo"] = { x = 0.86, y = 0.88, w = 0.12, h = 0.07, shown = true }, ... } }
--   (places as fractions of the screen, so it holds on any resolution)
--
-- Both sides use Clean: whatever comes from a file or from the network is rebuilt from what is known and in range.

OGP.UI.Arrangements = OGP.UI.Arrangements or {}
local Arrangements = OGP.UI.Arrangements

Arrangements.MAX_WIDGETS = 64
Arrangements.MAX_NAME = 40
Arrangements.MAX_BYTES = 16384 -- what the server accepts from a player

local ID_PATTERN = "^[a-z][a-z0-9_%.]*$"

local function number(v, lo, hi)
    if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return nil end
    v = math.max(lo, math.min(hi, v))
    return math.floor(v * 10000 + 0.5) / 10000
end

-- A clean arrangement from anything, or nil and the reason.
function Arrangements.Clean(data)
    if type(data) ~= "table" or type(data.widgets) ~= "table" then return nil, "not an arrangement" end
    local clean, count = { widgets = {} }, 0
    for id, entry in pairs(data.widgets) do
        if type(id) ~= "string" or #id > 64 or not string.match(id, ID_PATTERN) then return nil, "a widget has an invalid id" end
        if type(entry) ~= "table" then return nil, "'" .. id .. "' is not a place" end
        local x, y = number(entry.x, 0, 1), number(entry.y, 0, 1)
        local w, h = number(entry.w, 0.005, 1), number(entry.h, 0.005, 1)
        if not (x and y and w and h) then return nil, "'" .. id .. "' has no valid place" end
        count = count + 1
        if count > Arrangements.MAX_WIDGETS then return nil, "too many widgets" end
        clean.widgets[id] = { x = x, y = y, w = w, h = h, shown = entry.shown ~= false }
    end
    if count == 0 then return nil, "no widget" end
    return clean
end

-- A name for an arrangement: spaces trimmed, control characters out, at most MAX_NAME characters. nil if nothing is left.
function Arrangements.CleanName(name)
    if type(name) ~= "string" then return nil end
    name = string.gsub(name, "[%c]", "")
    name = string.gsub(string.gsub(name, "^%s+", ""), "%s+$", "")
    if #name > Arrangements.MAX_NAME then name = string.sub(name, 1, Arrangements.MAX_NAME) end
    if name == "" then return nil end
    return name
end
