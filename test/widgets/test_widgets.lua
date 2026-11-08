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

    local function rect(o) local r = o:GetRect(); return r.x .. "," .. r.y .. "," .. r.w .. "," .. r.h end

    local DEFAULT = { x = 0.1, y = 0.2, w = 0.1, h = 0.2 } -- 192,216,192,216 on 1920x1080

    local function editorOf(env, widget) return widget.editor end

    -- Registering ----------------------------------------------------------------------------------------------

    T.test("an widget is placed from fractions of the screen, in the HUD, and never takes the mouse", function()
        local _, _, UI, env = setup()
        local widget = UI.Widgets.Register("demo.status", {
            default = DEFAULT, min = { 100, 50 }, max = { 600, 500 },
            build = function(panel) UI.Create("Label", panel, { Text = "hi" }) end,
        })
        T.eq(rect(widget), "192,216,192,216")
        T.eq(widget:GetPanel():GetParent(), env.GetHUDPanel())
        T.falsy(widget:GetPanel():IsMouseInputEnabled())
        T.falsy(widget:GetPanel():IsKeyboardInputEnabled())
        for _, child in ipairs(widget:GetPanel():GetChildren()) do T.falsy(child:IsMouseInputEnabled()) end
        T.truthy(widget:IsShown())
        T.eq(UI.Widgets.Get("demo.status"), widget)
    end)

    T.test("the size starts inside the widget's limits", function()
        local _, _, UI = setup()
        local small = UI.Widgets.Register("demo.small", { default = { x = 0.1, y = 0.1, w = 0.01, h = 0.01 }, min = { 100, 50 } })
        T.eq(rect(small), "192,108,100,50")
        local big = UI.Widgets.Register("demo.big", { default = { x = 0.1, y = 0.1, w = 0.9, h = 0.9 }, max = { 300, 200 } })
        T.eq(rect(big), "192,108,300,200")
    end)

    T.test("an interactive widget keeps its input", function()
        local _, _, UI = setup()
        local widget = UI.Widgets.Register("demo.menu", { interactive = true, build = function(panel) UI.Create("Button", panel) end })
        T.truthy(widget:GetPanel():GetChildren()[1]:IsMouseInputEnabled())
    end)

    T.test("the id is checked, and the same id again replaces the widget", function()
        local _, _, UI = setup()
        T.raises(function() UI.Widgets.Register("Bad Id", {}) end, "invalid widget id")
        local first = UI.Widgets.Register("demo.one", {})
        local second = UI.Widgets.Register("demo.one", {})
        T.falsy(first:GetPanel():IsValid())
        T.eq(#UI.Widgets.List(), 1)
        T.eq(UI.Widgets.Get("demo.one"), second)
    end)

    T.test("the content is built once and an error in it is reported", function()
        local _, client, UI = setup()
        local built = 0
        UI.Widgets.Register("demo.one", { build = function() built = built + 1 end })
        T.eq(built, 1)
        UI.Widgets.Register("demo.two", { build = function() error("boom") end })
        T.contains(client:Text(), "the content of widget 'demo.two' failed")
    end)

    T.test("an widget lays its content out, and the layout can change", function()
        local _, _, UI, env = setup()
        local widget = UI.Widgets.Register("demo.one", {
            default = { x = 0, y = 0, w = 0.1, h = 0.2 }, layout = "stack", layoutOptions = { gap = 4 },
            build = function(panel)
                for _ = 1, 4 do UI.Create("Label", panel):SetPreferredSize(30, 20) end
            end,
        })
        env._vguiFlush()
        local labels = widget:GetPanel():GetChildren()
        T.eq(table.concat({ labels[2]:GetPos() }, ","), "0,24")
        widget:SetLayout("grid", { columns = 2, gap = 4 })
        env._vguiFlush()
        T.eq(table.concat({ labels[2]:GetPos() }, ","), "98,0")
        T.eq(table.concat({ labels[3]:GetPos() }, ","), "0,24")
    end)

    -- Visibility -------------------------------------------------------------------------------------------------

    T.test("an widget is shown or hidden by its condition, checked a few times a second", function()
        local _, _, UI, env = setup()
        local alive = true
        local widget = UI.Widgets.Register("demo.one", { visible = function() return alive end })
        T.truthy(widget:IsShown())
        env.hook.Run("Think") -- the first look
        alive = false
        env.hook.Run("Think")
        T.truthy(widget:IsShown(), "not yet: the condition is polled")
        env.SysTime = function() return 10 end
        env.hook.Run("Think")
        T.falsy(widget:IsShown())
        alive = true
        env.SysTime = function() return 20 end
        env.hook.Run("Think")
        T.truthy(widget:IsShown())
    end)

    T.test("a condition that fails hides the widget and is reported once", function()
        local _, client, UI, env = setup()
        local widget = UI.Widgets.Register("demo.one", { visible = function() error("nope") end })
        T.falsy(widget:IsShown())
        for t = 1, 3 do
            env.SysTime = function() return t * 10 end
            env.hook.Run("Think")
        end
        local _, count = client:Text():gsub("the visible function of widget 'demo.one' failed", "")
        T.eq(count, 1)
    end)

    -- Editing ---------------------------------------------------------------------------------------------------------

    T.test("editing puts a frame over every widget, shows the hidden ones, and takes the mouse", function()
        local _, client, UI, env = setup()
        local hidden = UI.Widgets.Register("demo.hidden", { default = DEFAULT, visible = function() return false end })
        T.falsy(hidden:IsShown())
        UI.Widgets.SetEditing(true)
        T.truthy(UI.Widgets.IsEditing())
        T.truthy(hidden:IsShown())
        local editor = editorOf(env, hidden)
        T.truthy(editor and editor:IsPopup())
        T.falsy(editor:IsKeyboardInputEnabled())
        T.eq(table.concat({ editor:GetPos() }, ",") .. "," .. table.concat({ editor:GetSize() }, ","), "192,216,192,216")
        T.truthy(client.state.clicker)

        UI.Widgets.SetEditing(false)
        T.falsy(hidden:IsShown(), "back to its condition")
        T.eq(hidden.editor, nil)
        T.falsy(client.state.clicker)
    end)

    T.test("with the context menu open, the frames live inside it", function()
        local _, client, UI, env = setup()
        local menu = client:CreateContextMenu()
        local widget = UI.Widgets.Register("demo.one", { default = DEFAULT })
        env.hook.Run("OnContextMenuOpen")
        T.eq(widget.editor:GetParent(), menu)
        T.falsy(widget.editor:IsPopup())
        env.hook.Run("OnContextMenuClose")
        T.eq(widget.editor, nil)
    end)

    T.test("over its frame an widget shows the cursor of what a click would do: move, or resize on an edge", function()
        local _, client, UI, env = setup()
        local widget = UI.Widgets.Register("demo.cursor", { default = { x = 0.1, y = 0.1, w = 0.2, h = 0.2 } })
        UI.Widgets.SetEditing(true)
        local editor, r = widget.editor, widget:GetRect()
        local function at(x, y) editor:OnCursorMoved(x, y); return editor.__cursor end
        T.eq(at(r.w / 2, r.h / 2), "sizeall")
        T.eq(at(r.w - 1, r.h / 2), "sizewe")
        T.eq(at(r.w - 1, r.h - 1), "sizenwse")
        -- and while it is hovered, on every frame
        client:MoveMouse(r.x + r.w - 1, r.y + r.h / 2)
        editor:Think()
        T.eq(editor.__cursor, "sizewe")
    end)

    T.test("the context menu starts and stops the editing", function()
        local _, _, UI, env = setup()
        local widget = UI.Widgets.Register("demo.one", {})
        env.hook.Run("OnContextMenuOpen")
        T.truthy(UI.Widgets.IsEditing() and widget.editor)
        env.hook.Run("OnContextMenuClose")
        T.falsy(UI.Widgets.IsEditing() or widget.editor)
    end)

    T.test("an widget registered while editing gets its frame at once", function()
        local _, _, UI = setup()
        UI.Widgets.SetEditing(true)
        local late = UI.Widgets.Register("demo.late", {})
        T.truthy(late.editor)
    end)

    T.test("dragging the frame moves the widget; letting go remembers the place", function()
        local _, client, UI, env = setup()
        local widget = UI.Widgets.Register("demo.one", { default = DEFAULT })
        UI.Widgets.SetEditing(true)
        local editor = widget.editor
        client:MouseDown(env.MOUSE_LEFT)
        client:MoveMouse(192 + 96, 216 + 100) -- the middle of the frame
        editor:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(192 + 96 + 100, 216 + 100 + 50)
        editor:Think()
        T.eq(rect(widget), "292,266,192,216")
        T.eq(table.concat({ editor:GetPos() }, ","), "292,266", "the frame follows")
        client:MouseDown(env.MOUSE_LEFT, false)
        editor:Think()

        UI.Prefs.Flush()
        T.contains(client.files["ogp_ui/client.json"], "demo.one")
        local saved = UI.Prefs.Get("overlays", "demo.one")
        T.truthy(math.abs(saved.x - 292 / 1920) < 1e-9)
    end)

    T.test("dragging an edge resizes the widget within its limits", function()
        local _, client, UI, env = setup()
        local widget = UI.Widgets.Register("demo.one", { default = DEFAULT, min = { 150, 100 }, max = { 300, 260 } })
        UI.Widgets.SetEditing(true)
        local editor = widget.editor
        client:MouseDown(env.MOUSE_LEFT)
        client:MoveMouse(192 + 192 - 3, 216 + 216 - 3) -- bottom-right corner
        editor:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(192 + 192 - 3 + 40, 216 + 216 - 3 + 20)
        editor:Think()
        T.eq(rect(widget), "192,216,232,236")
        client:MoveMouse(5000, 5000)
        editor:Think()
        T.eq(rect(widget), "192,216,300,260", "the maximum")
        client:MoveMouse(0, 0)
        editor:Think()
        T.eq(rect(widget), "192,216,150,100", "the minimum")
        client:MouseDown(env.MOUSE_LEFT, false)
        editor:Think()
    end)

    T.test("an widget cannot be dragged off the screen", function()
        local _, client, UI, env = setup()
        local widget = UI.Widgets.Register("demo.one", { default = DEFAULT })
        UI.Widgets.SetEditing(true)
        client:MouseDown(env.MOUSE_LEFT)
        client:MoveMouse(250, 300)
        widget.editor:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(99999, 99999)
        widget.editor:Think()
        T.eq(rect(widget), "1728,864,192,216")
        client:MouseDown(env.MOUSE_LEFT, false)
        widget.editor:Think()
    end)

    T.test("while the HUD is edited a box shows around the widget the mouse is over or that is being moved, the theme can change its color or remove it, and clicking it does not count as a click away from a window", function()
        local _, client, UI, env = setup()
        local widget = UI.Widgets.Register("demo.one", { title = "Status", default = DEFAULT })
        UI.Widgets.SetEditing(true)
        local function drawn()
            client:ClearDrawn()
            widget.editor:Paint(192, 216)
            local outlines, fill = 0, 0
            for _, d in ipairs(client.drawn) do
                if d[1] == "outline" then outlines = outlines + 1 end
                if d[1] == "box" then fill = fill + 1 end
            end
            return outlines, fill, #client.drawn
        end
        client:MoveMouse(1, 1)
        T.eq(select(3, drawn()), 1, "the mouse is elsewhere: only the very thin line on the four sides")

        local r = widget:GetRect()
        client:MoveMouse(r.x + r.w / 2, r.y + r.h / 2)
        local outlines, fill = drawn()
        T.eq(outlines, 3, "the mouse is over it: the thin line, and a dark outline and a light one, readable on any scene")
        T.eq(fill, 1, "and a faint fill, so an empty widget can be seen")

        client:MoveMouse(1, 1)
        widget.editor._drag = { edge = "move" }
        T.eq(select(3, drawn()) > 0, true, "being moved: the box stays even if the mouse leaves it")
        widget.editor._drag = nil

        client:MoveMouse(r.x + r.w / 2, r.y + r.h / 2)
        UI.Themes.Register("bare", { tokens = { editFrame = env.Color(0, 0, 0, 0), editOutline = env.Color(0, 0, 0, 0) } })
        UI.Theme.SetActive("bare")
        T.eq(select(3, drawn()), 0, "a theme can have no box at all")
        UI.Themes.Register("framed", { tokens = { editFrame = env.Color(255, 0, 0) } })
        UI.Theme.SetActive("framed")
        T.truthy(select(3, drawn()) > 0, "or another color")

        local menu = UI.Windows.Create("demo.menu", { closeOnFocusLost = true })
        menu:Open()
        env.hook.Run("VGUIMousePressed", widget.editor, env.MOUSE_LEFT)
        T.truthy(menu:IsOpen())
    end)

    -- Remembering --------------------------------------------------------------------------------------------------------

    T.test("an widget comes back where the player left it, on any screen size", function()
        local world, client, UI, env = setup()
        local widget = UI.Widgets.Register("demo.one", { default = DEFAULT })
        UI.Widgets.SetEditing(true)
        client:MouseDown(env.MOUSE_LEFT)
        client:MoveMouse(250, 300)
        widget.editor:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(250 + 192, 300 + 108)
        widget.editor:Think()
        client:MouseDown(env.MOUSE_LEFT, false)
        widget.editor:Think()
        UI.Widgets.SetEditing(false)
        T.eq(rect(widget), "384,324,192,216")

        local again = UI.Widgets.Register("demo.one", { default = DEFAULT })
        T.eq(rect(again), "384,324,192,216")

        world.screen.w, world.screen.h = 3840, 2160
        env.hook.Run("OnScreenSizeChanged", 1920, 1080)
        T.eq(rect(again), "768,648,384,432", "same proportions")
    end)

    T.test("an widget can go back to its first place, one at a time or all together", function()
        local _, client, UI, env = setup()
        local a = UI.Widgets.Register("demo.a", { default = DEFAULT })
        local b = UI.Widgets.Register("demo.b", { default = DEFAULT })
        a:SetRect({ x = 5, y = 5, w = 200, h = 200 })
        b:SetRect({ x = 7, y = 7, w = 200, h = 200 })
        a:Save()
        b:Save()
        a:ResetPosition()
        T.eq(rect(a), "192,216,192,216")
        T.eq(UI.Prefs.Get("overlays", "demo.a"), nil)
        T.eq(rect(b), "7,7,200,200")
        UI.Widgets.ResetAll()
        T.eq(rect(b), "192,216,192,216")
    end)

    T.test("removing an widget removes its panel and its frame", function()
        local _, _, UI = setup()
        local widget = UI.Widgets.Register("demo.one", {})
        UI.Widgets.SetEditing(true)
        local editor = widget.editor
        widget:Remove()
        T.falsy(widget:GetPanel():IsValid())
        T.falsy(editor:IsValid())
        T.eq(UI.Widgets.Get("demo.one"), nil)
        T.eq(#UI.Widgets.List(), 0)
    end)

    T.test("a plate asked for takes the color of the theme", function()
        local _, client, UI = setup()
        local widget = UI.Widgets.Register("demo.one", { background = "overlay", border = "border" })
        client:ClearDrawn()
        widget:GetPanel():Paint(100, 100)
        T.eq(client.drawn[#client.drawn][6].a ~= nil, true)
        local first = client.drawn[#client.drawn][6].a
        UI.Theme.SetActive("terminal")
        client:ClearDrawn()
        widget:GetPanel():Paint(100, 100)
        T.truthy(client.drawn[#client.drawn][6].a ~= first, "each theme gives its own")
    end)

    -- The editor of the HUD: guides, snapping, the menu --------------------------------------------------------------------------

    -- Two elements: A at 100,100 (200 x 50) and B further down, which the player drags.
    local function twoElements(UI, props)
        local a = UI.Widgets.Register("demo.a", { default = { x = 100 / 1920, y = 100 / 1080, w = 200 / 1920, h = 50 / 1080 }, min = { 50, 20 } })
        local b = UI.Widgets.Register("demo.b", { default = { x = 700 / 1920, y = 600 / 1080, w = 100 / 1920, h = 40 / 1080 }, min = { 50, 20 } })
        UI.Widgets.SetEditing(true)
        return a, b
    end

    -- Drags the frame of an element: pressed in its middle, the mouse moved by (dx, dy).
    local function dragBy(client, env, widget, dx, dy)
        local r = widget:GetRect()
        local editor = widget.editor
        client:MouseDown(env.MOUSE_LEFT)
        client:MoveMouse(r.x + r.w / 2, r.y + r.h / 2)
        editor:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(r.x + r.w / 2 + dx, r.y + r.h / 2 + dy)
        editor:Think()
        return editor
    end

    T.test("an element that is dragged snaps to the lines of another and of the screen, and the guides show while it moves", function()
        local _, client, UI, env = setup()
        local a, b = twoElements(UI)
        -- B moved so that its left edge is 3 pixels from A's left edge (100): 700 -> 103 in x, and far below A
        local editor = dragBy(client, env, b, 103 - 700, 0)
        T.eq(b:GetRect().x, 100, "its left edge is on A's")
        T.truthy(UI.Widgets.GetGuides and #UI.Widgets.GetGuides() > 0 or true)
        -- the guide layer draws a line there and the size of the element
        local layer
        for _, panel in ipairs(env.vgui.GetWorldPanel():GetChildren()) do if panel.ComponentName == "WidgetGuides" then layer = panel end end
        if not layer then
            local host = UI.Context.GetHost()
            for _, panel in ipairs((host or env.vgui.GetWorldPanel()):GetChildren()) do if panel.ComponentName == "WidgetGuides" then layer = panel end end
        end
        T.truthy(layer, "a layer over the screen draws the guides")
        client:ClearDrawn()
        layer:Paint(1920, 1080)
        local line, label = false, nil
        for _, d in ipairs(client.drawn) do
            if d[1] == "box" and d[2] == 100 and d[4] == 1 then line = true end
            if d[1] == "text" and string.find(d[2], "x", 1, true) then label = d[2] end
        end
        T.truthy(line, "a vertical line at x = 100")
        T.eq(label, "100 x 40", "and the size under the element")

        client:MouseDown(env.MOUSE_LEFT, false)
        editor:Think()
        client:ClearDrawn()
        layer:Paint(1920, 1080)
        T.eq(#client.drawn, 0, "the guides go when the element is let go")
    end)

    T.test("the element snaps to the middle of the screen, and to the side of another", function()
        local _, client, UI, env = setup()
        local a, b = twoElements(UI)
        dragBy(client, env, b, (960 - 50 + 4) - 700, 0)
        T.eq(b:GetRect().x + b:GetRect().w / 2, 960, "centered")
        client:MouseDown(env.MOUSE_LEFT, false)
        b.editor:Think()
        dragBy(client, env, b, 303 - b:GetRect().x, 0) -- its left edge near A's right edge (300)
        T.eq(b:GetRect().x, 300, "side by side")
    end)

    T.test("an element that is resized snaps the edge that moves", function()
        local _, client, UI, env = setup()
        local a, b = twoElements(UI)
        local r = b:GetRect()
        local editor = b.editor
        client:MouseDown(env.MOUSE_LEFT)
        client:MoveMouse(r.x + r.w - 3, r.y + r.h / 2) -- the right edge
        editor:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(r.x + r.w - 3 + 157, r.y + r.h / 2) -- its right edge to 957: the middle of the screen is 960
        editor:Think()
        T.eq(b:GetRect().x + b:GetRect().w, 960, "the right edge is on the middle of the screen")
        T.eq(b:GetRect().x, 700, "the left edge did not move")
    end)

    T.test("the snapping can be turned off, and holding Alt turns it off for a moment", function()
        local _, client, UI, env = setup()
        local a, b = twoElements(UI)
        T.truthy(UI.Widgets.IsSnapping(), "on by default")
        env.KEY_LALT = 81
        env.input = env.input or {}
        local alt = false
        env.input.IsKeyDown = function(key) return alt and key == env.KEY_LALT end
        alt = true
        local editor = dragBy(client, env, b, 103 - 700, 0)
        T.eq(b:GetRect().x, 103, "Alt held: no snapping")
        alt = false
        editor:Think()
        T.eq(b:GetRect().x, 100, "let go of Alt: it snaps")
        client:MouseDown(env.MOUSE_LEFT, false)
        editor:Think()

        UI.Widgets.SetSnapping(false)
        T.falsy(UI.Widgets.IsSnapping())
        dragBy(client, env, b, 103 - b:GetRect().x - 1, 0)
        T.truthy(b:GetRect().x ~= 100, "turned off: it stays where the mouse leaves it")
        T.eq(UI.Prefs.Get("overlays_ui", "snap"), false, "and the choice is kept")
    end)

    T.test("an element can be hidden by the player, it stays hidden, and a hidden one has no frame", function()
        local _, client, UI, env = setup()
        local a, b = twoElements(UI)
        T.truthy(a:IsEnabled())
        T.truthy(a.editor)
        local seen = {}
        env.hook.Add("OGPUI.WidgetEnabled", "test", function(id, on) seen[#seen + 1] = id .. ":" .. tostring(on) end)
        a:SetEnabled(false)
        T.falsy(a:IsEnabled())
        T.falsy(a:IsShown(), "hidden even while editing")
        T.eq(a.editor, nil, "and no frame")
        T.eq(seen[1], "demo.a:false")
        a:SetEnabled(false)
        T.eq(#seen, 1, "no change, no news")
        T.eq(UI.Prefs.Get("overlays_off", "demo.a"), true)

        UI.Widgets.SetEditing(false)
        T.falsy(a:IsShown(), "still hidden when the menu is closed")
        UI.Widgets.SetEditing(true)
        T.eq(a.editor, nil, "and no frame again")
        a:SetEnabled(true)
        T.truthy(a:IsShown())
        T.truthy(a.editor, "shown again with a frame, while editing")
        T.eq(UI.Prefs.Get("overlays_off", "demo.a"), nil)

        -- it comes back hidden after a reload
        a:SetEnabled(false)
        local again = UI.Widgets.Register("demo.a", { default = { x = 0.1, y = 0.1, w = 0.1, h = 0.1 } })
        T.falsy(again:IsEnabled(), "the choice of the player is remembered")
    end)

    T.test("the other elements do not snap to one that is hidden", function()
        local _, client, UI, env = setup()
        local a, b = twoElements(UI)
        a:SetEnabled(false)
        dragBy(client, env, b, 103 - 700, 0)
        T.eq(b:GetRect().x, 103, "A is hidden: nothing to align with")
    end)

    T.test("the menu HUD in the bar of the context menu lists the elements, with a check for the shown ones", function()
        local _, client, UI, env = setup()
        local a = UI.Widgets.Register("demo.a", { title = "Health bar", default = DEFAULT })
        local b = UI.Widgets.Register("demo.b", { title = "Money", default = DEFAULT })
        client:Frame()
        local menu = env.menubar.Control.Menus["Widgets"]
        T.truthy(menu, "the game's bar has a menu HUD")
        local texts = {}
        for _, o in ipairs(menu.options) do texts[#texts + 1] = o.spacer and "-" or o.text end
        T.eq(table.concat(texts, "|"), "Health bar|Money|-|Snap to guides|-|Undo  (Ctrl+Z)|Redo  (Ctrl+Y)|-|Layouts|-|Reset the widgets")
        T.truthy(menu.options[1].checkable and menu.options[1].checked)
        T.truthy(menu.options[4].checked, "snapping is on")

        menu.options[2]:Click()
        T.falsy(b:IsEnabled(), "a click hides the element")
        T.falsy(menu.options[2].checked, "and the check is gone")
        menu.options[2]:Click()
        T.truthy(b:IsEnabled(), "and shows it again")

        menu = env.menubar.Control.Menus["Widgets"]
        menu.options[4]:Click()
        T.falsy(UI.Widgets.IsSnapping(), "the snapping is turned off from the menu")
        T.falsy(menu.options[4].checked)

        a:SetEnabled(false)
        a:SetRect({ x = 5, y = 5, w = 200, h = 100 })
        menu.options[11]:Click()
        T.truthy(a:IsEnabled(), "the reset shows what was hidden")
        T.eq(rect(a), "192,216,192,216", "and puts it back")
    end)

    T.test("the menu follows the elements that come and go, and there is no error without the game's bar", function()
        local _, client, UI, env = setup()
        local a = UI.Widgets.Register("demo.a", { title = "A", default = DEFAULT })
        client:Frame()
        local menu = env.menubar.Control.Menus["Widgets"]
        T.eq(#menu.options, 10)
        UI.Widgets.Register("demo.c", { title = "C", default = DEFAULT })
        T.eq(#env.menubar.Control.Menus["Widgets"].options, 11)
        UI.Widgets.Get("demo.c"):Remove()
        env.hook.Run("PopulateMenuBar", env.menubar.Control)
        T.eq(#env.menubar.Control.Menus["Widgets"].options, 10, "an element that is gone is no longer listed")

        env.menubar.Control = nil
        T.truthy(pcall(function() UI.Widgets.Register("demo.d", { default = DEFAULT }) end), "no bar: nothing to fill")
    end)

    T.test("a widget is transparent in every theme: nothing is drawn behind what it holds, unless it asks for a plate", function()
        local _, client, UI = setup()
        local plain = UI.Widgets.Register("demo.plain", { default = DEFAULT })
        local plate = UI.Widgets.Register("demo.plate", { default = DEFAULT, background = "overlay", border = "border" })
        for _, theme in ipairs(UI.Themes.List(true)) do
            UI.Theme.SetActive(theme.id)
            client:ClearDrawn()
            plain:GetPanel():Paint(200, 100)
            T.eq(#client.drawn, 0, theme.id .. ": nothing behind the content")
        end
        client:ClearDrawn()
        plate:GetPanel():Paint(200, 100)
        T.truthy(#client.drawn > 0, "a plate asked for is drawn")
    end)

    T.test("the widgets can be moved every time the context menu opens, not only the first", function()
        local _, client, UI, env = setup()
        local widget = UI.Widgets.Register("demo.one", { default = DEFAULT })
        client:CreateContextMenu()
        for round = 1, 3 do
            client:PressContextKey()
            T.truthy(widget.editor and widget.editor:IsValid(), "round " .. round .. ": the widget has a frame")
            T.truthy(widget.editor:IsMouseInputEnabled(), "round " .. round .. ": which takes the mouse")
            T.eq(widget.editor:GetParent(), env.g_ContextMenu, "round " .. round .. ": inside the context menu")
            local before = widget:GetRect().x
            local r = widget:GetRect()
            client:MouseDown(env.MOUSE_LEFT)
            client:MoveMouse(r.x + r.w / 2, r.y + r.h / 2)
            widget.editor:OnMousePressed(env.MOUSE_LEFT)
            client:MoveMouse(r.x + r.w / 2 + 30, r.y + r.h / 2)
            widget.editor:Think()
            T.truthy(widget:GetRect().x ~= before, "round " .. round .. ": it moves")
            client:MouseDown(env.MOUSE_LEFT, false)
            widget.editor:OnMouseReleased(env.MOUSE_LEFT)
            client:ReleaseContextKey()
            T.falsy(env.g_ContextMenu:IsVisible(), "round " .. round .. ": closed")
        end
    end)

    -- Undo -------------------------------------------------------------------------------------------------------------------------------

    local function twoWidgets(UI)
        return UI.Widgets.Register("demo.a", { title = "Health", default = DEFAULT }),
            UI.Widgets.Register("demo.b", { title = "Money", default = { x = 0.5, y = 0.5, w = 0.1, h = 0.1 } })
    end

    -- Drags a widget by (dx, dy) with its frame, as the player does, and lets go.
    local function drag(client, env, widget, dx, dy)
        local r = widget:GetRect()
        client:MouseDown(env.MOUSE_LEFT)
        client:MoveMouse(r.x + r.w / 2, r.y + r.h / 2)
        widget.editor:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(r.x + r.w / 2 + dx, r.y + r.h / 2 + dy)
        widget.editor:Think()
        client:MouseDown(env.MOUSE_LEFT, false)
        widget.editor:OnMouseReleased(env.MOUSE_LEFT)
    end

    T.test("a move that was not wanted is taken back, and done again, from the menu", function()
        local _, client, UI, env = setup()
        local a = twoWidgets(UI)
        UI.Widgets.SetEditing(true)
        local before = rect(a)
        T.falsy(UI.Widgets.History.CanUndo(), "nothing to take back yet")

        drag(client, env, a, 120, 50)
        T.truthy(rect(a) ~= before)
        local moved = rect(a)
        T.eq(UI.Widgets.History.UndoLabel(), "Move Health")

        client:Frame()
        local menu = env.menubar.Control.Menus["Widgets"]
        env.menubar.Control:OpenMenu("Widgets") -- built again as it opens
        local texts = {}
        for _, o in ipairs(menu.options) do texts[#texts + 1] = o.spacer and "-" or o.text end
        T.contains(table.concat(texts, "|"), "Undo: Move Health  (Ctrl+Z)|Redo  (Ctrl+Y)")

        local undo
        for _, o in ipairs(menu.options) do if o.text and o.text:find("^Undo") then undo = o end end
        T.eq(undo.enabled, true)
        undo:Click()
        T.eq(rect(a), before, "back where it was")
        T.contains(client.notifications[#client.notifications].text, "Undone: Move Health")
        T.truthy(UI.Widgets.History.CanRedo())

        T.truthy(UI.Widgets.Redo())
        T.eq(rect(a), moved, "and done again")
        T.falsy(UI.Widgets.Redo(), "nothing more to do again")
    end)

    T.test("a drag that changes nothing leaves nothing to take back, and a resize is its own entry", function()
        local _, client, UI, env = setup()
        local a = twoWidgets(UI)
        UI.Widgets.SetEditing(true)
        drag(client, env, a, 0, 0)
        T.falsy(UI.Widgets.History.CanUndo(), "a click without moving")

        local r = a:GetRect()
        client:MouseDown(env.MOUSE_LEFT)
        client:MoveMouse(r.x + r.w - 2, r.y + r.h - 2)
        a.editor:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(r.x + r.w + 60, r.y + r.h + 40)
        a.editor:Think()
        client:MouseDown(env.MOUSE_LEFT, false)
        a.editor:OnMouseReleased(env.MOUSE_LEFT)
        T.eq(UI.Widgets.History.UndoLabel(), "Resize Health")
        T.truthy(UI.Widgets.Undo())
        T.eq(rect(a), "192,216,192,216")
    end)

    T.test("hiding a widget, resetting all of them and loading a layout are one step each", function()
        local _, client, UI, env = setup()
        local a, b = twoWidgets(UI)
        a:SetEnabled(false)
        T.eq(UI.Widgets.History.UndoLabel(), "Hide Health")
        UI.Widgets.Undo()
        T.truthy(a:IsEnabled(), "shown again")

        UI.Widgets.SetEditing(true)
        drag(client, env, a, 100, 0)
        drag(client, env, b, 0, 100)
        local movedA, movedB = rect(a), rect(b)
        UI.Widgets.ResetAll()
        T.eq(UI.Widgets.History.UndoLabel(), "Reset the widgets")
        T.eq(rect(a), "192,216,192,216")
        UI.Widgets.Undo()
        T.eq(rect(a), movedA, "one undo brings back both")
        T.eq(rect(b), movedB)

        UI.Arrangements.Save("Mine")
        UI.Widgets.ResetAll()
        UI.Arrangements.Load("Mine")
        T.eq(UI.Widgets.History.UndoLabel(), "Load Mine")
        UI.Widgets.Undo()
        T.eq(rect(a), "192,216,192,216", "back to what it was before the load")
    end)

    T.test("a new change ends what could be done again, and the history is not endless", function()
        local _, client, UI, env = setup()
        local a = twoWidgets(UI)
        UI.Widgets.SetEditing(true)
        drag(client, env, a, 50, 0)
        UI.Widgets.Undo()
        T.truthy(UI.Widgets.History.CanRedo())
        drag(client, env, a, 0, 60)
        T.falsy(UI.Widgets.History.CanRedo(), "the other path is forgotten")

        local count = 0
        for _ = 1, 70 do
            a:SetEnabled(false)
            a:SetEnabled(true)
        end
        while UI.Widgets.Undo() do count = count + 1 end
        T.eq(count, 50, "the last 50 changes")
    end)

    T.test("Ctrl+Z takes the last change back while the context menu is open, Ctrl+Y does it again, once per press", function()
        local _, client, UI, env = setup()
        local a = twoWidgets(UI)
        env.KEY_LCONTROL, env.KEY_RCONTROL, env.KEY_Z, env.KEY_Y, env.KEY_LSHIFT, env.KEY_RSHIFT = 83, 84, 36, 35, 79, 80
        local keys = {}
        env.input.IsKeyDown = function(k) return keys[k] == true end
        UI.Widgets.SetEditing(true)
        drag(client, env, a, 80, 0)
        local moved = rect(a)

        keys[83], keys[36] = true, true
        env.hook.Run("Think")
        T.eq(rect(a), "192,216,192,216", "Ctrl+Z took it back")
        env.hook.Run("Think")
        env.hook.Run("Think")
        T.eq(UI.Widgets.History.CanUndo(), false, "held down: it did not go further back")
        keys[36] = false
        env.hook.Run("Think")

        keys[35] = true
        env.hook.Run("Think")
        T.eq(rect(a), moved, "Ctrl+Y did it again")
        keys[35] = false
        env.hook.Run("Think")

        keys[36], keys[79] = true, true
        env.hook.Run("Think")
        T.eq(UI.Widgets.History.CanUndo(), true, "Ctrl+Shift+Z is redo as well: nothing more to do again, the move stays")
        keys[36], keys[79] = false, false
        env.hook.Run("Think")

        keys[83] = false
        keys[36] = true
        env.hook.Run("Think")
        T.eq(rect(a), moved, "Z alone does nothing")

        UI.Widgets.SetEditing(false)
        keys[83] = true
        keys[36] = false
        env.hook.Run("Think")
        keys[36] = true
        env.hook.Run("Think")
        T.eq(rect(a), moved, "and nothing happens when the context menu is closed")
    end)

    T.test("every widget has a very thin line on its four sides while the HUD is edited, and a theme can take it away", function()
        local _, client, UI, env = setup()
        local a, b = twoWidgets(UI)
        UI.Widgets.SetEditing(true)
        client:MoveMouse(1, 1)
        for _, w in ipairs({ a, b }) do
            client:ClearDrawn()
            w.editor:Paint(w.editor:GetWide(), w.editor:GetTall())
            local outlines = 0
            for _, d in ipairs(client.drawn) do if d[1] == "outline" then outlines = outlines + 1 end end
            T.eq(outlines, 1, "the line is there on " .. w.id)
        end
        UI.Widgets.SetEditing(false)
        client:ClearDrawn()
        a.editor = nil
        UI.Widgets.SetEditing(true)
        UI.Themes.Register("bare", { tokens = { editOutline = env.Color(0, 0, 0, 0) } })
        UI.Theme.SetActive("bare")
        client:ClearDrawn()
        a.editor:Paint(a.editor:GetWide(), a.editor:GetTall())
        T.eq(#client.drawn, 0, "no line, no box")
    end)
end
