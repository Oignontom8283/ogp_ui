return function(T, Mock, root, coreRoot)
    local function setup()
        local world = Mock.NewWorld(coreRoot)
        world:AddAddon(root, "ogp_ui")
        local server = world:NewServer()
        server:Boot()
        local client = world:NewClient("alice")
        client:Boot()
        return world, server, client, client.env.OGP.UI, client.env
    end

    local function lastBoxColor(client)
        for i = #client.drawn, 1, -1 do
            if client.drawn[i][1] == "box" then return client.drawn[i][6] end
        end
    end

    -- Creating -------------------------------------------------------------------------------------------------

    T.test("a component is created with its properties, and an unknown one or an unknown property is an error", function()
        local _, _, _, UI = setup()
        local label = UI.Create("Label", nil, { Text = "Hello", Size = { 120, 20 }, Pos = { 5, 6 } })
        T.eq(label:GetText(), "Hello")
        T.eq(select(1, label:GetSize()), 120)
        T.eq(select(2, label:GetPos()), 6)
        T.raises(function() UI.Create("Nonsense") end, "unknown component 'Nonsense'")
        T.raises(function() UI.Create("Label", nil, { Txet = "typo" }) end, "has no property 'Txet'")
        T.raises(function() UI.Create("Label", nil, { OnClick = "not a function" }) end, "has no property 'OnClick'")
    end)

    T.test("properties that depend on each other are applied in a safe order", function()
        local _, _, _, UI = setup()
        local dropdown = UI.Create("Dropdown", nil, { Value = "b", Options = { "a", "b", "c" } })
        T.eq(dropdown:GetValue(), "b")
        local slider = UI.Create("Slider", nil, { Value = 7, Range = { 0, 10 } })
        T.eq(slider:GetValue(), 7)
    end)

    T.test("every built-in component can be created", function()
        local _, _, _, UI = setup()
        for _, name in ipairs({ "Panel", "Label", "Button", "Separator", "Progress", "Checkbox", "Slider", "Dropdown", "TextEntry", "KeyBinder", "Scroll" }) do
            T.truthy(UI.Create(name), name)
        end
        T.truthy(UI.Components.Exists("Window"))
    end)

    T.test("callbacks that fail are reported and do not break the interface", function()
        local _, _, client, UI = setup()
        local button = UI.Create("Button", nil, { OnClick = function() error("kaboom") end })
        button:DoClick()
        T.contains(client:Text(), "Button.OnClick failed")
        T.contains(client:Text(), "kaboom")
    end)

    -- Panel and layouts -----------------------------------------------------------------------------------------

    T.test("a panel places its children with its layout", function()
        local _, _, client, UI, env = setup()
        local panel = UI.Create("Panel", nil, { Size = { 200, 300 }, Layout = { "stack", { gap = 4, padding = 10 } } })
        local a = UI.Create("Label", panel, { Text = "a" })
        local b = UI.Create("Button", panel, { Text = "b" })
        a:SetPreferredSize(50, 20)
        b:SetPreferredSize(50, 30)
        env._vguiFlush()
        T.eq(table.concat({ a:GetPos() }, ","), "10,10")
        T.eq(table.concat({ a:GetSize() }, ","), "180,20")
        T.eq(table.concat({ b:GetPos() }, ","), "10,34")
        T.eq(table.concat({ b:GetSize() }, ","), "180,30")
    end)

    T.test("gap and padding can name a theme token and follow the theme", function()
        local _, _, _, UI, env = setup()
        local panel = UI.Create("Panel", nil, { Size = { 200, 300 }, Layout = { "stack", { gap = "gap", padding = "padding" } } })
        local a, b = UI.Create("Label", panel), UI.Create("Label", panel)
        a:SetPreferredSize(10, 20)
        b:SetPreferredSize(10, 20)
        env._vguiFlush()
        T.eq(table.concat({ b:GetPos() }, ","), "8,34", "oignon: padding 8, gap 6")
        UI.Theme.SetActive("terminal")
        env._vguiFlush()
        T.eq(table.concat({ b:GetPos() }, ","), "8,32", "terminal: gap 4")
    end)

    T.test("flex gives a child the free room, and a hidden child takes none", function()
        local _, _, _, UI, env = setup()
        local panel = UI.Create("Panel", nil, { Size = { 100, 200 } })
        local a, b, c = UI.Create("Label", panel), UI.Create("Label", panel), UI.Create("Label", panel)
        a:SetPreferredSize(10, 40)
        b:SetPreferredSize(10, 10)
        b:SetFlex(1)
        c:SetPreferredSize(10, 30)
        c:SetVisible(false)
        env._vguiFlush()
        T.eq(select(2, b:GetSize()), 160)
        T.eq(select(2, b:GetPos()), 40)
    end)

    T.test("a panel can switch layout, and refuses one that does not exist", function()
        local _, _, _, UI, env = setup()
        local panel = UI.Create("Panel", nil, { Size = { 200, 100 } })
        local a, b = UI.Create("Label", panel), UI.Create("Label", panel)
        a:SetPreferredSize(10, 20)
        b:SetPreferredSize(10, 20)
        panel:SetLayout("grid", { columns = 2 })
        env._vguiFlush()
        T.eq(table.concat({ b:GetPos() }, ","), "100,0")
        T.raises(function() panel:SetLayout("nonsense") end, "unknown layout")
        T.eq(panel:GetLayout(), "grid")
    end)

    T.test("a panel's preferred size is what its layout measures", function()
        local _, _, _, UI = setup()
        local panel = UI.Create("Panel", nil, { Layout = { "stack", { gap = 2, padding = 5 } } })
        UI.Create("Label", panel):SetPreferredSize(40, 10)
        UI.Create("Label", panel):SetPreferredSize(60, 12)
        local w, h = panel:GetPreferredSize()
        T.eq(w, 70)
        T.eq(h, 34)
    end)

    -- Drawing and themes -----------------------------------------------------------------------------------------

    T.test("a label draws its text with the theme's font", function()
        local _, _, client, UI = setup()
        local label = UI.Create("Label", nil, { Text = "Hello", Size = { 100, 20 } })
        client:ClearDrawn()
        label:Paint(100, 20)
        T.eq(client:DrawnText()[1], "Hello")
        T.eq(client.drawn[1][3], UI.Theme.Font("fontBody"))
        T.eq(client.drawn[1][6].r, UI.Theme.Color("text").r)
    end)

    T.test("changing the theme changes how every existing component is drawn, with no recreation", function()
        local _, _, client, UI = setup()
        local button = UI.Create("Button", nil, { Text = "OK", Size = { 80, 26 } })
        client:MoveMouse(900, 900)
        client:ClearDrawn()
        button:Paint(80, 26)
        local before = lastBoxColor(client)

        UI.Theme.SetActive("terminal")
        client:ClearDrawn()
        button:Paint(80, 26)
        local after = lastBoxColor(client)
        T.truthy(before.r == 60 and after.r == 0, "oignon grey, then terminal black-green")
        T.eq(client.drawn[#client.drawn][3], UI.Theme.Font("fontBody"), "and the new font")
    end)

    T.test("every component is told when the theme changes, so it can recompute its size", function()
        local _, _, _, UI = setup()
        local calls = 0
        UI.Components.Register("Counter", {
            OnThemeChanged = function(self) calls = calls + 1 end,
        })
        UI.Create("Counter")
        UI.Create("Counter")
        UI.Theme.SetActive("light")
        T.eq(calls, 2)
    end)

    T.test("a button is as high as the theme says", function()
        local _, _, _, UI = setup()
        local button = UI.Create("Button", nil, { Text = "OK" })
        T.eq(select(2, button:GetPreferredSize()), 26)
        UI.Theme.SetActive("terminal")
        T.eq(select(2, button:GetPreferredSize()), 24)
    end)

    -- An addon's own component ------------------------------------------------------------------------------------

    T.test("an addon registers its own component, with its own token, and it follows the theme", function()
        local _, server, client, UI, env = setup()
        UI.Tokens.Define("gaugeFill", "color", env.Color(0, 200, 0))
        UI.Themes.Register("gauge_test", { base = "terminal", tokens = { gaugeFill = env.Color(255, 0, 255) } })
        UI.Components.Register("Gauge", {
            base = "Base",
            Init = function(self) self.value = 0.5 end,
            GetPreferredSize = function() return 100, 16 end,
            Paint = function(self, w, h)
                UI.Draw.Box(0, 0, w, h, "surface", "border")
                UI.Draw.Box(2, 2, (w - 4) * self.value, h - 4, "gaugeFill")
            end,
        })
        local gauge = UI.Create("Gauge", nil, { Size = { 100, 16 } })
        client:ClearDrawn()
        gauge:Paint(100, 16)
        T.eq(lastBoxColor(client).g, 200, "the default of the token")
        UI.Theme.SetActive("gauge_test")
        client:ClearDrawn()
        gauge:Paint(100, 16)
        T.eq(lastBoxColor(client).r, 255, "the theme's value")
        T.eq(select(2, gauge:GetPreferredSize()), 16)
    end)

    T.test("a component can be built on another, and Init runs from the base to the derived", function()
        local _, _, _, UI = setup()
        local order = {}
        UI.Components.Register("First", { Init = function() order[#order + 1] = "first" end })
        UI.Components.Register("Second", { base = "First", Init = function() order[#order + 1] = "second" end })
        UI.Components.Register("Third", { base = "Second", Init = function() order[#order + 1] = "third" end })
        UI.Create("Third")
        T.eq(table.concat(order, ","), "first,second,third")
    end)

    T.test("a derived component can call the base version of a method", function()
        local _, _, _, UI = setup()
        UI.Components.Register("LoudButton", {
            base = "Button",
            GetDisplayText = function(self) return string.upper(UI.Components.Get("Button").GetDisplayText(self)) end,
        })
        T.eq(UI.Create("LoudButton", nil, { Text = "ok" }):GetDisplayText(), "OK")
    end)

    T.test("registering a component checks its name and its base", function()
        local _, _, _, UI = setup()
        T.raises(function() UI.Components.Register("lowercase", {}) end, "invalid component name")
        T.raises(function() UI.Components.Register("Thing", "no") end, "expected a table")
        T.raises(function() UI.Components.Register("Thing", { base = "Missing" }) end, "base component 'Missing' does not exist")
    end)

    -- Button, checkbox, slider -------------------------------------------------------------------------------------

    T.test("a button is clicked by pressing and releasing on it", function()
        local _, _, client, UI, env = setup()
        local clicks = 0
        local button = UI.Create("Button", nil, { Text = "OK", Size = { 80, 26 }, Pos = { 10, 10 }, OnClick = function() clicks = clicks + 1 end })
        client:MoveMouse(20, 20)
        button:OnMousePressed(env.MOUSE_LEFT)
        T.eq(clicks, 0, "not yet")
        button:OnMouseReleased(env.MOUSE_LEFT)
        T.eq(clicks, 1)
    end)

    T.test("a button released somewhere else is not clicked, and only the left button clicks", function()
        local _, _, client, UI, env = setup()
        local clicks = 0
        local button = UI.Create("Button", nil, { Size = { 80, 26 }, Pos = { 10, 10 }, OnClick = function() clicks = clicks + 1 end })
        client:MoveMouse(20, 20)
        button:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(500, 500)
        button:OnMouseReleased(env.MOUSE_LEFT)
        T.eq(clicks, 0)
        client:MoveMouse(20, 20)
        button:OnMousePressed(env.MOUSE_RIGHT)
        button:OnMouseReleased(env.MOUSE_RIGHT)
        T.eq(clicks, 0)
    end)

    T.test("a disabled button does not click", function()
        local _, _, client, UI, env = setup()
        local clicks = 0
        local button = UI.Create("Button", nil, { Size = { 80, 26 }, OnClick = function() clicks = clicks + 1 end, Enabled = false })
        client:MoveMouse(5, 5)
        button:OnMousePressed(env.MOUSE_LEFT)
        button:OnMouseReleased(env.MOUSE_LEFT)
        T.eq(clicks, 0)
        T.falsy(button:IsEnabled())
    end)

    T.test("a button is wide enough for its text", function()
        local _, _, _, UI = setup()
        local button = UI.Create("Button", nil, { Text = "Save" })
        T.eq(button:GetPreferredSize(), (UI.Draw.TextSize("Save", "fontBody")) + 16, "the width of its text and its padding")
    end)

    T.test("a checkbox toggles, tells its listener, and can be set silently", function()
        local _, _, _, UI, env = setup()
        local seen = {}
        local box = UI.Create("Checkbox", nil, { Text = "Show", OnChange = function(_, v) seen[#seen + 1] = tostring(v) end })
        box:OnMousePressed(env.MOUSE_LEFT)
        box:OnMousePressed(env.MOUSE_RIGHT)
        T.truthy(box:GetChecked())
        box:SetChecked(false)
        box:SetChecked(true, true)
        box:SetChecked(true)
        T.eq(table.concat(seen, ","), "true,false")
        T.truthy(box:GetChecked())
    end)

    T.test("a slider keeps its value in range and rounded, and tells its listener only of real changes", function()
        local _, _, _, UI = setup()
        local seen = {}
        local slider = UI.Create("Slider", nil, { Range = { 0, 10 }, Decimals = 1, OnChange = function(_, v) seen[#seen + 1] = v end })
        slider:SetValue(3.14159)
        slider:SetValue(3.14159)
        slider:SetValue(99)
        slider:SetValue(-5)
        slider:SetValue(5, true)
        T.eq(table.concat(seen, ","), "3.1,10,0")
        T.eq(slider:GetValue(), 5)
        slider:SetFraction(0.25)
        T.eq(slider:GetValue(), 2.5)
    end)

    T.test("dragging a slider follows the mouse", function()
        local _, _, client, UI, env = setup()
        local slider = UI.Create("Slider", nil, { Size = { 208, 26 }, Pos = { 100, 100 }, Range = { 0, 100 }, Decimals = 0 })
        client:MoveMouse(100 + 8 + 96, 110) -- the middle of the track (padding 8 on each side)
        slider:OnMousePressed(env.MOUSE_LEFT)
        T.eq(slider:GetValue(), 50)
        client:MoveMouse(100 + 8 + 192, 110)
        slider:OnCursorMoved()
        T.eq(slider:GetValue(), 100)
        client:MoveMouse(0, 110)
        slider:OnCursorMoved()
        T.eq(slider:GetValue(), 0)
        slider:OnMouseReleased(env.MOUSE_LEFT)
        client:MoveMouse(150, 110)
        slider:OnCursorMoved()
        T.eq(slider:GetValue(), 0, "released: it no longer follows")
    end)

    -- Dropdown ---------------------------------------------------------------------------------------------------------

    T.test("a dropdown takes plain or labelled options and checks its value", function()
        local _, _, _, UI = setup()
        local dropdown = UI.Create("Dropdown", nil, { Options = { { id = "v", label = "Vertical" }, "grid" } })
        dropdown:SetValue("v")
        T.eq(dropdown:GetValue(), "v")
        T.raises(function() dropdown:SetValue("nonsense") end, "is not one of the options")
        local seen = {}
        dropdown.OnChange = function(_, id) seen[#seen + 1] = id end
        dropdown:SetValue("grid")
        dropdown:SetValue("grid")
        dropdown:SetValue("v", true)
        T.eq(table.concat(seen, ","), "grid")
    end)

    T.test("a dropdown opens a list under itself, and choosing a row sets the value and closes the list", function()
        local _, _, client, UI, env = setup()
        local dropdown = UI.Create("Dropdown", nil, { Size = { 150, 26 }, Pos = { 40, 40 }, Options = { "easy", "normal", "hard" }, Value = "easy" })
        local chosen
        dropdown.OnChange = function(_, id) chosen = id end

        dropdown:OnMousePressed(env.MOUSE_LEFT)
        T.truthy(dropdown:IsOpen())
        local world = env.vgui.GetWorldPanel()
        local list
        for _, c in ipairs(world:GetChildren()) do if c.ComponentName == "DropdownList" then list = c end end
        T.truthy(list and list:IsPopup())
        T.eq(table.concat({ list:GetPos() }, ","), "40,66")
        T.eq(table.concat({ list:GetSize() }, ","), "150,78")
        T.eq(list.OGPOwner, dropdown)

        client:MoveMouse(60, 66 + 26 + 10) -- the second row
        list:OnMousePressed(env.MOUSE_LEFT)
        T.eq(chosen, "normal")
        T.eq(dropdown:GetValue(), "normal")
        T.falsy(dropdown:IsOpen())
        T.falsy(list:IsValid())
    end)

    T.test("a click anywhere else closes a dropdown's list, and clicking the dropdown again closes it too", function()
        local _, _, _, UI, env = setup()
        local dropdown = UI.Create("Dropdown", nil, { Size = { 150, 26 }, Options = { "a", "b" } })
        dropdown:OnMousePressed(env.MOUSE_LEFT)
        T.truthy(dropdown:IsOpen())
        env.hook.Run("VGUIMousePressed", dropdown, env.MOUSE_LEFT)
        T.truthy(dropdown:IsOpen(), "the dropdown's own click is its business")
        env.hook.Run("VGUIMousePressed", env.vgui.GetWorldPanel(), env.MOUSE_LEFT)
        T.falsy(dropdown:IsOpen())

        dropdown:OnMousePressed(env.MOUSE_LEFT)
        dropdown:OnMousePressed(env.MOUSE_LEFT)
        T.falsy(dropdown:IsOpen())
        dropdown:OnMousePressed(env.MOUSE_LEFT)
        dropdown:Remove()
        for _, c in ipairs(env.vgui.GetWorldPanel():GetChildren()) do T.falsy(c.ComponentName == "DropdownList", "no list left behind") end
    end)

    -- A theme of its own ----------------------------------------------------------------------------------------------------

    T.test("a part of the interface can have a theme of its own, and the rest keeps the theme being shown", function()
        local _, _, client, UI = setup()
        local inside = UI.Create("Panel", nil, { Size = { 300, 100 } })
        local button = UI.Create("Button", inside, { Text = "x", Size = { 100, 26 } })
        local outside = UI.Create("Button", nil, { Text = "y", Size = { 100, 26 } })
        local shown = UI.Theme.GetId()

        client:ClearDrawn()
        outside:Paint(100, 26)
        local before = lastBoxColor(client)

        inside:SetTheme("terminal")
        T.eq(inside:GetTheme(), "terminal")
        T.eq(UI.Theme.GetId(), shown, "the theme being shown did not change")

        client:ClearDrawn()
        button:Paint(100, 26)
        local scopedColor = lastBoxColor(client)
        client:ClearDrawn()
        outside:Paint(100, 26)
        local outsideColor = lastBoxColor(client)

        T.eq(outsideColor.r .. "," .. outsideColor.g .. "," .. outsideColor.b, before.r .. "," .. before.g .. "," .. before.b, "the rest is as before")
        local terminal = UI.Themes.Resolve("terminal").hover
        T.eq(scopedColor.r .. "," .. scopedColor.g .. "," .. scopedColor.b, terminal.r .. "," .. terminal.g .. "," .. terminal.b, "inside it, the terminal theme draws")
    end)

    T.test("what is inside a part with a theme of its own is measured and written with that theme", function()
        local _, _, _, UI = setup()
        local box = UI.Create("Panel", nil, {})
        local button = UI.Create("Button", box, { Text = "x" })
        local _, plain = button:GetPreferredSize()
        local entry = UI.Create("TextEntry", box, {})
        local globalFont = entry.__font
        box:SetTheme("terminal")
        local _, scopedHeight = button:GetPreferredSize()
        T.eq(plain, UI.Theme.Number("controlHeight"))
        T.eq(scopedHeight, UI.Themes.Resolve("terminal").controlHeight, "its height is the one of that theme")
        T.truthy(entry.__font ~= globalFont, "the text field of that part has the font of that theme")
        box:SetTheme(nil)
        T.eq(select(2, button:GetPreferredSize()), plain, "without it, back to the theme being shown")
        T.eq(entry.__font, globalFont)
    end)

    T.test("the theme in use is put back after drawing, even when the drawing fails", function()
        local _, _, _, UI = setup()
        local box = UI.Create("Panel", nil, {})
        UI.Components.Register("Broken", { base = "Base", Paint = function() error("boom") end })
        local broken = UI.Create("Broken", box, {})
        box:SetTheme("terminal")
        local before = UI.Theme.Number("controlHeight")
        T.raises(function() broken:Paint(10, 10) end, "boom")
        T.eq(UI.Theme.Number("controlHeight"), before)
        T.raises(function() box:SetTheme("nonsense") end, "unknown theme")
    end)

    T.test("a theme of its own also reaches the list a dropdown opens", function()
        local _, _, client, UI = setup()
        local box = UI.Create("Panel", nil, { Size = { 300, 100 } })
        local dropdown = UI.Create("Dropdown", box, { Options = { "a", "b" }, Size = { 120, 26 } })
        box:SetTheme("terminal")
        dropdown:Open()
        local list
        for _, c in ipairs(client.env.vgui.GetWorldPanel():GetChildren()) do if c.ComponentName == "DropdownList" then list = c end end
        T.eq(UI.Components.ThemeOf(list), "terminal")
    end)

    -- Tones -----------------------------------------------------------------------------------------------------------------------

    T.test("a button has the color of a role of the theme or one of its own, lighter under the mouse and darker pressed", function()
        local _, _, client, UI, env = setup()
        client:MoveMouse(1900, 1000)
        local function fillOf(button)
            client:ClearDrawn()
            button:Paint(100, 26)
            return lastBoxColor(client)
        end
        local tokens = UI.Themes.Resolve(UI.Theme.GetId())
        local function same(c, o) return c.r == o.r and c.g == o.g and c.b == o.b end

        local plain = UI.Create("Button", nil, { Text = "x", Size = { 100, 26 } })
        T.truthy(same(fillOf(plain), tokens.surface))
        for _, role in ipairs({ "accent", "danger", "success", "warning" }) do
            local button = UI.Create("Button", nil, { Text = role, Style = role, Size = { 100, 26 } })
            T.truthy(same(fillOf(button), tokens[role]), role .. ": the color of the role")
        end

        local mine = env.Color(200, 100, 20)
        local custom = UI.Create("Button", nil, { Text = "mine", Style = mine, Size = { 100, 26 } })
        T.truthy(same(fillOf(custom), mine), "a color of its own")
        local sx, sy = custom:LocalToScreen(3, 3)
        client:MoveMouse(sx, sy)
        local lighter = fillOf(custom)
        T.truthy(lighter.r > mine.r, "lighter under the mouse")
        custom._pressed = true
        local darker = fillOf(custom)
        T.truthy(darker.r < mine.r, "darker while pressed")
        custom._pressed = false
        custom:SetEnabled(false)
        T.truthy(same(fillOf(custom), tokens.surface), "a button that is off has no color")
        T.raises(function() UI.Create("Button", nil, { Style = "blue" }) end, "unknown style")
        T.raises(function() UI.Components.ToneColor("blue") end, "unknown tone")
        T.eq(UI.Components.ToneColor("default"), nil)
        T.eq(UI.Components.ToneColor(nil), nil)
        T.eq(custom:GetStyle(), mine)
    end)

    T.test("the text on a button of a color of its own can be read: dark on a light color, light on a dark one", function()
        local _, _, client, UI, env = setup()
        client:MoveMouse(1900, 1000)
        local function textOf(color)
            local button = UI.Create("Button", nil, { Text = "t", Style = color, Size = { 100, 26 } })
            client:ClearDrawn()
            button:Paint(100, 26)
            for _, d in ipairs(client.drawn) do if d[1] == "text" then return d[6] end end
        end
        local onLight = textOf(env.Color(250, 250, 120))
        local onDark = textOf(env.Color(20, 20, 90))
        T.truthy(onLight.r < 100, "dark on yellow")
        T.truthy(onDark.r > 200, "light on dark blue")
    end)

    T.test("a progress bar is filled with a color token or a color of its own", function()
        local _, _, client, UI, env = setup()
        local bar = UI.Create("Progress", nil, { Value = 0.5, Size = { 100, 20 } })
        local function fillOf()
            client:ClearDrawn()
            bar:Paint(100, 20)
            return lastBoxColor(client)
        end
        local tokens = UI.Themes.Resolve(UI.Theme.GetId())
        T.eq(fillOf().r, tokens.accent.r)
        bar:SetColorToken("danger")
        T.eq(fillOf().r, tokens.danger.r)
        bar:SetColorToken(env.Color(1, 2, 3))
        T.eq(fillOf().g, 2)
    end)

    -- Text entry --------------------------------------------------------------------------------------------------------

    T.test("a text entry reports Enter and typing through its own callbacks", function()
        local _, _, _, UI = setup()
        local submitted, typed
        local entry = UI.Create("TextEntry", nil, { OnSubmit = function(_, t) submitted = t end, OnTextChanged = function(_, t) typed = t end })
        entry:Type("hello") -- as the game does it: OnTextChanged() with the panel only
        T.eq(typed, "hello")
        entry:OnEnter()
        T.eq(submitted, "hello")
    end)

    T.test("a text entry is a themed component and a stock text field at once", function()
        local _, _, client, UI = setup()
        local entry = UI.Create("TextEntry", nil, { Size = { 100, 26 } })
        T.truthy(entry.DrawTextEntryText, "it is a real text entry")
        T.truthy(entry.SetFlex and entry.OnThemeChanged, "and has what every component has")
        T.eq(entry.__font, UI.Theme.Font("fontBody"))
        UI.Theme.SetActive("terminal")
        T.eq(entry.__font, UI.Theme.Font("fontBody"), "its font follows the theme")
        client:ClearDrawn()
        entry:Paint(100, 26)
        T.truthy(#client.drawn > 0)
    end)

    -- Scroll --------------------------------------------------------------------------------------------------------------

    T.test("a scroll panel scrolls content that is taller than itself", function()
        local _, _, _, UI, env = setup()
        local scroll = UI.Create("Scroll", nil, { Size = { 200, 100 } })
        for i = 1, 8 do UI.Create("Label", scroll:GetContent()):SetPreferredSize(50, 30) end
        env._vguiFlush()
        local content = scroll:GetContent()
        T.eq(select(2, content:GetSize()), 8 * 30 + 7 * 6, "all the rows with the gaps")
        T.eq(select(1, content:GetSize()), 200 - 8 - 2, "room for the bar")
        T.truthy(scroll:IsScrollable())

        scroll:OnMouseWheeled(-1)
        T.eq(scroll:GetOffset(), 40)
        env._vguiFlush()
        T.eq(select(2, content:GetPos()), -40)
        scroll:OnMouseWheeled(1)
        scroll:OnMouseWheeled(1)
        T.eq(scroll:GetOffset(), 0, "never above the top")
        scroll:SetOffset(99999)
        env._vguiFlush()
        T.eq(scroll:GetOffset(), 8 * 30 + 7 * 6 - 100, "never below the end")
    end)

    T.test("a scroll panel with little content has no bar and ignores the wheel", function()
        local _, _, _, UI, env = setup()
        local scroll = UI.Create("Scroll", nil, { Size = { 200, 100 } })
        UI.Create("Label", scroll:GetContent()):SetPreferredSize(50, 30)
        env._vguiFlush()
        T.falsy(scroll:IsScrollable())
        T.eq(scroll:GetThumb(), nil)
        scroll:OnMouseWheeled(-1)
        T.eq(scroll:GetOffset(), 0)
        T.eq(select(1, scroll:GetContent():GetSize()), 200)
    end)

    T.test("the thumb of a scroll panel follows the offset and can be dragged", function()
        local _, _, client, UI, env = setup()
        local scroll = UI.Create("Scroll", nil, { Size = { 200, 100 }, Pos = { 0, 0 } })
        for _ = 1, 10 do UI.Create("Label", scroll:GetContent()):SetPreferredSize(50, 30) end
        env._vguiFlush()
        local y0, h = scroll:GetThumb()
        T.eq(y0, 0)
        T.truthy(h >= 20 and h < 100)
        scroll:SetOffset(99999)
        env._vguiFlush()
        local y1 = scroll:GetThumb()
        T.eq(y1, 100 - h, "at the bottom")

        scroll:SetOffset(0)
        env._vguiFlush()
        client:MoveMouse(196, h / 2)
        scroll:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(196, 100)
        scroll:OnCursorMoved(196, 100)
        env._vguiFlush()
        T.eq(scroll:GetOffset(), scroll:_MaxOffset(), "dragged to the end")
        scroll:OnMouseReleased(env.MOUSE_LEFT)
    end)

    -- Themes that draw the controls themselves ---------------------------------------------------------------------------

    local function withSkin(env, calls, failing)
        local skin = {}
        for _, name in ipairs({ "PaintButton", "PaintFrame", "PaintCheckBox", "PaintComboBox", "PaintNumSlider", "PaintSliderKnob" }) do
            skin[name] = function(_, panel, w, h)
                if failing == name then error("boom") end
                calls[#calls + 1] = { name, panel.Hovered, panel.Depressed, panel:GetDisabled(), panel:GetChecked(), w, h }
            end
        end
        env.derma = { GetDefaultSkin = function() return skin end }
        env.Matrix = function() return { Translate = function() end } end
        env.cam = { PushModelMatrix = function() end, PopModelMatrix = function() end }
    end

    T.test("the gmod theme draws a button with the game's skin, and the text is still ours", function()
        local _, _, client, UI, env = setup()
        local calls = {}
        withSkin(env, calls)
        UI.Theme.SetActive("gmod")
        local button = UI.Create("Button", nil, { Text = "Go", Size = { 100, 22 } })
        client:ClearDrawn()
        button:Paint(100, 22)
        T.eq(calls[1][1], "PaintButton")
        T.eq(calls[1][6], 100)
        T.contains(table.concat(client:DrawnText(), ","), "Go")
    end)

    T.test("a theme without a painter draws with its tokens, and so does the default", function()
        local _, _, client, UI, env = setup()
        local calls = {}
        withSkin(env, calls)
        local button = UI.Create("Button", nil, { Text = "Go", Size = { 100, 22 } })
        button:Paint(100, 22)
        T.eq(#calls, 0)
        T.truthy(lastBoxColor(client))
    end)

    T.test("a painter that fails is reported once and the control falls back to the tokens", function()
        local _, _, client, UI, env = setup()
        local calls = {}
        withSkin(env, calls, "PaintButton")
        UI.Theme.SetActive("gmod")
        local button = UI.Create("Button", nil, { Text = "Go", Size = { 100, 22 } })
        button:Paint(100, 22)
        button:Paint(100, 22)
        local _, count = client:Text():gsub("painter of theme 'gmod' failed", "")
        T.eq(count, 1)
        T.truthy(lastBoxColor(client), "drawn with the tokens")
        T.eq(UI.Theme.FailedPainters()[1], "gmod/Button")
    end)

    T.test("a game without the skin function leaves the drawing to the tokens", function()
        local _, _, client, UI, env = setup()
        env.derma = { GetDefaultSkin = function() return {} end }
        UI.Theme.SetActive("gmod")
        local button = UI.Create("Button", nil, { Text = "Go", Size = { 100, 22 } })
        button:Paint(100, 22)
        T.truthy(lastBoxColor(client))
    end)

    T.test("a painter can give the color of the text, which the component writes with", function()
        local _, _, client, UI, env = setup()
        local Color = env.Color
        UI.Themes.Register("flat", { paint = {
            Button = function(_, _, _, state) return true, state.hovered and Color(1, 2, 3) or Color(9, 8, 7) end,
        } })
        UI.Theme.SetActive("flat")
        local button = UI.Create("Button", nil, { Text = "Go", Size = { 100, 22 } })
        client:MoveMouse(1900, 1000)
        client:ClearDrawn()
        button:Paint(100, 22)
        local function textColor()
            for _, d in ipairs(client.drawn) do
                if d[1] == "text" and d[2] == "Go" then return d[6] end
            end
        end
        T.eq(textColor().r, 9)
        local x, y = button:LocalToScreen(3, 3)
        client:MoveMouse(x, y)
        client:ClearDrawn()
        button:Paint(100, 22)
        T.eq(textColor().r, 1, "the color follows what the control is doing")
    end)

    T.test("what a skin asks of the panel it draws is answered for every kind of control", function()
        local _, _, client, UI, env = setup()
        local Color = env.Color
        local seen = {}
        -- shaped like the game's skin: the notch color is read, the highlight is a field, a progress bar has a fraction
        local skin = {
            Colours = { Label = { Default = Color(209, 209, 209), Dark = Color(10, 10, 10) }, Button = {}, Window = {} },
            PaintNumSlider = function(_, panel) local c = panel:GetNotchColor(); seen.notch = c.r + c.a; panel:GetNotches() end,
            PaintMenuOption = function(_, panel)
                seen.rows = (seen.rows or 0) + 1
                if panel.Highlight then seen.highlighted = true end
                if panel.Hovered then seen.hovered = (seen.hovered or 0) + 1 end
                panel:GetRadio()
            end,
            PaintProgress = function(_, panel, w) seen.fraction = panel:GetFraction() * w end,
            PaintFrame = function(_, panel) seen.shadow = panel.m_bPaintShadow end,
        }
        env.derma = { GetDefaultSkin = function() return skin end }
        UI.Theme.SetActive("gmod")

        local slider = UI.Create("Slider", nil, { Range = { 0, 10 }, Value = 5, Size = { 200, 26 } })
        slider:Paint(200, 26)
        T.eq(seen.notch, 209 + 100, "the notches are the label's color, faded")

        local dropdown = UI.Create("Dropdown", nil, { Options = { "A", "B", "C" }, Value = "A", Size = { 100, 22 } })
        dropdown:Open()
        local list = dropdown._list
        client:MoveMouse(list:LocalToScreen(5, 5))
        list:Paint(100, 66)
        T.eq(seen.rows, 3)
        T.eq(seen.hovered, 1, "only the row under the cursor is hovered")
        T.falsy(seen.highlighted, "and none is highlighted")

        local progress = UI.Create("Progress", nil, { Value = 0.25, Size = { 100, 18 } })
        progress:Paint(100, 18)
        T.eq(seen.fraction, 25)

        local window = UI.Windows.Create("demo.skin", {})
        window:Open()
        window:Paint(360, 240)
        T.truthy(seen.shadow, "a window has its shadow")
        T.eq(#UI.Theme.FailedPainters(), 0)
    end)

    T.test("an addon theme can have its own painter, inherited by the themes built on it", function()
        local _, _, _, UI = setup()
        local seen = {}
        UI.Themes.Register("flat", { paint = { Button = function(_, w, h) seen[#seen + 1] = w .. "x" .. h; return true end } })
        UI.Themes.Register("flatter", { base = "flat" })
        UI.Theme.SetActive("flatter")
        local button = UI.Create("Button", nil, { Text = "Go", Size = { 40, 20 } })
        button:Paint(40, 20)
        T.eq(seen[1], "40x20")
        T.raises(function() UI.Themes.Register("bad", { paint = { Button = "no" } }) end, "paint expects a function")
    end)

    -- What a panel inherits is kept, and follows the changes --------------------------------------------------------------------

    T.test("the theme, the ground and the root a panel inherits are asked again when something above changes", function()
        local _, _, client, UI, env = setup()
        local box = UI.Create("Panel", nil, { Size = { 300, 100 } })
        local inner = UI.Create("Panel", box, { Size = { 100, 50 } })
        local label = UI.Create("Label", inner, { Text = "x" })
        T.eq(UI.Components.ThemeOf(label), nil)
        T.eq(UI.Components.GroundOf(label), "window")
        T.eq(UI.Components.VirtualRoot(label), nil)
        -- the answers are kept: the panels above are not walked again
        box:SetTheme("terminal")
        T.eq(UI.Components.ThemeOf(label), "terminal", "a theme set above reaches what was already asked")
        box:SetTheme(nil)
        T.eq(UI.Components.ThemeOf(label), nil)
        inner:SetBackground("surface")
        T.eq(UI.Components.GroundOf(label), "surface", "a ground set above reaches it too")
        inner:SetLook("glass")
        T.eq(UI.Components.GroundOf(label), "window")
        box.OGPVirtual = true
        UI.Components.Touch()
        T.eq(UI.Components.VirtualRoot(label), box)
    end)

    T.test("a panel moved to another parent finds the theme of its new parent", function()
        local _, _, client, UI = setup()
        local a = UI.Create("Panel", nil, { Size = { 100, 100 } })
        local b = UI.Create("Panel", nil, { Size = { 100, 100 } })
        a:SetTheme("terminal")
        local child = UI.Create("Label", a, { Text = "x" })
        T.eq(UI.Components.ThemeOf(child), "terminal")
        child:SetParent(b)
        T.eq(UI.Components.ThemeOf(child), nil, "the theme of the old parent is gone with it")
        child:SetParent(a)
        T.eq(UI.Components.ThemeOf(child), "terminal")
    end)

    T.test("a theme that gets a painter later, or is registered again, is asked again", function()
        local _, _, client, UI = setup()
        UI.Themes.Register("cachey", { name = "Cachey", base = "oignon" })
        T.eq(UI.Themes.GetPainter("cachey", "Button"), nil)
        local function painter() return true end
        UI.Themes.SetPaint("cachey", "Button", painter)
        T.eq(UI.Themes.GetPainter("cachey", "Button"), painter, "the painter added is found at once")
        UI.Themes.Register("cachey", { name = "Cachey", base = "oignon" })
        T.eq(UI.Themes.GetPainter("cachey", "Button"), nil, "and gone when the theme is registered again")
    end)

    -- Text types and text that fits ------------------------------------------------------------------------------------------------

    T.test("a label says what its text is, and the theme decides the font and the color", function()
        local _, _, client, UI = setup()
        local label = UI.Create("Label", nil, { Text = "Profile", Type = "title" })
        T.eq(label:GetType(), "title")
        local drawn = function()
            client:ClearDrawn()
            label:Paint(200, 20)
            for _, d in ipairs(client.drawn) do if d[1] == "text" then return d end end
        end
        local title = drawn()
        local theme = UI.Theme.Get()
        T.eq(title[6].r, theme.heading.r, "a title has the color of headings")
        label:SetType("caption")
        local caption = drawn()
        T.eq(caption[6].r, theme.textMuted.r, "a caption is muted")
        T.truthy(caption[3] ~= title[3], "and has another font")
        T.raises(function() label:SetType("loud") end, "unknown text type")
        T.truthy(table.concat(UI.TextTypes.Names(), ","):find("danger", 1, true))
    end)

    T.test("an addon adds a text type, and only roles of color are allowed", function()
        local _, _, client, UI = setup()
        UI.TextTypes.Define("price", { font = "fontTitle", color = "success" })
        local label = UI.Create("Label", nil, { Text = "$5", Type = "price" })
        client:ClearDrawn()
        label:Paint(100, 20)
        local text
        for _, d in ipairs(client.drawn) do if d[1] == "text" then text = d end end
        T.eq(text[6].g, UI.Theme.Get().success.g)
        T.raises(function() UI.TextTypes.Define("bad", { font = "fontBody", color = "pink" }) end, "must be a role")
        T.raises(function() UI.TextTypes.Define("bad", { font = "fontBody" }) end, "give")
    end)

    T.test("a text that fits grows with its room, shrinks when it would not fit, and the sizes are few", function()
        local _, _, client, UI = setup()
        local label = UI.Create("Label", nil, { Text = "12 / 90", Type = "value", Fit = true })
        local function size(w, h)
            client:ClearDrawn()
            label:Paint(w, h)
            for _, d in ipairs(client.drawn) do if d[1] == "text" then return client:FontSize(d[3]) end end
        end
        local small, big = size(80, 20), size(320, 80)
        T.truthy(small and big and big > small * 2, "four times the room, much bigger text")
        T.truthy(big <= 200)
        T.truthy(size(1000, 1000) <= 200, "never past the maximum")
        label:SetFitMax(40)
        T.truthy(size(1000, 1000) <= 40, "or the one the label was given")

        label:SetFit("shrink")
        label:SetFitMax(nil)
        local base = UI.Theme.FontSize("fontTitle")
        T.truthy(size(1000, 1000) <= base, "shrink never grows past the theme's size")
        T.truthy(size(60, 14) < base, "but gets smaller when the room is short")
        T.raises(function() label:SetFit("sometimes") end, "Fit is")

        -- the same size twice is the same font (a font is made once)
        local a, b = size(200, 50), size(200, 50)
        T.eq(a, b)
        local count = 0
        for _ in pairs(client.fonts or {}) do count = count + 1 end
        T.truthy(count < 80, "few fonts are made: " .. count)
    end)

    T.test("a text that fits is measured again when the theme changes", function()
        local _, _, client, UI = setup()
        local label = UI.Create("Label", nil, { Text = "Health", Type = "value", Fit = true })
        client:ClearDrawn()
        label:Paint(300, 60)
        UI.Theme.SetActive("terminal")
        label:OnThemeChanged()
        client:ClearDrawn()
        label:Paint(300, 60)
        local text
        for _, d in ipairs(client.drawn) do if d[1] == "text" then text = d end end
        T.truthy(text, "drawn with the other theme")
        T.falsy(string.find(client:Text(), "attempt to", 1, true))
    end)
end
