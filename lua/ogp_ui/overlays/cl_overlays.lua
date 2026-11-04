-- Overlays: interfaces drawn over the game like a HUD. They never take the mouse or the keyboard, so the player plays
-- normally with them on screen. While the context menu is open (the player holds C) each one gets a frame that can be
-- dragged and resized, within the limits the overlay gives; where the player puts it is remembered.
--
--   local overlay = OGP.UI.Overlays.Register("my_addon.status", {
--       title = "Status",                                    -- shown on the frame while editing
--       default = { x = 0.02, y = 0.40, w = 0.16, h = 0.20 }, -- first place, as fractions of the screen
--       min = { 160, 80 }, max = { 520, 420 },               -- pixels
--       layout = "stack", layoutOptions = { gap = "gap", padding = "padding" },
--       visible = function() return LocalPlayer():Alive() end, -- optional: when to show it
--       build = function(panel, overlay) OGP.UI.Create("Label", panel, { Text = "Hello" }) end,
--   })
--   overlay:SetLayout("grid", { columns = 2, gap = "gap", padding = "padding" })

local UI = OGP.UI
local Theme, Components, Draw, Geometry, Mouse, Prefs = UI.Theme, UI.Components, UI.Draw, UI.Geometry, UI.Mouse, UI.Prefs

local Overlays = {}
UI.Overlays = Overlays

local list, byId = {}, {}
local editing = false

local ID_PATTERN = "^[a-z][a-z0-9_.]*$"
local POLL_SECONDS = 0.2
local CURSORS = { n = "sizens", s = "sizens", e = "sizewe", w = "sizewe", ne = "sizenesw", sw = "sizenesw", nw = "sizenwse", se = "sizenwse" }

local function screen() return ScrW(), ScrH() end

-- The edit frame ---------------------------------------------------------------------------------------------------------------

Components.Register("OverlayEditor", {
    Init = function(self)
        self.OGPKeepFocus = true -- clicking it is not a click away from the windows
        self:SetMouseInputEnabled(true)
    end,

    SetOverlay = function(self, overlay) self._overlay = overlay end,

    -- Puts the frame over its overlay.
    Follow = function(self)
        local rect = self._overlay:GetRect()
        self:SetPos(rect.x, rect.y)
        self:SetSize(rect.w, rect.h)
    end,

    OnMousePressed = function(self, code)
        if code ~= MOUSE_LEFT then return end
        local x, y = self:LocalCursorPos()
        local edge = Geometry.EdgeAt(self:GetWide(), self:GetTall(), x, y, Theme.Number("handleSize")) or "move"
        self._drag = { edge = edge, mx = gui.MouseX(), my = gui.MouseY(), rect = self._overlay:GetRect() }
        self:MouseCapture(true)
    end,

    OnMouseReleased = function(self, code)
        if code ~= MOUSE_LEFT or not self._drag then return end
        self._drag = nil
        self:MouseCapture(false)
        self._overlay:Save()
    end,

    OnCursorMoved = function(self, x, y)
        if self._drag then return end
        local edge = Geometry.EdgeAt(self:GetWide(), self:GetTall(), x, y, Theme.Number("handleSize"))
        self:SetCursor(edge and CURSORS[edge] or "sizeall")
    end,

    Think = function(self)
        if not editing then
            -- never left on screen by mistake
            self:SetVisible(false)
            return
        end
        local drag = self._drag
        if not drag then
            if self:IsHovered() then
                local x, y = self:LocalCursorPos()
                local edge = Geometry.EdgeAt(self:GetWide(), self:GetTall(), x, y, Theme.Number("handleSize"))
                self:SetCursor(edge and CURSORS[edge] or "sizeall")
            end
            return
        end

        local sw, sh = screen()
        local dx, dy = gui.MouseX() - drag.mx, gui.MouseY() - drag.my
        local overlay = self._overlay
        if drag.edge == "move" then
            overlay:SetRect(Geometry.Move(drag.rect, dx, dy, sw, sh))
        else
            overlay:SetRect(Geometry.Resize(drag.rect, drag.edge, dx, dy, overlay:GetLimits(), sw, sh))
        end
        self:Follow()
    end,

    -- Nothing is drawn by default: the overlay stays as it is and only the cursor says it can be moved. A theme can give
    -- the editFrame token a color to show a thin outline.
    Paint = function(self, w, h)
        if not editing then return end
        local c = Theme.Color("editFrame")
        if c.a == 0 then return end
        surface.SetDrawColor(c.r, c.g, c.b, c.a)
        surface.DrawOutlinedRect(0, 0, w, h)
    end,
})

-- An overlay -----------------------------------------------------------------------------------------------------------------------

local Overlay = {}
Overlay.__index = Overlay

function Overlay:GetPanel() return self.panel end
function Overlay:GetId() return self.id end

function Overlay:GetLimits()
    return { minW = self.min[1], minH = self.min[2], maxW = self.max[1], maxH = self.max[2] }
end

function Overlay:GetRect()
    local x, y = self.panel:GetPos()
    local w, h = self.panel:GetSize()
    return { x = x, y = y, w = w, h = h }
end

-- Puts the overlay at a rect, kept inside its limits and on the screen.
function Overlay:SetRect(rect)
    local sw, sh = screen()
    local w, h = Geometry.ClampSize(rect.w, rect.h, self:GetLimits(), sw, sh)
    local placed = Geometry.ClampToScreen({ x = rect.x, y = rect.y, w = w, h = h }, sw, sh)
    self.panel:SetPos(placed.x, placed.y)
    self.panel:SetSize(placed.w, placed.h)
end

-- Remembers where the overlay is.
function Overlay:Save()
    local sw, sh = screen()
    Prefs.Set("overlays", self.id, Geometry.ToFractions(self:GetRect(), sw, sh))
end

-- Back to its first place, and forgets the player's.
function Overlay:ResetPosition()
    local sw, sh = screen()
    self:SetRect(Geometry.ToPixels(self.default, sw, sh))
    Prefs.Set("overlays", self.id, nil)
    if self.editor then self.editor:Follow() end
end

-- Changes how the overlay's content is laid out (see OGP.UI.Layouts).
function Overlay:SetLayout(name, opts)
    self.panel:SetLayout(name, opts)
end

function Overlay:IsShown() return self.panel:IsVisible() end

function Overlay:Remove()
    if self.editor then self.editor:Remove() end
    self.panel:Remove()
    byId[self.id] = nil
    for i, o in ipairs(list) do
        if o == self then table.remove(list, i) break end
    end
end

-- An overlay never takes the mouse: neither it nor anything inside it (unless it was made interactive).
local function releaseInput(panel)
    panel:SetMouseInputEnabled(false)
    panel:SetKeyboardInputEnabled(false)
    for _, child in ipairs(panel:GetChildren()) do releaseInput(child) end
end

function Overlay:ReleaseInput()
    if not self.interactive then releaseInput(self.panel) end
end

local function shouldShow(overlay)
    if editing then return true end
    if not overlay.visible then return true end
    local ok, result = pcall(overlay.visible, overlay)
    if not ok then
        if not overlay.failed then OGP.Log.Error("the visible function of overlay '%s' failed: %s", overlay.id, tostring(result)) end
        overlay.failed = true
        return false
    end
    overlay.failed = nil
    return result and true or false
end

-- Registering ------------------------------------------------------------------------------------------------------------------------

function Overlays.Get(id) return byId[id] end
function Overlays.IsEditing() return editing end

function Overlays.List()
    local copy = {}
    for i, o in ipairs(list) do copy[i] = o end
    return copy
end

-- Creates an overlay and shows it. See the top of this file. The same id again replaces it.
function Overlays.Register(id, opts)
    if type(id) ~= "string" or not string.match(id, ID_PATTERN) then
        error("OGP.UI.Overlays.Register: invalid overlay id '" .. tostring(id) .. "' (lowercase letters, digits, dots and underscores)", 2)
    end
    opts = opts or {}
    if byId[id] then byId[id]:Remove() end

    local sw, sh = screen()
    local overlay = setmetatable({
        id = id, title = opts.title or id, visible = opts.visible, interactive = opts.interactive == true,
        default = opts.default or { x = 0.02, y = 0.4, w = 0.18, h = 0.2 },
        min = opts.min or { 80, 40 }, max = opts.max or { math.floor(sw / 2), math.floor(sh / 2) },
    }, Overlay)

    overlay.panel = UI.Create("Panel", GetHUDPanel())
    overlay.panel:SetLayout(opts.layout or "stack", opts.layoutOptions or { gap = "gap", padding = "padding" })
    overlay.panel:SetBackground("overlay", "border")

    local saved = Prefs.Get("overlays", id)
    local frac = (type(saved) == "table" and saved.x and saved.w) and saved or overlay.default
    overlay:SetRect(Geometry.ToPixels(frac, sw, sh))

    byId[id] = overlay
    list[#list + 1] = overlay

    if opts.build then
        local ok, err = pcall(opts.build, overlay.panel, overlay)
        if not ok then OGP.Log.Error("the content of overlay '%s' failed: %s", id, tostring(err)) end
    end
    overlay:ReleaseInput()
    overlay.panel:SetVisible(shouldShow(overlay))
    if editing then Overlays.SetEditing(true) end
    return overlay
end

-- Editing ------------------------------------------------------------------------------------------------------------------------------

-- Starts or stops editing: every overlay is shown with a frame that moves and resizes it. The context menu does this by
-- itself; code can call it to edit without the context menu.
function Overlays.SetEditing(on)
    on = on == true
    if on == editing and on == false then return end
    local changed = on ~= editing
    editing = on

    for _, overlay in ipairs(list) do
        if on then
            overlay.panel:SetVisible(true)
            if not overlay.editor then
                -- made inside the game's context menu when it is open, so it receives the mouse like the menu's own panels
                local host = UI.Context.GetHost()
                local editor = UI.Create("OverlayEditor", host or vgui.GetWorldPanel())
                editor:SetOverlay(overlay)
                editor:Follow()
                if not host then
                    editor:MakePopup() -- editing without the context menu
                    editor:SetKeyboardInputEnabled(false)
                end
                overlay.editor = editor
            end
        else
            if overlay.editor then
                overlay.editor:Remove()
                overlay.editor = nil
            end
            overlay:Save()
            overlay.panel:SetVisible(shouldShow(overlay))
        end
    end

    if changed then
        if on then Mouse.Request(Overlays) else Mouse.Release(Overlays) end
        hook.Run("OGPUI.OverlayEditing", on)
    end
end

-- Puts every overlay back to its first place.
function Overlays.ResetAll()
    for _, overlay in ipairs(list) do overlay:ResetPosition() end
end

hook.Add("OGPUI.ContextChanged", "OGPUI.Overlays", function(open) Overlays.SetEditing(open) end)

-- Showing and hiding ----------------------------------------------------------------------------------------------------------------

local nextPoll = 0
hook.Add("Think", "OGPUI.Overlays", function()
    local now = SysTime()
    if now < nextPoll then return end
    nextPoll = now + POLL_SECONDS
    for _, overlay in ipairs(list) do
        local show = shouldShow(overlay)
        if show ~= overlay.panel:IsVisible() then overlay.panel:SetVisible(show) end
    end
end)

-- Another resolution: every overlay keeps its place as a fraction of the screen.
hook.Add("OnScreenSizeChanged", "OGPUI.Overlays", function()
    local sw, sh = screen()
    for _, overlay in ipairs(list) do
        local saved = Prefs.Get("overlays", overlay.id)
        local frac = (type(saved) == "table" and saved.x and saved.w) and saved or overlay.default
        overlay:SetRect(Geometry.ToPixels(frac, sw, sh))
        if overlay.editor then overlay.editor:Follow() end
    end
end)
