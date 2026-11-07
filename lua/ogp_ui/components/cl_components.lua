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

-- The width and height of a text in a font token.
function Draw.TextSize(text, font)
    surface.SetFont(Theme.Font(font))
    return surface.GetTextSize(text)
end

-- A theme of its own ------------------------------------------------------------------------------------------------------

-- The theme a panel is drawn with when it (or a panel above it, or the panel that opened it) has one of its own: SetTheme("terminal").
function Components.ThemeOf(panel)
    local steps = 0
    while IsValid(panel) and steps < 64 do
        local id = panel.OGPTheme
        if id then return id end
        panel = panel.OGPOwner or panel:GetParent()
        steps = steps + 1
    end
    return nil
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

    -- A theme for this component and everything inside it, whatever the theme of the rest of the interface (nil: no theme of its
    -- own). The theme is by its id: "terminal", "light"...
    SetTheme = function(self, id)
        if id ~= nil and not UI.Themes.Exists(id) then error("unknown theme '" .. tostring(id) .. "'", 2) end
        self.OGPTheme = id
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

    -- Fills the panel with a color token ("surface", "background"...) and an optional outline token.
    SetBackground = function(self, fill, border)
        self._fill, self._border = fill, border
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
        if self._fill and not Theme.Paint("Panel", self, w, h, {}) then Draw.Box(0, 0, w, h, self._fill, self._border) end
    end,
})
