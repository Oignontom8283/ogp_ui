-- Scroll: a panel whose content can be taller than it is. Put the children in GetContent(); the mouse wheel and the bar
-- on the right scroll it. The content is a "Panel" component, so it has a layout (a vertical stack by default).
--
--   local scroll = OGP.UI.Create("Scroll", parent)
--   OGP.UI.Create("Label", scroll:GetContent(), { Text = "Hello" })

local UI = OGP.UI
local Theme, Components, Draw = UI.Theme, UI.Components, UI.Draw

local WHEEL_STEP = 40

local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

Components.Register("Scroll", {
    Init = function(self)
        self._offset = 0
        self._content = UI.Create("Panel", self)
        self._content:SetLayout("stack", { gap = "gap" })
        self:SetMouseInputEnabled(true)
    end,

    GetContent = function(self) return self._content end,

    -- How far the content is scrolled, in pixels.
    GetOffset = function(self) return self._offset end,
    SetOffset = function(self, offset)
        self._offset = clamp(offset, 0, self._contentH and self:_MaxOffset() or math.huge)
        self:InvalidateLayout()
    end,

    _MaxOffset = function(self)
        return math.max(0, self._contentH - self:GetTall())
    end,

    IsScrollable = function(self)
        return self._contentH ~= nil and self._contentH > self:GetTall()
    end,

    PerformLayout = function(self, w, h)
        local _, wanted = self._content:GetPreferredSize()
        self._contentH = math.max(wanted, h)
        local scrollable = self._contentH > h
        local contentW = scrollable and (w - Theme.Number("scrollWidth") - 2) or w
        self._offset = clamp(self._offset, 0, math.max(0, self._contentH - h))
        self._content:SetPos(0, -self._offset)
        local cw, ch = self._content:GetSize()
        if cw ~= contentW or ch ~= self._contentH then self._content:SetSize(contentW, self._contentH) end
    end,

    OnMouseWheeled = function(self, delta)
        if not self:IsScrollable() then return end
        self:SetOffset(self._offset - delta * WHEEL_STEP)
        return true
    end,

    -- The thumb of the bar: its position and height, or nil when there is nothing to scroll.
    GetThumb = function(self)
        if not self:IsScrollable() then return nil end
        local h = self:GetTall()
        local thumbH = math.max(20, math.floor(h * h / self._contentH))
        local y = math.floor((h - thumbH) * self._offset / self:_MaxOffset())
        return y, thumbH
    end,

    OnMousePressed = function(self, code)
        if code ~= MOUSE_LEFT or not self:IsScrollable() then return end
        local x, y = self:LocalCursorPos()
        if x < self:GetWide() - Theme.Number("scrollWidth") - 2 then return end
        local thumbY, thumbH = self:GetThumb()
        if y >= thumbY and y < thumbY + thumbH then
            self._grab = y - thumbY
        else
            self._grab = thumbH / 2
        end
        self:MouseCapture(true)
        self:_DragTo(y)
    end,

    _DragTo = function(self, y)
        local _, thumbH = self:GetThumb()
        local room = self:GetTall() - thumbH
        if room <= 0 then return end
        self:SetOffset(clamp((y - self._grab) / room, 0, 1) * self:_MaxOffset())
    end,

    OnCursorMoved = function(self, _, y)
        if self._grab then self:_DragTo(y) end
    end,

    OnMouseReleased = function(self, code)
        if code ~= MOUSE_LEFT or not self._grab then return end
        self._grab = nil
        self:MouseCapture(false)
    end,

    Paint = function(self, w, h)
        local thumbY, thumbH = self:GetThumb()
        if not thumbY then return end
        local x = w - Theme.Number("scrollWidth")
        if Theme.Paint("ScrollBar", self, Theme.Number("scrollWidth"), h, {}, x, 0) then
            Theme.Paint("ScrollGrip", self, Theme.Number("scrollWidth"), thumbH, { down = self._grab ~= nil, hovered = self:IsHovered() }, x, thumbY)
            return
        end
        draw.RoundedBox(2, x, 0, Theme.Number("scrollWidth"), h, Theme.Color("surface"))
        draw.RoundedBox(2, x, thumbY, Theme.Number("scrollWidth"), thumbH, Theme.Color(self._grab and "accent" or "surfaceAlt"))
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        return 200, 120
    end,
})
