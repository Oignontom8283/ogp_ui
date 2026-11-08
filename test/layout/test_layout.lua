return function(T, Mock, root, coreRoot)
    local function L()
        local world = Mock.NewWorld(coreRoot)
        world:AddAddon(root, "ogp_ui")
        local server = world:NewServer()
        server:Boot()
        return server.env.OGP.UI.Layouts
    end

    local function item(w, h, flex, visible) return { w = w, h = h, flex = flex, visible = visible } end
    local function line(rect) return rect.x .. "," .. rect.y .. "," .. rect.w .. "," .. rect.h end
    local function lines(rects)
        local out = {}
        for i, rect in ipairs(rects) do out[i] = line(rect) end
        return table.concat(out, " | ")
    end

    T.test("a vertical stack puts items one under the other and stretches their width", function()
        local Layouts = L()
        local rects = Layouts.Arrange("stack", 200, 300, { item(50, 20), item(80, 30) }, {})
        T.eq(lines(rects), "0,0,200,20 | 0,20,200,30")
    end)

    T.test("gap and padding", function()
        local Layouts = L()
        local rects = Layouts.Arrange("stack", 200, 300, { item(50, 20), item(80, 30) }, { gap = 5, padding = 10 })
        T.eq(lines(rects), "10,10,180,20 | 10,35,180,30")
    end)

    T.test("a horizontal stack", function()
        local Layouts = L()
        local rects = Layouts.Arrange("stack", 300, 100, { item(50, 20), item(80, 30) }, { direction = "horizontal", gap = 4 })
        T.eq(lines(rects), "0,0,50,100 | 54,0,80,100")
    end)

    T.test("alignment across the stack", function()
        local Layouts = L()
        local items = { item(50, 20), item(80, 30) }
        T.eq(lines(Layouts.Arrange("stack", 200, 300, items, { align = "start" })), "0,0,50,20 | 0,20,80,30")
        T.eq(lines(Layouts.Arrange("stack", 200, 300, items, { align = "center" })), "75,0,50,20 | 60,20,80,30")
        T.eq(lines(Layouts.Arrange("stack", 200, 300, items, { align = "end" })), "150,0,50,20 | 120,20,80,30")
    end)

    T.test("justify along the stack when nothing is flexible", function()
        local Layouts = L()
        local items = { item(50, 20), item(50, 20) }
        T.eq(lines(Layouts.Arrange("stack", 100, 100, items, { align = "start", justify = "center" })), "0,30,50,20 | 0,50,50,20")
        T.eq(lines(Layouts.Arrange("stack", 100, 100, items, { align = "start", justify = "end" })), "0,60,50,20 | 0,80,50,20")
    end)

    T.test("flexible items share the free room by weight, the rest goes to the last", function()
        local Layouts = L()
        local rects = Layouts.Arrange("stack", 100, 200, { item(50, 20), item(50, 0, 1), item(50, 0, 2) }, { gap = 10 })
        -- free = 200 - 20 - 20 = 160: 53 for weight 1, 106 for weight 2, and the 1 left over goes to the last
        T.eq(lines(rects), "0,0,100,20 | 0,30,100,53 | 0,93,100,107")
        local sum = rects[2].h + rects[3].h
        T.eq(sum, 160)
    end)

    T.test("flexible items with no room left get nothing, not a negative size", function()
        local Layouts = L()
        local rects = Layouts.Arrange("stack", 100, 30, { item(50, 40), item(50, 0, 1) }, {})
        T.eq(rects[2].h, 0)
    end)

    T.test("hidden items take no room and are marked", function()
        local Layouts = L()
        local rects = Layouts.Arrange("stack", 100, 100, { item(50, 20), item(50, 30, 0, false), item(50, 10) }, { gap = 5 })
        T.eq(line(rects[1]), "0,0,100,20")
        T.eq(rects[2].hidden, true)
        T.eq(line(rects[3]), "0,25,100,10")
    end)

    T.test("measuring a stack", function()
        local Layouts = L()
        local w, h = Layouts.Measure("stack", { item(50, 20), item(80, 30) }, { gap = 5, padding = 10 })
        T.eq(w, 100)
        T.eq(h, 75)
        w, h = Layouts.Measure("stack", { item(50, 20), item(80, 30) }, { direction = "horizontal", gap = 5 })
        T.eq(w, 135)
        T.eq(h, 30)
        w, h = Layouts.Measure("stack", {}, { padding = 3 })
        T.eq(w, 6)
        T.eq(h, 6)
        w, h = Layouts.Measure("stack", { item(10, 10, 0, false) }, {})
        T.eq(h, 0, "hidden items do not count")
    end)

    T.test("a grid has columns of the same width and rows as tall as their tallest item", function()
        local Layouts = L()
        local items = { item(10, 20), item(10, 30), item(10, 10), item(10, 10), item(10, 40) }
        local rects = Layouts.Arrange("grid", 210, 500, items, { columns = 2, gap = 10 })
        T.eq(lines(rects), "0,0,100,20 | 110,0,100,30 | 0,40,100,10 | 110,40,100,10 | 0,60,100,40")
    end)

    T.test("a grid with three columns, padding and a row height for items without one", function()
        local Layouts = L()
        local items = { item(10, nil), item(10, nil), item(10, nil), item(10, nil) }
        local rects = Layouts.Arrange("grid", 320, 500, items, { columns = 3, padding = 10, gap = 10, rowHeight = 24 })
        T.eq(lines(rects), "10,10,93,24 | 113,10,93,24 | 216,10,93,24 | 10,44,93,24")
    end)

    T.test("a grid skips hidden items", function()
        local Layouts = L()
        local rects = Layouts.Arrange("grid", 200, 500, { item(10, 20), item(10, 20, 0, false), item(10, 20) }, { columns = 2 })
        T.eq(line(rects[1]), "0,0,100,20")
        T.eq(rects[2].hidden, true)
        T.eq(line(rects[3]), "100,0,100,20")
    end)

    T.test("measuring a grid", function()
        local Layouts = L()
        local w, h = Layouts.Measure("grid", { item(40, 20), item(60, 30), item(10, 10) }, { columns = 2, gap = 4, padding = 2 })
        T.eq(w, 2 * 2 + 60 * 2 + 4)
        T.eq(h, 2 * 2 + 30 + 4 + 10)
    end)

    T.test("fill gives every item the whole padded area", function()
        local Layouts = L()
        local rects = Layouts.Arrange("fill", 100, 80, { item(1, 1), item(5, 5), item(5, 5, 0, false) }, { padding = 10 })
        T.eq(lines({ rects[1], rects[2] }), "10,10,80,60 | 10,10,80,60")
        T.eq(rects[3].hidden, true)
        local w, h = Layouts.Measure("fill", { item(30, 10), item(20, 40) }, { padding = 5 })
        T.eq(w, 40)
        T.eq(h, 50)
    end)

    T.test("an addon can add a layout", function()
        local Layouts = L()
        Layouts.Register("diagonal", {
            arrange = function(_, _, items)
                local rects = {}
                for i, it in ipairs(items) do rects[i] = { x = (i - 1) * 10, y = (i - 1) * 10, w = it.w, h = it.h } end
                return rects
            end,
            measure = function(items) return #items * 10, #items * 10 end,
        })
        T.truthy(Layouts.Exists("diagonal"))
        T.eq(lines(Layouts.Arrange("diagonal", 100, 100, { item(5, 5), item(6, 6) })), "0,0,5,5 | 10,10,6,6")
        T.eq(select(1, Layouts.Measure("diagonal", { item(1, 1), item(1, 1) })), 20)
    end)

    T.test("layout names and definitions are checked", function()
        local Layouts = L()
        T.raises(function() Layouts.Arrange("nonsense", 1, 1, {}) end, "unknown layout 'nonsense'")
        T.raises(function() Layouts.Check("nonsense") end, "layouts: fill, flow, grid, stack")
        T.raises(function() Layouts.Register("Bad", {}) end, "invalid layout name")
        T.raises(function() Layouts.Register("ok", { arrange = function() end }) end, "arrange' and 'measure")
        T.eq(table.concat(Layouts.Names(), ","), "fill,flow,grid,stack")
    end)
end
