-- Rich tooltips: a small rectangle near the cursor that tells about what the mouse is over. It is made of components, so anything can be
-- in it: a model, a title, a paragraph, tags, and whatever else an addon puts in.
--
--   OGP.UI.Tooltips.Show(owner, {
--       key = "item 12",                                  -- the same key again: nothing is rebuilt, the tooltip only follows the mouse
--       model = "models/props_c17/oildrum001.mdl",        -- shown on the left, turning
--       title = "Barrel", subtitle = "Props",             -- the title is next to the model
--       description = "A barrel.\nSecond line.",          -- under them, wrapped to the width
--       tags = { "Heavy", { "Edible", "success" }, { "Illegal", "danger" } },    -- small pills: text, or { text, style }
--       extra = function(content) OGP.UI.Create("Progress", content, { Value = 0.5 }) end,   -- any component under all that
--   })
--   OGP.UI.Tooltips.Hide(owner)
--
-- This file also brings the components it is made of: Paragraph (wrapped text), Tag (a small pill) and the layout "flow" (see layouts)
-- puts tags one after the other, on a new line when the line is full.

local UI = OGP.UI
local Theme, Components, Draw = UI.Theme, UI.Components, UI.Draw

local function scale() return math.max(0.75, math.min(3, ScrH() / 1080)) end

-- Wrapped text ---------------------------------------------------------------------------------------------------------------------

local function letters(word)
    local list = {}
    for letter in string.gmatch(word, "[%z\1-\127\194-\244][\128-\191]*") do list[#list + 1] = letter end
    return list
end

-- The lines of a text in a font token, none wider than `maxWidth` (a word longer than a line is cut between two letters), a line break in
-- the text is kept. With `maxLines` the last line is cut with "...". Returns the lines and the width of the widest.
function Draw.Wrap(text, font, maxWidth, maxLines)
    text = string.gsub(tostring(text or ""), "\r", "")
    maxWidth = math.max(1, maxWidth or 1)
    local lines, widest = {}, 0
    if text == "" then return lines, 0 end
    local function width(t) return (Draw.TextSize(t, font)) end
    local function push(line)
        lines[#lines + 1] = line
        widest = math.max(widest, width(line))
    end
    for paragraph in string.gmatch(text .. "\n", "(.-)\n") do
        paragraph = string.gsub(paragraph, "%c", " ")
        local current = ""
        for word in string.gmatch(paragraph, "%S+") do
            local candidate = current == "" and word or (current .. " " .. word)
            if width(candidate) <= maxWidth then
                current = candidate
            else
                if current ~= "" then push(current) current = "" end
                if width(word) <= maxWidth then
                    current = word
                else
                    for _, letter in ipairs(letters(word)) do
                        if current == "" or width(current .. letter) <= maxWidth then current = current .. letter else push(current) current = letter end
                    end
                end
            end
        end
        push(current)
    end
    if maxLines and #lines > maxLines then
        for i = #lines, maxLines + 1, -1 do lines[i] = nil end
        local last = letters(lines[maxLines])
        while #last > 0 and width(table.concat(last) .. "...") > maxWidth do last[#last] = nil end
        lines[maxLines] = table.concat(last) .. "..."
        widest = 0
        for _, line in ipairs(lines) do widest = math.max(widest, width(line)) end
    end
    return lines, widest
end

Components.Register("Paragraph", {
    Init = function(self)
        self._text, self._font, self._color = "", "fontBody", "text"
        self:SetMouseInputEnabled(false)
    end,

    SetText = function(self, text) self._text = tostring(text or ""); self._cache = nil; self:InvalidateLayout() end,
    GetText = function(self) return self._text end,
    SetFontToken = function(self, token) self._font = token; self._cache = nil; self:InvalidateLayout() end,
    SetColorToken = function(self, token) self._color = token end,
    -- The text by what it is ("caption", "heading"...): see OGP.UI.TextTypes.
    SetType = function(self, name)
        local def = UI.TextTypes.Get(name)
        if not def then error("Paragraph: unknown text type '" .. tostring(name) .. "' (" .. table.concat(UI.TextTypes.Names(), ", ") .. ")", 2) end
        self._font, self._color, self._cache = def.font, def.color, nil
        self:InvalidateLayout()
    end,
    -- The width it would like (it wraps there when it measures itself), and how many lines at most.
    SetMaxWidth = function(self, width) self._maxWidth = width; self._cache = nil; self:InvalidateLayout() end,
    SetMaxLines = function(self, lines) self._maxLines = lines; self._cache = nil; self:InvalidateLayout() end,

    _Lines = function(self, width)
        local cache = self._cache
        if not cache or cache.width ~= width then
            local lines, widest = Draw.Wrap(self._text, self._font, width, self._maxLines)
            local _, lineH = Draw.TextSize("Ag", self._font)
            cache = { width = width, lines = lines, widest = widest, lineH = lineH + 2 }
            self._cache = cache
        end
        return cache
    end,

    OnThemeChanged = function(self) self._cache = nil; self:InvalidateLayout(true) end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local cache = self:_Lines(self._maxWidth or 320)
        return cache.widest, #cache.lines * cache.lineH
    end,

    Paint = function(self, w)
        local cache = self:_Lines(math.max(1, w))
        local color = Draw.GroundColor(self, self._color)
        for i, line in ipairs(cache.lines) do Draw.Text(line, self._font, 0, (i - 1) * cache.lineH, color, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP) end
    end,
})

-- A tag: a small pill with a word (a kind of food, "Illegal", "Heavy"). The style is a role of the theme: default, accent, success,
-- warning, danger.
local STYLE_ROLE = { default = "textMuted", accent = "accent", success = "success", warning = "warning", danger = "danger" }

Components.Register("Tag", {
    Init = function(self)
        self._text, self._style = "", "default"
        self:SetMouseInputEnabled(false)
    end,
    SetText = function(self, text) self._text = tostring(text or ""); self:InvalidateLayout() end,
    GetText = function(self) return self._text end,
    SetStyle = function(self, style)
        if not STYLE_ROLE[style] then error("Tag: unknown style '" .. tostring(style) .. "' (default, accent, success, warning, danger)", 2) end
        self._style = style
    end,
    GetStyle = function(self) return self._style end,
    OnThemeChanged = function(self) self:InvalidateLayout(true) end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local w, h = Draw.TextSize(self._text, "fontSmall")
        return w + 12, h + 4
    end,

    -- Square, filled with a faint tint of its role, the word in the role's color: a label on a crate, not a button.
    Paint = function(self, w, h)
        local role = STYLE_ROLE[self._style]
        local color = Draw.Color(Draw.GroundColor(self, role))
        local tint = Color(color.r, color.g, color.b, 38)
        Draw.Box(0, 0, w, h, tint, nil, 2)
        surface.SetDrawColor(color.r, color.g, color.b, 200)
        surface.DrawRect(0, 0, 2, h)
        Draw.Text(string.upper(self._text), "fontSmall", w / 2 + 1, h / 2, self._style == "default" and Draw.GroundColor(self, "text") or color, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end,
})

-- A line of a table of figures: the name on the left, the value on the right, a faint line under (Hunger ........ +20).
Components.Register("Stat", {
    Init = function(self)
        self._label, self._value, self._style = "", "", "default"
        self:SetMouseInputEnabled(false)
    end,
    SetLabel = function(self, text) self._label = tostring(text or ""); self:InvalidateLayout() end,
    SetValue = function(self, text) self._value = tostring(text or ""); self:InvalidateLayout() end,
    GetLabel = function(self) return self._label end,
    GetValue = function(self) return self._value end,
    SetStyle = function(self, style)
        if not STYLE_ROLE[style] then error("Stat: unknown style '" .. tostring(style) .. "' (default, accent, success, warning, danger)", 2) end
        self._style = style
    end,
    OnThemeChanged = function(self) self:InvalidateLayout(true) end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local lw, lh = Draw.TextSize(self._label, "fontSmall")
        local vw = Draw.TextSize(self._value, "fontBody")
        return lw + vw + 24, math.max(lh, 14) + 4
    end,

    Paint = function(self, w, h)
        local line = Draw.Color(Draw.GroundColor(self, "textMuted"))
        surface.SetDrawColor(line.r, line.g, line.b, 40)
        surface.DrawRect(0, h - 1, w, 1)
        local valueRole = self._style == "default" and "text" or STYLE_ROLE[self._style]
        local vw = Draw.TextSize(self._value, "fontBody")
        Draw.Text(self._value, "fontBody", w, h / 2, Draw.GroundColor(self, valueRole), TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
        -- the name gives way to the value if the line is short
        local room = math.max(0, w - vw - 12)
        local shown = letters(self._label)
        while #shown > 1 and Draw.TextSize(table.concat(shown), "fontSmall") > room do shown[#shown] = nil end
        local label = table.concat(shown)
        Draw.Text(label, "fontSmall", 0, h / 2, Draw.GroundColor(self, "textMuted"), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end,
})

-- The tooltip ------------------------------------------------------------------------------------------------------------------------

local Tooltips = {}
UI.Tooltips = Tooltips

local DELAY = 0.12 -- seconds the mouse stays before the tooltip shows

Components.Register("Tooltip", {
    base = "Panel",

    Init = function(self)
        self:SetLayout("stack", { gap = 0, padding = 0 })
        self:SetMouseInputEnabled(false)
        self:SetKeyboardInputEnabled(false)
        if self.SetDrawOnTop then self:SetDrawOnTop(true) end
    end,

    -- The role (accent, danger, success, warning...) of the colored edge: what the thing is.
    SetAccent = function(self, role) self._accent = role end,

    -- A dark plate with a thin frame and a line of color along the top, the way a game draws the card of an item.
    Paint = function(self, w, h)
        Draw.Box(0, 0, w, h, "surface", "border", 2)
        local role = STYLE_ROLE[self._accent or "accent"] or "accent"
        local c = Draw.Color(Draw.GroundColor(self, role == "textMuted" and "accent" or role))
        surface.SetDrawColor(c.r, c.g, c.b, 255)
        surface.DrawRect(1, 1, math.max(0, w - 2), 3)
    end,
})

local panel, current, shownAt = nil, nil, 0

local function ensure()
    if not IsValid(panel) then
        panel = UI.Create("Tooltip", nil, {})
        panel:SetVisible(false)
        panel:SetZPos(32767)
    end
    return panel
end

local function build(tip, spec)
    local s = scale()
    local width = math.floor((spec.width or 300) * s)
    tip:Clear()
    local pad = math.floor(8 * s)
    local inner = width - 2 * pad -- the padding on both sides
    tip:SetAccent(spec.accent)

    -- the head: a plate a little lighter than the card, with the model and the name beside it
    local modelSize = spec.model and math.floor(56 * s) or 0
    if spec.title or spec.subtitle or spec.model then
        local head = UI.Create("Panel", tip, { Layout = { "stack", { direction = "horizontal", gap = pad, padding = pad, align = "center" } } })
        head:SetBackground("surfaceAlt")
        if spec.model then UI.Create("Model", head, { Model = spec.model, PreferredSize = { modelSize, modelSize }, Spin = 25 }) end
        local titles = UI.Create("Panel", head, { Layout = { "stack", { gap = 2, align = "start", justify = "center" } } })
        local room = inner - (modelSize > 0 and (modelSize + pad) or 0)
        if spec.title then UI.Create("Paragraph", titles, { Text = spec.title, Type = "heading", MaxWidth = room, MaxLines = 2 }) end
        if spec.subtitle then UI.Create("Paragraph", titles, { Text = spec.subtitle, Type = "caption", MaxWidth = room, MaxLines = 1 }) end
        titles:SetFlex(1)
    end

    -- the body: the description, then the figures, then the tags
    local hasBody = (spec.description and spec.description ~= "") or (spec.stats and #spec.stats > 0) or (spec.tags and #spec.tags > 0) or spec.extra
    if hasBody then
        local body = UI.Create("Panel", tip, { Layout = { "stack", { gap = math.floor(5 * s), padding = pad } } })
        if spec.description and spec.description ~= "" then
            UI.Create("Paragraph", body, { Text = spec.description, Type = "muted", MaxWidth = inner, MaxLines = spec.maxLines or 8 })
        end
        for _, stat in ipairs(spec.stats or {}) do
            UI.Create("Stat", body, { Label = stat[1] or stat.label, Value = stat[2] or stat.value, Style = stat[3] or stat.style or "default" })
        end
        if spec.tags and #spec.tags > 0 then
            local row = UI.Create("Panel", body, { Layout = { "flow", { gap = 4, rowGap = 4, maxWidth = inner } } })
            for _, tag in ipairs(spec.tags) do
                local text, style = tag, "default"
                if type(tag) == "table" then text, style = tag[1] or tag.text, tag[2] or tag.style or "default" end
                if not STYLE_ROLE[style] then style = "default" end
                UI.Create("Tag", row, { Text = text, Style = style })
            end
        end
        if spec.extra then
            local ok, err = pcall(spec.extra, body)
            if not ok then ErrorNoHalt("[OGP UI] a tooltip's extra content failed: " .. tostring(err) .. "\n") end
        end
    end

    -- the foot: what the keys do, small, on the darkest plate
    if spec.hints and #spec.hints > 0 then
        local foot = UI.Create("Panel", tip, { Layout = { "stack", { gap = 1, padding = math.floor(5 * s) } } })
        foot:SetBackground("background")
        for _, hint in ipairs(spec.hints) do UI.Create("Paragraph", foot, { Text = hint, Type = "caption", MaxWidth = inner, MaxLines = 1 }) end
    end

    -- the size the content wants, no wider than the width and no narrower than a card
    local w, h = tip:GetPreferredSize()
    tip:SetSize(math.min(math.max(w, math.floor(170 * s)), width), math.max(h, 1))
    tip:InvalidateLayout(true)
end

-- Beside the thing it tells about (`spec.anchor`, a rectangle on the screen): on its right, or on its left when there is no room, level
-- with its top; else near the cursor. Always wholly on the screen.
local function place(tip, anchor)
    local w, h = tip:GetSize()
    local sw, sh = ScrW(), ScrH()
    local s = scale()
    local px, py
    if anchor then
        px, py = anchor.x + anchor.w + math.floor(8 * s), anchor.y
        if px + w > sw then px = anchor.x - w - math.floor(8 * s) end
    else
        local x, y = input.GetCursorPos()
        px, py = x + math.floor(18 * s), y + math.floor(22 * s)
        if px + w > sw then px = x - w - math.floor(10 * s) end
    end
    if py + h > sh then py = sh - h - 4 end
    tip:SetPos(math.max(0, math.min(px, sw - w)), math.max(0, math.min(py, sh - h)))
end

local function ownerGone(owner)
    if type(owner) ~= "table" and type(owner) ~= "userdata" then return false end
    if owner.IsValid and not owner:IsValid() then return true end
    if owner.IsVisible and not owner:IsVisible() then return true end
    return false
end

-- Shows the tooltip for `owner` (a panel or any table that names who asks). Called again with the same `spec.key` it does not rebuild.
function Tooltips.Show(owner, spec)
    if type(spec) ~= "table" then return end
    local tip = ensure()
    local key = spec.key
    if not current or current.owner ~= owner or key == nil or current.key ~= key then
        build(tip, spec)
        current = { owner = owner, key = key, anchor = spec.anchor }
        shownAt = SysTime()
        tip:SetVisible(false)
    end
    current.anchor = spec.anchor
    current.seen = SysTime()
end

function Tooltips.Hide(owner)
    if current and (owner == nil or current.owner == owner) then
        current = nil
        if IsValid(panel) then panel:SetVisible(false) end
    end
end

-- Is the tooltip of `owner` with this key the one that is up? (So a caller can skip making the description again.)
function Tooltips.Showing(owner, key)
    return current ~= nil and current.owner == owner and key ~= nil and current.key == key
end

function Tooltips.IsShown() return current ~= nil and IsValid(panel) and panel:IsVisible() end
function Tooltips.Panel() return panel end

-- The tooltip follows the mouse, shows after a short moment, and goes if whoever asked for it is gone.
hook.Add("Think", "OGPUI.Tooltips", function()
    if not current then return end
    if not IsValid(panel) or ownerGone(current.owner) then Tooltips.Hide() return end
    if not panel:IsVisible() and SysTime() - shownAt >= DELAY then
        panel:SetVisible(true)
        panel:MoveToFront()
    end
    if panel:IsVisible() then place(panel, current.anchor) end
end)

hook.Add("OGPUI.ThemeChanged", "OGPUI.Tooltips", function() Tooltips.Hide() end)
