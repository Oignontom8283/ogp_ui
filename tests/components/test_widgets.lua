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

    -- The ground the text is written on --------------------------------------------------------------------------------------------

    local function textColorOf(client, label)
        client:ClearDrawn()
        label:Paint(100, 20)
        for _, d in ipairs(client.drawn) do if d[1] == "text" then return d[6] end end
    end

    T.test("text is written for what it is on: the window, the body of a page or a section, a panel of the controls", function()
        local _, client, UI = setup()
        UI.Theme.SetActive("gmod")
        local tokens = UI.Themes.Resolve("gmod")
        local function same(c, token) return c.r == token.r and c.g == token.g and c.b == token.b end

        local plain = UI.Create("Label", nil, { Text = "plain", Size = { 100, 20 } })
        local tabs = UI.Create("Tabs", nil, { Size = { 300, 200 } })
        local inPage = UI.Create("Label", tabs:AddTab("A"), { Text = "page", Size = { 100, 20 } })
        local section = UI.Create("Collapsible", nil, { Text = "S", Size = { 200, 80 } })
        local inSection = UI.Create("Label", section:GetContent(), { Text = "section", Size = { 100, 20 } })
        local box = UI.Create("Panel", nil, { Size = { 200, 40 } })
        box:SetBackground("surface", "border")
        local onSurface = UI.Create("Label", box, { Text = "surface", Size = { 100, 20 } })
        local muted = UI.Create("Label", tabs:GetPage(1), { Text = "muted", ColorToken = "textMuted", Size = { 100, 20 } })
        local accent = UI.Create("Label", tabs:GetPage(1), { Text = "accent", ColorToken = "accent", Size = { 100, 20 } })

        T.truthy(same(textColorOf(client, plain), tokens.text), "on the window: the text color")
        T.truthy(same(textColorOf(client, inPage), tokens.bodyText), "on the body of a page: the dark text of the game's theme")
        T.truthy(same(textColorOf(client, inSection), tokens.bodyText), "in a section too")
        T.truthy(same(textColorOf(client, onSurface), tokens.surfaceText), "on a panel of the controls: the text of the controls")
        T.truthy(same(textColorOf(client, muted), tokens.bodyTextMuted), "muted text follows the ground as well")
        T.truthy(same(textColorOf(client, accent), tokens.accent), "another color is kept")
        T.falsy(same(tokens.bodyText, tokens.text), "and they are not the same colors in that theme")

        UI.Theme.SetActive("terminal")
        local terminal = UI.Themes.Resolve("terminal")
        T.truthy(same(textColorOf(client, inPage), terminal.text), "a theme that does not give them has the same text everywhere")
    end)

    -- Sounds ------------------------------------------------------------------------------------------------------------------------

    local function played(client) return table.concat(client.sounds, ",") end

    T.test("the components play the sounds of the theme when the player uses them, and none in a theme without sounds", function()
        local _, client, UI, env = setup()
        client:MoveMouse(1900, 1000)
        local button = UI.Create("Button", nil, { Text = "x", Size = { 100, 26 } })
        local function press(panel)
            local sx, sy = panel:LocalToScreen(3, 3)
            client:MoveMouse(sx, sy)
            panel:OnMousePressed(env.MOUSE_LEFT)
            panel:OnMouseReleased(env.MOUSE_LEFT)
        end
        press(button)
        T.eq(played(client), "", "the default theme has no sounds")

        UI.Theme.SetActive("gmod")
        press(button)
        T.eq(played(client), "garrysmod/ui_click.wav", "the game's theme: the click of the game's menus")

        client.sounds = {}
        button:OnCursorEntered()
        T.eq(played(client), "garrysmod/ui_hover.wav")
        client.sounds = {}
        button:SetEnabled(false)
        button:OnCursorEntered()
        press(button)
        T.eq(played(client), "", "a button that is off is silent")
    end)

    T.test("a component, or a panel above it, gives its own sounds, or none", function()
        local _, client, UI, env = setup()
        UI.Theme.SetActive("gmod")
        local box = UI.Create("Panel", nil, { Size = { 300, 100 } })
        local button = UI.Create("Button", box, { Text = "x", Size = { 100, 26 } })
        local function click()
            client.sounds = {}
            local sx, sy = button:LocalToScreen(3, 3)
            client:MoveMouse(sx, sy)
            button:OnMousePressed(env.MOUSE_LEFT)
            button:OnMouseReleased(env.MOUSE_LEFT)
            return played(client)
        end
        box:SetSounds({ click = "buttons/button14.wav" })
        T.eq(click(), "buttons/button14.wav", "what is in a panel has the sounds the panel gave")
        button:SetSounds({ click = "ambient/water/drip1.wav" })
        T.eq(click(), "ambient/water/drip1.wav", "its own come first")
        button:SetSounds({ click = false })
        T.eq(click(), "", "false is no sound")
        button:SetSounds(nil)
        box:SetSounds({ hover = false })
        T.eq(click(), "garrysmod/ui_click.wav", "an event that is not given has the sound of the theme")
        T.raises(function() button:SetSounds({ clik = "x.wav" }) end, "unknown sound event")
    end)

    T.test("the player can turn the sounds of the interface off, and it is remembered", function()
        local _, client, UI, env = setup()
        UI.Theme.SetActive("gmod")
        local button = UI.Create("Button", nil, { Text = "x", Size = { 100, 26 } })
        UI.Sound.SetEnabled(false)
        button:OnCursorEntered()
        T.eq(played(client), "")
        T.eq(UI.Prefs.Get("sounds", "enabled"), false)
        UI.Sound.SetEnabled(true)
        button:OnCursorEntered()
        T.eq(played(client), "garrysmod/ui_hover.wav")
    end)

    T.test("a part of the interface with a theme of its own plays the sounds of that theme", function()
        local _, client, UI, env = setup()
        local box = UI.Create("Panel", nil, { Size = { 200, 60 } })
        local button = UI.Create("Button", box, { Text = "x", Size = { 100, 26 } })
        button:OnCursorEntered()
        T.eq(played(client), "", "the theme being shown has none")
        box:SetTheme("gmod")
        button:OnCursorEntered()
        T.eq(played(client), "garrysmod/ui_hover.wav", "but this part has the sounds of its own")
    end)

    T.test("tabs, sections, radio buttons, tables and slots play a sound for what the player does", function()
        local _, client, UI, env = setup()
        UI.Theme.SetActive("gmod")
        local function press(panel, x, y)
            local sx, sy = panel:LocalToScreen(x, y)
            client:MoveMouse(sx, sy)
            panel:OnMousePressed(env.MOUSE_LEFT)
            if panel.OnMouseReleased then panel:OnMouseReleased(env.MOUSE_LEFT) end
        end
        local tabs = UI.Create("Tabs", nil, { Size = { 300, 200 } })
        tabs:AddTab("First")
        tabs:AddTab("Second")
        tabs:InvalidateLayout(true)
        local rects = tabs:_Rects()
        client.sounds = {}
        press(tabs, rects[2].x + 5, 5)
        T.eq(played(client), "garrysmod/ui_click.wav", "another tab")
        client.sounds = {}
        press(tabs, rects[2].x + 5, 5)
        T.eq(played(client), "", "the tab that is already shown: nothing")

        local box = UI.Create("Collapsible", nil, { Text = "S", Size = { 200, 80 } })
        client.sounds = {}
        press(box, 20, 5)
        T.eq(played(client), "garrysmod/ui_click.wav")

        local radio = UI.Create("Radio", nil, { Options = { "a", "b" }, Value = "a", Size = { 100, 60 } })
        client.sounds = {}
        press(radio, 10, UI.Theme.Number("controlHeight") + 3)
        T.eq(played(client), "garrysmod/ui_click.wav", "a radio button chosen")
        client.sounds = {}
        press(radio, 10, UI.Theme.Number("controlHeight") + 3)
        T.eq(played(client), "", "the one that is already chosen: nothing")

        local slot = UI.Create("ItemSlot", nil, { Size = { 60, 60 }, Group = "g" })
        slot:SetItem({ id = "x", name = "X" }, true)
        client.sounds = {}
        press(slot, 10, 10)
        T.eq(played(client), "garrysmod/ui_click.wav", "an item picked up")
    end)

    T.test("a window plays a sound when it opens and when it closes", function()
        local _, client, UI = setup()
        UI.Theme.SetActive("gmod")
        local window = UI.Windows.Create("demo.sound", { width = 300, height = 200 })
        window:Open()
        window:Close()
        T.eq(played(client), "garrysmod/ui_return.wav", "the game's theme has a sound for closing and none for opening")
        window:SetSounds({ open = "buttons/button1.wav" })
        client.sounds = {}
        window:Open()
        T.eq(played(client), "buttons/button1.wav")
    end)

    -- Looks and lists ---------------------------------------------------------------------------------------------------------------

    T.test("an area has a look: recessed, glass or a list, and the text on it has the colors that can be read there", function()
        local _, client, UI = setup()
        UI.Theme.SetActive("gmod")
        local tokens = UI.Themes.Resolve("gmod")
        local function same(c, o) return c.r == o.r and c.g == o.g and c.b == o.b end
        local function textOf(label)
            client:ClearDrawn()
            label:Paint(100, 20)
            for _, d in ipairs(client.drawn) do if d[1] == "text" then return d[6] end end
        end
        local inset = UI.Create("Panel", nil, { Size = { 200, 60 } })
        inset:SetLook("inset")
        T.eq(inset:GetLook(), "inset")
        local onInset = UI.Create("Label", inset, { Text = "log", Size = { 100, 20 } })
        T.truthy(same(textOf(onInset), tokens.insetText), "the text of a recess")

        local list = UI.Create("Panel", nil, { Size = { 200, 60 } })
        list:SetLook("list")
        T.truthy(same(textOf(UI.Create("Label", list, { Text = "line", Size = { 100, 20 } })), tokens.surfaceText), "the text of a list is the one of the controls")

        local glass = UI.Create("Panel", nil, { Size = { 200, 60 } })
        glass:SetLook("glass")
        T.truthy(same(textOf(UI.Create("Label", glass, { Text = "over the game", Size = { 100, 20 } })), tokens.text), "on glass, the light text of the window")

        inset:SetLook("default")
        T.eq(inset:GetLook(), nil)
        T.eq(inset.OGPGround, nil)
        T.raises(function() inset:SetLook("shiny") end, "unknown look")
    end)

    T.test("every look is drawn in every theme, and the theme decides how", function()
        local _, client, UI = setup()
        for _, theme in ipairs(UI.Themes.List(true)) do
            UI.Theme.SetActive(theme.id)
            for _, look in ipairs({ "inset", "glass", "list" }) do
                local panel = UI.Create("Panel", nil, { Size = { 100, 40 } })
                panel:SetLook(look)
                client:ClearDrawn()
                panel:Paint(100, 40)
                T.truthy(#client.drawn > 0, theme.id .. ": " .. look .. " draws")
            end
        end
        local function fillOf(look)
            local panel = UI.Create("Panel", nil, { Size = { 100, 40 } })
            panel:SetLook(look)
            client:ClearDrawn()
            panel:Paint(100, 40)
            local fill
            for _, d in ipairs(client.drawn) do if d[1] == "box" then fill = d[6] end end
            return fill
        end
        UI.Theme.SetActive("gmod")
        local gmodInset = fillOf("inset")
        UI.Theme.SetActive("darkrp")
        local darkrpInset = fillOf("inset")
        T.truthy(gmodInset.r ~= darkrpInset.r, "each theme has its own recess: the console's grey, DarkRP's black")
        T.eq(darkrpInset.r, 0)
        T.eq(#UI.Theme.FailedPainters(), 0)
    end)

    T.test("the lines of a list are lighter every other one, light up when chosen, and take the color of their bar", function()
        local _, client, UI, env = setup()
        client:MoveMouse(1900, 1000)
        local list = UI.Create("Panel", nil, { Size = { 300, 120 } })
        local mine = env.Color(255, 141, 0)
        local clicks, changes = 0, {}
        local a = UI.Create("ListItem", list, { Text = "One", Detail = "0/2", Tone = mine, Size = { 300, 26 }, OnClick = function() clicks = clicks + 1 end })
        local b = UI.Create("ListItem", list, { Text = "Two", Size = { 300, 26 } })
        local c = UI.Create("ListItem", list, { Text = "Three", Size = { 300, 26 } })
        T.eq(a:_IsAlt(), false)
        T.eq(b:_IsAlt(), true, "the second line is the other color")
        T.eq(c:_IsAlt(), false)
        b:SetAlt(false)
        T.eq(b:_IsAlt(), false, "unless it was said")
        T.eq(a:GetDetail(), "0/2")

        local function boxes(item)
            client:ClearDrawn()
            item:Paint(300, 26)
            local out = {}
            for _, d in ipairs(client.drawn) do if d[1] == "box" then out[#out + 1] = d[6] end end
            return out
        end
        local tokens = UI.Themes.Resolve(UI.Theme.GetId())
        T.eq(boxes(a)[1].r, tokens.listLine.r, "a line")
        T.eq(boxes(a)[2].g, 141, "and its bar of the color it was given")
        c:SetAlt(true)
        T.eq(boxes(c)[1].r, tokens.listLineAlt.r, "every other line")
        a.OnChange = function(_, selected) changes[#changes + 1] = selected end
        a:SetSelected(true)
        T.eq(changes[1], true)
        T.eq(boxes(a)[1].r, tokens.listSelected.r, "the line that is chosen")
        a:SetSelected(false, true)
        T.eq(#changes, 1, "silent does not call OnChange")

        local sx, sy = a:LocalToScreen(3, 3)
        client:MoveMouse(sx, sy)
        a:OnMousePressed(env.MOUSE_LEFT)
        a:OnMouseReleased(env.MOUSE_LEFT)
        T.eq(clicks, 1)
        a:SetEnabled(false)
        a:OnMousePressed(env.MOUSE_LEFT)
        a:OnMouseReleased(env.MOUSE_LEFT)
        T.eq(clicks, 1, "a line that cannot be chosen")
        T.raises(function() a:SetTone("blue") end, "unknown tone")
    end)

    T.test("a line of a list is drawn with the F4 look of DarkRP in that theme: black, a gray square for the icon, a bar of its color", function()
        local _, client, UI, env = setup()
        client:MoveMouse(1900, 1000)
        UI.Theme.SetActive("darkrp")
        T.eq(UI.Theme.Number("listItemHeight"), 52)
        local item = UI.Create("ListItem", nil, { Text = "Gun Dealer", Detail = "0/2", Tone = env.Color(255, 141, 0), Icon = "icon16/gun.png", Size = { 300, 52 } })
        client:ClearDrawn()
        item:Paint(300, 52)
        local boxes = {}
        for _, d in ipairs(client.drawn) do if d[1] == "box" then boxes[#boxes + 1] = d end end
        T.eq(boxes[1][6].r, 0, "the row is black")
        T.eq(boxes[2][6].g, 141, "with the bar of the job color")
        T.eq(boxes[2][3], 52 - 10, "ten high at the bottom")
        T.eq(boxes[2][2], 52, "starting after the square of the icon")
        T.eq(boxes[3][6].r, 140, "and the gray square of the model at the left")
        item:SetEnabled(false)
        client:ClearDrawn()
        item:Paint(300, 52)
        local grey
        for _, d in ipairs(client.drawn) do if d[1] == "box" then grey = d[6] break end end
        T.eq(grey.r, 50, "a line that cannot be chosen is dark gray")
        T.eq(UI.Theme.Number("listTextAlign"), 1, "its text is in the middle")
    end)

    T.test("a section can have a title of a color of its own, like a category of jobs", function()
        local _, client, UI, env = setup()
        client:MoveMouse(1900, 1000)
        local box = UI.Create("Collapsible", nil, { Text = "Citizens", Size = { 300, 80 } })
        local green = env.Color(0, 107, 0)
        box:SetTone(green)
        T.eq(box:GetTone(), green)
        client:ClearDrawn()
        box:Paint(300, 80)
        local first
        for _, d in ipairs(client.drawn) do if d[1] == "box" then first = d[6] end end
        T.eq(first.g, 107, "the title bar has that color")
        UI.Theme.SetActive("darkrp")
        T.eq(UI.Theme.Number("categoryHeight"), 40, "DarkRP's categories are 40 high")
        client:ClearDrawn()
        box:Paint(300, 80)
        local bar
        for _, d in ipairs(client.drawn) do if d[1] == "box" then bar = d break end end
        T.eq(bar[6].g, 107, "in DarkRP too, in a bar of that color")
        T.eq(bar[5], 40)
        T.raises(function() box:SetTone("purple") end, "unknown tone")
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
