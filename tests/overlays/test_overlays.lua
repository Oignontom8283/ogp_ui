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
end
