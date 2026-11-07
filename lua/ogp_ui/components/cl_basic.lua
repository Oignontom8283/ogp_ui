-- The simple components: label, button, separator, progress bar.

local UI = OGP.UI
local Theme, Components, Draw = UI.Theme, UI.Components, UI.Draw

local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

-- Label ---------------------------------------------------------------------------------------------------------------

Components.Register("Label", {
    Init = function(self)
        self._text, self._font, self._color, self._align = "", "fontBody", "text", "left"
        self:SetMouseInputEnabled(false)
    end,

    SetText = function(self, text) self._text = tostring(text); self:InvalidateLayout() end,
    GetText = function(self) return self._text end,
    -- The font token (fontBody, fontTitle, fontSmall...) and the color token (text, textMuted, accent...).
    SetFontToken = function(self, token) self._font = token; self:InvalidateLayout() end,
    SetColorToken = function(self, token) self._color = token end,
    SetAlign = function(self, align) self._align = align end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local w, h = Draw.TextSize(self._text, self._font)
        return w, h + 4
    end,

    Paint = function(self, w, h)
        local x, xAlign = 0, TEXT_ALIGN_LEFT
        if self._align == "center" then x, xAlign = w / 2, TEXT_ALIGN_CENTER
        elseif self._align == "right" then x, xAlign = w, TEXT_ALIGN_RIGHT end
        Draw.Text(self._text, self._font, x, h / 2, self._color, xAlign, TEXT_ALIGN_CENTER)
    end,
})

-- Button ---------------------------------------------------------------------------------------------------------------

Components.Register("Button", {
    Init = function(self)
        self._text, self._style, self._enabled, self._pressed = "", "default", true, false
        self:SetMouseInputEnabled(true)
        self:SetCursor("hand")
    end,

    SetText = function(self, text) self._text = tostring(text); self:InvalidateLayout() end,
    GetText = function(self) return self._text end,
    -- "default", "accent" (the main button) or "danger".
    SetStyle = function(self, style) self._style = style end,
    SetEnabled = function(self, enabled) self._enabled = enabled ~= false end,
    IsEnabled = function(self) return self._enabled end,

    -- What is written on the button; a component built on a button can show something else.
    GetDisplayText = function(self) return self._text end,

    DoClick = function(self)
        Components.Fire(self, "OnClick")
    end,

    OnMousePressed = function(self, code)
        if code == MOUSE_LEFT and self._enabled then
            self._pressed = true
            self:MouseCapture(true)
        end
    end,

    OnMouseReleased = function(self, code)
        if code ~= MOUSE_LEFT or not self._pressed then return end
        self._pressed = false
        self:MouseCapture(false)
        if self._enabled and self:IsHovered() then self:DoClick() end
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local w = Draw.TextSize(self:GetDisplayText(), "fontBody")
        return w + 2 * Theme.Number("padding"), Theme.Number("controlHeight")
    end,

    Paint = function(self, w, h)
        local fill, textColor = "surface", "surfaceText"
        if self._style == "accent" then fill, textColor = "accent", "accentText"
        elseif self._style == "danger" then fill, textColor = "danger", "accentText" end

        if not self._enabled then
            fill, textColor = "surface", "surfaceTextMuted"
        elseif self._pressed then
            if self._style == "default" then fill = "pressed" end
        elseif self:IsHovered() and self._style == "default" then
            fill = "hover"
        end
        local native, nativeText = Theme.Paint("Button", self, w, h, { hovered = self:IsHovered(), down = self._pressed, disabled = not self._enabled })
        if native then
            -- the theme drew the button; it may also say what color its text has in each state
            textColor = nativeText or (self._enabled and "surfaceText" or "surfaceTextMuted")
        else
            Draw.Box(0, 0, w, h, fill, "border")
        end
        Draw.Text(self:GetDisplayText(), "fontBody", w / 2, h / 2, textColor, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end,
})

-- Separator -------------------------------------------------------------------------------------------------------------

Components.Register("Separator", {
    Init = function(self) self:SetMouseInputEnabled(false) end,
    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        return 1, Theme.Number("borderWidth") + 4
    end,
    Paint = function(self, w, h)
        draw.RoundedBox(0, 0, h / 2, w, Theme.Number("borderWidth"), Theme.Color("border"))
    end,
})

-- Progress --------------------------------------------------------------------------------------------------------------

Components.Register("Progress", {
    Init = function(self)
        self._value, self._color, self._text = 0, "accent", nil
        self:SetMouseInputEnabled(false)
    end,

    -- From 0 to 1.
    SetValue = function(self, value) self._value = clamp(value, 0, 1) end,
    GetValue = function(self) return self._value end,
    -- The color token of the filled part: "accent" (default), "danger", "success", "warning".
    SetColorToken = function(self, token) self._color = token end,
    -- Text written over the bar.
    SetText = function(self, text) self._text = text end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        return 120, Theme.Number("controlHeight") - 6
    end,

    Paint = function(self, w, h)
        local native, nativeText = Theme.Paint("Progress", self, w, h, { fraction = self._value })
        if not native then
            Draw.Box(0, 0, w, h, "surface", "border")
            local bw = Theme.Number("borderWidth")
            local filled = math.floor((w - 2 * bw) * self._value)
            if filled > 0 then draw.RoundedBox(0, bw, bw, filled, h - 2 * bw, Theme.Color(self._color)) end
        end
        if self._text then Draw.Text(self._text, "fontSmall", w / 2, h / 2, nativeText or "surfaceText", TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER) end
    end,
})
