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

    local function tick(world, client, seconds)
        world.time = world.time + (seconds or 0.2)
        client.env.hook.Run("Think")
        client.env._vguiFlush()
    end

    -- Layout ---------------------------------------------------------------------------------------------------------------------

    T.test("the flow layout puts children one after the other and starts a new line when the next does not fit", function()
        local _, _, UI = setup()
        local items = { { w = 40, h = 20 }, { w = 40, h = 20 }, { w = 40, h = 30 }, { w = 40, h = 20 } }
        local rects = UI.Layouts.Arrange("flow", 100, 200, items, { gap = 4 })
        T.eq(rects[1].x .. "," .. rects[1].y, "0,0")
        T.eq(rects[2].x .. "," .. rects[2].y, "44,0")
        T.eq(rects[3].x .. "," .. rects[3].y, "0,24", "the third goes on a new line")
        T.eq(rects[4].x .. "," .. rects[4].y, "44,29", "centered on the line, which is as tall as its tallest child")
        local w, h = UI.Layouts.Measure("flow", items, { gap = 4, maxWidth = 100 })
        T.eq(w, 84)
        T.eq(h, 54)
        local wide = UI.Layouts.Arrange("flow", 30, 100, { { w = 80, h = 10 } }, {})
        T.eq(wide[1].w, 30, "a child wider than the line has the line")
        T.eq(#UI.Layouts.Arrange("flow", 100, 100, {}, {}), 0)
    end)

    -- Wrapped text -----------------------------------------------------------------------------------------------------------------

    T.test("a text is wrapped to the width, keeps its line breaks, cuts a word that is too long between two letters, and ends with dots when it has too many lines", function()
        local _, _, UI = setup()
        local width = function(text) return (UI.Draw.TextSize(text, "fontBody")) end
        local lines = UI.Draw.Wrap("one two three four five six seven", "fontBody", 90)
        T.truthy(#lines > 1)
        for _, line in ipairs(lines) do T.truthy(width(line) <= 90, "no line is wider than the room: " .. line) end
        T.eq(table.concat(lines, " "), "one two three four five six seven", "nothing lost")

        T.eq(#UI.Draw.Wrap("a\nb\n\nc", "fontBody", 500), 4, "line breaks are kept")
        T.eq(#UI.Draw.Wrap("", "fontBody", 100), 0)
        local long = UI.Draw.Wrap(string.rep("W", 60), "fontBody", 80)
        for _, line in ipairs(long) do T.truthy(width(line) <= 80) end
        T.eq(table.concat(long), string.rep("W", 60), "a long word is cut and nothing is lost")

        local cut = UI.Draw.Wrap(string.rep("word ", 40), "fontBody", 100, 2)
        T.eq(#cut, 2)
        T.eq(string.sub(cut[2], -3), "...")
        T.truthy(width(cut[2]) <= 100)

        -- letters of other scripts are not cut in two
        local russian = string.char(208, 159, 209, 128, 208, 184, 208, 178, 208, 181, 209, 130)
        for _, line in ipairs(UI.Draw.Wrap(string.rep(russian, 12), "fontBody", 70, 3)) do
            T.truthy(select(2, string.gsub(line, "[\128-\191]", "")) >= 0)
            local bad = false
            local i = 1
            while i <= #line do
                local c = string.byte(line, i)
                local len = c < 0x80 and 1 or (c >= 0xC2 and c < 0xE0) and 2 or (c >= 0xE0 and c < 0xF0) and 3 or 4
                for j = i + 1, i + len - 1 do
                    local d = string.byte(line, j)
                    if not d or d < 0x80 or d >= 0xC0 then bad = true end
                end
                i = i + len
            end
            T.falsy(bad, "no letter cut in two")
        end
    end)

    T.test("a paragraph measures itself wrapped at its width, and a tag is a pill around its word", function()
        local _, _, UI = setup()
        local p = UI.Create("Paragraph", nil, { Text = string.rep("word ", 30), MaxWidth = 120 })
        local w, h = p:GetPreferredSize()
        T.truthy(w <= 120 and h > 30, "wrapped: " .. w .. "x" .. h)
        p:SetMaxLines(2)
        local _, h2 = p:GetPreferredSize()
        T.truthy(h2 < h, "fewer lines")
        T.raises(function() UI.Create("Paragraph", nil, { Type = "nonsense" }) end, "unknown text type")

        local tag = UI.Create("Tag", nil, { Text = "Edible", Style = "success" })
        local tw, th = tag:GetPreferredSize()
        T.truthy(tw > 8 * 6 and th > 10)
        T.raises(function() UI.Create("Tag", nil, { Style = "pink" }) end, "unknown style")
    end)

    -- The tooltip -------------------------------------------------------------------------------------------------------------------

    T.test("a tooltip shows after a moment near the cursor, with the model on the left, the title beside it, the description under and the tags", function()
        local world, client, UI = setup()
        local owner = {}
        UI.Tooltips.Show(owner, {
            key = "a", model = "models/props_c17/oildrum001.mdl", title = "Barrel", subtitle = "Props",
            description = "A big barrel. It holds things, and it is heavy.", tags = { "Heavy", { "Edible", "success" }, { "Illegal", "danger" } },
        })
        local tip = UI.Tooltips.Panel()
        T.falsy(tip:IsVisible(), "not at once")
        client:MoveMouse(300, 300)
        tick(world, client)
        T.truthy(tip:IsVisible(), "after a moment")
        local w, h = tip:GetSize()
        T.truthy(w > 100 and w <= 330 and h > 80, "a rectangle that fits the content: " .. w .. "x" .. h)
        local x, y = tip:GetPos()
        T.truthy(x >= 300 and y >= 300, "next to the cursor, not under it")

        local kinds = {}
        local function walk(panel, depth)
            for _, child in ipairs(panel:GetChildren()) do
                kinds[child.ComponentName or child.ClassName or "?"] = (kinds[child.ComponentName or child.ClassName or "?"] or 0) + 1
                walk(child, depth + 1)
            end
        end
        walk(tip, 0)
        T.eq(kinds.Model, 1, "a model")
        T.eq(kinds.Tag, 3, "three tags")
        T.truthy((kinds.Paragraph or 0) >= 3, "title, subtitle and description")

        -- the model is at the left of the title
        local model, title
        local function find(panel)
            for _, child in ipairs(panel:GetChildren()) do
                if child.ComponentName == "Model" then model = child end
                if child.ComponentName == "Paragraph" and child:GetText() == "Barrel" then title = child end
                find(child)
            end
        end
        find(tip)
        local mx = model:LocalToScreen(0, 0)
        local tx = title:LocalToScreen(0, 0)
        T.truthy(mx < tx, "the model is on the left")

        client:ClearDrawn()
        tip:Paint(tip:GetSize())
        for _, child in ipairs(tip:GetChildren()) do if child.Paint then child:Paint(child:GetSize()) end end
        UI.Tooltips.Hide(owner)
        T.falsy(tip:IsVisible())
    end)

    T.test("the same key again does not rebuild, another key does, and it follows the mouse and stays on the screen", function()
        local world, client, UI = setup()
        local owner = {}
        UI.Tooltips.Show(owner, { key = 1, title = "One" })
        tick(world, client)
        local tip = UI.Tooltips.Panel()
        local first = tip:GetChildren()[1]
        UI.Tooltips.Show(owner, { key = 1, title = "One" })
        T.truthy(tip:GetChildren()[1] == first, "kept")
        UI.Tooltips.Show(owner, { key = 2, title = "Two" })
        T.truthy(tip:GetChildren()[1] ~= first, "rebuilt")

        tick(world, client)
        client:MoveMouse(100, 100)
        tick(world, client, 0.01)
        local x1 = tip:GetPos()
        client:MoveMouse(400, 100)
        tick(world, client, 0.01)
        T.truthy(select(1, tip:GetPos()) > x1, "it follows")

        local sw, sh = client.env.ScrW(), client.env.ScrH()
        client:MoveMouse(sw - 2, sh - 2)
        tick(world, client, 0.01)
        local w, h = tip:GetSize()
        local px, py = tip:GetPos()
        T.truthy(px >= 0 and py >= 0 and px + w <= sw and py + h <= sh, "wholly on the screen in the corner")
    end)

    T.test("a tooltip goes when its owner goes, any component can be put in it, and a failing extra does not break it", function()
        local world, client, UI = setup()
        local panel = UI.Create("Panel", nil, { Size = { 50, 50 } })
        UI.Tooltips.Show(panel, { key = 1, title = "Mine", extra = function(content) UI.Create("Progress", content, { Value = 0.5 }) end })
        tick(world, client)
        local tip = UI.Tooltips.Panel()
        local found = false
        local function look(p)
            for _, child in ipairs(p:GetChildren()) do
                if child.ComponentName == "Progress" then found = true end
                look(child)
            end
        end
        look(tip)
        T.truthy(found, "a Progress inside")
        T.truthy(tip:IsVisible())
        panel:Remove()
        tick(world, client)
        T.falsy(tip:IsVisible(), "its owner is gone")

        local other = {}
        UI.Tooltips.Show(other, { key = 1, title = "Fails", extra = function() error("boom") end })
        tick(world, client)
        T.truthy(UI.Tooltips.IsShown(), "still shown")
        T.contains(client:Text(), "boom")
    end)
    T.test("a tooltip is a card: a head with the model and the name, a body with the figures, and a foot with the keys; it sits beside what it tells about", function()
        local world, client, UI = setup()
        local owner = {}
        UI.Tooltips.Show(owner, {
            key = "card", model = "models/props_c17/oildrum001.mdl", title = "Barrel", subtitle = "Props", accent = "danger",
            description = "Heavy.", stats = { { "Quantity", "5" }, { "Hunger", "+20", "success" } }, tags = { "Heavy" },
            hints = { "Double click: equip", "Right click: actions" },
            anchor = { x = 100, y = 200, w = 80, h = 80 },
        })
        tick(world, client)
        local tip = UI.Tooltips.Panel()
        T.truthy(tip:IsVisible())
        local kinds = {}
        local function walk(p)
            for _, child in ipairs(p:GetChildren()) do
                local name = child.ComponentName or "?"
                kinds[name] = (kinds[name] or 0) + 1
                walk(child)
            end
        end
        walk(tip)
        T.eq(kinds.Stat, 2, "two lines of figures")
        T.eq(kinds.Tag, 1)
        T.eq(kinds.Model, 1)
        local x, y = tip:GetPos()
        T.eq(x, 100 + 80 + math.floor(8 * math.max(0.75, math.min(3, client.env.ScrH() / 1080))), "to the right of the thing")
        T.eq(y, 200, "level with its top")

        -- no room on the right: on its left
        UI.Tooltips.Show(owner, { key = "card2", title = "Edge", anchor = { x = client.env.ScrW() - 90, y = 10, w = 80, h = 80 } })
        tick(world, client)
        local lx = tip:GetPos()
        T.truthy(lx + tip:GetWide() <= client.env.ScrW() - 90, "on its left, still on the screen")

        client:ClearDrawn()
        tip:Paint(tip:GetSize())
        T.raises(function() UI.Create("Stat", nil, { Style = "pink" }) end, "unknown style")
        local stat = UI.Create("Stat", nil, { Label = string.rep("W", 80), Value = "+20" })
        stat:SetSize(120, 20)
        stat:Paint(120, 20)
    end)
end
