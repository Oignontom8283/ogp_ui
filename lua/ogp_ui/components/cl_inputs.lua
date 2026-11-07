-- The components a player uses to give a value: checkbox, slider, dropdown, text field.

local UI = OGP.UI
local Theme, Components, Draw = UI.Theme, UI.Components, UI.Draw

local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

-- Checkbox --------------------------------------------------------------------------------------------------------------

Components.Register("Checkbox", {
    Init = function(self)
        self._text, self._checked = "", false
        self:SetMouseInputEnabled(true)
        self:SetCursor("hand")
    end,

    SetText = function(self, text) self._text = tostring(text); self:InvalidateLayout() end,
    GetText = function(self) return self._text end,

    -- Checks or unchecks it. `silent` does not call OnChange (for setting it up).
    SetChecked = function(self, checked, silent)
        checked = checked == true
        if checked == self._checked then return end
        self._checked = checked
        if not silent then Components.Fire(self, "OnChange", checked) end
    end,
    GetChecked = function(self) return self._checked end,
    Toggle = function(self) self:SetChecked(not self._checked) end,

    OnMousePressed = function(self, code)
        if code == MOUSE_LEFT then
            Components.Sound(self, "toggle")
            self:Toggle()
        end
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local h = Theme.Number("controlHeight")
        local w = Draw.TextSize(self._text, "fontBody")
        return h + Theme.Number("checkGap") + w, h
    end,

    Paint = function(self, w, h)
        local size = math.min(h, Theme.Number("controlHeight")) - 8
        if Theme.HasPainter("Checkbox") then size = 15 end
        local y = math.floor((h - size) / 2)
        if Theme.Paint("Checkbox", self, size, size, { checked = self._checked, hovered = self:IsOver() }, 0, y) then
            -- drawn by the theme
        else
            Draw.Box(0, y, size, size, "surface", self:IsOver() and "accent" or "border")
        end
        if self._checked and not Theme.HasPainter("Checkbox") then
            local inset = math.max(3, math.floor(size / 4))
            draw.RoundedBox(math.max(Theme.Number("radius") - 2, 0), inset, y + inset, size - 2 * inset, size - 2 * inset, Theme.Color("accent"))
        end
        Draw.Text(self._text, "fontBody", size + Theme.Number("checkGap"), h / 2, Draw.GroundColor(self, "text"), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end,
})

-- Slider ----------------------------------------------------------------------------------------------------------------

Components.Register("Slider", {
    Init = function(self)
        self._min, self._max, self._value, self._decimals, self._text = 0, 1, 0, 2, ""
        self:SetMouseInputEnabled(true)
    end,

    SetText = function(self, text) self._text = tostring(text) end,
    -- SetRange(min, max) takes { min, max }.
    SetRange = function(self, range)
        self._min, self._max = range[1], range[2]
        self._value = clamp(self._value, self._min, self._max)
    end,
    SetDecimals = function(self, decimals) self._decimals = decimals end,

    GetValue = function(self) return self._value end,

    -- Sets the value; `silent` does not call OnChange.
    SetValue = function(self, value, silent)
        local factor = 10 ^ self._decimals
        value = math.floor(clamp(value, self._min, self._max) * factor + 0.5) / factor
        if value == self._value then return end
        self._value = value
        if not silent then Components.Fire(self, "OnChange", value) end
    end,

    -- From a position along the slider, 0 to 1.
    SetFraction = function(self, fraction)
        self:SetValue(self._min + clamp(fraction, 0, 1) * (self._max - self._min))
    end,

    _FromMouse = function(self)
        local x = self:GetCursor()
        local pad = Theme.Number("padding")
        self:SetFraction((x - pad) / math.max(1, self:GetWide() - 2 * pad))
    end,

    OnMousePressed = function(self, code)
        if code ~= MOUSE_LEFT then return end
        self._drag = true
        self:CaptureMouse(true)
        self:_FromMouse()
    end,

    OnCursorMoved = function(self)
        if self._drag then self:_FromMouse() end
    end,

    OnMouseReleased = function(self, code)
        if code ~= MOUSE_LEFT then return end
        self._drag = false
        self:CaptureMouse(false)
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        return 200, Theme.Number("controlHeight")
    end,

    Paint = function(self, w, h)
        local pad = Theme.Number("padding")
        local trackH = 6
        local trackY = h - trackH - 4
        local span = self._max - self._min
        local fraction = span > 0 and (self._value - self._min) / span or 0
        local x = math.floor(pad + fraction * (w - 2 * pad))

        Draw.Text(self._text, "fontSmall", 0, 0, Draw.GroundColor(self, "textMuted"), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
        Draw.Text(string.format("%." .. self._decimals .. "f", self._value), "fontSmall", w, 0, "text", TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP)
        if Theme.Paint("SliderTrack", self, w - 2 * pad, 15, {}, pad, trackY + math.floor(trackH / 2) - 7) then
            Theme.Paint("SliderKnob", self, 15, 15, { down = self._drag == true, hovered = self:IsOver() }, x - 7, trackY + math.floor(trackH / 2) - 7)
            return
        end
        Draw.Box(pad, trackY, w - 2 * pad, trackH, "surface", "border", 2)
        draw.RoundedBox(2, pad, trackY, math.max(0, x - pad), trackH, Theme.Color("accent"))
        Draw.Box(x - 4, trackY - 3, 8, trackH + 6, self._drag and "accentText" or "text", "border", 2)
    end,
})

-- Dropdown ----------------------------------------------------------------------------------------------------------------

-- The list that opens under a dropdown.
Components.Register("DropdownList", {
    Init = function(self)
        self._options, self._current = {}, nil
        self:SetMouseInputEnabled(true)
    end,

    SetOptions = function(self, options, current) self._options, self._current = options, current end,

    -- The list goes when the dropdown is no longer on screen (its window or the context menu was hidden).
    Think = function(self)
        local owner, panel, steps = self.OGPOwner, nil, 0
        panel = owner
        while IsValid(panel) and steps < 64 do
            if not panel:IsVisible() then break end
            panel, steps = panel:GetParent(), steps + 1
        end
        if IsValid(panel) or not IsValid(owner) then
            if IsValid(owner) then owner:Close() else self:Remove() end
        end
    end,

    _RowAt = function(self, y)
        local row = math.floor(y / Theme.Number("controlHeight")) + 1
        return self._options[row], row
    end,

    OnMousePressed = function(self, code)
        if code ~= MOUSE_LEFT then return end
        local _, y = self:GetCursor()
        local option = self:_RowAt(y)
        if option and self.OGPOwner then self.OGPOwner:Choose(option.id) end
    end,

    Paint = function(self, w, h)
        local native = Theme.Paint("Menu", self, w, h, {})
        if not native then Draw.Box(0, 0, w, h, "surface", "border") end
        local rowH = Theme.Number("controlHeight")
        local _, my = self:GetCursor()
        local hovered = self:IsOver() and select(2, self:_RowAt(my)) or nil
        for i, option in ipairs(self._options) do
            local y = (i - 1) * rowH
            local over = i == hovered
            local drawn, nativeText = Theme.Paint("MenuOption", self, w, rowH, { hovered = over }, 0, y)
            if over and not drawn then draw.RoundedBox(0, 1, y + 1, w - 2, rowH - 2, Theme.Color("hover")) end
            local textColor = nativeText or (option.id == self._current and not native and "accent" or "surfaceText")
            Draw.Text(option.label, "fontBody", Theme.Number("controlInset"), y + rowH / 2, textColor, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
    end,
})

local openList

local function closeList()
    if IsValid(openList) then
        local owner = openList.OGPOwner
        openList:Remove()
        if IsValid(owner) then owner._list = nil end
    end
    openList = nil
end

hook.Add("OGPUI.ContextChanged", "OGPUI.Dropdown", function() closeList() end)

-- A click anywhere else closes the list.
hook.Add("VGUIMousePressed", "OGPUI.Dropdown", function(panel)
    if not IsValid(openList) then return end
    if panel == openList or panel == openList.OGPOwner then return end
    if IsValid(panel) and panel:HasParent(openList) then return end
    closeList()
end)

Components.Register("Dropdown", {
    Init = function(self)
        self._options, self._value = {}, nil
        self:SetMouseInputEnabled(true)
        self:SetCursor("hand")
    end,

    OnRemove = function(self)
        if self._list then closeList() end
    end,

    -- The choices: { "easy", "hard" } or { { id = "easy", label = "Easy" }, ... }.
    SetOptions = function(self, options)
        local list = {}
        for i, option in ipairs(options) do
            if type(option) == "table" then list[i] = { id = option.id, label = tostring(option.label or option.id) }
            else list[i] = { id = option, label = tostring(option) } end
        end
        self._options = list
        if self._value ~= nil and not self:_Find(self._value) then self._value = nil end
    end,

    _Find = function(self, id)
        for _, option in ipairs(self._options) do
            if option.id == id then return option end
        end
    end,

    -- Chooses an id; `silent` does not call OnChange.
    SetValue = function(self, id, silent)
        if id ~= nil and not self:_Find(id) then error("Dropdown: '" .. tostring(id) .. "' is not one of the options", 2) end
        if id == self._value then return end
        self._value = id
        if not silent then Components.Fire(self, "OnChange", id) end
    end,
    GetValue = function(self) return self._value end,

    -- The player picked an option in the list.
    Choose = function(self, id)
        closeList()
        Components.Sound(self, "select")
        self:SetValue(id)
    end,

    IsOpen = function(self) return IsValid(self._list) end,

    Open = function(self)
        closeList()
        if #self._options == 0 then return end
        local rowH = Theme.Number("controlHeight")
        local list = UI.Create("DropdownList", vgui.GetWorldPanel())
        list.OGPOwner = self
        Components.Touch()
        list:SetOptions(self._options, self._value)
        local x, y = self:LocalToScreen(0, self:GetTall())
        list:SetPos(x, y)
        list:SetSize(self:GetWide(), #self._options * rowH)
        list:MakePopup()
        list:SetKeyboardInputEnabled(false)
        self._list, openList = list, list
    end,

    Close = function(self)
        if self._list then closeList() end
    end,

    OnMousePressed = function(self, code)
        if code ~= MOUSE_LEFT then return end
        Components.Sound(self, "click")
        if self:IsOpen() then self:Close() else self:Open() end
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local widest = 0
        for _, option in ipairs(self._options) do widest = math.max(widest, (Draw.TextSize(option.label, "fontBody"))) end
        return widest + Theme.Number("controlInset") + 24, Theme.Number("controlHeight")
    end,

    Paint = function(self, w, h)
        local state = { hovered = self:IsOver(), open = self:IsOpen(), down = self:IsOpen() }
        local native, nativeText = Theme.Paint("Dropdown", self, w, h, state)
        if not native then Draw.Box(0, 0, w, h, self:IsOver() and "hover" or "surface", "border") end
        local option = self._value ~= nil and self:_Find(self._value)
        Draw.Text(option and option.label or "", "fontBody", Theme.Number("controlInset"), h / 2, nativeText or "surfaceText", TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        if not Theme.Paint("DropdownArrow", self, 15, 15, state, w - 19, math.floor(h / 2) - 7) then
            Draw.Text(self:IsOpen() and "^" or "v", "fontBody", w - Theme.Number("padding"), h / 2, "surfaceText", TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
        end
    end,
})

-- TextEntry ---------------------------------------------------------------------------------------------------------------

Components.Register("TextEntry", {
    vguiBase = "DTextEntry",

    Init = function(self)
        self:SetPaintBackground(false)
        self:SetFont(Theme.Font("fontBody"))
    end,

    OnThemeChanged = function(self)
        self:SetFont(Theme.Font("fontBody"))
        self:InvalidateLayout(true)
    end,

    -- The player pressed Enter (OnSubmit(text)) or typed (OnTextChanged(text)). The callback is kept apart: the game calls
    -- the panel's own OnTextChanged() without the text, so that method must stay the game's (it ends in OnChange).
    SetOnTextChanged = function(self, fn) self._textChanged = fn end,
    OnEnter = function(self) Components.Fire(self, "OnSubmit", self:GetValue()) end,
    OnChange = function(self)
        if self._textChanged then Components.Fire(self, "_textChanged", self:GetValue()) end
    end,

    -- A window takes the keyboard away from the game, except while a field has the focus. The game's own handlers run first:
    -- they tell the context menu that a field needs the keyboard, which gives it the keyboard and keeps it open.
    OnGetFocus = function(self)
        local control = vgui.GetControlTable("DTextEntry")
        if control and control.OnGetFocus then control.OnGetFocus(self) else hook.Run("OnTextEntryGetFocus", self) end
        local window = UI.Windows and UI.Windows.OfPanel(self)
        if window then window:SetKeyboardInputEnabled(true) end
    end,
    OnLoseFocus = function(self)
        local control = vgui.GetControlTable("DTextEntry")
        if control and control.OnLoseFocus then control.OnLoseFocus(self) else hook.Call("OnTextEntryLoseFocus", nil, self) end
        local window = UI.Windows and UI.Windows.OfPanel(self)
        if window then window:SetKeyboardInputEnabled(window:WantsKeyboard()) end
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        return 160, Theme.Number("controlHeight")
    end,

    Paint = function(self, w, h)
        if Theme.Paint("TextEntry", self, w, h, { focus = self:HasFocus() }) then return end
        Draw.Box(0, 0, w, h, "surface", self:HasFocus() and "accent" or "border")
        self:DrawTextEntryText(Theme.Color("surfaceText"), Theme.Color("accent"), Theme.Color("surfaceText"))
    end,
})
