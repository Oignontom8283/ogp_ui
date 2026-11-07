-- The theme being shown. The server's theme is the default; if the server allows it, a player can pick another one,
-- which is remembered on their computer. Changing the theme changes every component at once.

local UI = OGP.UI
local Theme = UI.Theme
local Themes, Tokens, Prefs = UI.Themes, UI.Tokens, UI.Prefs

local serverId, serverAllows = Themes.DEFAULT, true
local playerId = Prefs.Get("theme", "id")
local fontSerial = 0

-- What is drawn with: a theme's id, its tokens and its fonts. There is the theme being shown (globalView), and the view of
-- a part of the interface that has a theme of its own (Theme.Enter): `view` is the one in use.
local globalView = { id = nil, tokens = nil, fonts = {} }
local view = globalView
local scopedViews = {}

Theme._id, Theme._tokens = nil, nil

-- Fonts must be created before they are used. A theme change makes new ones, under new names.
local function buildFonts(tokens, fonts, tag)
    fontSerial = fontSerial + 1
    for _, name in ipairs(Tokens.Names()) do
        if Tokens.Kind(name) == "font" then
            local f = tokens[name]
            if type(f) == "string" then
                fonts[name] = f -- a font the game already has
            else
                local fontName = "OGPUI_" .. tag .. name .. "_" .. fontSerial
                surface.CreateFont(fontName, { font = f.name, size = f.size, weight = f.weight, italic = f.italic, antialias = f.antialias })
                fonts[name] = fontName
            end
        end
    end
end

-- Shows a theme. Returns true, or false and a message.
local function show(id)
    if not Themes.Exists(id) then return false, "unknown theme '" .. tostring(id) .. "'" end
    local tokens = Themes.Resolve(id)
    buildFonts(tokens, globalView.fonts, "")
    local old = globalView.id
    globalView.id, globalView.tokens = id, tokens
    globalView.sized, globalView.tag = {}, ""
    Theme._id, Theme._tokens = id, tokens
    scopedViews = {} -- the themes of parts of the interface are made again, from the tokens as they are now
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
function Theme.GetId() return globalView.id end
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

-- All the tokens of the theme in use (shared: read it, do not change it).
function Theme.Get() return view.tokens end

-- A part of the interface can have a theme of its own. Between Enter(id) and Leave(previous), the colors, numbers, fonts and
-- painters are those of that theme; Enter(nil) changes nothing. Always Leave what was entered.
function Theme.Enter(id)
    local previous = view
    if id ~= nil and id ~= view.id then
        local scoped = scopedViews[id]
        if not scoped then
            if not Themes.Exists(id) then return previous end
            scoped = { id = id, tokens = Themes.Resolve(id), fonts = {}, sized = {}, tag = "s" .. id .. "_" }
            buildFonts(scoped.tokens, scoped.fonts, "s" .. id .. "_")
            scopedViews[id] = scoped
        end
        view = scoped
    end
    return previous
end

function Theme.Leave(previous) view = previous end

local function token(name, kind)
    local v = view.tokens[name]
    if v == nil then error("unknown theme token '" .. tostring(name) .. "'", 3) end
    return v
end

-- The value of a color or number token.
function Theme.Color(name) return token(name) end
function Theme.Number(name) return token(name) end
-- The path of the sound of a sound token, "" when the theme gives none.
function Theme.Sound(name)
    local v = view.tokens[name]
    return type(v) == "string" and v or ""
end

-- Painters ---------------------------------------------------------------------------------------------------------------------

local failed = {} -- failed[themeId][kind] = true (nested: no string is made at every paint)

-- True if the theme being shown draws this kind of control itself.
function Theme.HasPainter(kind)
    local gaveUp = failed[view.id]
    return Themes.GetPainter(view.id, kind) ~= nil and not (gaveUp and gaveUp[kind])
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
    local id = view.id
    local painter = Themes.GetPainter(id, kind)
    if not painter then return false end
    local gaveUp = failed[id]
    if gaveUp and gaveUp[kind] then return false end
    state = state or NO_STATE
    local ok, drawn, extra
    if x and x ~= 0 or y and y ~= 0 then
        ok, drawn, extra = pcall(paintMoved, painter, panel, w, h, state, x or 0, y or 0)
    else
        ok, drawn, extra = pcall(painter, panel, w, h, state)
    end
    if not ok then
        if not gaveUp then gaveUp = {}; failed[id] = gaveUp end
        gaveUp[kind] = true
        OGP.Log.Warn("the '%s' painter of theme '%s' failed (%s); the plain drawing is used instead", kind, tostring(view.id), tostring(drawn))
        return false
    end
    return drawn == true, extra
end

-- The kinds whose painter failed, for the diagnostics.
function Theme.FailedPainters()
    local list = {}
    for id, kinds in pairs(failed) do
        for kind in pairs(kinds) do list[#list + 1] = tostring(id) .. "/" .. kind end
    end
    table.sort(list)
    return list
end

-- The font of a font token at another size (for text that fits the room it is given). Sizes go by two so that the fonts made stay few; a
-- font of the game itself (a token that names one) cannot be resized and comes back as it is.
local MIN_FONT, MAX_FONT = 6, 200
function Theme.FontSized(name, size)
    local spec = view.tokens[name]
    if type(spec) ~= "table" then return Theme.Font(name) end
    size = math.max(MIN_FONT, math.min(MAX_FONT, math.floor(size / 2) * 2))
    local sized = view.sized
    local byName = sized[name]
    if not byName then byName = {}; sized[name] = byName end
    local fontName = byName[size]
    if not fontName then
        fontSerial = fontSerial + 1
        fontName = "OGPUI_" .. (view.tag or "") .. name .. "_" .. size .. "_" .. fontSerial
        surface.CreateFont(fontName, { font = spec.name, size = size, weight = spec.weight, italic = spec.italic, antialias = spec.antialias })
        byName[size] = fontName
    end
    return fontName
end

-- The size a font token is declared with (nil for a font of the game).
function Theme.FontSize(name)
    local spec = view.tokens[name]
    return type(spec) == "table" and spec.size or nil
end

-- The name of the font of a font token, ready for surface.SetFont and draw.SimpleText.
function Theme.Font(name)
    local f = view.fonts[name]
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
    scopedViews = {}
    if globalView.id and (id == globalView.id or id == effective()) then refresh() end
end)
hook.Add("OGPUI.TokenDefined", "OGPUI.Theme", function()
    scopedViews = {}
    if globalView.id then refresh() end
end)

refresh()
