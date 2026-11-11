-- Floating windows: a title bar to drag, edges to resize, a close button, a focus, and behaviours that decide when the
-- window appears and disappears.
--
--   local window = OGP.UI.Windows.Create("my_addon.settings", {
--       title = "Settings", width = 420, height = 320,
--       minSize = { 260, 160 }, maxSize = { 700, 600 },
--       contextOnly = true,            -- shown only while the context menu (C) is open
--       closeOnFocusLost = true,       -- closes when the player clicks somewhere else
--       build = function(content, window) OGP.UI.Create("Label", content, { Text = "Hello" }) end,
--   })
--   window:Open()   window:Close()   window:Toggle()
--
-- Options (all optional):
--   title, width, height, x, y      the first size and place (centered by default; the player's own place is remembered)
--   minSize, maxSize                { w, h } limits when resizing
--   draggable, resizable, closable  true by default
--   keyboard                        true to take the keyboard away from the game while it is open (false by default:
--                                   the player keeps walking; text fields take it while they have the focus)
--   contextOnly                     opens by itself when the context menu opens
--   autoOpen                        with contextOnly: false to not open by itself (the code opens it)
--   closeWithContext                closes when the context menu closes (true with contextOnly)
--   closeOnFocusLost                closes when a click lands outside the window
--   closeOnEscape                   closes when the player presses Escape, instead of the game's menu opening (true by default;
--                                   false for a window of the context menu, which the game's menu handles itself)
--   holdContext                     with contextOnly: the context menu stays open after C is released, as long as the
--                                   window has the focus (true by default; false to close with C)
--   persist                         false to not remember where the player put it
--   contextIcon                     { title, icon }: adds an icon to the context menu (C) that opens and closes the window,
--                                   like the icons other addons add there (use autoOpen = false so it waits for the click)
--   layout, layoutOptions           how the content is laid out (a vertical stack by default)
--   padding                         the room between the content and the edges of the window (the theme's padding by default; 0: the
--                                   content has the whole window under the title bar)
--   build(content, window)          creates the content, once
--   PaintTitle(window, w, h, color) draws what is in the title bar instead of the title text (tabs, for instance); w x h is the bar
--   OnTitlePress(window, x, y, code) a press in the title bar: return true if it was dealt with (a tab), else the bar is dragged
--   TitleCursor(window, x, y)       the cursor over a point of the title bar ("hand" over a tab); the four arrows when it returns nil
--   PaintFrame(window, w, h)        draws the frame of the window (its background and edge) instead of the theme: a window with a look of
--                                   its own (an inventory) keeps it whatever the theme
--   PaintClose(window, x, y, w, h, hovered, down)  draws the close button (in the rectangle given) instead of the theme
--   OnOpen(window), OnClose(window) callbacks

local UI = OGP.UI
local Theme, Components, Draw, Geometry, Mouse, Prefs = UI.Theme, UI.Components, UI.Draw, UI.Geometry, UI.Mouse, UI.Prefs

local Windows = {}
UI.Windows = Windows

local gameLists = list -- the game's lists (DesktopWindows...), before `list` below hides them
local list, byId, focused = {}, {}, nil

local CURSORS = { n = "sizens", s = "sizens", e = "sizewe", w = "sizewe", ne = "sizenesw", sw = "sizenesw", nw = "sizenwse", se = "sizenwse" }
local ID_PATTERN = "^[a-z][a-z0-9_.]*$"

-- Who owns a panel ---------------------------------------------------------------------------------------------------------

-- The window a panel belongs to: its own ancestors, or the panel that opened it (a dropdown's list belongs to the window
-- of the dropdown). nil if it belongs to none.
function Windows.ResolveWindow(panel)
    local steps = 0
    while IsValid(panel) and steps < 64 do
        if panel.IsOGPWindow then return panel end
        panel = panel.OGPOwner or panel:GetParent()
        steps = steps + 1
    end
    return nil
end
Windows.OfPanel = Windows.ResolveWindow

-- The icon the game made in the context menu for one of our windows (see AddContextIcon): clicking it opens or closes the
-- window, so it is not a click away from it (the click would close the window just before the icon's own click reopens it).
local function isOwnIcon(panel)
    local steps = 0
    while IsValid(panel) and steps < 4 do
        local class = panel.WidgetClass
        if type(class) == "string" and string.sub(class, 1, 7) == "ogp_ui." then return true end
        panel = panel:GetParent()
        steps = steps + 1
    end
    return false
end

-- A panel marked OGPKeepFocus (or inside one), or the icon of one of our windows, can be clicked without the windows
-- counting it as a click elsewhere.
local function isNeutral(panel)
    if isOwnIcon(panel) then return true end
    local steps = 0
    while IsValid(panel) and steps < 64 do
        if panel.OGPKeepFocus then return true end
        panel = panel.OGPOwner or panel:GetParent()
        steps = steps + 1
    end
    return false
end

-- The manager ----------------------------------------------------------------------------------------------------------------

function Windows.Get(id) return byId[id] end

-- Is the panel on screen? A panel inside a hidden one (a window in the context menu while the menu is closed) is not.
local function isShown(panel)
    local steps = 0
    while IsValid(panel) and steps < 64 do
        if not panel:IsVisible() then return false end
        panel = panel:GetParent()
        steps = steps + 1
    end
    return true
end

-- The topmost open window under the cursor, found by its place on the screen.
function Windows.AtCursor()
    local mx, my = gui.MouseX(), gui.MouseY()
    for i = #list, 1, -1 do
        local w = list[i]
        if w._open and isShown(w) then
            local x, y = w:LocalToScreen(0, 0)
            local ww, wh = w:GetSize()
            if mx >= x and my >= y and mx < x + ww and my < y + wh then return w end
        end
    end
    return nil
end
function Windows.GetFocused() return focused end

-- Every window, the one on top last.
function Windows.List()
    local copy = {}
    for i, w in ipairs(list) do copy[i] = w end
    return copy
end

local function toTop(window)
    for i, w in ipairs(list) do
        if w == window then table.remove(list, i) break end
    end
    list[#list + 1] = window
end

-- Gives a window the focus and brings it to the front. The window that had it closes if it asked to (closeOnFocusLost).
function Windows.Focus(window)
    if window == focused then return end
    local old = focused
    focused = window
    if window then
        toTop(window)
        window:MoveToFront()
    end
    if IsValid(old) and old._open and old._closeOnFocusLost and old ~= window then old:Close("focus lost") end
    hook.Run("OGPUI.WindowFocused", window, old)
end

-- The context menu stays open after C is released while a context window that holds it has the focus. Clicking elsewhere
-- does not close it (as when a text field of the game's menu keeps it open): C pressed again does, or the window closing.
UI.Context.AddHold("windows", function()
    return IsValid(focused) and focused._open and focused._contextOnly and focused._holdContext and isShown(focused)
end)

-- A panel was clicked.
function Windows.NotifyPress(panel)
    local window = Windows.ResolveWindow(panel)
    if not window then
        -- the engine may name another panel (the context menu under a window): trust where the cursor is
        window = Windows.AtCursor()
    end
    if window then
        UI.Debug.Log("press on %s -> window %s", tostring(IsValid(panel) and panel.ClassName), tostring(window:GetId()))
        Windows.Focus(window)
        return
    end
    if isNeutral(panel) then return end
    UI.Debug.Log("press outside every window (%s)", tostring(IsValid(panel) and panel.ClassName or panel))

    -- a click outside every window: nobody has the focus any more
    local old = focused
    focused = nil
    for i = #list, 1, -1 do
        local w = list[i]
        if w._open and w._closeOnFocusLost then w:Close("click outside") end
    end
    if old then hook.Run("OGPUI.WindowFocused", nil, old) end
end

hook.Add("VGUIMousePressed", "OGPUI.Windows", function(panel) Windows.NotifyPress(panel) end)

-- The window Escape closes: the one on top (the one that has the focus is always on top) that is open on screen and asks for it.
function Windows.EscapeTarget()
    for i = #list, 1, -1 do
        local w = list[i]
        if w._open and w._closeOnEscape and isShown(w) then return w end
    end
    return nil
end

-- Escape closes a window instead of opening the game's menu (returning false keeps that menu closed). One window each time:
-- with none left, Escape opens the menu as usual.
hook.Add("OnPauseMenuShow", "OGPUI.Windows", function()
    local window = Windows.EscapeTarget()
    if not window then return end
    window:Close("escape")
    return false
end)

hook.Add("OGPUI.ContextChanged", "OGPUI.Windows", function(open)
    for _, window in ipairs(Windows.List()) do
        if open then
            if window._contextOnly and window._autoOpen then window:Open() end
        elseif window._open and window._closeWithContext then
            window:Close("context menu closed")
        end
    end
    if not open and IsValid(focused) and focused._inContext then
        -- a window left in the closed menu is hidden with it and has no focus until it is clicked again
        local old = focused
        focused = nil
        hook.Run("OGPUI.WindowFocused", nil, old)
    end
end)

-- The window component -----------------------------------------------------------------------------------------------------

local function screen() return ScrW(), ScrH() end

-- A window is built on an EditablePanel: that is what lets a text field inside a popup take the keyboard.
Components.Register("Window", {
    vguiBase = "EditablePanel",

    Init = function(self)
        self.IsOGPWindow = true
        self._id, self._title, self._open = nil, "", false
        self._draggable, self._resizable, self._closable, self._wantsKeyboard = true, true, true, false
        self._contextOnly, self._autoOpen, self._closeWithContext, self._closeOnFocusLost = false, true, false, false
        self._persist = true
        self._closeOnEscape = true
        self._holdContext = false
        local sw, sh = screen()
        self._minW, self._minH, self._maxW, self._maxH = 200, 120, math.floor(sw * 0.9), math.floor(sh * 0.9)
        self._content = UI.Create("Panel", self)
        self._content:SetLayout("stack", { gap = "gap" })
        self:SetVisible(false)
        self:SetMouseInputEnabled(true)
    end,

    OnRemove = function(self)
        if self._open then Mouse.Release(self) end
        for i, w in ipairs(list) do
            if w == self then table.remove(list, i) break end
        end
        if self._id and byId[self._id] == self then
            byId[self._id] = nil
            gameLists.Set("DesktopWindows", "ogp_ui." .. self._id, nil)
        end
        if focused == self then focused = nil end
    end,

    GetContent = function(self) return self._content end,
    SetTitle = function(self, title) self._title = tostring(title) end,
    GetTitle = function(self) return self._title end,
    GetId = function(self) return self._id end,

    SetLimits = function(self, limits)
        self._minW, self._minH = limits.minW or self._minW, limits.minH or self._minH
        self._maxW, self._maxH = limits.maxW or self._maxW, limits.maxH or self._maxH
    end,
    GetLimits = function(self) return { minW = self._minW, minH = self._minH, maxW = self._maxW, maxH = self._maxH } end,

    WantsKeyboard = function(self) return self._wantsKeyboard end,

    IsOpen = function(self) return self._open end,

    Open = function(self)
        if self._open then Windows.Focus(self) return end
        self._open = true
        UI.Debug.Log("window %s opens", tostring(self._id))
        if self._contextOnly and UI.Context.Attach(self) then
            -- inside the game's context menu, so it receives the mouse like the menu's own panels (and the cursor is the
            -- game's: this window is hidden with the menu and must not keep the cursor on screen after it)
            self:SetVisible(true)
            self._inContext = true
        else
            Mouse.Request(self)
            self:_Popup()
        end
        self:SetKeyboardInputEnabled(self._wantsKeyboard)
        self:InvalidateLayout(true)
        Windows.Focus(self)
        Components.Sound(self, "open")
        Components.Fire(self, "OnOpen")
    end,

    -- Shows the window as a popup over the world (outside the context menu, or when there is none). From then on it stays a
    -- popup: the game loses the input of a popup that changes parent.
    _Popup = function(self)
        if self._inContext then
            self:SetParent(vgui.GetWorldPanel())
            self._inContext = false
        end
        self:SetVisible(true)
        self:MakePopup()
        self:SetKeyboardInputEnabled(self._wantsKeyboard)
    end,

    Close = function(self, reason)
        if not self._open then return end
        UI.Debug.Log("window %s closes (%s)", tostring(self._id), tostring(reason or "asked"))
        Components.Sound(self, "close")
        self._open = false
        self:EndDrag()
        self:SetVisible(false)
        if self._inContext then
            -- not left inside the context menu: the game may build it again, which removes what is inside
            self:SetParent(vgui.GetWorldPanel())
            self._inContext = false
        end
        Mouse.Release(self)
        if focused == self then focused = nil end
        Components.Fire(self, "OnClose")
        UI.Context.Recheck()
    end,

    Toggle = function(self)
        if self._open then self:Close() else self:Open() end
    end,

    Focus = function(self) Windows.Focus(self) end,

    -- Applies the options of Windows.Create.
    Configure = function(self, opts)
        if opts.title ~= nil then self:SetTitle(opts.title) end
        if opts.minSize then self._minW, self._minH = opts.minSize[1], opts.minSize[2] end
        if opts.maxSize then self._maxW, self._maxH = opts.maxSize[1], opts.maxSize[2] end
        for key, field in pairs({
            draggable = "_draggable", resizable = "_resizable", closable = "_closable", keyboard = "_wantsKeyboard",
            contextOnly = "_contextOnly", autoOpen = "_autoOpen", closeWithContext = "_closeWithContext",
            closeOnFocusLost = "_closeOnFocusLost", persist = "_persist", holdContext = "_holdContext",
            closeOnEscape = "_closeOnEscape",
        }) do
            if opts[key] ~= nil then self[field] = opts[key] == true end
        end
        if opts.contextOnly and opts.closeWithContext == nil then self._closeWithContext = true end
        if opts.contextOnly and opts.closeOnEscape == nil then self._closeOnEscape = false end
        if opts.padding ~= nil then self._padding = math.max(0, tonumber(opts.padding) or 0) end
        if opts.layout then self._content:SetLayout(opts.layout, opts.layoutOptions) end
        if opts.PaintTitle then self._paintTitle = opts.PaintTitle end
        if opts.OnTitlePress then self._onTitlePress = opts.OnTitlePress end
        if opts.TitleCursor then self._titleCursor = opts.TitleCursor end
        if opts.PaintFrame then self._paintFrame = opts.PaintFrame end
        if opts.PaintClose then self._paintClose = opts.PaintClose end
        if opts.OnOpen then self.OnOpen = opts.OnOpen end
        if opts.OnClose then self.OnClose = opts.OnClose end
    end,

    -- Moving and resizing ------------------------------------------------------------------------------------------

    GetRect = function(self)
        local x, y = self:GetPos()
        local w, h = self:GetSize()
        return { x = x, y = y, w = w, h = h }
    end,

    -- Puts the window at a rect, kept inside its limits and on the screen.
    SetRect = function(self, rect)
        local sw, sh = screen()
        local w, h = Geometry.ClampSize(rect.w, rect.h, self:GetLimits(), sw, sh)
        local placed = Geometry.ClampToScreen({ x = rect.x, y = rect.y, w = w, h = h }, sw, sh)
        self:SetPos(placed.x, placed.y)
        self:SetSize(placed.w, placed.h)
    end,

    BeginDrag = function(self, edge)
        self._drag = { edge = edge, mx = gui.MouseX(), my = gui.MouseY(), rect = self:GetRect() }
        self:MouseCapture(true)
    end,

    EndDrag = function(self)
        if not self._drag then return end
        self._drag = nil
        self:MouseCapture(false)
        self:Remember()
    end,

    -- Saves where the player put the window (as fractions of the screen, so it survives another resolution).
    Remember = function(self)
        if not (self._persist and self._id) then return end
        local sw, sh = screen()
        Prefs.Set("windows", self._id, Geometry.ToFractions(self:GetRect(), sw, sh))
    end,

    _CloseRect = function(self)
        local t = Theme.Number("titleHeight")
        local width = Theme.Number("closeWidth")
        if width <= 0 then width = t end
        return self:GetWide() - width - Theme.Number("closeInset"), 0, width, t
    end,

    OnMousePressed = function(self, code)
        if code ~= MOUSE_LEFT then return end
        Windows.Focus(self)
        local x, y = self:LocalCursorPos()
        local w, h = self:GetSize()

        if self._closable then
            local cx, cy, cw, ch = self:_CloseRect()
            if x >= cx and x < cx + cw and y >= cy and y < cy + ch then
                -- armed now, done when the mouse is let go on it (as the game's own windows): the press and its release stay in this
                -- window, and do not go on to the world (where a weapon in the hand would fire)
                self._closeArmed = true
                self:MouseCapture(true)
                return
            end
        end
        local edge = self._resizable and Geometry.EdgeAt(w, h, x, y, Theme.Number("handleSize")) or nil
        if edge then
            self:BeginDrag(edge)
        elseif y < Theme.Number("titleHeight") and self._onTitlePress and self._onTitlePress(self, x, y, code) then
            return -- a tab or another control of the bar took the press
        elseif self._draggable and y < Theme.Number("titleHeight") then
            self:BeginDrag("move")
        end
    end,

    OnMouseReleased = function(self, code)
        if code ~= MOUSE_LEFT then return end
        self:EndDrag()
        if self._closeArmed then
            self._closeArmed = false
            self:MouseCapture(false)
            local x, y = self:LocalCursorPos()
            local cx, cy, cw, ch = self:_CloseRect()
            if self._closable and x >= cx and x < cx + cw and y >= cy and y < cy + ch then self:Close("close button") end
        end
    end,

    -- The cursor over a point of the window: arrows on the edges, the four arrows on the title bar (as the game's own windows),
    -- a hand on the close button.
    _CursorAt = function(self, x, y)
        if self._closable then
            local cx, cy, cw, ch = self:_CloseRect()
            if x >= cx and x < cx + cw and y >= cy and y < cy + ch then return "hand" end
        end
        local edge = self._resizable and Geometry.EdgeAt(self:GetWide(), self:GetTall(), x, y, Theme.Number("handleSize")) or nil
        if edge then return CURSORS[edge] end
        if y < Theme.Number("titleHeight") and self._titleCursor then
            local cursor = self._titleCursor(self, x, y)
            if cursor then return cursor end
        end
        if self._draggable and y < Theme.Number("titleHeight") then return "sizeall" end
        return "arrow"
    end,

    OnCursorMoved = function(self, x, y)
        if self._drag then return end
        self:SetCursor(self:_CursorAt(x, y))
    end,

    Think = function(self)
        local drag = self._drag
        if not drag then
            -- the cursor is set here as well as on movement: it is not always told when the window shows again
            if self:IsHovered() then self:SetCursor(self:_CursorAt(self:LocalCursorPos())) end
            return
        end

        local sw, sh = screen()
        local dx, dy = gui.MouseX() - drag.mx, gui.MouseY() - drag.my
        local rect
        if drag.edge == "move" then
            rect = Geometry.Move(drag.rect, dx, dy, sw, sh)
        else
            rect = Geometry.Resize(drag.rect, drag.edge, dx, dy, self:GetLimits(), sw, sh)
        end
        self:SetPos(rect.x, rect.y)
        self:SetSize(rect.w, rect.h)
    end,

    OnThemeChanged = function(self)
        self:InvalidateLayout(true)
    end,

    PerformLayout = function(self, w, h)
        local pad, title = self._padding or Theme.Number("padding"), Theme.Number("titleHeight")
        self._content:SetPos(pad, title + pad)
        local cw, ch = self._content:GetSize()
        local wantW, wantH = math.max(0, w - 2 * pad), math.max(0, h - title - 2 * pad)
        if cw ~= wantW or ch ~= wantH then self._content:SetSize(wantW, wantH) end
    end,

    Paint = function(self, w, h)
        local title = Theme.Number("titleHeight")
        local radius = Theme.Number("radius")
        local hasFocus = focused == self
        local native, titleColor
        if self._paintFrame then
            native = true
            local ok, err = pcall(self._paintFrame, self, w, h)
            if not ok then ErrorNoHalt("[OGP UI] the frame of '" .. tostring(self._id) .. "' failed: " .. tostring(err) .. "\n") end
        else
            native, titleColor = Theme.Paint("Window", self, w, h, { focus = hasFocus })
        end
        if not native then
            draw.RoundedBox(radius, 2, 3, w, h, Theme.Color("shadow"))
            Draw.Box(0, 0, w, h, "background", "border")
            Draw.Box(0, 0, w, title, "surfaceAlt", "border", radius)
        end
        if self._paintTitle then
            local ok, err = pcall(self._paintTitle, self, w, title, titleColor)
            if not ok then ErrorNoHalt("[OGP UI] the title bar of '" .. tostring(self._id) .. "' failed: " .. tostring(err) .. "\n") end
        else
            Draw.Text(self._title, "fontTitle", Theme.Number("titleInset"), title / 2, titleColor or (hasFocus and "text" or "textMuted"), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end

        if self._closable then
            local cx, cy, cw, ch = self:_CloseRect()
            local x, y = self:LocalCursorPos()
            local over = self:IsHovered() and x >= cx and x < cx + cw and y >= cy and y < cy + ch
            local down = over and input.IsMouseDown(MOUSE_LEFT)
            if self._paintClose then
                local ok, err = pcall(self._paintClose, self, cx, cy, cw, ch, over, down)
                if not ok then ErrorNoHalt("[OGP UI] the close button of '" .. tostring(self._id) .. "' failed: " .. tostring(err) .. "\n") end
            elseif not Theme.Paint("WindowClose", self, cw, ch, { hovered = over, down = down }, cx, cy) then
                if over then draw.RoundedBox(radius, cx + 1, cy + 1, cw - 2, ch - 2, Theme.Color("danger")) end
                Draw.Text("x", "fontTitle", cx + cw / 2, cy + ch / 2, over and "accentText" or "textMuted", TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
            end
        end

        if self._resizable then
            local handle = Theme.Number("handleSize")
            local color = Theme.Color("textMuted")
            for i = 1, 3 do
                draw.RoundedBox(0, w - 3 - i * 3, h - 3, 2, 2, color)
                draw.RoundedBox(0, w - 3, h - 3 - i * 3, 2, 2, color)
            end
        end
    end,
})

-- The context menu's icons -----------------------------------------------------------------------------------------------------

-- The game's context menu (C) shows an icon for every entry of the list "DesktopWindows"; clicking it calls init(icon, frame)
-- with an empty frame the game made for it. Our window is made differently (it follows the theme), so the frame is dropped
-- and the window is opened or closed instead.
--
-- The game reads the list once, when it builds the context menu, which happens before most addons have loaded. So the menu is
-- built again once (when it is closed and none of our windows is in it) to show the new icon.
local rebuildWanted = false

local function rebuildContextMenu()
    if not rebuildWanted then return end
    local menu = UI.Context.GetPanel()
    if not menu or type(CreateContextMenu) ~= "function" then rebuildWanted = false return end
    if menu:IsVisible() then return end
    for _, w in ipairs(list) do
        if w._inContext then return end
    end
    rebuildWanted = false
    UI.Debug.Log("the context menu is built again to show the new icons")
    CreateContextMenu()
end

hook.Add("OGPUI.ContextChanged", "OGPUI.Windows.Icons", function(open)
    -- a moment later: the game closes its menu after the addons' hooks
    if not open then timer.Simple(0, rebuildContextMenu) end
end)

function Windows.AddContextIcon(id, icon)
    rebuildWanted = true
    timer.Simple(0, rebuildContextMenu)
    gameLists.Set("DesktopWindows", "ogp_ui." .. id, {
        title = tostring(icon.title or id),
        icon = icon.icon or "icon64/tool.png",
        width = 1, height = 1,
        init = function(_, frame)
            if IsValid(frame) then frame:Remove() end
            local window = byId[id]
            if IsValid(window) then window:Toggle() end
        end,
    })
end

-- Creating -------------------------------------------------------------------------------------------------------------------

-- Creates a window (closed). See the top of this file for the options. An id is `<addon>.<name>`; creating the same
-- id again replaces the window.
function Windows.Create(id, opts)
    if type(id) ~= "string" or not string.match(id, ID_PATTERN) then
        error("OGP.UI.Windows.Create: invalid window id '" .. tostring(id) .. "' (lowercase letters, digits, dots and underscores)", 2)
    end
    opts = opts or {}
    if byId[id] then byId[id]:Remove() end

    local sw, sh = screen()
    local window = UI.Create("Window", vgui.GetWorldPanel())
    window._id = id
    window:Configure(opts)

    local w, h = opts.width or 360, opts.height or 240
    local rect = { x = opts.x or math.floor((sw - w) / 2), y = opts.y or math.floor((sh - h) / 2), w = w, h = h }
    local saved = window._persist and Prefs.Get("windows", id)
    if type(saved) == "table" and saved.x and saved.w then rect = Geometry.ToPixels(saved, sw, sh) end
    window:SetRect(rect)

    if type(opts.contextIcon) == "table" then Windows.AddContextIcon(id, opts.contextIcon) end

    byId[id] = window
    list[#list + 1] = window
    window:InvalidateLayout(true)

    if opts.build then
        local ok, err = pcall(opts.build, window:GetContent(), window)
        if not ok then OGP.Log.Error("the content of window '%s' failed: %s", id, tostring(err)) end
    end
    return window
end
