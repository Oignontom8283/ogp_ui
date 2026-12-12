-- Declaring an interface: a tree of elements with their properties, like a markup would describe it.
--
--   local ui = OGP.UI
--   local s = ui.State{ name = "", volume = 30, fps = true }
--
--   ui.Window{ id = "my_addon.settings", title = "Settings", size = { 560, 520 },
--     ui.VBox{ gap = 6, padding = 8,
--       ui.Label{ "Name" },
--       ui.Input{ bind = s.name, on_submit = function(text) end },
--       ui.HBox{
--         ui.Label{ "Volume", grow = 1 },
--         ui.Slider{ min = 0, max = 100, bind = s.volume },
--       },
--       ui.Checkbox{ "Show the frame rate", bind = s.fps },
--       ui.Button{ "Save", style = "accent", on_click = function() end },
--     },
--   }
--
-- The elements are the components of OGP.UI.Components, so they take their look from the theme. Where the tree goes is
-- chosen by the surface it is given to (ui.Window, ui.Hud, ui.Screen, ui.Area, ui.World, see cl_surfaces.lua), or by
-- ui.Mount(tree, panel) for any panel.
--
-- Properties (snake_case; a value of a State can be given instead of a plain value, to follow it):
--   text (the first string in the braces)   grow   size = {w, h}   visible   enabled   color   font   style   id
--   on_click / on_change / on_submit...     callbacks, called with the values (on_change(value)), without the panel
--   on_mount(panel)                         called with the real panel once it is made
--   sound_click = "buttons/button14.wav"    the sound of an event (click, hover, toggle, select, tab, drop, open, close, error);
--                                           false is no sound; or sounds = { click = ..., hover = ... }
-- Containers (VBox, HBox, Grid, Box, Fill): gap, padding, align, justify, columns, row_height, direction, layout,
-- background, border.

local UI = OGP.UI
local Components = UI.Components

local Node = {}
Node.__index = Node
function UI.IsNode(value) return getmetatable(value) == Node end

local ELEMENTS = {}

-- What the braces hold: the first string is the text, the elements are the children (lists of elements are opened).
local function collect(args, name, takesText)
    local text, children = nil, {}
    local function add(item)
        if UI.IsNode(item) then
            children[#children + 1] = item
        elseif UI.IsRef(item) or type(item) == "string" or type(item) == "number" then
            if not takesText then error(name .. " does not take a text", 4) end
            if text ~= nil then error(name .. " takes one text only", 4) end
            text = UI.IsRef(item) and item or tostring(item)
        elseif type(item) == "table" and getmetatable(item) == nil then
            for _, sub in ipairs(item) do add(sub) end
        elseif item ~= nil then
            error(name .. ": cannot put a " .. type(item) .. " between the braces", 4)
        end
    end
    for _, item in ipairs(args) do add(item) end
    local props = {}
    for key, value in pairs(args) do
        if type(key) ~= "number" then props[key] = value end
    end
    return text, children, props
end

local function camel(key)
    return (string.gsub(string.gsub(key, "^%l", string.upper), "_(%l)", function(c) return string.upper(c) end))
end

local GLOBAL = {
    grow = "Flex", color = "ColorToken", font = "FontToken", size = "PreferredSize", text = "Text",
    visible = "Visible", enabled = "Enabled", style = "Style", type = "Type", fit = "Fit", fit_max = "FitMax",
}

-- Properties the declaring handles itself; they are not passed to the component.
local OWN = { id = true, on_mount = true, items = true, watch = true, bind = true, min = true, max = true,
    background = true, border = true }
local LAYOUT_KEYS = { gap = "gap", padding = "padding", direction = "direction", align = "align", justify = "justify",
    columns = "columns", row_height = "rowHeight" }

local function propName(def, key)
    return (def.alias and def.alias[key]) or GLOBAL[key] or camel(key)
end

-- Elements ----------------------------------------------------------------------------------------------------------------

-- Makes an element usable as ui.<Name>{ ... }.
--   component   the component it creates (the name by default)
--   text        true if the first string is its text
--   bind        how bind = <value of a State> works: { prop, event, set } (two ways) or { prop } (shows it only)
--   container   "stack" / "grid" / "fill": it places children; "scroll": its children go into its content; "tabs": its
--               children are Tab elements
--   into        "content": the children go into the content panel of the component (a Collapsible)
--   alias       { on_change = "OnTextChanged" }: names that differ from the usual
function UI.Declare(name, def)
    def = def or {}
    def.component = def.component or name
    def.name = name
    if not Components.Exists(def.component) then
        error("OGP.UI.Declare('" .. name .. "'): the component '" .. def.component .. "' does not exist", 2)
    end
    ELEMENTS[name] = def
    UI[name] = function(args)
        if type(args) ~= "table" then args = { args } end
        local text, children, props = collect(args, name, def.text)
        if #children > 0 and not def.container then error(name .. " cannot have children", 2) end
        return setmetatable({ kind = name, text = text, children = children, props = props }, Node)
    end
end

local function silent(method) return function(panel, value) panel[method](panel, value, true) end end

-- For a choice among options: a value that is not one of them (a theme that is not listed) shows nothing chosen, instead of an error.
local function choose(panel, value)
    if value ~= nil and panel._Find and not panel:_Find(value) then value = nil end
    panel:SetValue(value, true)
end

UI.Declare("Label",     { text = true, bind = { prop = "Text" } })
UI.Declare("Button",    { text = true, alias = { tone = "Style" } })
UI.Declare("Checkbox",  { text = true, bind = { prop = "Checked", event = "OnChange", set = silent("SetChecked") } })
UI.Declare("Slider",    { bind = { prop = "Value", event = "OnChange", set = silent("SetValue") } })
UI.Declare("Select",    { component = "Dropdown", bind = { prop = "Value", event = "OnChange", set = choose, tolerant = true } })
UI.Declare("Input",     { component = "TextEntry", bind = { prop = "Value", event = "OnTextChanged",
    set = function(panel, value) if panel:GetValue() ~= value then panel:SetValue(value) end end },
    alias = { on_change = "OnTextChanged" } })
UI.Declare("Progress",  { bind = { prop = "Value" }, alias = { tone = "ColorToken" } })
UI.Declare("Separator", {})
UI.Declare("KeyBinder", { bind = { prop = "Value", event = "OnChange", set = silent("SetValue") } })
UI.Declare("Radio",     { bind = { prop = "Value", event = "OnChange", set = choose, tolerant = true } })
UI.Declare("Table",     { bind = { prop = "Value", event = "OnChange", set = silent("SetValue") } })
UI.Declare("Model",     {})
UI.Declare("Paragraph", { text = true, bind = { prop = "Text" } })
UI.Declare("Tag",       { text = true, bind = { prop = "Text" } })
UI.Declare("Stat",      {})
UI.Declare("Slot",      { component = "ItemSlot" })
UI.Declare("Tabs",      { container = "tabs", bind = { prop = "Selected", event = "OnChange", set = silent("SetSelected") } })
UI.Declare("Tab",       { component = "Panel", container = "stack", text = true })
UI.Declare("Collapsible", { text = true, container = "stack", into = "content" })
UI.Declare("ListItem",  { text = true, bind = { prop = "Selected", event = "OnChange", set = silent("SetSelected") } })
UI.Declare("Scroll",    { container = "scroll" })
UI.Declare("Box",       { component = "Panel", container = "stack" })
UI.Declare("VBox",      { component = "Panel", container = "stack", direction = "vertical" })
UI.Declare("HBox",      { component = "Panel", container = "stack", direction = "horizontal" })
UI.Declare("Grid",      { component = "Panel", container = "grid" })
UI.Declare("Fill",      { component = "Panel", container = "fill" })
UI.Declare("List",      { component = "Panel", container = "stack", direction = "vertical" })

-- Mounting ----------------------------------------------------------------------------------------------------------------

-- What a mounted tree remembers: the panels that have an id, and the lists to make again when asked.
local function newContext() return { ids = {}, lists = {} } end

local function wrap(fn)
    return function(_, ...) return fn(...) end
end

local function resolve(value)
    if UI.IsRef(value) then return value:Get() end
    return value
end

local function layoutOf(def, props, panel)
    local kind = def.container
    if kind == "scroll" then return end

    local function apply()
        local explicit = resolve(props.layout)
        if explicit then panel:SetLayout(explicit) return end
        local opts = {}
        if kind == "stack" then opts.gap = "gap" end
        if kind == "grid" then opts.gap, opts.columns = "gap", 2 end
        if def.direction then opts.direction = def.direction end
        for key, name in pairs(LAYOUT_KEYS) do
            local value = resolve(props[key])
            if value ~= nil then opts[name] = value end
        end
        panel:SetLayout(kind, opts)
    end
    apply()
    local watched = { props.layout }
    for key in pairs(LAYOUT_KEYS) do watched[#watched + 1] = props[key] end
    for _, value in pairs(watched) do
        if UI.IsRef(value) then value:Subscribe(panel, apply) end
    end
end

-- Gives a property its new value. A value that went away (nil) is given to the setter as it is: Apply would skip it.
local function applyOne(panel, name, value)
    if value == nil then
        local setter = panel["Set" .. name]
        if type(setter) == "function" then setter(panel, nil) end
        return
    end
    Components.Apply(panel, { [name] = value })
end

local mount

local function mountChildren(children, parent, ctx)
    for _, child in ipairs(children) do mount(child, parent, ctx) end
end

function mount(node, parent, ctx)
    local def = ELEMENTS[node.kind]
    if node.kind == "Tab" then error("a Tab goes inside Tabs: ui.Tabs{ ui.Tab{ \"General\", ... } }", 2) end
    local panel = UI.Create(def.component, parent)
    local props, watched = {}, {}

    local function put(key, value)
        local name = propName(def, key)
        if UI.IsRef(value) then
            props[name] = value:Get()
            watched[#watched + 1] = { name, value }
        elseif type(value) == "function" and string.sub(key, 1, 3) == "on_" then
            props[name] = wrap(value)
        else
            props[name] = value
        end
    end

    if node.text ~= nil then put("text", node.text) end
    local sounds
    for key, value in pairs(node.props) do
        local event = string.match(key, "^sound_(%l+)$")
        if event then
            sounds = sounds or {}
            sounds[event] = value
        elseif not OWN[key] and not (def.container and (LAYOUT_KEYS[key] or key == "layout")) then
            put(key, value)
        end
    end
    if sounds then props.Sounds = sounds end
    if node.props.min ~= nil or node.props.max ~= nil then
        props.Range = { node.props.min or 0, node.props.max or 1 }
    end

    -- bind: the control shows the value and changes it
    local bind = node.props.bind
    if bind ~= nil then
        if not UI.IsRef(bind) then error(node.kind .. ": bind needs a value of a State (s.name), not a " .. type(bind), 2) end
        if not def.bind then error(node.kind .. " cannot be bound to a value", 2) end
        if not def.bind.tolerant then props[def.bind.prop] = bind:Get() end
        watched[#watched + 1] = { def.bind.prop, bind, def.bind.set }
        if def.bind.event then
            local user = props[def.bind.event]
            props[def.bind.event] = function(self, value)
                bind:Set(value)
                if user then user(self, value) end
            end
        end
    end

    Components.Apply(panel, props)
    -- a tolerant choice is given its value once its options are there
    if bind ~= nil and def.bind.tolerant then def.bind.set(panel, bind:Get()) end

    for _, entry in ipairs(watched) do
        local name, ref, set = entry[1], entry[2], entry[3]
        ref:Subscribe(panel, function(value)
            if set then set(panel, value) else applyOne(panel, name, value) end
        end)
    end

    if def.container == "tabs" then
        for _, tab in ipairs(node.children) do
            if tab.kind ~= "Tab" then error("Tabs holds Tab elements (ui.Tab{ \"General\", ... }), not " .. tab.kind, 2) end
            local text = tab.text
            local page = panel:AddTab(tab.props.title or (UI.IsRef(text) and text:Get()) or text or "")
            layoutOf(ELEMENTS.Tab, tab.props, page)
            mountChildren(tab.children, page, ctx)
            if tab.props.id then ctx.ids[tab.props.id] = page end
        end
    elseif def.container then
        if node.props.background then panel:SetBackground(node.props.background, node.props.border) end
        local into = (def.container == "scroll" or def.into == "content") and panel:GetContent() or panel
        layoutOf(def, node.props, into)
        mountChildren(node.children, into, ctx)
    end

    if node.props.items then
        local make = node.props.items
        panel.Refresh = function(self)
            self:Clear()
            local _, children = collect({ make() }, "List", false)
            mountChildren(children, self, ctx)
            self:InvalidateLayout()
        end
        ctx.lists[#ctx.lists + 1] = panel
        panel:Refresh()
        for _, ref in ipairs(node.props.watch or {}) do ref:Subscribe(panel, function() panel:Refresh() end) end
    end

    if node.props.id then ctx.ids[node.props.id] = panel end
    if node.props.on_mount then node.props.on_mount(panel) end
    return panel
end

-- Makes the panels of a tree under a panel (the screen if nil). Returns the panel of the root element and the context
-- (ctx.ids: the panels that have an id; ctx.lists: the lists, to make again with panel:Refresh()).
function UI.Mount(tree, parent, ctx)
    if not UI.IsNode(tree) then error("OGP.UI.Mount: give an element (ui.VBox{...}), not a " .. type(tree), 2) end
    ctx = ctx or newContext()
    return mount(tree, parent, ctx), ctx
end

-- Gives a panel the theme of its own that a surface was given (a theme id, or a value of a State that holds one or nil).
local function giveTheme(panel, theme)
    if theme == nil then return end
    if UI.IsRef(theme) then
        applyOne(panel, "Theme", theme:Get())
        theme:Subscribe(panel, function(id) applyOne(panel, "Theme", id) end)
    else
        applyOne(panel, "Theme", theme)
    end
end

-- The sounds a surface was given: sounds = { click = ... } and sound_click = ... (see the top of this file).
local function giveSounds(panel, props)
    local sounds = props.sounds
    for key, value in pairs(props) do
        local event = string.match(key, "^sound_(%l+)$")
        if event then
            sounds = sounds or {}
            sounds[event] = value
        end
    end
    if sounds then panel:SetSounds(sounds) end
end

-- For the surfaces (cl_surfaces.lua).
UI._declare = {
    giveTheme = giveTheme, giveSounds = giveSounds,
    collect = collect, mountChildren = mountChildren, newContext = newContext,
    refresh = function(ctx) for _, list in ipairs(ctx.lists) do if IsValid(list) then list:Refresh() end end end,
}
