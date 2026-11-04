-- A small store for what a player chose on their own computer: their theme, where they put a window or an overlay.
-- One file for the whole of OGP UI: garrysmod/data/ogp_ui/client.json.

OGP.UI.Prefs = OGP.UI.Prefs or {}
local Prefs = OGP.UI.Prefs

local FILE = "ogp_ui/client.json"
local FORMAT = 1
local SAVE_DELAY = 1

local data
local scheduled = false

local function load()
    if data then return data end
    local stored = OGP.Files.ReadJSON(FILE, FORMAT)
    data = stored and type(stored.data) == "table" and stored.data or {}
    return data
end

-- The value saved under section/key, or `default`.
function Prefs.Get(section, key, default)
    local group = load()[section]
    if type(group) ~= "table" or group[key] == nil then return default end
    return group[key]
end

-- Saves a value (nil removes it). The file is written a moment later, once for any number of changes.
function Prefs.Set(section, key, value)
    local all = load()
    all[section] = all[section] or {}
    all[section][key] = value
    if next(all[section]) == nil then all[section] = nil end

    if scheduled then return end
    scheduled = true
    timer.Simple(SAVE_DELAY, function() Prefs.Flush() end)
end

-- Writes the file now.
function Prefs.Flush()
    scheduled = false
    if data then OGP.Files.WriteJSON(FILE, { format = FORMAT, data = data }) end
end
