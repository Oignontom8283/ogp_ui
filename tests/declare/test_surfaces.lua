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

    -- Window ----------------------------------------------------------------------------------------------------------

    T.test("a window is declared with its tree, and opens", function()
        local _, _, UI = setup()
        local s = UI.State{ name = "x" }
        local window = UI.Window{ id = "demo.win", title = "Demo", size = { 400, 300 }, min = { 200, 150 },
            UI.VBox{ UI.Input{ id = "in", bind = s.name } },
        }
        T.eq(UI.Windows.Get("demo.win"), window)
        T.falsy(window:IsOpen(), "closed until asked")
        local w, h = window:GetSize()
        T.eq(w, 400)
        T.eq(h, 300)
        window:Open()
        T.truthy(window:IsOpen())
        T.eq(window:Find("in"):GetValue(), "x")
        T.eq(select(1, window:GetContent():GetLayout()), "fill", "one child fills the window")
    end)

    T.test("a window can have a theme of its own that a value switches on and off, and the other windows keep theirs", function()
        local _, _, UI = setup()
        local s = UI.State{ styled = false }
        local styled = UI.Window{ id = "demo.styled", size = { 300, 200 }, theme = s.styled:Map(function(on) return on and "terminal" or nil end),
            UI.Button{ "x" } }
        local plain = UI.Window{ id = "demo.plain", size = { 300, 200 }, UI.Button{ "y" } }
        T.eq(styled:GetTheme(), nil)
        s.styled:Set(true)
        T.eq(styled:GetTheme(), "terminal")
        T.eq(UI.Components.ThemeOf(find(styled, "Button")[1]), "terminal", "what is inside has it")
        T.eq(UI.Components.ThemeOf(find(plain, "Button")[1]), nil, "the other window does not")
        T.eq(UI.Theme.GetId(), UI.Theme.GetServerId(), "the theme being shown did not change")
        s.styled:Set(false)
        T.eq(styled:GetTheme(), nil)
        local fixed = UI.Window{ id = "demo.fixed", size = { 300, 200 }, theme = "light", UI.Button{ "z" } }
        T.eq(fixed:GetTheme(), "light")
    end)

    T.test("a declared window is closed by Escape, unless it says close_on_escape = false", function()
        local _, _, UI, env = setup()
        local normal = UI.Window{ id = "demo.normal", size = { 300, 200 }, UI.Label{ "a" } }
        local stays = UI.Window{ id = "demo.stays", size = { 300, 200 }, close_on_escape = false, UI.Label{ "b" } }
        stays:Open()
        T.eq(env.hook.Run("OnPauseMenuShow"), nil)
        stays:Close()
        normal:Open()
        T.eq(env.hook.Run("OnPauseMenuShow"), false)
        T.falsy(normal:IsOpen())
    end)

    T.test("a window needs an id", function()
        local _, _, UI = setup()
        T.raises(function() UI.Window{ title = "x" } end, "give 'id'")
    end)

    T.test("a window with an icon belongs to the context menu, like the ones of the game", function()
        local world, client, UI = setup()
        client:CreateContextMenu()
        local opened = 0
        local window = UI.Window{ id = "demo.win", title = "Demo - settings", icon = "icon64/tool.png", icon_title = "Demo",
            size = { 300, 200 }, on_open = function() opened = opened + 1 end,
            UI.Label{ "hello" },
        }
        world:Flush() -- the game builds its menu again to show the icon
        T.falsy(window:IsOpen(), "it waits for its icon")
        client:PressContextKey()
        local icon = client:ContextIcon("ogp_ui.demo.win")
        T.truthy(icon, "the icon is in the menu")
        client:ClickOn(icon)
        T.truthy(window:IsOpen())
        T.eq(opened, 1)
        client:ReleaseContextKey()
        T.truthy(window:IsOpen(), "the menu closes, the window waits in it like the ones of the game")
        client:PressContextKey()
        client:ClickOn(client:ContextIcon("ogp_ui.demo.win"))
        T.falsy(window:IsOpen(), "its icon closes it again")
    end)

    T.test("a window makes its lists again each time it opens", function()
        local _, _, UI = setup()
        local items = { "a" }
        local window = UI.Window{ id = "demo.win", size = { 300, 200 },
            UI.List{ items = function()
                local nodes = {}
                for _, name in ipairs(items) do nodes[#nodes + 1] = UI.Label{ name } end
                return nodes
            end },
        }
        window:Open()
        T.eq(#find(window, "Label"), 1)
        window:Close()
        items = { "a", "b" }
        window:Open()
        T.eq(#find(window, "Label"), 2)
    end)

    -- Hud ---------------------------------------------------------------------------------------------------------------

    T.test("a hud is an overlay the player moves with C, with the declared tree", function()
        local _, client, UI = setup()
        local s = UI.State{ hp = 0.5 }
        local hud = UI.Hud{ id = "demo.hud", title = "Demo", default = { x = 0.02, y = 0.4, w = 0.16, h = 0.2 }, min = { 100, 60 },
            UI.VBox{ UI.Progress{ id = "bar", bind = s.hp } },
        }
        T.eq(UI.Overlays.Get("demo.hud"), hud)
        T.eq(hud:Find("bar"):GetValue(), 0.5)
        s.hp:Set(0.8)
        T.eq(hud:Find("bar"):GetValue(), 0.8)
        client:PressContextKey()
        T.truthy(hud.editor, "while C is held it has a frame to move it")
    end)

    -- Screen and Area -----------------------------------------------------------------------------------------------------

    T.test("a screen covers the screen and lets the mouse through; an area is a part of it", function()
        local _, _, UI, env = setup()
        local screen = UI.Screen{ id = "demo.screen", UI.Label{ "full" } }
        T.truthy(screen:IsOpen())
        local w, h = screen:GetPanel():GetSize()
        T.eq(w, env.ScrW())
        T.eq(h, env.ScrH())
        T.falsy(screen:GetPanel():IsMouseInputEnabled())
        T.eq(UI.Mouse.Count(), 0, "it does not take the cursor")

        local area = UI.Area{ id = "demo.area", size = { 200, 100 }, pos = { 10, 20 }, UI.Label{ "part" } }
        local x, y = area:GetPanel():GetPos()
        T.eq(x, 10)
        T.eq(y, 20)
        T.eq(select(1, area:GetPanel():GetSize()), 200)
    end)

    T.test("an area can be anchored on the screen and follows its size", function()
        local _, _, UI, env = setup()
        local screen = UI.Screen{ id = "demo.full" }
        local corner = UI.Area{ id = "demo.corner", size = { 100, 50 }, anchor = "bottom-right" }
        env.ScrW, env.ScrH = function() return 800 end, function() return 600 end
        env.hook.Run("OnScreenSizeChanged")
        T.eq(select(1, screen:GetPanel():GetSize()), 800)
        T.eq(select(2, screen:GetPanel():GetSize()), 600)
        T.eq(select(1, corner:GetPanel():GetPos()), 700)
        T.eq(select(2, corner:GetPanel():GetPos()), 550)
        screen:Remove()
        corner:Remove()
        env.ScrW, env.ScrH = function() return 1920 end, function() return 1080 end
        local area = UI.Area{ id = "demo.area", size = { 200, 100 }, anchor = "bottom-right", margin = 10 }
        local x, y = area:GetPanel():GetPos()
        T.eq(x, env.ScrW() - 200 - 10)
        T.eq(y, env.ScrH() - 100 - 10)
        local center = UI.Area{ id = "demo.center", size = { 200, 100 }, anchor = "center" }
        local cx, cy = center:GetPanel():GetPos()
        T.eq(cx, math.floor((env.ScrW() - 200) / 2))
        T.eq(cy, math.floor((env.ScrH() - 100) / 2))
        T.raises(function() UI.Area{ id = "demo.bad", size = { 1, 1 }, anchor = "middle" } end, "unknown anchor")
        T.raises(function() UI.Area{ id = "demo.bad" } end, "size")
    end)

    T.test("a surface that takes input asks for the cursor while it is open, and gives it back", function()
        local _, client, UI = setup()
        local screen = UI.Screen{ id = "demo.menu", input = true, open = false, UI.Button{ "x" } }
        T.eq(UI.Mouse.Count(), 0)
        screen:Open()
        T.eq(UI.Mouse.Count(), 1)
        T.truthy(client.state.clicker)
        screen:Close()
        T.eq(UI.Mouse.Count(), 0)
        T.falsy(client.state.clicker)
        screen:Toggle()
        T.truthy(screen:IsOpen())
        screen:Remove()
        T.eq(UI.Mouse.Count(), 0)
    end)

    T.test("a surface with a condition shows only while it is true", function()
        local _, _, UI, env = setup()
        local alive = true
        local area = UI.Area{ id = "demo.cond", size = { 50, 50 }, visible = function() return alive end }
        T.truthy(area:GetPanel():IsVisible())
        alive = false
        env.hook.Run("Think")
        T.falsy(area:GetPanel():IsVisible())
        alive = true
        env.hook.Run("Think")
        T.truthy(area:GetPanel():IsVisible())
        area:Close()
        env.hook.Run("Think")
        T.falsy(area:GetPanel():IsVisible(), "closed stays hidden")
    end)

    -- World -------------------------------------------------------------------------------------------------------------------

    local function fakeEntity(env, pos)
        local ent = { pos = pos }
        function ent:IsValid() return true end
        function ent:LocalToWorld(v) return self.pos + v end
        function ent:LocalToWorldAngles(a) return a end
        return ent
    end

    local function drawnWorld(client)
        local n = 0
        for _, entry in ipairs(client.drawn) do if entry[1] == "paint3d2d" then n = n + 1 end end
        return n
    end

    T.test("a tree is drawn in the world on an entity, near the player, and only there", function()
        local _, client, UI, env = setup()
        local ent = fakeEntity(env, env.Vector(50, 0, 0))
        local world = UI.World{ id = "demo.world", entity = ent, offset = env.Vector(0, 0, 10), size = { 256, 128 }, scale = 0.1,
            UI.Label{ "Shop" },
        }
        T.truthy(world:IsOpen())
        client:ClearDrawn()
        env.hook.Run("PostDrawTranslucentRenderables", false, false)
        T.eq(drawnWorld(client), 1)
        local at = client.drawn[#client.drawn][3]
        T.eq(at.pos.z, 10)
        T.eq(at.scale, 0.1)
        T.eq(env.cam.__in3d2d, nil, "the 3D drawing is ended")

        client:ClearDrawn()
        env.hook.Run("PostDrawTranslucentRenderables", false, true)
        T.eq(drawnWorld(client), 0, "not in the skybox pass")

        ent.pos = env.Vector(5000, 0, 0)
        env.hook.Run("PostDrawTranslucentRenderables", false, false)
        T.eq(drawnWorld(client), 0, "too far")

        world:Remove()
        ent.pos = env.Vector(50, 0, 0)
        env.hook.Run("PostDrawTranslucentRenderables", false, false)
        T.eq(drawnWorld(client), 0, "removed")
    end)

    T.test("a tree can be drawn at a place instead of an entity, and a closed one is not drawn", function()
        local _, client, UI, env = setup()
        local world = UI.World{ id = "demo.world", at = function() return env.Vector(10, 0, 0), env.Angle(0, 90, 0) end, size = { 100, 50 },
            UI.Label{ "Sign" } }
        client:ClearDrawn()
        env.hook.Run("PostDrawTranslucentRenderables", false, false)
        T.eq(drawnWorld(client), 1)
        world:Close()
        client:ClearDrawn()
        env.hook.Run("PostDrawTranslucentRenderables", false, false)
        T.eq(drawnWorld(client), 0)
        T.raises(function() UI.World{ id = "demo.bad", size = { 1, 1 } } end, "entity")
        T.raises(function() UI.World{ id = "demo.bad", at = function() end } end, "size")
    end)

    T.test("the panel of a world tree is not painted by the game's own pass and takes no mouse", function()
        local _, _, UI, env = setup()
        local world = UI.World{ id = "demo.world", at = function() return env.Vector(0, 0, 0), env.Angle() end, size = { 100, 50 } }
        T.truthy(world:GetPanel():IsPaintedManually())
        T.falsy(world:GetPanel():IsMouseInputEnabled())
    end)
end
