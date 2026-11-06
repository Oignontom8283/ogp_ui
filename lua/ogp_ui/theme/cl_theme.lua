-- The theme being shown. The server's theme is the default; if the server allows it, a player can pick another one,
-- which is remembered on their computer. Changing the theme changes every component at once.

local UI = OGP.UI
local Theme = UI.Theme
local Themes, Tokens, Prefs = UI.Themes, UI.Tokens, UI.Prefs

local serverId, serverAllows = Themes.DEFAULT, true
local playerId = Prefs.Get("theme", "id")
local fontSerial = 0
local fontNames = {}

Theme._id, Theme._tokens = nil, nil

-- Fonts must be created before they are used. A theme change makes new ones, under new names.
local function buildFonts(tokens)
    fontSerial = fontSerial + 1
    for _, name in ipairs(Tokens.Names()) do
        if Tokens.Kind(name) == "font" then
            local f = tokens[name]
            if type(f) == "string" then
                fontNames[name] = f -- a font the game already has
            else
                local fontName = "OGPUI_" .. name .. "_" .. fontSerial
                surface.CreateFont(fontName, { font = f.name, size = f.size, weight = f.weight, italic = f.italic, antialias = f.antialias })
                fontNames[name] = fontName
            end
        end
    end
end

-- Shows a theme. Returns true, or false and a message.
local function show(id)
    if not Themes.Exists(id) then return false, "unknown theme '" .. tostring(id) .. "'" end
    local tokens = Themes.Resolve(id)
    buildFonts(tokens)
    local old = Theme._id
    Theme._id, Theme._tokens = id, tokens
    hook.Run("OGPUI.ThemeChanged", id, old)
    return true
end

local function effective()
    if serverAllows and playerId and Themes.Exists(playerId) then return playerId end
    return serverId
end

local function refresh()
    local id = effective()
    if not Themes.Exists(id) then id = Themes.DEFAULT end
    show(id)
end

-- The theme being shown.
function Theme.GetId() return Theme._id end
function Theme.GetServerId() return serverId end
function Theme.AllowsPlayerTheme() return serverAllows end

-- The player's own choice, or nil when they follow the server.
function Theme.GetPlayerId() return playerId end

-- Picks a theme for this player (saved on their computer); nil goes back to the server's. Returns true, or false and
-- a message (an unknown theme, or a server that does not allow it).
function Theme.SetActive(id)
    if id ~= nil then
        if not Themes.Exists(id) then return false, "unknown theme '" .. tostring(id) .. "'" end
        if not serverAllows then return false, "this server does not let players pick their theme" end
    end
    playerId = id
    Prefs.Set("theme", "id", id)
    refresh()
    return true
end

-- All the tokens of the theme being shown (shared: read it, do not change it).
function Theme.Get() return Theme._tokens end

local function token(name, kind)
    local v = Theme._tokens[name]
    if v == nil then error("unknown theme token '" .. tostring(name) .. "'", 3) end
    return v
end

-- The value of a color or number token.
function Theme.Color(name) return token(name) end
function Theme.Number(name) return token(name) end

-- Painters ---------------------------------------------------------------------------------------------------------------------

local failed = {}

-- True if the theme being shown draws this kind of control itself.
function Theme.HasPainter(kind)
    return Themes.GetPainter(Theme._id, kind) ~= nil and not failed[Theme._id .. "/" .. kind]
end

-- Asks the theme to draw the background of a kind of control at (x, y) with the size w x h. `state` says what the control
-- is doing (hovered, down, disabled, checked, focus, open). Returns true if the theme drew it (then the component only
-- adds its text), and what the painter gave besides (the title color of a window). A painter that fails is reported once
-- and given up: the component draws itself with the tokens.
local NO_STATE = {}
local moveMatrix, moveVector -- one of each, reused: a painter runs for every control at every frame

-- Runs a painter with the drawing moved by (x, y) (the matrix is always taken off again).
local function paintMoved(painter, panel, w, h, state, x, y)
    moveMatrix = moveMatrix or Matrix()
    moveVector = moveVector or Vector(0, 0, 0)
    moveVector.x, moveVector.y, moveVector.z = x, y, 0
    moveMatrix:Identity()
    moveMatrix:Translate(moveVector)
    cam.PushModelMatrix(moveMatrix, true)
    local ok, drawn, extra = pcall(painter, panel, w, h, state)
    cam.PopModelMatrix()
    if not ok then error(drawn, 0) end
    return drawn, extra
end

function Theme.Paint(kind, panel, w, h, state, x, y)
    local key = tostring(Theme._id) .. "/" .. kind
    local painter = Themes.GetPainter(Theme._id, kind)
    if not painter or failed[key] then return false end
    state = state or NO_STATE
    local ok, drawn, extra
    if x and x ~= 0 or y and y ~= 0 then
        ok, drawn, extra = pcall(paintMoved, painter, panel, w, h, state, x or 0, y or 0)
    else
        ok, drawn, extra = pcall(painter, panel, w, h, state)
    end
    if not ok then
        failed[key] = true
        OGP.Log.Warn("the '%s' painter of theme '%s' failed (%s); the plain drawing is used instead", kind, tostring(Theme._id), tostring(drawn))
        return false
    end
    return drawn == true, extra
end

-- The kinds whose painter failed, for the diagnostics.
function Theme.FailedPainters()
    local list = {}
    for key in pairs(failed) do list[#list + 1] = key end
    table.sort(list)
    return list
end

-- The name of the font of a font token, ready for surface.SetFont and draw.SimpleText.
function Theme.Font(name)
    local f = fontNames[name]
    if not f then error("unknown font token '" .. tostring(name) .. "'", 2) end
    return f
end

net.Receive("ogp_ui_theme", function()
    serverId = net.ReadString()
    serverAllows = net.ReadBool()
    refresh()
end)

-- A theme registered again while it is shown (an addon reloaded) is shown again, and a token defined later gets fonts.
hook.Add("OGPUI.ThemeRegistered", "OGPUI.Theme", function(id)
    if Theme._id and (id == Theme._id or id == effective()) then refresh() end
end)
hook.Add("OGPUI.TokenDefined", "OGPUI.Theme", function()
    if Theme._id then refresh() end
end)

refresh()
