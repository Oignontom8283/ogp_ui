-- Themes: a name and a value for some or all tokens. A theme can be built on another one and only change what differs.
-- The server picks the theme every player sees (see the configuration), so a server can make every interface of every
-- addon that uses OGP UI look the same, for instance like a terminal.
--
--   OGP.UI.Themes.Register("scp", {
--       name = "SCP terminal",
--       base = "terminal",                       -- optional: start from another theme
--       hidden = true,                           -- optional: not listed for players to pick (for one part of an interface)
--       tokens = { accent = Color(255, 160, 0), radius = 0 },
--       paint = { Button = function(panel, w, h, state) ... return true end },   -- optional: draw a kind of control yourself
--   })
--
-- A painter draws the background of one kind of control (Button, Window, Checkbox...) and returns true; without one, or when
-- it does not return true, the component draws itself with the tokens. Painters are only called on the client.

OGP.UI = OGP.UI or {}
OGP.UI.Themes = OGP.UI.Themes or {}
local Themes = OGP.UI.Themes
local Tokens = OGP.UI.Tokens

Themes._themes = Themes._themes or {}
local cache = {}
local cacheVersion = -1

local ID_PATTERN = "^[a-z][a-z0-9_]*$"
local MAX_DEPTH = 10

local painters = {} -- see Themes.GetPainter

function Themes.Register(id, def)
    if type(id) ~= "string" or not string.match(id, ID_PATTERN) then
        error("OGP.UI.Themes.Register: invalid theme id '" .. tostring(id) .. "' (lowercase letters, digits, underscores)", 2)
    end
    if type(def) ~= "table" then error("OGP.UI.Themes.Register('" .. id .. "'): expected a definition table", 2) end
    if def.base ~= nil and not Themes._themes[def.base] then
        error("OGP.UI.Themes.Register('" .. id .. "'): the base theme '" .. tostring(def.base) .. "' is not registered", 2)
    end
    if def.base == id then error("OGP.UI.Themes.Register('" .. id .. "'): a theme can not be its own base", 2) end

    local tokens = {}
    for name, value in pairs(def.tokens or {}) do
        local kind = Tokens.Kind(name)
        if not kind then
            error("OGP.UI.Themes.Register('" .. id .. "'): unknown token '" .. tostring(name) .. "' (define it with OGP.UI.Tokens.Define first)", 2)
        end
        local ok, checked = Tokens.Check(kind, value)
        if not ok then error("OGP.UI.Themes.Register('" .. id .. "'): token '" .. name .. "': " .. checked, 2) end
        tokens[name] = checked
    end

    local paint = {}
    for kind, painter in pairs(def.paint or {}) do
        if type(kind) ~= "string" or type(painter) ~= "function" then
            error("OGP.UI.Themes.Register('" .. id .. "'): paint expects a function for each kind of control", 2)
        end
        paint[kind] = painter
    end

    Themes._themes[id] = {
        paint = paint,
        id = id,
        name = type(def.name) == "string" and def.name or id,
        description = type(def.description) == "string" and def.description or "",
        base = def.base,
        hidden = def.hidden == true,
        tokens = tokens,
    }
    cache = {}
    painters = {}
    hook.Run("OGPUI.ThemeRegistered", id)
end

-- Adds or replaces the painter of one kind of control in a registered theme (for the client side of a shared theme).
function Themes.SetPaint(id, kind, painter)
    local theme = Themes._themes[id]
    if not theme then error("OGP.UI.Themes.SetPaint: the theme '" .. tostring(id) .. "' is not registered", 2) end
    if type(painter) ~= "function" then error("OGP.UI.Themes.SetPaint: expected a function", 2) end
    theme.paint[kind] = painter
    painters = {}
end

-- The painter of a kind of control in a theme: its own, else its base's. nil if there is none.
-- It is asked for every control at every frame, so the answer (the chain of bases is walked once) is kept in painters[id][kind]
-- (false: none), until a theme or a painter is added.
function Themes.GetPainter(id, kind)
    local byKind = painters[id]
    if not byKind then byKind = {}; painters[id] = byKind end
    local found = byKind[kind]
    if found ~= nil then return found or nil end
    local theme, depth = Themes._themes[id], 0
    found = false
    while theme and depth < MAX_DEPTH do
        if theme.paint[kind] then found = theme.paint[kind] break end
        theme, depth = theme.base and Themes._themes[theme.base] or nil, depth + 1
    end
    byKind[kind] = found
    return found or nil
end

function Themes.Exists(id) return Themes._themes[id] ~= nil end

-- { id, name, description, base, hidden } or nil.
function Themes.Get(id)
    local t = Themes._themes[id]
    return t and { id = t.id, name = t.name, description = t.description, base = t.base, hidden = t.hidden } or nil
end

-- Every theme, sorted by name. A theme registered with `hidden = true` (made for one part of an interface, like the screen of a
-- TV) is left out, unless includeHidden is true: it is not one to offer to a player.
function Themes.List(includeHidden)
    local list = {}
    for _, t in pairs(Themes._themes) do
        if includeHidden or not t.hidden then list[#list + 1] = Themes.Get(t.id) end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- Every token with its value in this theme: the theme's own, else its base's, else the token's default.
-- The table is kept and shared: read it, do not change it.
function Themes.Resolve(id)
    if cacheVersion ~= Tokens._version then cache, cacheVersion = {}, Tokens._version end
    if cache[id] then return cache[id] end
    local theme = Themes._themes[id]
    if not theme then return nil end

    local chain, current, depth = {}, theme, 0
    while current do
        depth = depth + 1
        if depth > MAX_DEPTH then error("the theme '" .. id .. "' has too many bases, or a base loop", 2) end
        table.insert(chain, 1, current)
        current = current.base and Themes._themes[current.base] or nil
    end

    local resolved, given = {}, {}
    for _, name in ipairs(Tokens.Names()) do resolved[name] = Tokens.Default(name) end
    for _, t in ipairs(chain) do
        for name, value in pairs(t.tokens) do resolved[name], given[name] = value, true end
    end
    -- a token that follows another one takes its value when no theme of the chain gave it one; the one it follows can follow another one
    local settled = {}
    local function settle(name, steps)
        if settled[name] or steps > 16 then return end
        settled[name] = true
        local follows = Tokens.Follows(name)
        if follows and not given[name] then
            settle(follows, steps + 1)
            if resolved[follows] ~= nil then resolved[name] = resolved[follows] end
        end
    end
    for _, name in ipairs(Tokens.Names()) do settle(name, 0) end
    cache[id] = resolved
    return resolved
end

-- The themes that come with OGP UI ----------------------------------------------------------------------------------

local function rgb(r, g, b, a) return Color(r, g, b, a or 255) end

-- The id of the theme everyone gets unless the server says otherwise.
Themes.DEFAULT = "oignon"

-- Oignon: sober dark grey with a blue accent. It is the default of every token, so any other theme only lists what differs.
Themes.Register("oignon", { name = "Oignon", description = "Sober dark grey with a blue accent. The default theme.", tokens = {} })

-- Garry's Mod: the game's own interface (Derma, Source 1). The values come from the game's own skin and its texture
-- (lua/skins/default.lua, materials/gwenskin/GModDefault.png): grey windows with a lighter title bar and light text, light
-- controls with dark text, square corners, Tahoma. On the client the controls are drawn with the skin itself (cl_gmod.lua);
-- these values are for what the skin has no control for (a progress label, a HUD widget) and for a game that has no skin.
Themes.Register("gmod", {
    name = "Garry's Mod",
    description = "The look of the game's own interface: grey windows, light controls, Tahoma.",
    tokens = {
        background = rgb(108, 111, 114), surface = rgb(227, 227, 227), surfaceAlt = rgb(120, 123, 125), border = rgb(50, 50, 50),
        text = rgb(209, 209, 209), textMuted = rgb(209, 209, 209, 130), surfaceText = rgb(82, 82, 82),
        surfaceTextMuted = rgb(110, 110, 110), heading = rgb(240, 240, 240),
        -- the looks of the game's interface: the console's recessed text (77, 79, 82), the spawn menu's dark glass, the tool menu's list
        insetBackground = rgb(77, 79, 82), glassBackground = rgb(29, 33, 37, 200),
        listLine = rgb(255, 255, 255), listLineAlt = rgb(237, 237, 237), listSelected = rgb(0, 168, 255), listText = rgb(30, 30, 30),
        listItemHeight = 18, categoryHeight = 22,
        -- the sounds of the game's own menus
        soundClick = "garrysmod/ui_click.wav", soundHover = "garrysmod/ui_hover.wav", soundClose = "garrysmod/ui_return.wav",
        -- the body of a page is the grey of the frame of the tabs over the window (157, 161, 165 at 60% over 108, 111, 114): dark text on it
        bodyBackground = rgb(137, 141, 145), bodyText = rgb(10, 10, 10), bodyTextMuted = rgb(40, 40, 40), bodyHeading = rgb(10, 10, 10),
        surfaceHeading = rgb(30, 100, 170),
        -- the tabs of the game (vgui/dpropertysheet.lua): 28 high, the others 20, overlapping by 5, the text 10 in and 4 down
        tabHeight = 28, tabLift = 8, tabOverlap = 5, tabPadding = 10, tabTextTop = 4, tabsInset = 8,
        accent = rgb(84, 178, 245), accentText = rgb(255, 255, 255),
        hover = rgb(240, 240, 240), pressed = rgb(84, 178, 245), danger = rgb(255, 20, 20), success = rgb(25, 239, 61),
        warning = rgb(255, 200, 100), overlay = rgb(55, 57, 61, 210), shadow = rgb(0, 0, 0, 100),
        radius = 0, borderWidth = 1, padding = 5, gap = 4, controlHeight = 22, titleHeight = 24, handleSize = 5,
        closeWidth = 31, closeInset = 4, titleInset = 8, controlInset = 8, checkGap = 9, scrollWidth = 15,
        fontBody = "DermaDefault", fontTitle = "DermaDefault",
        fontSmall = { name = "Tahoma", size = 11, weight = 500 },
    },
})

-- The colors are those measured in the texture of DarkRP's own skin (gamemodes/darkrp/gamemode/modules/dermaskin, darkrp/darkrpderma):
-- a dark window (35, 35, 35) and panels (59, 59, 59) with white text, a blue (46, 114, 178) where the skin lights something up. On the
-- client, while DarkRP is the gamemode, the controls are drawn with that skin itself (cl_gmod.lua); the tokens draw them otherwise.
Themes.Register("darkrp", {
    name = "DarkRP",
    description = "The look of DarkRP's own menus: dark panels with white text and a blue accent.",
    tokens = {
        background = rgb(35, 35, 35), surface = rgb(59, 59, 59), surfaceAlt = rgb(28, 28, 28), border = rgb(10, 10, 10),
        text = rgb(255, 255, 255), textMuted = rgb(170, 170, 170), surfaceText = rgb(255, 255, 255), surfaceTextMuted = rgb(175, 175, 175),
        accent = rgb(46, 114, 178), accentText = rgb(255, 255, 255), heading = rgb(255, 255, 255),
        -- the F4 menu: black recesses and rows (cl_menuitem.lua), the dark window glass (35, 35, 35 at 60%), categories 40 high, rows 52
        insetBackground = rgb(0, 0, 0), glassBackground = rgb(35, 35, 35, 153),
        listLine = rgb(0, 0, 0), listLineAlt = rgb(0, 0, 0), listSelected = rgb(46, 114, 178), listText = rgb(255, 255, 255),
        listItemHeight = 52, categoryHeight = 40, listTextAlign = 1,
        soundClick = "garrysmod/ui_click.wav", soundHover = "garrysmod/ui_hover.wav", soundClose = "garrysmod/ui_return.wav",
        hover = rgb(82, 82, 82), pressed = rgb(24, 24, 24), danger = rgb(200, 60, 50), overlay = rgb(20, 20, 20, 190), shadow = rgb(0, 0, 0, 110),
        radius = 4, borderWidth = 1, padding = 5, gap = 4, controlHeight = 22, titleHeight = 24, handleSize = 5,
        closeWidth = 31, closeInset = 4, titleInset = 8, controlInset = 8, checkGap = 9, scrollWidth = 15,
        tabHeight = 28, tabLift = 8, tabOverlap = 5, tabPadding = 10, tabTextTop = 4, tabsInset = 8,
        fontBody = "DermaDefault", fontTitle = "DermaDefault",
        fontSmall = { name = "Tahoma", size = 11, weight = 500 },
    },
})

Themes.Register("light", {
    name = "Light",
    description = "Light grey and white.",
    tokens = {
        background = rgb(235, 235, 238), surface = rgb(250, 250, 252), surfaceAlt = rgb(222, 222, 228), border = rgb(170, 170, 182),
        text = rgb(30, 30, 35), textMuted = rgb(110, 110, 122), accent = rgb(52, 120, 200), accentText = rgb(255, 255, 255),
        hover = rgb(214, 214, 222), pressed = rgb(196, 196, 206), overlay = rgb(255, 255, 255, 205), shadow = rgb(0, 0, 0, 60),
        insetBackground = rgb(226, 227, 233), insetText = rgb(30, 30, 35), insetTextMuted = rgb(110, 110, 122), insetHeading = rgb(52, 120, 200),
        glassBackground = rgb(255, 255, 255, 170), listLine = rgb(255, 255, 255), listLineAlt = rgb(240, 240, 245),
    },
})

Themes.Register("terminal", {
    name = "Terminal",
    description = "Green on black, square, in a monospace font.",
    tokens = {
        background = rgb(0, 12, 0), surface = rgb(0, 24, 0), surfaceAlt = rgb(0, 44, 0), border = rgb(0, 190, 0),
        text = rgb(60, 255, 60), textMuted = rgb(0, 150, 0), accent = rgb(0, 255, 70), accentText = rgb(0, 12, 0),
        hover = rgb(0, 62, 0), pressed = rgb(0, 96, 0), danger = rgb(255, 70, 40), success = rgb(60, 255, 60),
        warning = rgb(255, 200, 0), overlay = rgb(0, 16, 0, 205), shadow = rgb(0, 0, 0, 0),
        insetBackground = rgb(0, 6, 0), glassBackground = rgb(0, 16, 0, 200),
        radius = 0, gap = 4, controlHeight = 24, titleHeight = 24, checkGap = 4,
        fontBody = { name = "Courier New", size = 16, weight = 500 },
        fontTitle = { name = "Courier New", size = 17, weight = 800 },
        fontSmall = { name = "Courier New", size = 13, weight = 500 },
    },
})
