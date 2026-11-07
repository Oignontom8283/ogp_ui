-- Components that hold or choose among several things: tabs, a section that opens and closes, radio buttons, a table.

local UI = OGP.UI
local Theme, Components, Draw = UI.Theme, UI.Components, UI.Draw

local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

-- Asks every container above a panel to place its children again (a section that opens changes the room it takes).
local function invalidateUp(panel)
    local steps = 0
    while IsValid(panel) and steps < 64 do
        panel:InvalidateLayout()
        panel = panel:GetParent()
        steps = steps + 1
    end
end

-- { "a", "b" } or { { id = "a", label = "Alpha" } } as a list of { id, label }.
local function normalizeOptions(options)
    local list = {}
    for i, option in ipairs(options) do
        if type(option) == "table" then list[i] = { id = option.id, label = tostring(option.label or option.id) }
        else list[i] = { id = option, label = tostring(option) } end
    end
    return list
end

-- Tabs ----------------------------------------------------------------------------------------------------------------------

Components.Register("Tabs", {
    Init = function(self)
        self._tabs, self._selected = {}, 1
        self:SetMouseInputEnabled(true)
    end,

    -- Adds a tab and returns its page, a Panel to put the content in.
    AddTab = function(self, title)
        local page = UI.Create("Panel", self)
        page:SetLayout("stack", { gap = "gap", padding = "padding" })
        self._tabs[#self._tabs + 1] = { title = tostring(title), page = page }
        page:SetVisible(#self._tabs == self._selected)
        self:InvalidateLayout()
        return page
    end,

    GetTabCount = function(self) return #self._tabs end,
    GetPage = function(self, index) local tab = self._tabs[index]; return tab and tab.page end,

    -- The number of the tab that is shown (1 for the first); `silent` does not call OnChange.
    SetSelected = function(self, index, silent)
        index = math.max(1, math.floor(index))
        if #self._tabs > 0 then index = math.min(index, #self._tabs) end
        if index == self._selected then return end
        self._selected = index
        self:_ShowPages()
        invalidateUp(self)
        if not silent then Components.Fire(self, "OnChange", index) end
    end,
    GetSelected = function(self) return self._selected end,

    _ShowPages = function(self)
        for i, tab in ipairs(self._tabs) do tab.page:SetVisible(i == self._selected) end
    end,

    -- The height of the tab that is shown; the other tabs are `tabLift` shorter, and the frame of the tabs starts under them.
    _BarHeight = function() return Theme.Number("tabHeight") end,
    _BodyTop = function(self) return Theme.Number("tabHeight") - Theme.Number("tabLift") end,

    -- Where each tab is on the bar: { x, w }.
    _Rects = function(self)
        local rects, x, pad, overlap = {}, 0, Theme.Number("tabPadding"), Theme.Number("tabOverlap")
        for i, tab in ipairs(self._tabs) do
            local w = Draw.TextSize(tab.title, "fontBody") + 2 * pad
            rects[i] = { x = x, w = w }
            x = x + w - overlap
        end
        return rects, math.max(0, x + overlap)
    end,

    _TabAt = function(self, x, y)
        if y < 0 then return nil end
        local lift = Theme.Number("tabLift")
        local found
        for i, rect in ipairs(self:_Rects()) do
            local height = i == self._selected and self:_BarHeight() or (self:_BarHeight() - lift)
            if x >= rect.x and x < rect.x + rect.w and y < height then
                -- where tabs overlap the one on top (the one that is shown) takes the click
                if not found or i == self._selected then found = i end
            end
        end
        return found
    end,

    OnMousePressed = function(self, code)
        if code ~= MOUSE_LEFT then return end
        local index = self:_TabAt(self:LocalCursorPos())
        if index then self:SetSelected(index) end
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local inset = Theme.Number("tabsInset")
        local w, h = select(2, self:_Rects()), 0
        for _, tab in ipairs(self._tabs) do
            local pw, ph = tab.page:GetPreferredSize()
            w, h = math.max(w, pw + 2 * inset), math.max(h, ph + 2 * inset)
        end
        return w, self:_BodyTop() + h
    end,

    PerformLayout = function(self, w, h)
        local top, inset = self:_BodyTop(), Theme.Number("tabsInset")
        self:_ShowPages()
        for _, tab in ipairs(self._tabs) do
            tab.page:SetPos(inset, top + inset)
            local pw, ph = tab.page:GetSize()
            local wantW, wantH = math.max(0, w - 2 * inset), math.max(0, h - top - 2 * inset)
            if pw ~= wantW or ph ~= wantH then tab.page:SetSize(wantW, wantH) end
        end
    end,

    Paint = function(self, w, h)
        local bar, top, lift = self:_BarHeight(), self:_BodyTop(), Theme.Number("tabLift")
        -- the frame of the tabs, then the tabs that are not shown, then the one that is shown on top
        if not Theme.Paint("TabControl", self, w, h - top, {}, 0, top) then
            draw.RoundedBox(0, 0, top - 1, w, 1, Theme.Color("border"))
        end
        local mx, my = self:LocalCursorPos()
        local hovered = self:IsHovered() and self:_TabAt(mx, my)
        local rects = self:_Rects()
        local textTop = Theme.Number("tabTextTop")
        local order = {}
        for i = 1, #rects do if i ~= self._selected then order[#order + 1] = i end end
        if rects[self._selected] then order[#order + 1] = self._selected end
        for _, i in ipairs(order) do
            local rect, selected = rects[i], i == self._selected
            local height = selected and bar or (bar - lift)
            local drawn, native = Theme.Paint("Tab", self, rect.w, height, { active = selected, hovered = hovered == i }, rect.x, 0)
            local color
            if drawn then
                color = native or "surfaceText"
            else
                if selected then
                    draw.RoundedBox(0, rect.x, 0, rect.w, height - 1, Theme.Color("surface"))
                    draw.RoundedBox(0, rect.x, height - 3, rect.w, 3, Theme.Color("accent"))
                elseif hovered == i then
                    draw.RoundedBox(0, rect.x, 0, rect.w, height - 1, Theme.Color("hover"))
                end
                color = (selected or hovered == i) and "surfaceText" or "textMuted"
            end
            if textTop > 0 then
                Draw.Text(self._tabs[i].title, "fontBody", rect.x + rect.w / 2, textTop, color, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
            else
                Draw.Text(self._tabs[i].title, "fontBody", rect.x + rect.w / 2, (height - 1) / 2, color, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
            end
        end
    end,
})

-- Collapsible ---------------------------------------------------------------------------------------------------------------

Components.Register("Collapsible", {
    Init = function(self)
        self._text, self._open = "", true
        self._content = UI.Create("Panel", self)
        self._content:SetLayout("stack", { gap = "gap" })
        self:SetMouseInputEnabled(true)
    end,

    SetText = function(self, text) self._text = tostring(text) end,
    GetText = function(self) return self._text end,
    GetContent = function(self) return self._content end,

    -- Opens or closes it; `silent` does not call OnChange.
    SetOpen = function(self, open, silent)
        open = open ~= false
        if open == self._open then return end
        self._open = open
        self._content:SetVisible(open)
        invalidateUp(self)
        if not silent then Components.Fire(self, "OnChange", open) end
    end,
    IsOpen = function(self) return self._open end,

    OnMousePressed = function(self, code)
        local _, y = self:LocalCursorPos()
        if code == MOUSE_LEFT and y < Theme.Number("controlHeight") then self:SetOpen(not self._open) end
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local head = Theme.Number("controlHeight")
        local w = Draw.TextSize(self._text, "fontBody") + 3 * Theme.Number("padding") + 12
        if not self._open then return w, head end
        local cw, ch = self._content:GetPreferredSize()
        return math.max(w, cw + Theme.Number("padding")), head + Theme.Number("gap") + ch
    end,

    PerformLayout = function(self, w, h)
        local head, pad = Theme.Number("controlHeight"), Theme.Number("padding")
        self._content:SetVisible(self._open)
        self._content:SetPos(pad, head + Theme.Number("gap"))
        local cw, ch = self._content:GetSize()
        local wantW, wantH = math.max(0, w - pad), math.max(0, h - head - Theme.Number("gap"))
        if cw ~= wantW or ch ~= wantH then self._content:SetSize(wantW, wantH) end
    end,

    Paint = function(self, w, h)
        local head = Theme.Number("controlHeight")
        local _, y = self:LocalCursorPos()
        local hovered = self:IsHovered() and y < head
        local drawn, native = Theme.Paint("Collapsible", self, w, self._open and h or head, { header = head, expanded = self._open, hovered = hovered })
        if drawn then
            Draw.Text(self._text, "fontBody", Theme.Number("padding") * 2, head / 2, native or "surfaceText", TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            return
        end
        Draw.Box(0, 0, w, head, hovered and "hover" or "surface", "border")
        Draw.Text(self._open and "v" or ">", "fontBody", Theme.Number("padding"), head / 2, "surfaceText", TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        Draw.Text(self._text, "fontBody", Theme.Number("padding") * 2 + 8, head / 2, "surfaceText", TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end,
})

-- Radio ---------------------------------------------------------------------------------------------------------------------
-- One choice among a few, all in view.

Components.Register("Radio", {
    Init = function(self)
        self._options, self._value = {}, nil
        self:SetMouseInputEnabled(true)
        self:SetCursor("hand")
    end,

    SetOptions = function(self, options)
        self._options = normalizeOptions(options)
        if self._value ~= nil and not self:_Find(self._value) then self._value = nil end
    end,

    _Find = function(self, id)
        for _, option in ipairs(self._options) do
            if option.id == id then return option end
        end
    end,

    -- Chooses an id; `silent` does not call OnChange.
    SetValue = function(self, id, silent)
        if id ~= nil and not self:_Find(id) then error("Radio: '" .. tostring(id) .. "' is not one of the options", 2) end
        if id == self._value then return end
        self._value = id
        if not silent then Components.Fire(self, "OnChange", id) end
    end,
    GetValue = function(self) return self._value end,

    _RowAt = function(self, y)
        local row = math.floor(y / Theme.Number("controlHeight")) + 1
        return self._options[row]
    end,

    OnMousePressed = function(self, code)
        if code ~= MOUSE_LEFT then return end
        local _, y = self:LocalCursorPos()
        local option = self:_RowAt(y)
        if option then self:SetValue(option.id) end
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local rowH, widest = Theme.Number("controlHeight"), 0
        for _, option in ipairs(self._options) do widest = math.max(widest, (Draw.TextSize(option.label, "fontBody"))) end
        return rowH + Theme.Number("checkGap") + widest, rowH * #self._options
    end,

    Paint = function(self, w, h)
        local rowH = Theme.Number("controlHeight")
        local size = rowH - 8
        local _, my = self:LocalCursorPos()
        local hovered = self:IsHovered() and self:_RowAt(my)
        for i, option in ipairs(self._options) do
            local y = (i - 1) * rowH + math.floor((rowH - size) / 2)
            -- a skin draws its own round box, 15 pixels wide
            local skinY = (i - 1) * rowH + math.floor((rowH - 15) / 2)
            local boxSize = size
            if Theme.Paint("Radio", self, 15, 15, { checked = option.id == self._value, hovered = hovered == option }, 0, skinY) then
                boxSize = 15 -- drawn by the theme
            else
                Draw.Box(0, y, size, size, "surface", hovered == option and "accent" or "border", size / 2)
                if option.id == self._value then
                    local inset = math.max(3, math.floor(size / 4))
                    draw.RoundedBox((size - 2 * inset) / 2, inset, y + inset, size - 2 * inset, size - 2 * inset, Theme.Color("accent"))
                end
            end
            Draw.Text(option.label, "fontBody", boxSize + Theme.Number("checkGap"), (i - 1) * rowH + rowH / 2, "text", TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
    end,
})

-- Table ---------------------------------------------------------------------------------------------------------------------
-- Rows of cells under column titles; the player picks a row.
--   Columns = { { id = "name", title = "Name", width = 2 }, { id = "ping", title = "Ping" } }   (width: a share, 1 by default)
--   Rows = { { id = 1, name = "Alice", ping = 32 }, ... }   (a row is a table with one value per column, and an id)

Components.Register("Table", {
    Init = function(self)
        self._columns, self._rows, self._value, self._offset = {}, {}, nil, 0
        self:SetMouseInputEnabled(true)
    end,

    SetColumns = function(self, columns)
        local list = {}
        for i, column in ipairs(columns) do list[i] = { id = column.id, title = tostring(column.title or column.id), width = column.width or 1 } end
        self._columns = list
    end,

    SetRows = function(self, rows)
        self._rows = rows
        if self._value ~= nil and not self:_RowIndex(self._value) then self._value = nil end
        self._offset = clamp(self._offset, 0, self:_MaxOffset())
    end,
    GetRows = function(self) return self._rows end,

    _RowIndex = function(self, id)
        for i, row in ipairs(self._rows) do
            if row.id == id then return i end
        end
    end,

    -- Chooses a row by its id, nil (or the id of a row that is not there) chooses none; `silent` does not call OnChange.
    SetValue = function(self, id, silent)
        if id ~= nil and not self:_RowIndex(id) then id = nil end
        if id == self._value then return end
        self._value = id
        if not silent then Components.Fire(self, "OnChange", id) end
    end,
    GetValue = function(self) return self._value end,

    _RowHeight = function() return Theme.Number("controlHeight") end,

    _Visible = function(self) return math.max(0, math.floor((self:GetTall() - self:_RowHeight()) / self:_RowHeight())) end,
    _MaxOffset = function(self) return math.max(0, #self._rows - self:_Visible()) end,

    -- Where each column starts and how wide it is.
    _ColumnRects = function(self, w)
        local total = 0
        for _, column in ipairs(self._columns) do total = total + column.width end
        local rects, x = {}, 0
        for i, column in ipairs(self._columns) do
            local cw = i == #self._columns and (w - x) or math.floor(w * column.width / total)
            rects[i] = { x = x, w = cw }
            x = x + cw
        end
        return rects
    end,

    _RowAt = function(self, y)
        local rowH = self:_RowHeight()
        if y < rowH then return nil end
        return self._rows[math.floor((y - rowH) / rowH) + 1 + self._offset]
    end,

    OnMousePressed = function(self, code)
        if code ~= MOUSE_LEFT then return end
        local _, y = self:LocalCursorPos()
        local row = self:_RowAt(y)
        if row then self:SetValue(row.id) end
    end,

    OnMouseWheeled = function(self, delta)
        if self:_MaxOffset() == 0 then return end
        self._offset = clamp(self._offset - delta, 0, self:_MaxOffset())
        return true
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        return 260, self:_RowHeight() * (1 + math.min(#self._rows, 6))
    end,

    Paint = function(self, w, h)
        local rowH = self:_RowHeight()
        local pad = Theme.Number("padding")
        local rects = self:_ColumnRects(w)
        if not Theme.Paint("TableBackground", self, w, h, {}) then Draw.Box(0, 0, w, h, "surface", "border") end
        -- the header: a button of the skin for each column, or one bar
        local colors, anyNative = {}, false
        for i = 1, #self._columns do
            local drawn, native = Theme.Paint("TableHeader", self, rects[i].w, rowH, {}, rects[i].x, 0)
            if drawn then anyNative, colors[i] = true, native or "surfaceText" end
        end
        if not anyNative then draw.RoundedBox(0, 1, 1, w - 2, rowH - 1, Theme.Color("surfaceAlt")) end
        for i, column in ipairs(self._columns) do
            Draw.Text(column.title, "fontSmall", rects[i].x + pad, rowH / 2, colors[i] or "text", TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
        local _, my = self:LocalCursorPos()
        local hovered = self:IsHovered() and self:_RowAt(my)
        local y = rowH
        for index = self._offset + 1, #self._rows do
            if y + rowH > h then break end
            local row = self._rows[index]
            local selected = row.id == self._value
            local drawn, native = Theme.Paint("TableRow", self, w - 2, rowH, { selected = selected, hovered = hovered == row, alt = index % 2 == 0 }, 1, y)
            if not drawn then
                if selected then draw.RoundedBox(0, 1, y, w - 2, rowH, Theme.Color("accent"))
                elseif hovered == row then draw.RoundedBox(0, 1, y, w - 2, rowH, Theme.Color("hover")) end
            end
            local color = native or (selected and "accentText" or "surfaceText")
            for i, column in ipairs(self._columns) do
                Draw.Text(tostring(row[column.id] == nil and "" or row[column.id]), "fontBody", rects[i].x + pad, y + rowH / 2,
                    color, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            end
            y = y + rowH
        end
    end,
})
