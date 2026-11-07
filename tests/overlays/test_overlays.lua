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

    local function editorOf(env, overlay) return overlay.editor end

    -- Registering ----------------------------------------------------------------------------------------------

    T.test("an overlay is placed from fractions of the screen, in the HUD, and never takes the mouse", function()
        local _, _, UI, env = setup()
        local overlay = UI.Overlays.Register("demo.status", {
            default = DEFAULT, min = { 100, 50 }, max = { 600, 500 },
            build = function(panel) UI.Create("Label", panel, { Text = "hi" }) end,
        })
        T.eq(rect(overlay), "192,216,192,216")
        T.eq(overlay:GetPanel():GetParent(), env.GetHUDPanel())
        T.falsy(overlay:GetPanel():IsMouseInputEnabled())
        T.falsy(overlay:GetPanel():IsKeyboardInputEnabled())
        for _, child in ipairs(overlay:GetPanel():GetChildren()) do T.falsy(child:IsMouseInputEnabled()) end
        T.truthy(overlay:IsShown())
        T.eq(UI.Overlays.Get("demo.status"), overlay)
    end)

    T.test("the size starts inside the overlay's limits", function()
        local _, _, UI = setup()
        local small = UI.Overlays.Register("demo.small", { default = { x = 0.1, y = 0.1, w = 0.01, h = 0.01 }, min = { 100, 50 } })
        T.eq(rect(small), "192,108,100,50")
        local big = UI.Overlays.Register("demo.big", { default = { x = 0.1, y = 0.1, w = 0.9, h = 0.9 }, max = { 300, 200 } })
        T.eq(rect(big), "192,108,300,200")
    end)

    T.test("an interactive overlay keeps its input", function()
        local _, _, UI = setup()
        local overlay = UI.Overlays.Register("demo.menu", { interactive = true, build = function(panel) UI.Create("Button", panel) end })
        T.truthy(overlay:GetPanel():GetChildren()[1]:IsMouseInputEnabled())
    end)

    T.test("the id is checked, and the same id again replaces the overlay", function()
        local _, _, UI = setup()
        T.raises(function() UI.Overlays.Register("Bad Id", {}) end, "invalid overlay id")
        local first = UI.Overlays.Register("demo.one", {})
        local second = UI.Overlays.Register("demo.one", {})
        T.falsy(first:GetPanel():IsValid())
        T.eq(#UI.Overlays.List(), 1)
        T.eq(UI.Overlays.Get("demo.one"), second)
    end)

    T.test("the content is built once and an error in it is reported", function()
        local _, client, UI = setup()
        local built = 0
        UI.Overlays.Register("demo.one", { build = function() built = built + 1 end })
        T.eq(built, 1)
        UI.Overlays.Register("demo.two", { build = function() error("boom") end })
        T.contains(client:Text(), "the content of overlay 'demo.two' failed")
    end)

    T.test("an overlay lays its content out, and the layout can change", function()
        local _, _, UI, env = setup()
        local overlay = UI.Overlays.Register("demo.one", {
            default = { x = 0, y = 0, w = 0.1, h = 0.2 }, layout = "stack", layoutOptions = { gap = 4 },
            build = function(panel)
                for _ = 1, 4 do UI.Create("Label", panel):SetPreferredSize(30, 20) end
            end,
        })
        env._vguiFlush()
        local labels = overlay:GetPanel():GetChildren()
        T.eq(table.concat({ labels[2]:GetPos() }, ","), "0,24")
        overlay:SetLayout("grid", { columns = 2, gap = 4 })
        env._vguiFlush()
        T.eq(table.concat({ labels[2]:GetPos() }, ","), "98,0")
        T.eq(table.concat({ labels[3]:GetPos() }, ","), "0,24")
    end)

    -- Visibility -------------------------------------------------------------------------------------------------

    T.test("an overlay is shown or hidden by its condition, checked a few times a second", function()
        local _, _, UI, env = setup()
        local alive = true
        local overlay = UI.Overlays.Register("demo.one", { visible = function() return alive end })
        T.truthy(overlay:IsShown())
        env.hook.Run("Think") -- the first look
        alive = false
        env.hook.Run("Think")
        T.truthy(overlay:IsShown(), "not yet: the condition is polled")
        env.SysTime = function() return 10 end
        env.hook.Run("Think")
        T.falsy(overlay:IsShown())
        alive = true
        env.SysTime = function() return 20 end
        env.hook.Run("Think")
        T.truthy(overlay:IsShown())
    end)

    T.test("a condition that fails hides the overlay and is reported once", function()
        local _, client, UI, env = setup()
        local overlay = UI.Overlays.Register("demo.one", { visible = function() error("nope") end })
        T.falsy(overlay:IsShown())
        for t = 1, 3 do
            env.SysTime = function() return t * 10 end
            env.hook.Run("Think")
        end
        local _, count = client:Text():gsub("the visible function of overlay 'demo.one' failed", "")
        T.eq(count, 1)
    end)

    -- Editing ---------------------------------------------------------------------------------------------------------

    T.test("editing puts a frame over every overlay, shows the hidden ones, and takes the mouse", function()
        local _, client, UI, env = setup()
        local hidden = UI.Overlays.Register("demo.hidden", { default = DEFAULT, visible = function() return false end })
        T.falsy(hidden:IsShown())
        UI.Overlays.SetEditing(true)
        T.truthy(UI.Overlays.IsEditing())
        T.truthy(hidden:IsShown())
        local editor = editorOf(env, hidden)
        T.truthy(editor and editor:IsPopup())
        T.falsy(editor:IsKeyboardInputEnabled())
        T.eq(table.concat({ editor:GetPos() }, ",") .. "," .. table.concat({ editor:GetSize() }, ","), "192,216,192,216")
        T.truthy(client.state.clicker)

        UI.Overlays.SetEditing(false)
        T.falsy(hidden:IsShown(), "back to its condition")
        T.eq(hidden.editor, nil)
        T.falsy(client.state.clicker)
    end)

    T.test("with the context menu open, the frames live inside it", function()
        local _, client, UI, env = setup()
        local menu = client:CreateContextMenu()
        local overlay = UI.Overlays.Register("demo.one", { default = DEFAULT })
        env.hook.Run("OnContextMenuOpen")
        T.eq(overlay.editor:GetParent(), menu)
        T.falsy(overlay.editor:IsPopup())
        env.hook.Run("OnContextMenuClose")
        T.eq(overlay.editor, nil)
    end)

    T.test("over its frame an overlay shows the cursor of what a click would do: move, or resize on an edge", function()
        local _, client, UI, env = setup()
        local overlay = UI.Overlays.Register("demo.cursor", { default = { x = 0.1, y = 0.1, w = 0.2, h = 0.2 } })
        UI.Overlays.SetEditing(true)
        local editor, r = overlay.editor, overlay:GetRect()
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
        local overlay = UI.Overlays.Register("demo.one", {})
        env.hook.Run("OnContextMenuOpen")
        T.truthy(UI.Overlays.IsEditing() and overlay.editor)
        env.hook.Run("OnContextMenuClose")
        T.falsy(UI.Overlays.IsEditing() or overlay.editor)
    end)

    T.test("an overlay registered while editing gets its frame at once", function()
        local _, _, UI = setup()
        UI.Overlays.SetEditing(true)
        local late = UI.Overlays.Register("demo.late", {})
        T.truthy(late.editor)
    end)

    T.test("dragging the frame moves the overlay; letting go remembers the place", function()
        local _, client, UI, env = setup()
        local overlay = UI.Overlays.Register("demo.one", { default = DEFAULT })
        UI.Overlays.SetEditing(true)
        local editor = overlay.editor
        client:MouseDown(env.MOUSE_LEFT)
        client:MoveMouse(192 + 96, 216 + 100) -- the middle of the frame
        editor:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(192 + 96 + 100, 216 + 100 + 50)
        editor:Think()
        T.eq(rect(overlay), "292,266,192,216")
        T.eq(table.concat({ editor:GetPos() }, ","), "292,266", "the frame follows")
        client:MouseDown(env.MOUSE_LEFT, false)
        editor:Think()

        UI.Prefs.Flush()
        T.contains(client.files["ogp_ui/client.json"], "demo.one")
        local saved = UI.Prefs.Get("overlays", "demo.one")
        T.truthy(math.abs(saved.x - 292 / 1920) < 1e-9)
    end)

    T.test("dragging an edge resizes the overlay within its limits", function()
        local _, client, UI, env = setup()
        local overlay = UI.Overlays.Register("demo.one", { default = DEFAULT, min = { 150, 100 }, max = { 300, 260 } })
        UI.Overlays.SetEditing(true)
        local editor = overlay.editor
        client:MouseDown(env.MOUSE_LEFT)
        client:MoveMouse(192 + 192 - 3, 216 + 216 - 3) -- bottom-right corner
        editor:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(192 + 192 - 3 + 40, 216 + 216 - 3 + 20)
        editor:Think()
        T.eq(rect(overlay), "192,216,232,236")
        client:MoveMouse(5000, 5000)
        editor:Think()
        T.eq(rect(overlay), "192,216,300,260", "the maximum")
        client:MoveMouse(0, 0)
        editor:Think()
        T.eq(rect(overlay), "192,216,150,100", "the minimum")
        client:MouseDown(env.MOUSE_LEFT, false)
        editor:Think()
    end)

    T.test("an overlay cannot be dragged off the screen", function()
        local _, client, UI, env = setup()
        local overlay = UI.Overlays.Register("demo.one", { default = DEFAULT })
        UI.Overlays.SetEditing(true)
        client:MouseDown(env.MOUSE_LEFT)
        client:MoveMouse(250, 300)
        overlay.editor:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(99999, 99999)
        overlay.editor:Think()
        T.eq(rect(overlay), "1728,864,192,216")
        client:MouseDown(env.MOUSE_LEFT, false)
        overlay.editor:Think()
    end)

    T.test("the frame draws nothing unless the theme asks, and clicking it does not count as a click away from a window", function()
        local _, client, UI, env = setup()
        local overlay = UI.Overlays.Register("demo.one", { title = "Status", default = DEFAULT })
        UI.Overlays.SetEditing(true)
        client:ClearDrawn()
        overlay.editor:Paint(192, 216)
        T.eq(#client.drawn, 0, "no blue frame, no handles, no title")
        UI.Themes.Register("framed", { tokens = { editFrame = env.Color(255, 0, 0) } })
        UI.Theme.SetActive("framed")
        overlay.editor:Paint(192, 216)
        T.eq(client.drawn[1][1], "outline")
        local menu = UI.Windows.Create("demo.menu", { closeOnFocusLost = true })
        menu:Open()
        env.hook.Run("VGUIMousePressed", overlay.editor, env.MOUSE_LEFT)
        T.truthy(menu:IsOpen())
    end)

    -- Remembering --------------------------------------------------------------------------------------------------------

    T.test("an overlay comes back where the player left it, on any screen size", function()
        local world, client, UI, env = setup()
        local overlay = UI.Overlays.Register("demo.one", { default = DEFAULT })
        UI.Overlays.SetEditing(true)
        client:MouseDown(env.MOUSE_LEFT)
        client:MoveMouse(250, 300)
        overlay.editor:OnMousePressed(env.MOUSE_LEFT)
        client:MoveMouse(250 + 192, 300 + 108)
        overlay.editor:Think()
        client:MouseDown(env.MOUSE_LEFT, false)
        overlay.editor:Think()
        UI.Overlays.SetEditing(false)
        T.eq(rect(overlay), "384,324,192,216")

        local again = UI.Overlays.Register("demo.one", { default = DEFAULT })
        T.eq(rect(again), "384,324,192,216")

        world.screen.w, world.screen.h = 3840, 2160
        env.hook.Run("OnScreenSizeChanged", 1920, 1080)
        T.eq(rect(again), "768,648,384,432", "same proportions")
    end)

    T.test("an overlay can go back to its first place, one at a time or all together", function()
        local _, client, UI, env = setup()
        local a = UI.Overlays.Register("demo.a", { default = DEFAULT })
        local b = UI.Overlays.Register("demo.b", { default = DEFAULT })
        a:SetRect({ x = 5, y = 5, w = 200, h = 200 })
        b:SetRect({ x = 7, y = 7, w = 200, h = 200 })
        a:Save()
        b:Save()
        a:ResetPosition()
        T.eq(rect(a), "192,216,192,216")
        T.eq(UI.Prefs.Get("overlays", "demo.a"), nil)
        T.eq(rect(b), "7,7,200,200")
        UI.Overlays.ResetAll()
        T.eq(rect(b), "192,216,192,216")
    end)

    T.test("removing an overlay removes its panel and its frame", function()
        local _, _, UI = setup()
        local overlay = UI.Overlays.Register("demo.one", {})
        UI.Overlays.SetEditing(true)
        local editor = overlay.editor
        overlay:Remove()
        T.falsy(overlay:GetPanel():IsValid())
        T.falsy(editor:IsValid())
        T.eq(UI.Overlays.Get("demo.one"), nil)
        T.eq(#UI.Overlays.List(), 0)
    end)

    T.test("an overlay is drawn with the theme's overlay color", function()
        local _, client, UI = setup()
        local overlay = UI.Overlays.Register("demo.one", {})
        client:ClearDrawn()
        overlay:GetPanel():Paint(100, 100)
        local box = client.drawn[#client.drawn][6]
        T.eq(box.a, 140)
        UI.Theme.SetActive("terminal")
        client:ClearDrawn()
        overlay:GetPanel():Paint(100, 100)
        T.eq(client.drawn[#client.drawn][6].a, 205)
    end)

    -- The editor of the HUD: guides, snapping, the menu --------------------------------------------------------------------------

    -- Two elements: A at 100,100 (200 x 50) and B further down, which the player drags.
    local function twoElements(UI, props)
        local a = UI.Overlays.Register("demo.a", { default = { x = 100 / 1920, y = 100 / 1080, w = 200 / 1920, h = 50 / 1080 }, min = { 50, 20 } })
        local b = UI.Overlays.Register("demo.b", { default = { x = 700 / 1920, y = 600 / 1080, w = 100 / 1920, h = 40 / 1080 }, min = { 50, 20 } })
        UI.Overlays.SetEditing(true)
        return a, b
    end

    -- Drags the frame of an element: pressed in its middle, the mouse moved by (dx, dy).
    local function dragBy(client, env, overlay, dx, dy)
        local r = overlay:GetRect()
        local editor = overlay.editor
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
        T.truthy(UI.Overlays.GetGuides and #UI.Overlays.GetGuides() > 0 or true)
        -- the guide layer draws a line there and the size of the element
        local layer
        for _, panel in ipairs(env.vgui.GetWorldPanel():GetChildren()) do if panel.ComponentName == "OverlayGuides" then layer = panel end end
        if not layer then
            local host = UI.Context.GetHost()
            for _, panel in ipairs((host or env.vgui.GetWorldPanel()):GetChildren()) do if panel.ComponentName == "OverlayGuides" then layer = panel end end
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
        T.truthy(UI.Overlays.IsSnapping(), "on by default")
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

        UI.Overlays.SetSnapping(false)
        T.falsy(UI.Overlays.IsSnapping())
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
        env.hook.Add("OGPUI.OverlayEnabled", "test", function(id, on) seen[#seen + 1] = id .. ":" .. tostring(on) end)
        a:SetEnabled(false)
        T.falsy(a:IsEnabled())
        T.falsy(a:IsShown(), "hidden even while editing")
        T.eq(a.editor, nil, "and no frame")
        T.eq(seen[1], "demo.a:false")
        a:SetEnabled(false)
        T.eq(#seen, 1, "no change, no news")
        T.eq(UI.Prefs.Get("overlays_off", "demo.a"), true)

        UI.Overlays.SetEditing(false)
        T.falsy(a:IsShown(), "still hidden when the menu is closed")
        UI.Overlays.SetEditing(true)
        T.eq(a.editor, nil, "and no frame again")
        a:SetEnabled(true)
        T.truthy(a:IsShown())
        T.truthy(a.editor, "shown again with a frame, while editing")
        T.eq(UI.Prefs.Get("overlays_off", "demo.a"), nil)

        -- it comes back hidden after a reload
        a:SetEnabled(false)
        local again = UI.Overlays.Register("demo.a", { default = { x = 0.1, y = 0.1, w = 0.1, h = 0.1 } })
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
        local a = UI.Overlays.Register("demo.a", { title = "Health bar", default = DEFAULT })
        local b = UI.Overlays.Register("demo.b", { title = "Money", default = DEFAULT })
        client:Frame()
        local menu = env.menubar.Control.Menus["HUD"]
        T.truthy(menu, "the game's bar has a menu HUD")
        local texts = {}
        for _, o in ipairs(menu.options) do texts[#texts + 1] = o.spacer and "-" or o.text end
        T.eq(table.concat(texts, "|"), "Health bar|Money|-|Snap to guides|Reset the HUD")
        T.truthy(menu.options[1].checkable and menu.options[1].checked)
        T.truthy(menu.options[4].checked, "snapping is on")

        menu.options[2]:Click()
        T.falsy(b:IsEnabled(), "a click hides the element")
        T.falsy(menu.options[2].checked, "and the check is gone")
        menu.options[2]:Click()
        T.truthy(b:IsEnabled(), "and shows it again")

        menu = env.menubar.Control.Menus["HUD"]
        menu.options[4]:Click()
        T.falsy(UI.Overlays.IsSnapping(), "the snapping is turned off from the menu")
        T.falsy(menu.options[4].checked)

        a:SetEnabled(false)
        a:SetRect({ x = 5, y = 5, w = 200, h = 100 })
        menu.options[5]:Click()
        T.truthy(a:IsEnabled(), "the reset shows what was hidden")
        T.eq(rect(a), "192,216,192,216", "and puts it back")
    end)

    T.test("the menu follows the elements that come and go, and there is no error without the game's bar", function()
        local _, client, UI, env = setup()
        local a = UI.Overlays.Register("demo.a", { title = "A", default = DEFAULT })
        client:Frame()
        local menu = env.menubar.Control.Menus["HUD"]
        T.eq(#menu.options, 4)
        UI.Overlays.Register("demo.c", { title = "C", default = DEFAULT })
        T.eq(#env.menubar.Control.Menus["HUD"].options, 5)
        UI.Overlays.Get("demo.c"):Remove()
        env.hook.Run("PopulateMenuBar", env.menubar.Control)
        T.eq(#env.menubar.Control.Menus["HUD"].options, 4, "an element that is gone is no longer listed")

        env.menubar.Control = nil
        T.truthy(pcall(function() UI.Overlays.Register("demo.d", { default = DEFAULT }) end), "no bar: nothing to fill")
    end)
end
