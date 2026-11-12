-- Surfaces: where a declared tree is shown. The tree is the same everywhere; the surface decides what is around it.
--
--   ui.Window{ id, title, size, pos, min, max, icon, ... , tree }   a floating window (drag, resize, close button)
--   ui.Widget{ id, title, default, min, max, visible, ... , tree }  a widget of the HUD: the player moves, resizes and hides it (C)
--   ui.Screen{ id, input, visible, ... , tree }                     the whole screen, no frame
--   ui.Area{ id, pos / anchor, size, input, visible, ... , tree }   a part of the screen, no frame
--   ui.World{ id, entity / at, size, scale, distance, interact, ... , tree }  drawn in the 3D world, on an entity or at a place
--   ui.WeaponScreen{ id, weapon, material, size, ... , tree }       on the screen of a weapon held in the hand, like the Toolgun's
--
-- Each returns a handle: :Open() :Close() :Toggle() :IsOpen() :Remove() :Find(id) :GetPanel().

local UI = OGP.UI
local Mouse, Windows, Widgets = UI.Mouse, UI.Windows, UI.Widgets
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
    D.giveSounds(window, props)
    if props.open then window:Open() end
    return window
end

-- Widget --------------------------------------------------------------------------------------------------------------------------
--   title (shown on the frame while editing), default = {x, y, w, h} as fractions of the screen, min = {w, h}, max = {w, h}
--   visible = function() return true end     when to show it

function UI.Widget(args)
    local _, children, props = D.collect(args, "Widget", false)
    local id = need(props, "id", "Widget")
    local ctx = D.newContext()
    local widget = Widgets.Register(id, {
        title = props.title, default = props.default, min = props.min, max = props.max, visible = props.visible, background = props.background, border = props.border,
        layout = "fill", layoutOptions = {},
        build = function(panel) D.mountChildren(children, panel, ctx) end,
    })
    function widget:Find(name) return ctx.ids[name] end
    D.giveTheme(widget:GetPanel(), props.theme)
    D.giveSounds(widget:GetPanel(), props)
    return widget
end

-- The first name of widgets in the declarations: ui.Hud{...} still works.
UI.Hud = UI.Widget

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
--   interact = true     the player points at it with the crosshair: a dot follows (only the player who points sees it) and the
--                       buttons work. The use key (E) is the
--                       click, or the attack key with interact_key = "attack". reach = 150: how close the player has to be.
--                       The handle has :GetCursor() (x, y on the surface, or nil) and :IsAimed().

-- WeaponScreen --------------------------------------------------------------------------------------------------------------------
-- A tree on the screen of the weapon the player holds, the way the Toolgun does it: the screen of the weapon is a material of its model
-- whose texture is a render target; the tree is drawn into that render target, and the weapon is told to show it.
--   weapon = "gmod_tool"      the class of the weapon (or a function(weapon) that says if it is the one)
--   material = "models/weapons/v_toolgun/screen"   the material of the model that is the screen
--   size = { 256, 256 }       pixels of the screen (a power of two is best)
--   visible = function() return true end
-- The tree takes the place of whatever the weapon drew on its screen while the surface is open.

function UI.WeaponScreen(args)
    local _, children, props = D.collect(args, "WeaponScreen", false)
    local id = need(props, "id", "WeaponScreen")
    local class = need(props, "weapon", "WeaponScreen")
    local materialPath = need(props, "material", "WeaponScreen")
    if type(class) ~= "string" and type(class) ~= "function" then error("WeaponScreen: weapon is a class name or a function", 2) end
    local size = props.size or { 256, 256 }

    local self = setmetatable({
        id = id, ctx = D.newContext(), open = false, input = false, size = size, visible = props.visible,
        onOpen = props.on_open, onClose = props.on_close,
    }, Surface)

    self.panel = UI.Create("Panel", GetHUDPanel())
    self.panel:ParentToHUD()
    self.panel:SetPaintedManually(true)
    self.panel:SetMouseInputEnabled(false)
    self.panel:SetLayout("fill", {})
    self.panel:SetSize(size[1], size[2])
    self.panel:SetPos(0, 0)
    if props.background then self.panel:SetBackground(props.background, props.border) end
    D.giveTheme(self.panel, props.theme)
    D.mountChildren(children, self.panel, self.ctx)

    function self:Place() end
    function self:Update() end

    local target = GetRenderTarget("OGPUI_" .. id .. "_" .. size[1] .. "x" .. size[2], size[1], size[2])
    local material = Material(materialPath)
    local drawnFrame = -1
    local function matches(weapon)
        if type(class) == "function" then return class(weapon) == true end
        return weapon:GetClass() == class
    end

    -- draws the tree into the render target, once a frame, and gives it to the screen of the weapon
    local function drawScreen()
        if drawnFrame == FrameNumber() then return end
        drawnFrame = FrameNumber()
        material:SetTexture("$basetexture", target)
        render.PushRenderTarget(target)
        render.Clear(0, 0, 0, 255)
        cam.Start2D()
        self.panel:PaintManual()
        cam.End2D()
        render.PopRenderTarget()
    end

    local hookName = "OGPUI.WeaponScreen." .. id
    -- The engine asks the weapon in the hand to draw its screen (SWEP:RenderScreen) before drawing it: this weapon is asked for ours
    -- instead, and when the engine does not ask, it is drawn here.
    hook.Add("PreDrawViewModel", hookName, function(_, _, weapon)
        if not self.open or not IsValid(weapon) or not matches(weapon) then return end
        if self.visible and self.visible() ~= true then return end
        if weapon.OGPScreenOwner ~= self then
            weapon.OGPScreenOwner, weapon.OGPOriginalScreen = self, weapon.RenderScreen
            weapon.RenderScreen = drawScreen
        end
        drawScreen()
    end)
    self.remove = function()
        hook.Remove("PreDrawViewModel", hookName)
        local player = LocalPlayer()
        local weapons = IsValid(player) and player:GetWeapons() or {}
        for _, weapon in ipairs(weapons) do
            if weapon.OGPScreenOwner == self then
                weapon.RenderScreen, weapon.OGPScreenOwner, weapon.OGPOriginalScreen = weapon.OGPOriginalScreen, nil, nil
            end
        end
    end

    self.open = true
    if props.open == false then self.open = false end
    D.refresh(self.ctx)
    return self
end

-- Where the player aims on a surface drawn at pos with the angles ang: x and y on the surface (in its pixels), and how far the
-- player is. nil when the player is not looking at its face.
local function aimPoint(pos, ang, scale)
    local player = LocalPlayer()
    if not IsValid(player) then return nil end
    local eye, direction = player:EyePos(), player:GetAimVector()
    local normal = ang:Up()
    if direction:Dot(normal) >= 0 then return nil end -- looking at its back
    local hit = util.IntersectRayWithPlane(eye, direction, pos, normal)
    if not hit then return nil end
    local relative = hit - pos
    return relative:Dot(ang:Forward()) / scale, relative:Dot(ang:Right()) / scale, eye:Distance(hit)
end

-- The panel under a point of a tree: the deepest one that is shown and takes the mouse.
local function deepestAt(panel, x, y)
    local children = panel:GetChildren()
    for i = #children, 1, -1 do
        local child = children[i]
        if child:IsVisible() then
            local cx, cy = child:GetPos()
            local cw, ch = child:GetSize()
            if x >= cx and y >= cy and x < cx + cw and y < cy + ch then
                local inside = deepestAt(child, x - cx, y - cy)
                if inside then return inside end
                if child:IsMouseInputEnabled() then return child end
            end
        end
    end
    return nil
end

function Surface:GetCursor()
    local cursor = self.panel.OGPCursor
    if cursor then return cursor.x, cursor.y end
    return nil
end
function Surface:IsAimed() return self.panel.OGPCursor ~= nil end

-- Follows the aim: the cursor, what it is over (told when it enters and leaves), and its moves.
function Surface:_Track(pos, ang)
    local root = self.panel
    local x, y, distance = aimPoint(pos, ang, self.scale)
    local w, h = self.size[1], self.size[2]
    local cursor
    if x and distance <= self.reach and x >= 0 and y >= 0 and x < w and y < h then cursor = { x = x, y = y } end
    local moved = cursor and (not root.OGPCursor or root.OGPCursor.x ~= x or root.OGPCursor.y ~= y)
    root.OGPCursor = cursor

    local target = cursor and deepestAt(root, x, y) or nil
    local old = root.OGPHover
    if target ~= old then
        root.OGPHover = target
        if IsValid(old) and old.OnCursorExited then old:OnCursorExited() end
        if IsValid(target) and target.OnCursorEntered then target:OnCursorEntered() end
    end
    if moved then
        local mover = IsValid(root.OGPCaptured) and root.OGPCaptured or target
        if IsValid(mover) and mover.OnCursorMoved then
            local lx, ly = mover:GetCursor()
            mover:OnCursorMoved(lx, ly)
        end
    end
    if not cursor and IsValid(self.pressed) then self:_Release(MOUSE_LEFT) end
end

function Surface:_Press(code)
    local root = self.panel
    local target = root.OGPHover
    if not root.OGPCursor or not IsValid(target) then return false end
    self.pressed = target
    if target.OnMousePressed then target:OnMousePressed(code) end
    return true
end

function Surface:_Release(code)
    local target = IsValid(self.panel.OGPCaptured) and self.panel.OGPCaptured or self.pressed
    self.pressed = nil
    if IsValid(target) and target.OnMouseReleased then target:OnMouseReleased(code) end
end

-- The cursor where the player points: a small dot by default, in the colors and the size the theme of the surface gives; a theme can
-- draw its own (the "Cursor" painter, called with state { x, y, size, color, outline }). It is drawn by the client of the player who
-- points, on the surface: nobody else sees it.
function Surface:_DrawCursor()
    local cursor = self.panel.OGPCursor
    if not cursor then return end
    local Theme = UI.Theme
    local previous = Theme.Enter(UI.Components.ThemeOf(self.panel))
    local size, fill, edge = Theme.Number("cursorSize"), Theme.Color("cursorColor"), Theme.Color("cursorOutline")
    local x, y = math.floor(cursor.x), math.floor(cursor.y)
    if not Theme.Paint("Cursor", self.panel, 0, 0, { x = x, y = y, size = size, color = fill, outline = edge }) then
        local r = math.max(1, math.floor(size / 2))
        draw.RoundedBox(r + 1, x - r - 1, y - r - 1, 2 * r + 2, 2 * r + 2, edge)
        draw.RoundedBox(r, x - r, y - r, 2 * r, 2 * r, fill)
    end
    Theme.Leave(previous)
end

function UI.World(args)
    local _, children, props = D.collect(args, "World", false)
    local self = setmetatable({
        id = need(props, "id", "World"), ctx = D.newContext(), open = false, input = false,
        size = props.size, scale = props.scale or 0.05, distance = props.distance or 500, visible = props.visible,
        at = props.at, entity = props.entity, offset = props.offset, angle = props.angle,
        onOpen = props.on_open, onClose = props.on_close,
        interact = props.interact == true, reach = props.reach or 150,
    }, Surface)
    local key = props.interact_key == "attack" and IN_ATTACK or IN_USE
    if props.interact_key ~= nil and props.interact_key ~= "use" and props.interact_key ~= "attack" then
        error("World: interact_key is \"use\" or \"attack\"", 2)
    end
    if type(self.size) ~= "table" then error("World: give 'size' = { w, h }", 2) end
    if not self.at and not self.entity then error("World: give 'entity' or 'at'", 2) end

    self.panel = UI.Create("Panel", GetHUDPanel())
    self.panel:ParentToHUD()
    self.panel:SetPaintedManually(true)
    self.panel:SetMouseInputEnabled(false)
    self.panel.OGPVirtual = self.interact -- its own cursor: see Components.VirtualRoot
    UI.Components.Touch()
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
    self.remove = function()
        hook.Remove("PostDrawOpaqueRenderables", hookName)
        hook.Remove("KeyPress", hookName)
        hook.Remove("KeyRelease", hookName)
    end
    if self.interact then
        -- the key that clicks: pressing it while the cursor is on the surface presses what is under it, letting it go releases
        hook.Add("KeyPress", hookName, function(_, pressed)
            if pressed == key and self.open and IsFirstTimePredicted() then self:_Press(MOUSE_LEFT) end
        end)
        hook.Add("KeyRelease", hookName, function(_, released)
            if released == key and IsFirstTimePredicted() then self:_Release(MOUSE_LEFT) end
        end)
    end
    -- Drawn with the opaque things, not after the translucent ones: what is see-through in the world (the beam of the physics gun, glass,
    -- smoke) does not write depth, so a surface drawn after it would be painted over it even where it is in front of the surface. Drawn
    -- before them, the surface writes its depth and the translucent things are drawn over it or behind it as they should be.
    hook.Add("PostDrawOpaqueRenderables", hookName, function(depth, skybox)
        if depth or skybox or not self.open or not IsValid(self.panel) then return end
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
        if IsValid(player) then
            -- cheap early-outs, before any 2D work: too far (squared, no root), seen from behind (a surface has one face), or out of
            -- the view (behind the player, farther than the size of the surface)
            local eye = player:EyePos()
            local offset = pos - eye
            local limit = self.distance
            if offset:LengthSqr() > limit * limit then return end
            if offset:Dot(ang:Up()) > 0 then return end
            local reach = math.max(self.panel:GetWide(), self.panel:GetTall()) * self.scale
            if offset:Dot(player:GetAimVector()) < -reach then return end
        end
        if self.interact then self:_Track(pos, ang) end
        cam.Start3D2D(pos, ang, self.scale)
        self.panel:PaintManual()
        if self.interact then self:_DrawCursor() end
        cam.End3D2D()
    end)

    self.open = true
    if props.open == false then self.open = false end
    D.refresh(self.ctx)
    return self
end
