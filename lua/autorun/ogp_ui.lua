-- OGP UI loader.
--
-- Components that take their look from a theme. Install it on the server only: players download what they need.
-- It needs OGP Core. Like the core, it is a set of modules, one folder each under lua/ogp_ui/, whose module.lua lists
-- its files in load order (sh_ server and client, sv_ server only, cl_ client only).

if SERVER then AddCSLuaFile() end

if not OGP or not OGP.Addon then
    ErrorNoHalt("[OGP UI] OGP Core is not installed (or loaded after this addon): ogp_ui is disabled.\n")
    return
end

OGP.Addon.Declare({
    id = "ogp_ui",
    name = "OGP UI",
    description = "Themeable user interface for OGP addons: components, windows and overlays that all take their look from the server's theme.",
    version = "0.1.0",
    requires = { ogp_core = ">=0.10" },
})

OGP.UI = OGP.UI or {}

local FOLDER = "ogp_ui/"

-- Load order: a module can use the ones above it.
local MODULES = {
    "debug",
    "prefs",
    "theme",
    "geometry",
    "layout",
    "mouse",
    "components",
    "context",
    "windows",
    "overlays",
    "declare",
}

local function loadFile(path)
    local prefix = string.sub(string.match(path, "[^/]+$"), 1, 3)

    if prefix == "sv_" then
        if SERVER then include(path) end
    elseif prefix == "cl_" then
        if SERVER then AddCSLuaFile(path) end
        if CLIENT then include(path) end
    else
        if SERVER then AddCSLuaFile(path) end
        include(path)
    end
end

for _, module in ipairs(MODULES) do
    local folder = FOLDER .. module .. "/"
    if SERVER then AddCSLuaFile(folder .. "module.lua") end

    for _, name in ipairs(include(folder .. "module.lua")) do
        loadFile(folder .. name)
    end
end
