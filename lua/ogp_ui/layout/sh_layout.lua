-- Layouts: how a container places its children. A layout takes the size of the container and a list of items
-- ({ w, h, flex, visible }, in pixels) and returns one rect per item. Pure calculation, so it can be used and tested
-- without any panel.
--
-- Built in:
--   stack  one after the other.  direction = "vertical" (default) or "horizontal", gap, padding,
--          align = "stretch" (default) | "start" | "center" | "end" (across), justify = "start" | "center" | "end" (along,
--          when no item has flex). An item with flex = n takes its share of the free room.
--   grid   columns of the same width.  columns (default 2), gap, padding, rowHeight (for items without a height).
--   fill   every item takes the whole area (padding applies).
-- An addon can add its own with Layouts.Register.

OGP.UI = OGP.UI or {}
OGP.UI.Layouts = OGP.UI.Layouts or {}
local Layouts = OGP.UI.Layouts

Layouts._defs = Layouts._defs or {}

-- Adds a layout:
--   Layouts.Register("name", {
--       arrange = function(w, h, items, opts) return rects end,   -- one { x, y, w, h } per item
--       measure = function(items, opts) return w, h end,           -- the size it would like
--   })
function Layouts.Register(name, def)
    if type(name) ~= "string" or not string.match(name, "^[a-z][a-z0-9_]*$") then
        error("OGP.UI.Layouts.Register: invalid layout name '" .. tostring(name) .. "'", 2)
    end
    if type(def) ~= "table" or type(def.arrange) ~= "function" or type(def.measure) ~= "function" then
        error("OGP.UI.Layouts.Register('" .. name .. "'): give 'arrange' and 'measure' functions", 2)
    end
    Layouts._defs[name] = def
end

function Layouts.Exists(name) return Layouts._defs[name] ~= nil end

function Layouts.Names()
    local names = {}
    for name in pairs(Layouts._defs) do names[#names + 1] = name end
    table.sort(names)
    return names
end

local function get(name)
    local def = Layouts._defs[name]
    if not def then error("unknown layout '" .. tostring(name) .. "' (layouts: " .. table.concat(Layouts.Names(), ", ") .. ")", 3) end
    return def
end

-- Errors if the layout does not exist.
function Layouts.Check(name) get(name) end

-- One rect per item. An item that is not visible gets { x = 0, y = 0, w = 0, h = 0, hidden = true }.
function Layouts.Arrange(name, w, h, items, opts)
    return get(name).arrange(w, h, items, opts or {})
end

-- The size a layout would like for these items.
function Layouts.Measure(name, items, opts)
    return get(name).measure(items, opts or {})
end

local function visibleItems(items)
    local list = {}
    for i, item in ipairs(items) do
        if item.visible ~= false then list[#list + 1] = { index = i, item = item } end
    end
    return list
end

local HIDDEN = function() return { x = 0, y = 0, w = 0, h = 0, hidden = true } end

-- stack ------------------------------------------------------------------------------------------------------------

Layouts.Register("stack", {
    arrange = function(w, h, items, opts)
        local vertical = opts.direction ~= "horizontal"
        local padding, gap = opts.padding or 0, opts.gap or 0
        local align, justify = opts.align or "stretch", opts.justify or "start"
        local innerW, innerH = w - 2 * padding, h - 2 * padding
        local mainSpace, crossSpace = vertical and innerH or innerW, vertical and innerW or innerH

        local list = visibleItems(items)
        local fixed, flexTotal = 0, 0
        for _, entry in ipairs(list) do
            local flex = entry.item.flex or 0
            if flex > 0 then flexTotal = flexTotal + flex else fixed = fixed + (vertical and entry.item.h or entry.item.w) end
        end
        local free = mainSpace - fixed - gap * math.max(#list - 1, 0)

        local sizes, used, lastFlex = {}, 0, nil
        for i, entry in ipairs(list) do
            local flex = entry.item.flex or 0
            if flex > 0 then
                sizes[i] = math.max(0, math.floor(free * flex / flexTotal))
                used = used + sizes[i]
                lastFlex = i
            else
                sizes[i] = vertical and entry.item.h or entry.item.w
            end
        end
        if lastFlex and free > used then sizes[lastFlex] = sizes[lastFlex] + (free - used) end -- the rounding goes to the last

        local offset = 0
        if flexTotal == 0 and free > 0 then
            if justify == "center" then offset = math.floor(free / 2) elseif justify == "end" then offset = free end
        end

        local rects, cursor = {}, padding + offset
        for i, entry in ipairs(list) do
            local item = entry.item
            local main = sizes[i]
            local cross = vertical and item.w or item.h
            local crossPos = padding
            if align == "stretch" then
                cross = crossSpace
            elseif align == "center" then
                crossPos = padding + math.floor((crossSpace - cross) / 2)
            elseif align == "end" then
                crossPos = padding + crossSpace - cross
            end
            if vertical then
                rects[entry.index] = { x = crossPos, y = cursor, w = cross, h = main }
            else
                rects[entry.index] = { x = cursor, y = crossPos, w = main, h = cross }
            end
            cursor = cursor + main + gap
        end
        for i = 1, #items do rects[i] = rects[i] or HIDDEN() end
        return rects
    end,

    measure = function(items, opts)
        local vertical = opts.direction ~= "horizontal"
        local padding, gap = opts.padding or 0, opts.gap or 0
        local list = visibleItems(items)
        local main, cross = 0, 0
        for _, entry in ipairs(list) do
            main = main + (vertical and entry.item.h or entry.item.w)
            cross = math.max(cross, vertical and entry.item.w or entry.item.h)
        end
        main = main + gap * math.max(#list - 1, 0) + 2 * padding
        cross = cross + 2 * padding
        if vertical then return cross, main end
        return main, cross
    end,
})

-- grid -------------------------------------------------------------------------------------------------------------

Layouts.Register("grid", {
    arrange = function(w, _, items, opts)
        local columns = math.max(1, math.floor(opts.columns or 2))
        local padding, gap = opts.padding or 0, opts.gap or 0
        local cellW = math.max(0, math.floor((w - 2 * padding - gap * (columns - 1)) / columns))

        local list = visibleItems(items)
        local rects, y = {}, padding
        for first = 1, #list, columns do
            local rowH = 0
            for c = 0, columns - 1 do
                local entry = list[first + c]
                if entry then rowH = math.max(rowH, entry.item.h or opts.rowHeight or 0) end
            end
            for c = 0, columns - 1 do
                local entry = list[first + c]
                if entry then
                    rects[entry.index] = { x = padding + c * (cellW + gap), y = y, w = cellW, h = entry.item.h or opts.rowHeight or rowH }
                end
            end
            y = y + rowH + gap
        end
        for i = 1, #items do rects[i] = rects[i] or HIDDEN() end
        return rects
    end,

    measure = function(items, opts)
        local columns = math.max(1, math.floor(opts.columns or 2))
        local padding, gap = opts.padding or 0, opts.gap or 0
        local list = visibleItems(items)
        local cellW, height = 0, 2 * padding
        for first = 1, #list, columns do
            local rowH = 0
            for c = 0, columns - 1 do
                local entry = list[first + c]
                if entry then
                    rowH = math.max(rowH, entry.item.h or opts.rowHeight or 0)
                    cellW = math.max(cellW, entry.item.w or 0)
                end
            end
            height = height + rowH + (first + columns <= #list and gap or 0)
        end
        return 2 * padding + cellW * columns + gap * (columns - 1), height
    end,
})

-- flow -------------------------------------------------------------------------------------------------------------

-- Children one after the other from the left, on a new line when the next one does not fit (tags, small icons). Nothing is stretched. A child
-- wider than the line has the line. `maxWidth` (an option) is the width it would like when it measures itself.
local function flowRows(items, width, gap, rowGap)
    local list = visibleItems(items)
    local rows, row, x = {}, { h = 0, w = 0, entries = {} }, 0
    for _, entry in ipairs(list) do
        local w = math.min(entry.item.w, width)
        if x > 0 and x + w > width then
            rows[#rows + 1] = row
            row, x = { h = 0, w = 0, entries = {} }, 0
        end
        row.entries[#row.entries + 1] = { index = entry.index, x = x, w = w, h = entry.item.h }
        row.h = math.max(row.h, entry.item.h)
        x = x + w + gap
        row.w = x - gap
    end
    if #row.entries > 0 then rows[#rows + 1] = row end
    return rows
end

Layouts.Register("flow", {
    arrange = function(w, _, items, opts)
        local padding, gap = opts.padding or 0, opts.gap or 0
        local rowGap = opts.rowGap or gap
        local rects, y = {}, padding
        for _, row in ipairs(flowRows(items, math.max(1, w - 2 * padding), gap, rowGap)) do
            for _, e in ipairs(row.entries) do rects[e.index] = { x = padding + e.x, y = y + math.floor((row.h - e.h) / 2), w = e.w, h = e.h } end
            y = y + row.h + rowGap
        end
        for i = 1, #items do rects[i] = rects[i] or HIDDEN() end
        return rects
    end,

    measure = function(items, opts)
        local padding, gap = opts.padding or 0, opts.gap or 0
        local rowGap = opts.rowGap or gap
        local rows = flowRows(items, math.max(1, (opts.maxWidth or 1e9) - 2 * padding), gap, rowGap)
        local widest, height = 0, 0
        for _, row in ipairs(rows) do
            widest = math.max(widest, row.w)
            height = height + row.h
        end
        return widest + 2 * padding, height + rowGap * math.max(#rows - 1, 0) + 2 * padding
    end,
})

-- fill -------------------------------------------------------------------------------------------------------------

Layouts.Register("fill", {
    arrange = function(w, h, items, opts)
        local padding = opts.padding or 0
        local rects = {}
        for i, item in ipairs(items) do
            rects[i] = item.visible == false and HIDDEN() or { x = padding, y = padding, w = math.max(0, w - 2 * padding), h = math.max(0, h - 2 * padding) }
        end
        return rects
    end,

    measure = function(items, opts)
        local padding, w, h = opts.padding or 0, 0, 0
        for _, entry in ipairs(visibleItems(items)) do
            w, h = math.max(w, entry.item.w or 0), math.max(h, entry.item.h or 0)
        end
        return w + 2 * padding, h + 2 * padding
    end,
})
