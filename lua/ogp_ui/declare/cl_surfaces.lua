-- Surfaces: where a declared tree is shown. The tree is the same everywhere; the surface decides what is around it.
--
--   ui.Window{ id, title, size, pos, min, max, icon, ... , tree }   a floating window (drag, resize, close button)
--   ui.Hud{ id, title, default, min, max, visible, ... , tree }     a HUD the player moves and resizes with C
--   ui.Screen{ id, input, visible, ... , tree }                     the whole screen, no frame
--   ui.Area{ id, pos / anchor, size, input, visible, ... , tree }   a part of the screen, no frame
--   ui.World{ id, entity / at, size, scale, distance, ... , tree }  drawn in the 3D world, on an entity or at a place
--
-- Each returns a handle: :Open() :Close() :Toggle() :IsOpen() :Remove() :Find(id) :GetPanel().

local UI = OGP.UI
local Mouse, Windows, Overlays = UI.Mouse, UI.Windows, UI.Overlays
local D = UI._declare

local function need(props, key, who)
    if props[key] == nil then error(who .. ": give '" .. key .. "'", 3) end
    return props[key]
end

-- Window ------------------------------------------------------------------------------------------------------------------------
--   title, size = {w, h}, pos = {x, y}, min = {w, h}, max = {w, h}
--   icon = "icon64/tool.png"     an icon in the context menu (C) opens and closes the window; the window belongs to that menu
--                                like the game's own windows there. icon_title: the name under the icon (the title by default)
--   context = true               shown by the context menu without an icon (auto_open = false: only when asked)
--   open = true                  open it now
--   theme = "terminal"           a theme for this window only (a value of a State can be given: it follows it)
--   draggable, resizable, closable, keyboard, persist, hold_context, close_with_context, close_on_focus_lost
--   close_on_escape              Escape closes it instead of opening the game's menu (true; false for a window of the context menu)
--   on_open(), on_close()

function UI.Window(args)
    local _, children, props = D.collect(args, "Window", false)
    local id = need(props, "id", "Window")
    local ctx = D.newContext()
    local size, pos = props.size or {}, props.pos or {}
    local icon = props.icon

    local opts = {
        title = props.title, width = size[1], height = size[2], x = pos[1], y = pos[2],
        minSize = props.min, maxSize = props.max,
        draggable = props.draggable, resizable = props.resizable, closable = props.closable, keyboard = props.keyboard,
        persist = props.persist, holdContext = props.hold_context, closeOnFocusLost = props.close_on_focus_lost,
        closeWithContext = props.close_with_context, closeOnEscape = props.close_on_escape,
        contextOnly = (props.context or icon ~= nil) and true or nil,
        autoOpen = props.auto_open,
    }
    if icon ~= nil then
        opts.contextIcon = { title = props.icon_title or props.title or id, icon = icon }
        if opts.autoOpen == nil then opts.autoOpen = false end
        if opts.closeWithContext == nil then opts.closeWithContext = false end
    end
    if #children == 1 then opts.layout, opts.layoutOptions = "fill", {} end

    opts.build = function(content) D.mountChildren(children, content, ctx) end
    opts.OnOpen = function()
        D.refresh(ctx)
        if props.on_open then props.on_open() end
    end
    opts.OnClose = function() if props.on_close then props.on_close() end end

    local window = Windows.Create(id, opts)
    function window:Find(name) return ctx.ids[name] end
    D.giveTheme(window, props.theme)
    if props.open then window:Open() end
    return window
end

-- Hud --------------------------------------------------------------------------------------------------------------------------
--   title (shown on the frame while editing), default = {x, y, w, h} as fractions of the screen, min = {w, h}, max = {w, h}
--   visible = function() return true end     when to show it

function UI.Hud(args)
    local _, children, props = D.collect(args, "Hud", false)
    local id = need(props, "id", "Hud")
    local ctx = D.newContext()
    local overlay = Overlays.Register(id, {
        title = props.title, default = props.default, min = props.min, max = props.max, visible = props.visible,
        layout = "fill", layoutOptions = {},
        build = function(panel) D.mountChildren(children, panel, ctx) end,
    })
    function overlay:Find(name) return ctx.ids[name] end
    D.giveTheme(overlay:GetPanel(), props.theme)
    return overlay
end

-- Screen and Area ---------------------------------------------------------------------------------------------------------------
-- A tree on the screen without a frame. By default it only shows (the mouse goes through to the game); input = true gives
-- it the mouse (and keyboard = true the keyboard) while it is open.
--   Area: size = {w, h} in pixels; pos = {x, y}, or anchor = "top-left" | "top" | "top-right" | "left" | "center" | "right" |
--   "bottom-left" | "bottom" | "bottom-right" with margin = pixels
--   visible = function() return true end   shown only while it says so
--   open = false                           to start closed; on_open(), on_close()

local Surface = {}
Surface.__index = Surface
local surfaces = {}

local ANCHORS = {
    ["top-left"] = { 0, 0 }, top = { 0.5, 0 }, ["top-right"] = { 1, 0 },
    left = { 0, 0.5 }, center = { 0.5, 0.5 }, right = { 1, 0.5 },
    ["bottom-left"] = { 0, 1 }, bottom = { 0.5, 1 }, ["bottom-right"] = { 1, 1 },
}

function Surface:GetPanel() return self.panel end
function Surface:IsOpen() return self.open end
function Surface:Find(name) return self.ctx.ids[name] end

function Surface:Place()
    local sw, sh = ScrW(), ScrH()
    if self.full then
        self.panel:SetPos(0, 0)
        self.panel:SetSize(sw, sh)
        return
    end
    local w, h = self.size[1], self.size[2]
    local x, y = (self.pos or {})[1] or 0, (self.pos or {})[2] or 0
    if self.anchor then
        local a = ANCHORS[self.anchor]
        local m = self.margin
        x = math.floor((sw - w) * a[1] + (a[1] == 0 and m or (a[1] == 1 and -m or 0)))
        y = math.floor((sh - h) * a[2] + (a[2] == 0 and m or (a[2] == 1 and -m or 0)))
    end
    self.panel:SetPos(x, y)
    self.panel:SetSize(w, h)
end

function Surface:Update()
    local show = self.open and (self.visible == nil or self.visible() == true)
    if IsValid(self.panel) and self.panel:IsVisible() ~= show then self.panel:SetVisible(show) end
end

function Surface:Open()
    if self.open then return end
    self.open = true
    if self.input then
        Mouse.Request(self)
        self.panel:MakePopup()
        self.panel:SetKeyboardInputEnabled(self.keyboard)
    end
    self:Update()
    self:Place()
    D.refresh(self.ctx)
    if self.onOpen then self.onOpen() end
end

function Surface:Close()
    if not self.open then return end
    self.open = false
    if self.input then Mouse.Release(self) end
    self:Update()
    if self.onClose then self.onClose() end
end

function Surface:Toggle()
    if self.open then self:Close() else self:Open() end
end

function Surface:Remove()
    self:Close()
    surfaces[self] = nil
    if self.remove then self.remove(self) end
    if IsValid(self.panel) then self.panel:Remove() end
end

local function newSurface(args, who, full)
    local _, children, props = D.collect(args, who, false)
    local self = setmetatable({
        id = need(props, "id", who), full = full, ctx = D.newContext(), open = false,
        size = props.size, pos = props.pos, anchor = props.anchor, margin = props.margin or 0,
        input = props.input == true, keyboard = props.keyboard == true, visible = props.visible,
        onOpen = props.on_open, onClose = props.on_close,
    }, Surface)
    if not full then
        if type(self.size) ~= "table" then error(who .. ": give 'size' = { w, h }", 3) end
        if self.anchor and not ANCHORS[self.anchor] then error(who .. ": unknown anchor '" .. tostring(self.anchor) .. "'", 3) end
    end

    self.panel = UI.Create("Panel", self.input and vgui.GetWorldPanel() or GetHUDPanel())
    self.panel:SetLayout("fill", {})
    if props.background then self.panel:SetBackground(props.background, props.border) end
    D.giveTheme(self.panel, props.theme)
    if not self.input then self.panel:SetMouseInputEnabled(false) end
    self.panel:SetVisible(false)
    D.mountChildren(children, self.panel, self.ctx)
    surfaces[self] = true
    self:Place()
    if props.open ~= false then self:Open() end
    return self
end

function UI.Screen(args) return newSurface(args, "Screen", true) end
function UI.Area(args) return newSurface(args, "Area", false) end

hook.Add("OnScreenSizeChanged", "OGPUI.Surfaces", function()
    for surface in pairs(surfaces) do surface:Place() end
end)

-- a surface with a condition follows it
hook.Add("Think", "OGPUI.Surfaces", function()
    for surface in pairs(surfaces) do
        if surface.visible then surface:Update() end
    end
end)

-- World -------------------------------------------------------------------------------------------------------------------------
-- A tree drawn in the 3D world: on a prop or entity, or at a place. It only shows; it does not take the mouse.
--   size = {w, h}       pixels of the drawing surface (a tree is laid out in it)
--   scale = 0.05        world units per pixel
--   entity = ent        (or a function returning one) the tree follows; offset = Vector, angle = Angle (relative to it)
--   at = function() return pos, angles end      a place instead of an entity
--   distance = 500      not drawn farther from the player than this
--   visible = function() return true end

function UI.World(args)
    local _, children, props = D.collect(args, "World", false)
    local self = setmetatable({
        id = need(props, "id", "World"), ctx = D.newContext(), open = false, input = false,
        size = props.size, scale = props.scale or 0.05, distance = props.distance or 500, visible = props.visible,
        at = props.at, entity = props.entity, offset = props.offset, angle = props.angle,
        onOpen = props.on_open, onClose = props.on_close,
    }, Surface)
    if type(self.size) ~= "table" then error("World: give 'size' = { w, h }", 2) end
    if not self.at and not self.entity then error("World: give 'entity' or 'at'", 2) end

    self.panel = UI.Create("Panel", GetHUDPanel())
    self.panel:ParentToHUD()
    self.panel:SetPaintedManually(true)
    self.panel:SetMouseInputEnabled(false)
    self.panel:SetLayout("fill", {})
    self.panel:SetSize(self.size[1], self.size[2])
    self.panel:SetPos(0, 0)
    if props.background then self.panel:SetBackground(props.background, props.border) end
    D.giveTheme(self.panel, props.theme)
    D.mountChildren(children, self.panel, self.ctx)

    function self:Place() end
    -- the surface is drawn only where we say, never by the game's own paint pass
    function self:Update() end

    local hookName = "OGPUI.World." .. self.id
    self.remove = function() hook.Remove("PostDrawTranslucentRenderables", hookName) end
    hook.Add("PostDrawTranslucentRenderables", hookName, function(_, skybox)
        if skybox or not self.open or not IsValid(self.panel) then return end
        if self.visible and self.visible() ~= true then return end
        local pos, ang
        if self.at then
            pos, ang = self.at()
        else
            local ent = type(self.entity) == "function" and self.entity() or self.entity
            if not IsValid(ent) then return end
            pos = ent:LocalToWorld(self.offset or Vector(0, 0, 0))
            ang = ent:LocalToWorldAngles(self.angle or Angle(0, 0, 0))
        end
        if not pos or not ang then return end
        local player = LocalPlayer()
        if IsValid(player) and player:GetPos():Distance(pos) > self.distance then return end
        cam.Start3D2D(pos, ang, self.scale)
        self.panel:PaintManual()
        cam.End3D2D()
    end)

    self.open = true
    if props.open == false then self.open = false end
    D.refresh(self.ctx)
    return self
end
