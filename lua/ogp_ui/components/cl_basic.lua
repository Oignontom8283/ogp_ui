-- The simple components: label, button, separator, progress bar.

local buttonState, progressState = {}, {} -- see the painters below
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

    -- The text by what it is ("title", "caption", "danger"...), see OGP.UI.TextTypes: the theme decides the font and the color.
    SetType = function(self, name)
        local def = UI.TextTypes.Get(name)
        if not def then error("Label: unknown text type '" .. tostring(name) .. "' (" .. table.concat(UI.TextTypes.Names(), ", ") .. ")", 2) end
        self._type, self._font, self._color = name, def.font, def.color
        self._fitSize = nil
        self:InvalidateLayout()
    end,
    GetType = function(self) return self._type end,

    -- The text follows the size of the label: true makes it as big as the room allows (up to FitMax, 200 by default), "shrink" only
    -- makes it smaller when it would not fit. A widget of the HUD that the player resizes is made of such labels.
    SetFit = function(self, fit)
        if fit ~= nil and fit ~= false and fit ~= true and fit ~= "shrink" then error("Label: Fit is true, \"shrink\" or false", 2) end
        self._fit = fit or nil
        self._fitSize = nil
    end,
    GetFit = function(self) return self._fit end,
    SetFitMax = function(self, size) self._fitMax = size; self._fitSize = nil end,

    OnThemeChanged = function(self)
        self._fitSize = nil
        self:InvalidateLayout(true) -- its size depends on the theme
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local w, h = Draw.TextSize(self._text, self._font)
        return w, h + 4
    end,

    Paint = function(self, w, h)
        local x, xAlign = 0, TEXT_ALIGN_LEFT
        if self._align == "center" then x, xAlign = w / 2, TEXT_ALIGN_CENTER
        elseif self._align == "right" then x, xAlign = w, TEXT_ALIGN_RIGHT end
        if self._fit and self._text ~= "" then
            local base = Theme.FontSize(self._font)
            if base then
                -- the size is looked for again only when the text or the room changes
                if self._fitSize == nil or self._fitText ~= self._text or self._fitW ~= w or self._fitH ~= h then
                    local highest = self._fit == "shrink" and base or (self._fitMax or 200)
                    self._fitSize = Draw.FitSize(self._text, self._font, w, h, 6, highest)
                    self._fitText, self._fitW, self._fitH = self._text, w, h
                end
                Draw.TextFont(self._text, Theme.FontSized(self._font, self._fitSize), x, h / 2, Draw.GroundColor(self, self._color), xAlign, TEXT_ALIGN_CENTER)
                return
            end
        end
        Draw.Text(self._text, self._font, x, h / 2, Draw.GroundColor(self, self._color), xAlign, TEXT_ALIGN_CENTER)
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
    -- The tone of the button: "default", "accent" (the main button), "danger", "success", "warning", or a Color of your own.
    SetStyle = function(self, style)
        if not Components.IsTone(style) then error("Button: unknown style '" .. tostring(style) .. "' (default, accent, danger, success, warning, or a Color)", 2) end
        self._style = style
    end,
    GetStyle = function(self) return self._style end,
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
            self:CaptureMouse(true)
        end
    end,

    OnMouseReleased = function(self, code)
        if code ~= MOUSE_LEFT or not self._pressed then return end
        self._pressed = false
        self:CaptureMouse(false)
        if self._enabled and self:IsOver() then
            Components.Sound(self, "click")
            self:DoClick()
        end
    end,

    OnCursorEntered = function(self)
        if self._enabled then Components.Sound(self, "hover") end
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local w = Draw.TextSize(self:GetDisplayText(), "fontBody")
        return w + 2 * Theme.Number("padding"), Theme.Number("controlHeight")
    end,

    Paint = function(self, w, h)
        local tone = self._enabled and Components.ToneColor(self._style) or nil
        local hovered, down = self:IsOver(), self._pressed
        -- one table for every button, refilled each frame: a painter reads it at once and keeps nothing (no garbage per button per frame)
        local state = buttonState
        state.hovered, state.down, state.disabled, state.tint = hovered, down, not self._enabled, tone
        local native, nativeText = Theme.Paint("Button", self, w, h, state)
        local textColor
        if native then
            -- the theme drew the button (tinted with the tone, if it has one); it may also say what color its text has in each state
            textColor = tone and Components.ReadableOn(tone) or nativeText or (self._enabled and "surfaceText" or "surfaceTextMuted")
        else
            local fill
            if not self._enabled then
                fill, textColor = "surface", "surfaceTextMuted"
            elseif tone then
                fill = down and Components.Shade(tone, 0.82) or (hovered and Components.Shade(tone, 1.15) or tone)
                textColor = (self._style == "accent" or self._style == "danger") and "accentText" or Components.ReadableOn(tone)
            else
                fill = down and "pressed" or (hovered and "hover" or "surface")
                textColor = "surfaceText"
            end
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
    -- The color of the filled part: a color token ("accent" by default, "danger", "success", "warning"...) or a Color of your own,
    -- which a theme that draws with a skin applies on its textures as well.
    SetColorToken = function(self, token) self._color, self._colorSet = token, true end,
    -- Text written over the bar.
    SetText = function(self, text) self._text = text end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        return 120, Theme.Number("controlHeight") - 6
    end,

    Paint = function(self, w, h)
        local fillColor = Draw.Color(self._color)
        local state = progressState
        state.fraction, state.tint = self._value, self._colorSet and fillColor or nil
        local native, nativeText = Theme.Paint("Progress", self, w, h, state)
        if not native then
            Draw.Box(0, 0, w, h, "surface", "border")
            local bw = Theme.Number("borderWidth")
            local filled = math.floor((w - 2 * bw) * self._value)
            if filled > 0 then draw.RoundedBox(0, bw, bw, filled, h - 2 * bw, fillColor) end
        end
        if self._text then
            -- the text lies over the empty track and over the fill: a color that can be read on both
            local textColor, outline = nativeText, nil
            if not textColor then
                textColor, outline = Components.ReadableOnBoth(Theme.Color("surfaceText"), Theme.Color("surface"), fillColor)
            end
            if outline then
                for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
                    Draw.Text(self._text, "fontSmall", w / 2 + d[1], h / 2 + d[2], outline, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
                end
            end
            Draw.Text(self._text, "fontSmall", w / 2, h / 2, textColor, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end
    end,
})
