-- Components: the building blocks of every interface (buttons, labels, sliders...). A component never decides its own
-- colors, sizes or fonts: it asks the theme (OGP.UI.Theme.Color("text"), OGP.UI.Theme.Number("padding")...), so the same
-- component looks different under each theme, and changes at once when the theme changes.
--
-- An addon adds its own component with Components.Register, and it follows the theme as well as the built-in ones:
--
--   OGP.UI.Components.Register("Gauge", {
--       base = "Base",                                   -- another component to build on (Base by default)
--       Init = function(self) self.value = 0 end,
--       Paint = function(self, w, h)
--           OGP.UI.Draw.Box(0, 0, w, h, "surface", "border")
--           OGP.UI.Draw.Box(2, 2, (w - 4) * self.value, h - 4, "accent")
--       end,
--   })
--   local gauge = OGP.UI.Create("Gauge", parent, { Size = { 120, 18 } })

local UI = OGP.UI
local Theme = UI.Theme

UI.Components = UI.Components or {}
UI.Draw = UI.Draw or {}
local Components, Draw = UI.Components, UI.Draw

Components._defs = Components._defs or {}
Components._instances = Components._instances or setmetatable({}, { __mode = "k" })

-- Drawing helpers: a color is a token name ("surface") or a Color --------------------------------------------------

local function color(c)
    if type(c) == "string" then return Theme.Color(c) end
    return c
end
Draw.Color = color

-- A filled box with an optional outline, rounded as the theme says.
function Draw.Box(x, y, w, h, fill, border, radius)
    radius = radius or Theme.Number("radius")
    local bw = Theme.Number("borderWidth")
    if border and bw > 0 and w > 2 * bw and h > 2 * bw then
        draw.RoundedBox(radius, x, y, w, h, color(border))
        draw.RoundedBox(math.max(radius - bw, 0), x + bw, y + bw, w - 2 * bw, h - 2 * bw, color(fill))
    else
        draw.RoundedBox(radius, x, y, w, h, color(fill))
    end
end

-- Text in a font token and a color.
function Draw.Text(text, font, x, y, textColor, xAlign, yAlign)
    return draw.SimpleText(text, Theme.Font(font), x, y, color(textColor), xAlign or TEXT_ALIGN_LEFT, yAlign or TEXT_ALIGN_TOP)
end

-- Text in a font that is already resolved (a name for surface.SetFont, as Theme.FontSized gives).
function Draw.TextFont(text, fontName, x, y, textColor, xAlign, yAlign)
    return draw.SimpleText(text, fontName, x, y, color(textColor), xAlign or TEXT_ALIGN_LEFT, yAlign or TEXT_ALIGN_TOP)
end

-- The largest size (by two) at which a text in a font token fits in w x h, from `lowest` to `highest`.
function Draw.FitSize(text, font, w, h, lowest, highest)
    local lo, hi = math.floor(lowest / 2), math.floor(highest / 2)
    if lo > hi then return lowest end
    -- binary search: the biggest size that fits (sizes that fit are all below the ones that do not)
    local best = lo
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        surface.SetFont(Theme.FontSized(font, mid * 2))
        local tw, th = surface.GetTextSize(text)
        if tw <= w and th <= h then best, lo = mid, mid + 1 else hi = mid - 1 end
    end
    return best * 2
end

-- The width and height of a text in a font token.
function Draw.TextSize(text, font)
    surface.SetFont(Theme.Font(font))
    return surface.GetTextSize(text)
end

-- A theme of its own ------------------------------------------------------------------------------------------------------

-- The theme a panel is drawn with when it (or a panel above it, or the panel that opened it) has one of its own: SetTheme("terminal").
-- What a panel inherits from the panels above it (its theme, its ground, its virtual root) is looked for once and kept on the panel,
-- not walked again at every draw, every mouse move and every layout of every component. The answer holds until something that can
-- change it happens: Components.Touch() (a theme, a ground or a root is set somewhere), the panel having another parent or owner, or
-- about two seconds of frames (the net for a panel moved far above this one, which the panel cannot see).
local epoch = 1
local lookState = {} -- the state given to the painter of a look: one table, refilled at each draw
local LIFETIME = 120 -- frames

function Components.Touch() epoch = epoch + 1 end

local function inherited(panel)
    local c = panel.OGPInherited
    local parent, owner, frame = panel:GetParent(), panel.OGPOwner, FrameNumber()
    if c and c.epoch == epoch and c.parent == parent and c.owner == owner and frame <= c.expires then return c end
    c = c or {}
    local theme, ground, virtual
    local p, steps = panel, 0
    while IsValid(p) and steps < 64 do
        if theme == nil and p.OGPTheme then theme = p.OGPTheme end
        if ground == nil and p.OGPGround then ground = p.OGPGround end
        if virtual == nil and p.OGPVirtual then virtual = p end
        p = p.OGPOwner or p:GetParent()
        steps = steps + 1
    end
    c.epoch, c.parent, c.owner, c.expires = epoch, parent, owner, frame + LIFETIME
    c.theme, c.ground, c.virtual = theme or false, ground or "window", virtual or false
    panel.OGPInherited = c
    return c
end

function Components.ThemeOf(panel)
    if not IsValid(panel) then return nil end
    return inherited(panel).theme or nil
end

-- Tells a panel and everything inside it that its theme changed (sizes and fonts are asked again).
function Components.Retheme(panel)
    if panel.OnThemeChanged then panel:OnThemeChanged() end
    for _, child in ipairs(panel:GetChildren()) do Components.Retheme(child) end
end

-- What a component draws and measures, it does with the theme of its own when it has one.
-- (what the mouse does too: where a click lands depends on the sizes the theme gave)
local SCOPED = { "Paint", "PaintOver", "GetPreferredSize", "PerformLayout", "OnThemeChanged",
    "OnMousePressed", "OnMouseReleased", "OnCursorMoved", "OnMouseWheeled", "Think" }

local function scoped(fn)
    return function(self, ...)
        local id = Components.ThemeOf(self)
        if not id then return fn(self, ...) end
        local previous = Theme.Enter(id)
        local ok, a, b, c = pcall(fn, self, ...)
        Theme.Leave(previous)
        if not ok then error(a, 0) end
        return a, b, c
    end
end

-- The ground under a panel -------------------------------------------------------------------------------------------------------

-- What a panel is drawn on: "window" (the dark body of a window, by default), "body" (the body of a page of tabs or of a section that
-- opens) or "surface" (a panel with the color of the controls). It decides the color of the text written on it.
local GROUNDS = {
    window = { text = "text", textMuted = "textMuted", heading = "heading" },
    inset = { text = "insetText", textMuted = "insetTextMuted", heading = "insetHeading" },
    body = { text = "bodyText", textMuted = "bodyTextMuted", heading = "bodyHeading" },
    surface = { text = "surfaceText", textMuted = "surfaceTextMuted", heading = "surfaceHeading" },
}

function Components.GroundOf(panel)
    if not IsValid(panel) then return "window" end
    return inherited(panel).ground
end

-- The color token to write with: the text, muted text and heading tokens become the ones of the ground the panel is on; any other
-- color (a token like "accent" or "danger", or a Color) is kept.
function Draw.GroundColor(panel, token)
    local ground = GROUNDS[Components.GroundOf(panel)]
    return ground and ground[token] or token
end

-- A cursor of its own ---------------------------------------------------------------------------------------------------------------

-- A tree drawn in the world (UI.World with interact = true) has no mouse of the game: the player aims at it, and the surface holds a
-- cursor (OGPCursor), the panel that is under it (OGPHover) and the panel that holds the mouse (OGPCaptured). The panel that holds
-- them is the virtual root. Everything under it asks its cursor from the root instead of from the game.
function Components.VirtualRoot(panel)
    if not IsValid(panel) then return nil end
    return inherited(panel).virtual or nil
end

-- Tones: the color of a button, a bar... --------------------------------------------------------------------------------------------

-- A thing that has a color takes it from the theme by its role, or from the developer as a color of their own:
--   default            what the theme gives it (nil here)
--   accent, danger, success, warning   the color the theme gives to that role
--   Color(255, 140, 0) a color of their own, which a theme that draws with the textures of a skin applies on them as well
local ROLES = { accent = true, danger = true, success = true, warning = true }

function Components.ToneColor(tone)
    if tone == nil or tone == "default" then return nil end
    if type(tone) == "string" then
        if not ROLES[tone] then
            error("unknown tone '" .. tone .. "' (default, accent, danger, success, warning, or a Color)", 3)
        end
        return Theme.Color(tone)
    end
    return tone
end

function Components.IsTone(tone)
    return tone == nil or tone == "default" or ROLES[tone] == true or (type(tone) == "table" and tone.r ~= nil)
end

local function channel(v) return math.max(0, math.min(255, math.floor(v + 0.5))) end

-- A color lighter (factor above 1) or darker (below 1).
function Components.Shade(color, factor)
    return Color(channel(color.r * factor), channel(color.g * factor), channel(color.b * factor), color.a)
end

-- The text color that can be read on a color: white or almost black.
function Components.ReadableOn(color)
    local function lin(c) c = c / 255 return c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4 end
    local lum = 0.2126 * lin(color.r) + 0.7152 * lin(color.g) + 0.0722 * lin(color.b)
    return lum > 0.4 and Color(10, 10, 10) or Color(255, 255, 255)
end

-- The text color to write on two things at once (a bar's empty track and its fill): the preferred one when it can be read on both,
-- else the black or the white that can be read the most on the worse of the two. When not even that reaches a ratio of 3 (a bright
-- fill on a dark track), it also gives the color of an outline to draw around the text, which makes it readable on anything.
function Components.ReadableOnBoth(preferred, a, b)
    local function lin(c) c = c / 255 return c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4 end
    local function lum(c) return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b) end
    local function ratio(x, y) local hi, lo = math.max(lum(x), lum(y)), math.min(lum(x), lum(y)) return (hi + 0.05) / (lo + 0.05) end
    local function worst(c) return math.min(ratio(c, a), ratio(c, b)) end
    if worst(preferred) >= 3 then return preferred end
    local black, white = Color(10, 10, 10), Color(255, 255, 255)
    local best = worst(black) >= worst(white) and black or white
    if worst(best) >= 3 then return best end
    return best, best == black and white or black
end

-- Sounds ------------------------------------------------------------------------------------------------------------------------------

-- The player can turn the sounds of the interface off (kept on their computer).
UI.Sound = UI.Sound or {}
UI.Sound.Enabled = UI.Prefs.Get("sounds", "enabled", true) ~= false
function UI.Sound.SetEnabled(on)
    UI.Sound.Enabled = on == true
    UI.Prefs.Set("sounds", "enabled", on == true)
end

local SOUND_TOKENS = {
    click = "soundClick", hover = "soundHover", toggle = "soundToggle", select = "soundSelect", tab = "soundTab",
    drop = "soundDrop", open = "soundOpen", close = "soundClose", error = "soundError",
}
Components.SoundEvents = {}
for event in pairs(SOUND_TOKENS) do Components.SoundEvents[#Components.SoundEvents + 1] = event end
table.sort(Components.SoundEvents)

-- The sound of an event for a panel: the one the panel gave (SetSounds), or one of the panels it is inside of, or the one of the
-- theme it is drawn with. A sound given as false is no sound at all.
function Components.SoundFor(panel, event)
    local token = SOUND_TOKENS[event]
    if not token then error("unknown sound event '" .. tostring(event) .. "' (" .. table.concat(Components.SoundEvents, ", ") .. ")", 2) end
    local steps, p = 0, panel
    while IsValid(p) and steps < 64 do
        local own = p.OGPSounds and p.OGPSounds[event]
        if own ~= nil then return own or nil end
        p = p.OGPOwner or p:GetParent()
        steps = steps + 1
    end
    local theme = Components.ThemeOf(panel)
    local previous = Theme.Enter(theme)
    local path = Theme.Sound(token)
    Theme.Leave(previous)
    return path ~= "" and path or nil
end

-- Plays the sound of an event for a panel (what the player did on it).
function Components.Sound(panel, event)
    if not UI.Sound.Enabled then return end
    local path = Components.SoundFor(panel, event)
    if path then surface.PlaySound(path) end
end

-- Registering ----------------------------------------------------------------------------------------------------------

-- The methods of a component and of everything it is built on, the base first.
local function flatten(def)
    local chain, current = {}, def
    while current do
        table.insert(chain, 1, current)
        current = current.base and Components._defs[current.base] or nil
    end
    local merged = {}
    for _, d in ipairs(chain) do
        for k, v in pairs(d) do
            if k ~= "base" and k ~= "vguiBase" and k ~= "Init" and k ~= "_init" then merged[k] = v end
        end
    end
    return merged
end

function Components.Register(name, def)
    if type(name) ~= "string" or not string.match(name, "^[A-Z][A-Za-z0-9]*$") then
        error("OGP.UI.Components.Register: invalid component name '" .. tostring(name) .. "' (letters and digits, starting with a capital)", 2)
    end
    if type(def) ~= "table" then error("OGP.UI.Components.Register('" .. name .. "'): expected a table", 2) end

    local baseName = def.base
    if name ~= "Base" then baseName = baseName or "Base" end
    local baseDef = baseName and Components._defs[baseName]
    if baseName and not baseDef then
        error("OGP.UI.Components.Register('" .. name .. "'): the base component '" .. baseName .. "' does not exist", 2)
    end

    local panel
    local vguiBase
    local nativeInit
    if def.vguiBase then
        -- built on a stock panel (a text entry): the component's own behavior is copied in, since a panel has one parent
        panel = baseDef and flatten(baseDef) or {}
        for k, v in pairs(def) do
            if k ~= "base" and k ~= "vguiBase" and k ~= "Init" then panel[k] = v end
        end
        vguiBase = def.vguiBase
        local control = vgui.GetControlTable and vgui.GetControlTable(def.vguiBase)
        nativeInit = control and control.Init
    else
        panel = {}
        for k, v in pairs(def) do
            if k ~= "base" and k ~= "vguiBase" and k ~= "Init" then panel[k] = v end
        end
        vguiBase = baseDef and ("OGPUI_" .. baseName) or "Panel"
    end

    -- Init functions are chained here, so that it does not depend on the engine calling a base Init
    local baseInit = baseDef and baseDef._init
    local ownInit = def.Init
    panel.Init = function(self)
        if nativeInit then nativeInit(self) end
        if baseInit then baseInit(self) end
        if ownInit then ownInit(self) end
    end
    def._init = panel.Init
    panel.ComponentName = name
    for _, method in ipairs(SCOPED) do
        if type(panel[method]) == "function" then panel[method] = scoped(panel[method]) end
    end

    Components._defs[name] = def
    vgui.Register("OGPUI_" .. name, panel, vguiBase)
end

function Components.Exists(name) return Components._defs[name] ~= nil end

-- The definition of a component, to call a base method from a derived one: Components.Get("Button").Paint(self, w, h).
function Components.Get(name) return Components._defs[name] end

function Components.Names()
    local names = {}
    for name in pairs(Components._defs) do names[#names + 1] = name end
    table.sort(names)
    return names
end

-- Calls a callback property of a panel (OnClick...) and reports an error in it instead of breaking the interface.
function Components.Fire(panel, name, ...)
    local fn = panel[name]
    if type(fn) ~= "function" then return end
    local ok, err = pcall(fn, panel, ...)
    if not ok then OGP.Log.Error("%s.%s failed: %s", tostring(panel.ComponentName or panel.ClassName), name, tostring(err)) end
end

-- Creating --------------------------------------------------------------------------------------------------------------

local FIRST = { Layout = 1, Range = 2, Options = 3 }

-- Sets properties on a panel: for each key a SetKey method is called with the value; Size and Pos take { a, b };
-- PreferredSize takes { w, h }; keys that start with On take a function (a callback).
function Components.Apply(panel, props)
    local keys = {}
    for key in pairs(props) do keys[#keys + 1] = key end
    -- Callbacks (OnChange...) go last, so that setting the first value does not call them.
    local function rank(key)
        if FIRST[key] then return FIRST[key] end
        return string.sub(key, 1, 2) == "On" and 20 or 9
    end
    table.sort(keys, function(a, b)
        local pa, pb = rank(a), rank(b)
        if pa ~= pb then return pa < pb end
        return a < b
    end)

    for _, key in ipairs(keys) do
        local value = props[key]
        local setter = panel["Set" .. key]
        if key == "Size" then
            panel:SetSize(value[1], value[2])
        elseif key == "Pos" then
            panel:SetPos(value[1], value[2])
        elseif key == "PreferredSize" then
            panel:SetPreferredSize(value[1], value[2])
        elseif type(setter) == "function" then
            setter(panel, value)
        elseif string.sub(key, 1, 2) == "On" and type(value) == "function" then
            panel[key] = value
        else
            error(tostring(panel.ComponentName or panel.ClassName) .. " has no property '" .. key .. "'", 3)
        end
    end
end

-- Creates a component under `parent` (the screen if nil) and sets its properties.
--   local button = OGP.UI.Create("Button", parent, { Text = "Save", OnClick = function() end })
function UI.Create(name, parent, props)
    if not Components._defs[name] then
        error("unknown component '" .. tostring(name) .. "' (components: " .. table.concat(Components.Names(), ", ") .. ")", 2)
    end
    local panel = vgui.Create("OGPUI_" .. name, parent)
    if props then Components.Apply(panel, props) end
    return panel
end

-- When the theme changes, every component is told so that it can recompute its sizes.
hook.Add("OGPUI.ThemeChanged", "OGPUI.Components", function()
    for panel in pairs(Components._instances) do
        if IsValid(panel) and panel.OnThemeChanged then panel:OnThemeChanged() end
    end
end)

-- A theme registered again while a part of the interface uses it
hook.Add("OGPUI.ThemeRegistered", "OGPUI.Components.Scoped", function(id)
    for panel in pairs(Components._instances) do
        if IsValid(panel) and panel.OGPTheme == id and panel.OnThemeChanged then panel:OnThemeChanged() end
    end
end)

-- Base: what every component has -------------------------------------------------------------------------------------

Components.Register("Base", {
    Init = function(self)
        Components._instances[self] = true
        self.OGPFlex = 0
    end,

    -- Called when the theme changes. A component with sizes that depend on the theme overrides this.
    OnThemeChanged = function(self)
        self:InvalidateLayout(true)
    end,

    -- The sounds of this component and what is inside it: { click = "buttons/button14.wav", hover = false }. An event that is not
    -- here has the sound of the theme; false is no sound. Events: click, hover, toggle, select, tab, drop, open, close, error.
    SetSounds = function(self, sounds)
        for event in pairs(sounds or {}) do Components.SoundFor(self, event) end -- an unknown event is an error
        self.OGPSounds = sounds
    end,
    GetSounds = function(self) return self.OGPSounds end,

    -- Where the cursor is, in the coordinates of this component: the mouse of the game, or the cursor of the world surface it is on.
    GetCursor = function(self)
        local root = Components.VirtualRoot(self)
        if not root then return self:LocalCursorPos() end
        local cursor = root.OGPCursor
        if not cursor then return -10000, -10000 end
        local x, y, p, steps = cursor.x, cursor.y, self, 0
        while IsValid(p) and p ~= root and steps < 64 do
            local px, py = p:GetPos()
            x, y = x - px, y - py
            p = p:GetParent()
            steps = steps + 1
        end
        return x, y
    end,

    -- Is the cursor on this component (and not on something above it)?
    IsOver = function(self)
        local root = Components.VirtualRoot(self)
        if not root then return self:IsHovered() end
        return root.OGPHover == self
    end,

    -- Holds the mouse until it is let go (a slider being dragged): the mouse of the game, or the cursor of the world surface.
    CaptureMouse = function(self, on)
        local root = Components.VirtualRoot(self)
        if not root then self:MouseCapture(on) return end
        if on then root.OGPCaptured = self elseif root.OGPCaptured == self then root.OGPCaptured = nil end
    end,

    -- A theme for this component and everything inside it, whatever the theme of the rest of the interface (nil: no theme of its
    -- own). The theme is by its id: "terminal", "light"...
    SetTheme = function(self, id)
        if id ~= nil and not UI.Themes.Exists(id) then error("unknown theme '" .. tostring(id) .. "'", 2) end
        self.OGPTheme = id
        Components.Touch()
        Components.Retheme(self)
        self:InvalidateLayout(true)
    end,
    GetTheme = function(self) return self.OGPTheme end,

    -- The share of the free room this component takes inside a stack (0 = only its own size).
    SetFlex = function(self, flex)
        self.OGPFlex = flex
        local parent = self:GetParent()
        if parent and parent.InvalidateLayout then parent:InvalidateLayout() end
    end,
    GetFlex = function(self) return self.OGPFlex end,

    -- The size this component would like, which a container uses to place it. SetPreferredSize fixes it.
    SetPreferredSize = function(self, w, h)
        self._prefW, self._prefH = w, h
        local parent = self:GetParent()
        if parent and parent.InvalidateLayout then parent:InvalidateLayout() end
    end,
    GetPreferredSize = function(self)
        local w, h = self:GetSize()
        return self._prefW or w, self._prefH or h
    end,
})

-- Panel: a container that places its children with a layout --------------------------------------------------------------

local function resolveOptions(opts)
    local resolved = {}
    for k, v in pairs(opts) do
        -- gap and padding can name a theme token: { gap = "gap", padding = "padding" }
        if (k == "gap" or k == "padding") and type(v) == "string" then v = Theme.Number(v) end
        resolved[k] = v
    end
    return resolved
end

local function itemsOf(panel)
    local children, items = panel:GetChildren(), {}
    for i, child in ipairs(children) do
        local w, h = child:GetSize()
        if child.GetPreferredSize then w, h = child:GetPreferredSize() end
        items[i] = { w = w, h = h, flex = child.OGPFlex or 0, visible = child:IsVisible() and not child.OGPFloating }
    end
    return children, items
end

Components.Register("Panel", {
    Init = function(self)
        self._layout, self._layoutOptions = "stack", {}
    end,

    -- How the children are placed: SetLayout("stack", { direction = "horizontal", gap = "gap", padding = "padding" }).
    -- See OGP.UI.Layouts for the layouts and their options.
    SetLayout = function(self, name, opts)
        if type(name) == "table" then name, opts = name[1], name[2] end -- Layout = { "stack", { gap = 4 } } as a property
        UI.Layouts.Check(name)
        self._layout, self._layoutOptions = name, opts or {}
        self:InvalidateLayout()
    end,
    GetLayout = function(self) return self._layout, self._layoutOptions end,

    -- How the area looks, whatever the theme: "default", "inset" (recessed, like the text of the game's console), "glass" (translucent and
    -- dark, like the frame of the spawn menu) or "list" (a light list, like the tool menu). Each theme draws them in its own way, and
    -- the text on them has the colors that can be read there.
    SetLook = function(self, look)
        local grounds = { default = false, inset = "inset", glass = "window", list = "surface" }
        if look ~= nil and grounds[look] == nil then error("Panel: unknown look '" .. tostring(look) .. "' (default, inset, glass, list)", 2) end
        self._look = (look ~= "default") and look or nil
        self.OGPGround = grounds[look or "default"] or nil
        Components.Touch()
    end,
    GetLook = function(self) return self._look end,

    -- Fills the panel with a color token ("surface", "background"...) and an optional outline token.
    SetBackground = function(self, fill, border)
        self._fill, self._border = fill, border
        -- what is written on a fill of the color of the controls is written like on a control
        self.OGPGround = (fill == "surface" or fill == "hover") and "surface" or nil
        Components.Touch()
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local _, items = itemsOf(self)
        return UI.Layouts.Measure(self._layout, items, resolveOptions(self._layoutOptions))
    end,

    PerformLayout = function(self, w, h)
        local children, items = itemsOf(self)
        local rects = UI.Layouts.Arrange(self._layout, w, h, items, resolveOptions(self._layoutOptions))
        for i, child in ipairs(children) do
            local rect = rects[i]
            if rect and not rect.hidden then
                child:SetPos(rect.x, rect.y)
                local cw, ch = child:GetSize()
                if cw ~= rect.w or ch ~= rect.h then child:SetSize(rect.w, rect.h) end
            end
        end
    end,

    Paint = function(self, w, h)
        local look = self._look
        if look then
            lookState.look = look
            if not Theme.Paint("Look", self, w, h, lookState) then
                -- by the tokens: a recess, glass over the game, a list
                local fill = (look == "inset" and "insetBackground") or (look == "glass" and "glassBackground") or "listLine"
                Draw.Box(0, 0, w, h, fill, look ~= "glass" and "border" or nil)
            end
            return
        end
        if self._fill and not Theme.Paint("Panel", self, w, h) then Draw.Box(0, 0, w, h, self._fill, self._border) end
    end,
})
