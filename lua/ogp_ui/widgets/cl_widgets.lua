-- Widgets: interfaces drawn over the game like a HUD. They never take the mouse or the keyboard, so the player plays
-- normally with them on screen. While the context menu is open (the player holds C) each one gets a frame that can be
-- dragged and resized, within the limits the widget gives; where the player puts it is remembered.
--
--   local widget = OGP.UI.Widgets.Register("my_addon.status", {
--       title = "Status",                                    -- shown on the frame while editing
--       default = { x = 0.02, y = 0.40, w = 0.16, h = 0.20 }, -- first place, as fractions of the screen
--       min = { 160, 80 }, max = { 520, 420 },               -- pixels
--       layout = "stack", layoutOptions = { gap = "gap", padding = "padding" },
--       visible = function() return LocalPlayer():Alive() end, -- optional: when to show it
--       build = function(panel, widget) OGP.UI.Create("Label", panel, { Text = "Hello" }) end,
--   })
--   widget:SetLayout("grid", { columns = 2, gap = "gap", padding = "padding" })
--
-- Holding C is a small editor of the HUD, like those of image editors: every element has a frame that moves and resizes it; while it
-- moves, guide lines show where its left, middle, right, top and bottom meet those of the other elements and of the screen, and it
-- snaps to them (Alt held turns the snapping off). A menu "Widgets" in the bar at the top of the context menu lists the elements: each one
-- can be shown or hidden, the snapping turned off, and the whole HUD put back.

local UI = OGP.UI
local Theme, Components, Draw, Geometry, Mouse, Prefs = UI.Theme, UI.Components, UI.Draw, UI.Geometry, UI.Mouse, UI.Prefs

local Widgets = {}
UI.Widgets = Widgets

local list, byId = {}, {}
local editing = false

-- Snapping to guides while an element is moved (see the header): the player's choice is kept; the guide lines being shown, and the
-- widget that is being moved
local snapping = Prefs.Get("overlays_ui", "snap", true) ~= false
local guides, dragged = nil, nil
local SNAP_PIXELS = 6

local function altDown()
    return input and input.IsKeyDown and KEY_LALT and input.IsKeyDown(KEY_LALT) or false
end

local ID_PATTERN = "^[a-z][a-z0-9_.]*$"
local POLL_SECONDS = 0.2
local CURSORS = { n = "sizens", s = "sizens", e = "sizewe", w = "sizewe", ne = "sizenesw", sw = "sizenesw", nw = "sizenwse", se = "sizenwse" }

local function screen() return ScrW(), ScrH() end

-- Undo ---------------------------------------------------------------------------------------------------------------------------------
-- Every change the player makes to the widgets (a move, a resize, hiding or showing one, loading a layout, resetting) can be taken back,
-- from the menu "Widgets" or with Ctrl+Z while the context menu is open (Ctrl+Y or Ctrl+Shift+Z does it again). A history entry is the
-- place and the visibility of every widget as they were before the change. A drag is one change, however long it lasts.

Widgets.History = Widgets.History or {}
local History = Widgets.History
local HISTORY_MAX = 50
local undoStack, redoStack = {}, {}
local pending        -- the entry of a drag that is going on
local suppressed = 0 -- while > 0 the changes are part of a bigger one that was already recorded

local function snapshot()
    local sw, sh = screen()
    local state = {}
    for _, widget in ipairs(list) do
        state[widget.id] = { frac = Geometry.ToFractions(widget:GetRect(), sw, sh), enabled = widget.enabled }
    end
    return state
end

local function sameState(a, b)
    for id, s in pairs(a) do
        local o = b[id]
        if not o or o.enabled ~= s.enabled then return false end
        for _, key in ipairs({ "x", "y", "w", "h" }) do
            if math.abs(o.frac[key] - s.frac[key]) > 1e-6 then return false end
        end
    end
    for id in pairs(b) do
        if not a[id] then return false end
    end
    return true
end

local function restore(state)
    local sw, sh = screen()
    suppressed = suppressed + 1
    for _, widget in ipairs(list) do
        local s = state[widget.id]
        if s then
            widget:SetRect(Geometry.ToPixels(s.frac, sw, sh))
            widget:Save()
            widget:SetEnabled(s.enabled)
            if widget.editor then widget.editor:Follow() end
        end
    end
    suppressed = suppressed - 1
end

local function record(entry)
    undoStack[#undoStack + 1] = entry
    if #undoStack > HISTORY_MAX then table.remove(undoStack, 1) end
    redoStack = {}
end

-- Records the state as it is now, before a change that is about to be made.
function History.Push(label)
    if suppressed > 0 then return end
    record({ label = label, state = snapshot() })
end

-- Runs fn as one change: one entry in the history, however many widgets it touches.
function History.Group(label, fn)
    History.Push(label)
    suppressed = suppressed + 1
    local ok, err = pcall(fn)
    suppressed = suppressed - 1
    if not ok then error(err, 0) end
end

-- A change that lasts (a drag): Begin when it starts, Commit when it ends; nothing is recorded if nothing changed.
function History.Begin(label)
    pending = { label = label, state = snapshot() }
end

function History.Commit()
    local entry = pending
    pending = nil
    if entry and not sameState(entry.state, snapshot()) then record(entry) end
end

function History.CanUndo() return #undoStack > 0 end
function History.CanRedo() return #redoStack > 0 end
function History.UndoLabel() return undoStack[#undoStack] and undoStack[#undoStack].label end
function History.RedoLabel() return redoStack[#redoStack] and redoStack[#redoStack].label end

-- What the menu shows of it: when this changes the menu is built again.
function History.Signature()
    return #undoStack .. ":" .. tostring(History.UndoLabel()) .. "/" .. #redoStack .. ":" .. tostring(History.RedoLabel())
end

function Widgets.Undo()
    local entry = table.remove(undoStack)
    if not entry then return false end
    redoStack[#redoStack + 1] = { label = entry.label, state = snapshot() }
    restore(entry.state)
    return true, entry.label
end

function Widgets.Redo()
    local entry = table.remove(redoStack)
    if not entry then return false end
    undoStack[#undoStack + 1] = { label = entry.label, state = snapshot() }
    restore(entry.state)
    return true, entry.label
end

-- The edit frame ---------------------------------------------------------------------------------------------------------------

Components.Register("WidgetEditor", {
    Init = function(self)
        self.OGPKeepFocus = true -- clicking it is not a click away from the windows
        self:SetMouseInputEnabled(true)
    end,

    SetWidget = function(self, widget) self._widget = widget end,

    -- Puts the frame over its widget.
    Follow = function(self)
        local rect = self._widget:GetRect()
        self:SetPos(rect.x, rect.y)
        self:SetSize(rect.w, rect.h)
    end,

    OnMousePressed = function(self, code)
        if code ~= MOUSE_LEFT then return end
        local x, y = self:LocalCursorPos()
        local edge = Geometry.EdgeAt(self:GetWide(), self:GetTall(), x, y, Theme.Number("handleSize")) or "move"
        self._drag = { edge = edge, mx = gui.MouseX(), my = gui.MouseY(), rect = self._widget:GetRect() }
        History.Begin((edge == "move" and "Move " or "Resize ") .. self._widget.title)
        self:MouseCapture(true)
    end,

    OnMouseReleased = function(self, code)
        if code ~= MOUSE_LEFT or not self._drag then return end
        self._drag = nil
        guides, dragged = nil, nil
        self:MouseCapture(false)
        self._widget:Save()
        History.Commit()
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
        local widget = self._widget
        local rect
        if drag.edge == "move" then
            rect = Geometry.Move(drag.rect, dx, dy, sw, sh)
        else
            rect = Geometry.Resize(drag.rect, drag.edge, dx, dy, widget:GetLimits(), sw, sh)
        end
        -- the guides: the lines of the other elements and of the screen
        guides, dragged = {}, widget
        if snapping and not altDown() then
            local others = {}
            for _, other in ipairs(Widgets.List()) do
                if other ~= widget and other:IsEnabled() and other.panel:IsVisible() then others[#others + 1] = other:GetRect() end
            end
            rect, guides = Geometry.Snap(rect, drag.edge, others, sw, sh, SNAP_PIXELS)
        end
        widget:SetRect(rect)
        self:Follow()
    end,

    -- A widget is transparent, so while the HUD is edited a box shows around the one the mouse is over and the one being moved or
    -- resized: a light outline over a dark one, which reads on any scene, and a faint fill. The theme sets its color with the
    -- editFrame token (transparent: no box).
    Paint = function(self, w, h)
        if not editing then return end
        -- a very thin line on the four sides of every widget while the HUD is edited, so that a widget with nothing to show can be found
        local o = Theme.Color("editOutline")
        if o.a > 0 then
            surface.SetDrawColor(o.r, o.g, o.b, o.a)
            surface.DrawOutlinedRect(0, 0, w, h)
        end
        if not (self._drag or self:IsOver()) then return end
        local c = Theme.Color("editFrame")
        if c.a == 0 then return end
        draw.RoundedBox(0, 1, 1, w - 2, h - 2, Color(c.r, c.g, c.b, math.floor(c.a / 10)))
        surface.SetDrawColor(0, 0, 0, math.floor(c.a * 0.7))
        surface.DrawOutlinedRect(0, 0, w, h)
        surface.SetDrawColor(c.r, c.g, c.b, c.a)
        surface.DrawOutlinedRect(1, 1, w - 2, h - 2)
    end,
})

-- The guides ------------------------------------------------------------------------------------------------------------------------------

-- Lines over the screen while an element is moved: where it meets the others, and its size.
Components.Register("WidgetGuides", {
    Init = function(self) self:SetMouseInputEnabled(false) end,

    Paint = function(self)
        if not guides or not dragged then return end
        local color = Theme.Color("guideColor")
        for _, g in ipairs(guides) do
            if g.axis == "x" then draw.RoundedBox(0, math.floor(g.at), math.floor(g.from), 1, math.floor(g.to - g.from), color)
            else draw.RoundedBox(0, math.floor(g.from), math.floor(g.at), math.floor(g.to - g.from), 1, color) end
        end
        local r = dragged:GetRect()
        Draw.Text(r.w .. " x " .. r.h, "fontSmall", r.x + r.w / 2, r.y + r.h + 3, "guideColor", TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
    end,
})

-- An widget -----------------------------------------------------------------------------------------------------------------------

local Widget = {}
Widget.__index = Widget

function Widget:GetPanel() return self.panel end
function Widget:GetId() return self.id end

function Widget:GetLimits()
    return { minW = self.min[1], minH = self.min[2], maxW = self.max[1], maxH = self.max[2] }
end

function Widget:GetRect()
    local x, y = self.panel:GetPos()
    local w, h = self.panel:GetSize()
    return { x = x, y = y, w = w, h = h }
end

-- Puts the widget at a rect, kept inside its limits and on the screen.
function Widget:SetRect(rect)
    local sw, sh = screen()
    local w, h = Geometry.ClampSize(rect.w, rect.h, self:GetLimits(), sw, sh)
    local placed = Geometry.ClampToScreen({ x = rect.x, y = rect.y, w = w, h = h }, sw, sh)
    self.panel:SetPos(placed.x, placed.y)
    self.panel:SetSize(placed.w, placed.h)
end

-- Remembers where the widget is.
function Widget:Save()
    local sw, sh = screen()
    Prefs.Set("overlays", self.id, Geometry.ToFractions(self:GetRect(), sw, sh))
end

-- Back to its first place (the one the server's arrangement gives, else the one of the addon), and forgets the player's.
function Widget:ResetPosition()
    local sw, sh = screen()
    local frac = Widgets.Resolve(self.id, self.default, true)
    self:SetRect(Geometry.ToPixels(frac, sw, sh))
    Prefs.Set("overlays", self.id, nil)
    if self.editor then self.editor:Follow() end
end

-- Changes how the widget's content is laid out (see OGP.UI.Layouts).
function Widget:SetLayout(name, opts)
    self.panel:SetLayout(name, opts)
end

function Widget:IsShown() return self.panel:IsVisible() end

-- Is the element part of the player's HUD? The player can hide it from the menu "Widgets" of the context menu (kept on their computer).
function Widget:IsEnabled() return self.enabled end

local refreshMenu, ensureEditor, shouldShow -- below

-- `silent`: the choice is not kept as the player's (it comes from an arrangement, not from them).
function Widget:SetEnabled(on, silent)
    on = on == true
    if on == self.enabled then return end
    if not silent then History.Push((on and "Show " or "Hide ") .. self.title) end
    self.enabled = on
    if not silent then Prefs.Set("overlays_off", self.id, (not on) or nil) end
    self.panel:SetVisible(shouldShow(self))
    if editing then
        if on then ensureEditor(self)
        elseif self.editor then self.editor:Remove(); self.editor = nil end
    end
    hook.Run("OGPUI.WidgetEnabled", self.id, on)
    refreshMenu()
end

function Widget:Remove()
    if self.editor then self.editor:Remove() end
    self.panel:Remove()
    byId[self.id] = nil
    for i, o in ipairs(list) do
        if o == self then table.remove(list, i) break end
    end
end

-- An widget never takes the mouse: neither it nor anything inside it (unless it was made interactive).
local function releaseInput(panel)
    panel:SetMouseInputEnabled(false)
    panel:SetKeyboardInputEnabled(false)
    for _, child in ipairs(panel:GetChildren()) do releaseInput(child) end
end

function Widget:ReleaseInput()
    if not self.interactive then releaseInput(self.panel) end
end

function shouldShow(widget)
    if not widget.enabled then return false end -- hidden by the player (menu HUD), even while they edit
    if editing then return true end
    if not widget.visible then return true end
    local ok, result = pcall(widget.visible, widget)
    if not ok then
        if not widget.failed then OGP.Log.Error("the visible function of widget '%s' failed: %s", widget.id, tostring(result)) end
        widget.failed = true
        return false
    end
    widget.failed = nil
    return result and true or false
end

-- Registering ------------------------------------------------------------------------------------------------------------------------

function Widgets.Get(id) return byId[id] end
function Widgets.IsEditing() return editing end

function Widgets.List()
    local copy = {}
    for i, o in ipairs(list) do copy[i] = o end
    return copy
end

-- Where a widget is (as fractions of the screen) and whether it is shown, with where that comes from: "live" (what the player did last),
-- "mod" (what the addon gave). Arrangements (arrangements/) puts the player's default and the server's between. With `ignoreLive`
-- what the player did is left out: the first place.
function Widgets.Resolve(id, default, ignoreLive)
    local frac, source, enabled = default, "mod", true
    if not ignoreLive then
        local saved = Prefs.Get("overlays", id)
        if type(saved) == "table" and saved.x and saved.w then frac, source = saved, "live" end
        enabled = Prefs.Get("overlays_off", id) ~= true
    end
    return frac, enabled, source
end

-- Creates an widget and shows it. See the top of this file. The same id again replaces it.
function Widgets.Register(id, opts)
    if type(id) ~= "string" or not string.match(id, ID_PATTERN) then
        error("OGP.UI.Widgets.Register: invalid widget id '" .. tostring(id) .. "' (lowercase letters, digits, dots and underscores)", 2)
    end
    opts = opts or {}
    if byId[id] then byId[id]:Remove() end

    local sw, sh = screen()
    local widget = setmetatable({
        id = id, title = opts.title or id, visible = opts.visible, interactive = opts.interactive == true,
        default = opts.default or { x = 0.02, y = 0.4, w = 0.18, h = 0.2 },
        min = opts.min or { 80, 40 }, max = opts.max or { math.floor(sw / 2), math.floor(sh / 2) },
    }, Widget)

    widget.panel = UI.Create("Panel", GetHUDPanel())
    widget.panel:SetLayout(opts.layout or "stack", opts.layoutOptions or { gap = "gap", padding = "padding" })
    -- A widget is transparent: nothing is drawn behind what it holds, in any theme (so a theme has nothing to apply to it). An addon
    -- that wants a plate behind its widget gives background = "<color token>" (and border = "<color token>").
    if opts.background then widget.panel:SetBackground(opts.background, opts.border) end

    local frac, enabled = Widgets.Resolve(id, widget.default)
    widget:SetRect(Geometry.ToPixels(frac, sw, sh))
    widget.enabled = enabled

    byId[id] = widget
    list[#list + 1] = widget

    if opts.build then
        local ok, err = pcall(opts.build, widget.panel, widget)
        if not ok then OGP.Log.Error("the content of widget '%s' failed: %s", id, tostring(err)) end
    end
    widget:ReleaseInput()
    widget.panel:SetVisible(shouldShow(widget))
    if editing then Widgets.SetEditing(true) end
    refreshMenu()
    return widget
end

-- Editing ------------------------------------------------------------------------------------------------------------------------------

-- Starts or stops editing: every widget is shown with a frame that moves and resizes it. The context menu does this by
-- itself; code can call it to edit without the context menu.
-- The frame that moves and resizes an element: made inside the game's context menu when it is open, so it receives the mouse like
-- the menu's own panels.
function ensureEditor(widget)
    if widget.editor or not widget.enabled then return end
    local host = UI.Context.GetHost()
    local editor = UI.Create("WidgetEditor", host or vgui.GetWorldPanel())
    editor:SetWidget(widget)
    editor:Follow()
    if not host then
        editor:MakePopup() -- editing without the context menu
        editor:SetKeyboardInputEnabled(false)
    end
    widget.editor = editor
end

local guideLayer

function Widgets.SetEditing(on)
    on = on == true
    if not on then pending = nil end
    if on == editing and on == false then return end
    local changed = on ~= editing
    editing = on

    for _, widget in ipairs(list) do
        if on then
            widget.panel:SetVisible(widget.enabled)
            ensureEditor(widget)
        else
            if widget.editor then
                widget.editor:Remove()
                widget.editor = nil
            end
            widget:Save()
            widget.panel:SetVisible(shouldShow(widget))
        end
    end

    -- the guides are drawn over the frames
    if IsValid(guideLayer) then guideLayer:Remove() end
    guideLayer = nil
    guides, dragged = nil, nil
    if on then
        local host = UI.Context.GetHost()
        guideLayer = UI.Create("WidgetGuides", host or vgui.GetWorldPanel())
        local sw, sh = screen()
        guideLayer:SetPos(0, 0)
        guideLayer:SetSize(sw, sh)
    end

    if changed then
        if on then Mouse.Request(Widgets) else Mouse.Release(Widgets) end
        hook.Run("OGPUI.WidgetEditing", on)
    end
end

-- Puts every widget back to its first place, and shows (or hides) it as that place says.
function Widgets.ResetAll()
    History.Group("Reset the widgets", function()
        for _, widget in ipairs(list) do
            local _, enabled = Widgets.Resolve(widget.id, widget.default, true)
            widget:ResetPosition()
            Prefs.Set("overlays_off", widget.id, nil)
            widget:SetEnabled(enabled, true)
        end
    end)
end

-- Places again the widgets the player has not placed themselves (an arrangement of the server arrived, or changed).
function Widgets.Refresh()
    local sw, sh = screen()
    for _, widget in ipairs(list) do
        local frac, enabled, source = Widgets.Resolve(widget.id, widget.default)
        if source ~= "live" and source ~= "player" then
            widget:SetRect(Geometry.ToPixels(frac, sw, sh))
            widget:SetEnabled(enabled, true)
            if widget.editor then widget.editor:Follow() end
        end
    end
    refreshMenu()
end

-- Snapping to the guides while an element is moved: on by default; the player turns it off in the menu "Widgets".
function Widgets.IsSnapping() return snapping end

function Widgets.SetSnapping(on)
    snapping = on == true
    Prefs.Set("overlays_ui", "snap", snapping)
    refreshMenu()
end

-- The menu "Widgets" in the bar at the top of the context menu (the game's own bar, with its menus "Display"...): the elements with a
-- check mark to show or hide each, the snapping, the layouts (arrangements/) and a way to put the widgets back.
--
-- The game's menus are delicate, so the menu is built with care:
--   * it is built again just before it opens, and only if what it shows changed (never while the player is using it: a menu that is
--     rebuilt under the mouse loses the option that was clicked and the sub menu that was open);
--   * a sub menu is made with SetDeleteSelf(false): the game deletes every menu it closes unless told not to, and a deleted sub menu
--     shows nothing when the mouse comes back to it (Widgets.SubMenu does it).
local MENU = "Widgets"

-- A sub menu of a menu of the bar that stays alive (see above). Returns the sub menu and its option.
function Widgets.SubMenu(menu, text)
    local sub, option = menu:AddSubMenu(text)
    if sub.SetDeleteSelf then sub:SetDeleteSelf(false) end
    return sub, option
end

-- What the menu shows: when this changes, it is built again.
local function signature()
    local parts = { snapping and "snap" or "nosnap", History.Signature() }
    for _, widget in ipairs(list) do parts[#parts + 1] = widget.id .. "=" .. widget.title .. (widget.enabled and "+" or "-") end
    if Widgets.MenuSignature then parts[#parts + 1] = Widgets.MenuSignature() end
    return table.concat(parts, "|")
end

-- Undo and redo, with a small message that says what was taken back (or done again).
local function announce(verb, label)
    notification.AddLegacy(verb .. ": " .. label, NOTIFY_UNDO, 2)
end

local function undoOne()
    local ok, label = Widgets.Undo()
    if ok then announce("Undone", label) end
end

local function redoOne()
    local ok, label = Widgets.Redo()
    if ok then announce("Done again", label) end
end

local function build(menu)
    menu:Clear()
    for _, widget in ipairs(list) do
        local option = menu:AddOption(widget.title)
        option:SetIsCheckable(true)
        option:SetChecked(widget.enabled)
        option.OnChecked = function(_, checked) widget:SetEnabled(checked) end
    end
    menu:AddSpacer()
    local snap = menu:AddOption("Snap to guides")
    snap:SetIsCheckable(true)
    snap:SetChecked(snapping)
    snap.OnChecked = function(_, checked) snapping = checked == true; Prefs.Set("overlays_ui", "snap", snapping) end
    menu:AddSpacer()
    local undo = menu:AddOption(History.CanUndo() and ("Undo: " .. History.UndoLabel() .. "  (Ctrl+Z)") or "Undo  (Ctrl+Z)", undoOne)
    undo:SetEnabled(History.CanUndo())
    local redo = menu:AddOption(History.CanRedo() and ("Redo: " .. History.RedoLabel() .. "  (Ctrl+Y)") or "Redo  (Ctrl+Y)", redoOne)
    redo:SetEnabled(History.CanRedo())
    -- the layouts the player saved and the one of the server (arrangements/)
    if Widgets.ExtendMenu then Widgets.ExtendMenu(menu) end
    menu:AddSpacer()
    menu:AddOption("Reset the widgets", function() Widgets.ResetAll() end)
    menu.OGPSignature = signature()
    UI.Debug.Log("the menu %s was built: %d widgets, %s", MENU, #list, Widgets.ExtendMenu and "with the layouts" or "WITHOUT the layouts (cl_arrangements.lua did not load)")
end

local function buildIfChanged(menu)
    if menu.OGPSignature ~= signature() then build(menu) end
end

function refreshMenu()
    local bar = menubar and menubar.Control
    if not IsValid(bar) or not bar.AddOrGetMenu then
        UI.Debug.Log("the menu %s was not built: the bar of the context menu does not exist yet", MENU)
        return
    end
    local menu = bar:AddOrGetMenu(MENU)
    if not IsValid(menu) then return end
    if not menu.OGPOpenHooked then
        -- built again just before it opens
        menu.OGPOpenHooked = true
        local open = menu.Open
        menu.Open = function(self, ...)
            buildIfChanged(self)
            if Widgets.OnMenuOpen then Widgets.OnMenuOpen() end
            return open(self, ...)
        end
    end
    if not menu:IsVisible() then buildIfChanged(menu) end
end

function Widgets.RefreshMenu() refreshMenu() end

-- Ctrl+Z takes the last change back while the context menu is open; Ctrl+Y or Ctrl+Shift+Z does it again. The keys are read as they are
-- pressed (once for each press), unless a text field has the keyboard.
local keysWere = {}
hook.Add("Think", "OGPUI.Widgets.Keys", function()
    if not editing then
        keysWere.z, keysWere.y = false, false
        return
    end
    local function down(key) return key ~= nil and input.IsKeyDown(key) == true end
    local focus = vgui.GetKeyboardFocus and vgui.GetKeyboardFocus()
    local typing = focus ~= nil and IsValid(focus) and focus.GetClassName ~= nil and focus:GetClassName() == "TextEntry"
    local ctrl = not typing and (down(KEY_LCONTROL) or down(KEY_RCONTROL))
    local z, y = ctrl and down(KEY_Z), ctrl and down(KEY_Y)
    local shift = down(KEY_LSHIFT) or down(KEY_RSHIFT)
    if z and not keysWere.z then
        if shift then redoOne() else undoOne() end
    elseif y and not keysWere.y then
        redoOne()
    end
    keysWere.z, keysWere.y = z, y
end)

hook.Add("PopulateMenuBar", "OGPUI.Widgets", function() refreshMenu() end)
timer.Simple(0, refreshMenu)

-- The menu is also built again each time the context menu opens: the game can make its bar again (and the menu with it) without telling.
hook.Add("OGPUI.ContextChanged", "OGPUI.Widgets", function(open)
    Widgets.SetEditing(open)
    if open then refreshMenu() end
end)

-- Showing and hiding ----------------------------------------------------------------------------------------------------------------

local nextPoll = 0
hook.Add("Think", "OGPUI.Widgets", function()
    local now = SysTime()
    if now < nextPoll then return end
    nextPoll = now + POLL_SECONDS
    for _, widget in ipairs(list) do
        local show = shouldShow(widget)
        if show ~= widget.panel:IsVisible() then widget.panel:SetVisible(show) end
    end
end)

-- Another resolution: every widget keeps its place as a fraction of the screen.
hook.Add("OnScreenSizeChanged", "OGPUI.Widgets", function()
    local sw, sh = screen()
    for _, widget in ipairs(list) do
        local frac = Widgets.Resolve(widget.id, widget.default)
        widget:SetRect(Geometry.ToPixels(frac, sw, sh))
        if widget.editor then widget.editor:Follow() end
    end
end)
