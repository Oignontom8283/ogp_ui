return function(T, Mock, root, coreRoot)
    local function setup()
        local world = Mock.NewWorld(coreRoot)
        world:AddAddon(root, "ogp_ui")
        local server = world:NewServer()
        server:Boot()
        local client = world:NewClient("alice")
        client:Boot()
        return world, client, client.env.OGP.UI, client.env
    end

    local function find(panel, componentName)
        local found = {}
        local function walk(p)
            if p.ComponentName == componentName then found[#found + 1] = p end
            for _, c in ipairs(p:GetChildren()) do walk(c) end
        end
        walk(panel)
        return found
    end

    -- Where the mouse is: a click on a panel at a place of it
    local function clickAt(client, panel, x, y)
        local sx, sy = panel:LocalToScreen(x, y)
        client:MoveMouse(sx, sy)
        panel:OnMousePressed(client.env.MOUSE_LEFT)
        if panel.OnMouseReleased then panel:OnMouseReleased(client.env.MOUSE_LEFT) end
    end

    -- Tabs ------------------------------------------------------------------------------------------------------------

    T.test("tabs show one page at a time, and the player picks the tab on the bar", function()
        local _, client, UI = setup()
        local tabs = UI.Create("Tabs", nil, { Size = { 400, 300 } })
        local first = tabs:AddTab("General")
        local second = tabs:AddTab("Keys")
        UI.Create("Label", first, { Text = "one" })
        UI.Create("Label", second, { Text = "two" })
        T.eq(tabs:GetTabCount(), 2)
        T.eq(tabs:GetSelected(), 1)
        T.truthy(first:IsVisible())
        T.falsy(second:IsVisible(), "the other pages wait")

        local changed
        tabs.OnChange = function(_, index) changed = index end
        local bar = UI.Theme.Number("controlHeight")
        local rects = tabs:_Rects()
        clickAt(client, tabs, rects[2].x + 5, bar / 2)
        T.eq(tabs:GetSelected(), 2)
        T.eq(changed, 2)
        T.falsy(first:IsVisible())
        T.truthy(second:IsVisible())

        clickAt(client, tabs, 5, bar + 40) -- on a page: not on the bar
        T.eq(tabs:GetSelected(), 2)
        tabs:SetSelected(1, true)
        T.eq(changed, 2, "silent does not call OnChange")
        T.eq(tabs:GetPage(1), first)
    end)

    T.test("the pages of tabs fill what is under the bar, and the size wanted is the biggest page", function()
        local _, _, UI = setup()
        local tabs = UI.Create("Tabs", nil, { Size = { 400, 300 } })
        local page = tabs:AddTab("A")
        UI.Create("Button", page, { Text = "x", PreferredSize = { 150, 40 } })
        tabs:AddTab("B")
        tabs:InvalidateLayout(true)
        local bar = UI.Theme.Number("controlHeight")
        local w, h = page:GetSize()
        T.eq(w, 400)
        T.eq(h, 300 - bar)
        local _, y = page:GetPos()
        T.eq(y, bar)
        local pw, ph = tabs:GetPreferredSize()
        T.truthy(pw >= 150)
        T.truthy(ph >= bar + 40)
    end)

    T.test("a tab chosen before the tabs exist is kept, and one that is too far is the last", function()
        local _, _, UI = setup()
        local tabs = UI.Create("Tabs", nil, { Size = { 100, 100 }, Selected = 2 })
        tabs:AddTab("A")
        local b = tabs:AddTab("B")
        T.truthy(b:IsVisible())
        tabs:SetSelected(9)
        T.eq(tabs:GetSelected(), 2)
        tabs:SetSelected(0)
        T.eq(tabs:GetSelected(), 1)
    end)

    -- The look of the themes -----------------------------------------------------------------------------------------------

    T.test("tabs take their sizes from the theme: the game's theme has a taller tab that is shown, and a page inside the frame", function()
        local _, client, UI = setup()
        local tabs = UI.Create("Tabs", nil, { Size = { 400, 300 } })
        tabs:AddTab("First")
        local page2 = tabs:AddTab("Second")
        tabs:InvalidateLayout(true)
        local _, plainY = tabs:GetPage(1):GetPos()
        T.eq(plainY, UI.Theme.Number("controlHeight"), "by default the page is right under the bar")

        tabs:SetTheme("gmod")
        tabs:InvalidateLayout(true)
        local x, y = tabs:GetPage(1):GetPos()
        T.eq(x, 8, "the page is 8 inside the frame")
        T.eq(y, 20 + 8, "the frame starts at 20 (28 minus 8) and the page 8 under it")
        local w, h = tabs:GetPage(1):GetSize()
        T.eq(w, 400 - 16)
        T.eq(h, 300 - 20 - 16)

        -- the tabs are 5 apart less than their width, the one that is shown is taller, the others are 20 high
        local rects = tabs:_Rects()
        local scoped = UI.Theme.Enter("gmod")
        local overlapping = tabs:_Rects()
        UI.Theme.Leave(scoped)
        T.truthy(overlapping[2].x < overlapping[1].x + overlapping[1].w, "neighbours overlap")
        T.eq(overlapping[1].x + overlapping[1].w - overlapping[2].x, 5)

        -- a click under the short tabs (below 20) on the first one lands on the page, not on the tab
        tabs:SetSelected(2, true)
        local sx, sy = tabs:LocalToScreen(overlapping[1].x + 10, 24)
        client:MoveMouse(sx, sy)
        tabs:OnMousePressed(client.env.MOUSE_LEFT)
        T.eq(tabs:GetSelected(), 2, "an inactive tab is 20 high: 24 is not on it")
        sx, sy = tabs:LocalToScreen(overlapping[1].x + 10, 10)
        client:MoveMouse(sx, sy)
        tabs:OnMousePressed(client.env.MOUSE_LEFT)
        T.eq(tabs:GetSelected(), 1)
        T.truthy(page2)
    end)

    T.test("every new component is drawn in every theme without an error, with or without the skin of the game", function()
        local _, client, UI = setup()
        local tabs = UI.Create("Tabs", nil, { Size = { 300, 200 } })
        UI.Create("Label", tabs:AddTab("A"), { Text = "x" })
        tabs:AddTab("B")
        local box = UI.Create("Collapsible", nil, { Text = "More", Size = { 200, 80 } })
        local radio = UI.Create("Radio", nil, { Options = { "a", "b" }, Value = "a", Size = { 100, 60 } })
        local tbl = UI.Create("Table", nil, { Size = { 240, 100 }, Columns = { { id = "n", title = "N" } }, Rows = { { id = 1, n = "One" }, { id = 2, n = "Two" } } })
        tbl:SetValue(1)
        local slot = UI.Create("ItemSlot", nil, { Size = { 60, 60 }, Group = "g" })
        slot:SetItem({ id = "x", name = "Item", count = 3 }, true)
        local model = UI.Create("Model", nil, { Model = "models/props_c17/oildrum001.mdl", Size = { 100, 100 } })
        for _, theme in ipairs(UI.Themes.List(true)) do
            UI.Theme.SetActive(theme.id)
            for _, panel in ipairs({ tabs, box, radio, tbl, slot, model }) do
                client:ClearDrawn()
                panel:Paint(panel:GetWide(), panel:GetTall())
                T.truthy(#client.drawn > 0, theme.id .. ": " .. panel.ComponentName .. " draws")
            end
        end
        T.eq(#UI.Theme.FailedPainters(), 0, "no painter of a theme failed")
        T.falsy(string.find(client:Text(), "failed", 1, true))
    end)

    -- Collapsible -----------------------------------------------------------------------------------------------------------

    T.test("a collapsible section opens and closes when its title is pressed, and takes the room of what it shows", function()
        local _, client, UI = setup()
        local box = UI.Create("Collapsible", nil, { Text = "Advanced", Size = { 300, 200 } })
        UI.Create("Label", box:GetContent(), { Text = "inside" })
        local _, openH = box:GetPreferredSize()
        local changes = {}
        box.OnChange = function(_, open) changes[#changes + 1] = open end
        T.truthy(box:IsOpen())
        clickAt(client, box, 20, 5)
        T.falsy(box:IsOpen())
        T.falsy(box:GetContent():IsVisible())
        local _, closedH = box:GetPreferredSize()
        T.eq(closedH, UI.Theme.Number("controlHeight"))
        T.truthy(closedH < openH)
        clickAt(client, box, 20, 5)
        T.truthy(box:IsOpen())
        T.eq(changes[1], false)
        T.eq(changes[2], true)
        clickAt(client, box, 20, 120) -- in the content: nothing
        T.truthy(box:IsOpen())
        box:SetOpen(false, true)
        T.eq(#changes, 2, "silent does not call OnChange")
    end)

    -- Radio -----------------------------------------------------------------------------------------------------------------

    T.test("radio buttons choose one option, by the row that is pressed", function()
        local _, client, UI = setup()
        local radio = UI.Create("Radio", nil, { Options = { "Easy", { id = "hard", label = "Hard" }, "Mad" }, Value = "Easy", Size = { 200, 100 } })
        local row = UI.Theme.Number("controlHeight")
        local got
        radio.OnChange = function(_, id) got = id end
        clickAt(client, radio, 10, row + 3)
        T.eq(radio:GetValue(), "hard")
        T.eq(got, "hard")
        clickAt(client, radio, 10, row * 2 + 3)
        T.eq(radio:GetValue(), "Mad")
        clickAt(client, radio, 10, row * 9)
        T.eq(radio:GetValue(), "Mad", "under the last row: nothing")
        radio:SetValue("Easy", true)
        T.eq(got, "Mad", "silent does not call OnChange")
        T.raises(function() radio:SetValue("nonsense") end, "not one of the options")
        local _, h = radio:GetPreferredSize()
        T.eq(h, row * 3)
    end)

    -- Table -----------------------------------------------------------------------------------------------------------------

    T.test("a table lists rows under columns, and the player picks a row", function()
        local _, client, UI = setup()
        local rows = {}
        for i = 1, 10 do rows[i] = { id = i, name = "Player " .. i, ping = i * 10 } end
        local tbl = UI.Create("Table", nil, { Size = { 300, 130 },
            Columns = { { id = "name", title = "Name", width = 2 }, { id = "ping", title = "Ping" } }, Rows = rows })
        local rowH = UI.Theme.Number("controlHeight")
        local got
        tbl.OnChange = function(_, id) got = id end

        clickAt(client, tbl, 10, 5) -- the title row
        T.eq(tbl:GetValue(), nil)
        clickAt(client, tbl, 10, rowH + 3)
        T.eq(got, 1)
        T.eq(tbl:GetValue(), 1)
        clickAt(client, tbl, 10, rowH * 3 + 3)
        T.eq(got, 3)

        local rects = tbl:_ColumnRects(300)
        T.eq(rects[1].w, 200, "a column of width 2 takes twice what one of width 1 takes")
        T.eq(rects[1].w + rects[2].w, 300)

        -- more rows than the room: the wheel scrolls
        local visible = math.floor((130 - rowH) / rowH)
        T.eq(tbl:_Visible(), visible)
        T.truthy(tbl:OnMouseWheeled(-1))
        clickAt(client, tbl, 10, rowH + 3)
        T.eq(got, 2, "the first row shown is now the second")
        for _ = 1, 20 do tbl:OnMouseWheeled(-1) end
        clickAt(client, tbl, 10, rowH + 3)
        T.eq(got, 10 - visible + 1, "the end of the list")
    end)

    T.test("the rows of a table can be replaced, and a row that is gone is not selected any more", function()
        local _, _, UI = setup()
        local tbl = UI.Create("Table", nil, { Size = { 300, 130 }, Columns = { { id = "name" } }, Rows = { { id = "a", name = "A" }, { id = "b", name = "B" } } })
        tbl:SetValue("b")
        tbl:SetRows({ { id = "a", name = "A" } })
        T.eq(tbl:GetValue(), nil)
        tbl:SetValue("a")
        tbl:SetValue("zzz")
        T.eq(tbl:GetValue(), nil, "an id that is not a row chooses none")
        local called = false
        tbl.OnChange = function() called = true end
        tbl:SetValue("a", true)
        T.falsy(called)
    end)

    -- Model -----------------------------------------------------------------------------------------------------------------

    T.test("a model is shown in a frame, with the camera where the whole model is in view, turning slowly", function()
        local _, client, UI = setup()
        local model = UI.Create("Model", nil, { Model = "models/props_c17/oildrum001.mdl", Size = { 160, 160 }, Spin = 90 })
        T.eq(model:GetModel(), "models/props_c17/oildrum001.mdl")
        local look, cam = model:GetLookAt(), model:GetCamPos()
        T.eq(look.z, 30, "it looks at the middle of the model")
        T.truthy(cam.x > look.x and cam.z >= look.z, "and stands back from it")

        -- a tall thin frame is filled by the width of the model, a wide one by its height: the camera is nearer in the first
        model:SetSize(100, 400)
        model:Paint(100, 400)
        local tall = model:GetCamPos().x - model:GetLookAt().x
        model:SetSize(400, 100)
        model:Paint(400, 100)
        local wide = model:GetCamPos().x - model:GetLookAt().x
        T.truthy(tall < wide, "nearer for a tall frame than for a wide one")
        model:SetSize(160, 160)
        model:Paint(160, 160)

        client:ClearDrawn()
        model:Paint(160, 160)
        local drew
        for _, entry in ipairs(client.drawn) do if entry[1] == "model" then drew = entry[2] end end
        T.eq(drew, "models/props_c17/oildrum001.mdl", "the model is drawn")
        T.eq(model:GetSpin(), 90)
        client.env.SysTime = function() return 2 end
        model:Paint(160, 160)
        T.eq(model:GetEntity().angles.y, 180, "at 90 degrees a second, after 2 seconds")
        model:SetSpin(0)
        model:Paint(160, 160)
        T.eq(model:GetEntity().angles.y, 0, "without spin it stays still")
        T.falsy(model:IsMouseInputEnabled(), "it lets the mouse through")
    end)

    -- Items and drag and drop ---------------------------------------------------------------------------------------------

    local function slots(UI, group, count)
        local made = {}
        for i = 1, count do
            local slot = UI.Create("ItemSlot", nil, { Group = group, Size = { 56, 56 }, Pos = { (i - 1) * 100, 0 } })
            slot:SetVisible(true)
            made[i] = slot
        end
        return made
    end

    local function drag(client, from, to)
        client:MousePress(from)
        local x, y = to:LocalToScreen(to:GetWide() / 2, to:GetTall() / 2)
        client:MoveMouse(x, y)
        client:Frame(2) -- the game notices the drag, then the slot under the cursor
        local hovering = to._target
        client:MouseRelease()
        return hovering
    end

    T.test("an item is dragged from a slot to an empty one, which lights up while it is over it", function()
        local _, client, UI = setup()
        local a, b = unpack(slots(UI, "bag", 2))
        local item = { id = "medkit", name = "Medkit" }
        a:SetItem(item, true)
        local changes = {}
        a.OnChange = function(_, i) changes[#changes + 1] = "a:" .. tostring(i and i.id) end
        b.OnChange = function(_, i) changes[#changes + 1] = "b:" .. tostring(i and i.id) end
        local lit = drag(client, a, b)
        T.truthy(lit, "the slot under the cursor lit up")
        T.eq(a:GetItem(), nil)
        T.eq(b:GetItem(), item)
        T.falsy(b._target, "and does not stay lit")
        T.contains(table.concat(changes, ","), "a:nil")
        T.contains(table.concat(changes, ","), "b:medkit")
        T.eq(b:GetTooltip(), "Medkit")
        T.eq(a:GetTooltip(), nil)
        T.falsy(client.env.dragndrop.IsDragging(), "the drag is over")
    end)

    T.test("dropping on a slot that holds an item swaps the two", function()
        local _, client, UI = setup()
        local a, b = unpack(slots(UI, "bag", 2))
        local one, two = { id = "one", name = "One" }, { id = "two", name = "Two" }
        a:SetItem(one, true)
        b:SetItem(two, true)
        drag(client, a, b)
        T.eq(a:GetItem(), two)
        T.eq(b:GetItem(), one)
    end)

    T.test("a slot of another group does not take the item, and an empty slot cannot be dragged", function()
        local _, client, UI = setup()
        local a = slots(UI, "bag", 1)[1]
        local other = UI.Create("ItemSlot", nil, { Group = "equipment", Size = { 56, 56 }, Pos = { 100, 0 } })
        other:SetVisible(true)
        local item = { id = "medkit", name = "Medkit" }
        a:SetItem(item, true)
        drag(client, a, other)
        T.eq(a:GetItem(), item, "it did not move")
        T.eq(other:GetItem(), nil)

        local empty = slots(UI, "g2", 2)
        client:MousePress(empty[1])
        client:MoveMouse(300, 300)
        client:Frame(2)
        T.falsy(client.env.dragndrop.IsDragging(), "nothing to carry, so nothing is dragged")
        client:MouseRelease()
        T.eq(empty[2]:GetItem(), nil)
    end)

    T.test("a slot can refuse an item; the item stays where it was", function()
        local _, client, UI = setup()
        local a, b = unpack(slots(UI, "bag", 2))
        local item = { id = "pistol", name = "Pistol", kind = "weapon" }
        a:SetItem(item, true)
        b:SetAccept(function(i) return i.kind == "food" end)
        drag(client, a, b)
        T.eq(a:GetItem(), item)
        T.eq(b:GetItem(), nil)
        T.falsy(b._refuse, "and the red mark is gone")
        b:SetAccept(nil)
        drag(client, a, b)
        T.eq(b:GetItem(), item)
    end)

    T.test("an item let go over nothing stays in its slot", function()
        local _, client, UI = setup()
        local a = slots(UI, "bag", 1)[1]
        local item = { id = "x", name = "X" }
        a:SetItem(item, true)
        client:MousePress(a)
        client:MoveMouse(900, 900)
        client:Frame(2)
        client:MouseRelease()
        T.eq(a:GetItem(), item)
        T.falsy(client.env.dragndrop.IsDragging())
    end)

    T.test("a slot is drawn with its item, its count, and empty while the item is being dragged", function()
        local _, client, UI = setup()
        local slot = UI.Create("ItemSlot", nil, { Size = { 56, 56 } })
        slot:SetItem({ id = "ammo", name = "Ammo", count = 5 }, true)
        client:ClearDrawn()
        slot:Paint(56, 56)
        local texts = {}
        for _, d in ipairs(client.drawn) do if d[1] == "text" then texts[#texts + 1] = tostring(d[2]) end end
        T.contains(table.concat(texts, "|"), "Ammo")
        T.contains(table.concat(texts, "|"), "x5")
        slot.Dragging = true
        client:ClearDrawn()
        slot:Paint(56, 56)
        local after = 0
        for _, d in ipairs(client.drawn) do if d[1] == "text" then after = after + 1 end end
        T.eq(after, 0, "the item is under the cursor, not in the slot")
    end)
end
