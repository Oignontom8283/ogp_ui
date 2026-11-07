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

    -- A world surface the player points at -------------------------------------------------------------------------------------

    -- A surface lying on the ground at the origin, 200 x 100 pixels at 0.1 unit a pixel (20 x 10 units): the player looks down at it.
    -- The x of the surface goes along the world's X, its y along the world's -Y.
    local function lookAt(env, x, y, height)
        local me = env.LocalPlayer()
        me.eyePos = env.Vector(x * 0.1, -y * 0.1, height or 30)
        me.aim = env.Vector(0, 0, -1)
    end

    local function floorSurface(UI, env, props, ...)
        local def = { id = "demo.floor", at = function() return env.Vector(0, 0, 0), env.Angle(0, 0, 0) end, size = { 200, 100 },
            scale = 0.1, interact = true }
        for k, v in pairs(props or {}) do def[k] = v end
        for i, child in ipairs({ ... }) do def[i] = child end
        return UI.World(def)
    end

    local function frame(env) env.hook.Run("PostDrawTranslucentRenderables", false, false) end

    T.test("the player points at a world surface: a cursor follows the aim, and only while it is on the surface and near", function()
        local _, client, UI, env = setup()
        local world = floorSurface(UI, env, nil, UI.Label{ "x" })
        lookAt(env, 50, 20)
        frame(env)
        local x, y = world:GetCursor()
        T.truthy(math.abs(x - 50) < 1e-6 and math.abs(y - 20) < 1e-6, "where the aim meets the surface, in its pixels")
        T.truthy(world:IsAimed())

        lookAt(env, 250, 20)
        frame(env)
        T.falsy(world:IsAimed(), "beside it")
        lookAt(env, 50, 20, 300)
        frame(env)
        T.falsy(world:IsAimed(), "too far (reach 150 units)")

        lookAt(env, 50, 20)
        env.LocalPlayer().aim = env.Vector(0, 0, 1)
        frame(env)
        T.falsy(world:IsAimed(), "looking away")
        env.LocalPlayer().eyePos = env.Vector(5, -2, -30)
        env.LocalPlayer().aim = env.Vector(0, 0, 1)
        frame(env)
        T.falsy(world:IsAimed(), "from behind it")

        lookAt(env, 50, 20)
        env.LocalPlayer().aim = env.Vector(0, 0, -1)
        client:ClearDrawn()
        frame(env)
        local dot = false
        for _, d in ipairs(client.drawn) do
            -- the outline of the dot: 8 pixels at the default size of 6, around the cursor
            if d[1] == "box" and d[4] == 8 and d[5] == 8 and math.abs(d[2] + 4 - 50) < 1 and math.abs(d[3] + 4 - 20) < 1 then dot = true end
        end
        T.truthy(dot, "a dot is drawn at the cursor")
    end)

    T.test("a surface that does not ask for interaction has no cursor", function()
        local _, client, UI, env = setup()
        local world = floorSurface(UI, env, { interact = false }, UI.Label{ "x" })
        lookAt(env, 50, 20)
        frame(env)
        T.falsy(world:IsAimed())
        T.eq(world:GetCursor(), nil)
    end)

    T.test("a button on a world surface is pressed with the use key while the cursor is on it, and not elsewhere", function()
        local _, client, UI, env = setup()
        local clicks = 0
        local world = floorSurface(UI, env, nil, UI.VBox{ UI.Button{ "Go", id = "b", size = { 60, 30 }, on_click = function() clicks = clicks + 1 end } })
        env._vguiFlush()
        local button = world:Find("b")
        local bx, by = button:GetPos()
        local me = env.LocalPlayer()
        local function useKey()
            env.hook.Run("KeyPress", me, env.IN_USE)
            env.hook.Run("KeyRelease", me, env.IN_USE)
        end

        lookAt(env, bx + 10, by + 10)
        frame(env)
        T.truthy(button:IsOver(), "the cursor is over the button")
        useKey()
        T.eq(clicks, 1)

        lookAt(env, 190, 90)
        frame(env)
        T.falsy(button:IsOver())
        useKey()
        T.eq(clicks, 1, "the cursor is not on the button: nothing")

        lookAt(env, bx + 10, by + 10)
        frame(env)
        env.hook.Run("KeyPress", me, env.IN_USE)
        lookAt(env, 190, 90)
        frame(env)
        env.hook.Run("KeyRelease", me, env.IN_USE)
        T.eq(clicks, 1, "let go away from the button: it is not a click")
    end)

    T.test("the cursor tells what it enters and leaves, so a button plays its hover sound", function()
        local _, client, UI, env = setup()
        UI.Theme.SetActive("gmod")
        local world = floorSurface(UI, env, nil, UI.VBox{ UI.Button{ "Go", id = "b", size = { 60, 30 } } })
        env._vguiFlush()
        local button = world:Find("b")
        local bx, by = button:GetPos()
        client.sounds = {}
        lookAt(env, bx + 10, by + 10)
        frame(env)
        T.eq(table.concat(client.sounds, ","), "garrysmod/ui_hover.wav", "entering")
        frame(env)
        T.eq(#client.sounds, 1, "once, not at every frame")
        lookAt(env, 190, 90)
        frame(env)
        T.falsy(button:IsOver(), "leaving")
    end)

    T.test("the use key can be swapped for the attack key", function()
        local _, client, UI, env = setup()
        local clicks = 0
        local world = floorSurface(UI, env, { interact_key = "attack" }, UI.VBox{ UI.Button{ "Go", id = "b", size = { 60, 30 }, on_click = function() clicks = clicks + 1 end } })
        env._vguiFlush()
        local bx, by = world:Find("b"):GetPos()
        lookAt(env, bx + 10, by + 10)
        frame(env)
        local me = env.LocalPlayer()
        env.hook.Run("KeyPress", me, env.IN_USE)
        env.hook.Run("KeyRelease", me, env.IN_USE)
        T.eq(clicks, 0)
        env.hook.Run("KeyPress", me, env.IN_ATTACK)
        env.hook.Run("KeyRelease", me, env.IN_ATTACK)
        T.eq(clicks, 1)
        T.raises(function() floorSurface(UI, env, { id = "demo.bad", interact_key = "jump" }) end, "interact_key")
    end)

    T.test("a slider on a world surface follows the cursor while the key is held", function()
        local _, client, UI, env = setup()
        local world = floorSurface(UI, env, nil, UI.Slider{ id = "s", min = 0, max = 100, decimals = 0, size = { 100, 20 } })
        env._vguiFlush()
        local slider = world:Find("s")
        local sx, sy = slider:GetPos()
        local me = env.LocalPlayer()
        lookAt(env, sx + 10, sy + 10)
        frame(env)
        env.hook.Run("KeyPress", me, env.IN_USE)
        local low = slider:GetValue()
        lookAt(env, sx + 90, sy + 10)
        frame(env)
        local high = slider:GetValue()
        env.hook.Run("KeyRelease", me, env.IN_USE)
        T.truthy(high > low, "dragged to the right")
        lookAt(env, sx + 20, sy + 10)
        frame(env)
        T.eq(slider:GetValue(), high, "let go: it stays")
    end)

    T.test("a component in a world surface asks the cursor of the surface, with the place of its parents taken into account", function()
        local _, client, UI, env = setup()
        local world = floorSurface(UI, env, nil, UI.VBox{ padding = 20, UI.Button{ "A", id = "b", size = { 60, 30 } } })
        env._vguiFlush()
        local button = world:Find("b")
        local ax, ay = button:GetPos()
        local parentX, parentY = button:GetParent():GetPos()
        lookAt(env, parentX + ax + 7, parentY + ay + 9)
        frame(env)
        local cx, cy = button:GetCursor()
        T.truthy(math.abs(cx - 7) < 1e-6 and math.abs(cy - 9) < 1e-6, "in its own coordinates")
    end)

    -- The screen of a weapon in the hand --------------------------------------------------------------------------------------------

    local function fakeWeapon(env, class)
        local weapon = { class = class }
        function weapon:IsValid() return true end
        function weapon:GetClass() return self.class end
        return weapon
    end

    local function paintedInto(client)
        local list = {}
        for _, d in ipairs(client.drawn) do
            if d[1] == "paint2d" then list[#list + 1] = d[3] and d[3].name or "screen" end
        end
        return table.concat(list, ",")
    end

    T.test("a tree is drawn on the screen of the weapon in the hand, the way the Toolgun does, and only for that weapon", function()
        local _, client, UI, env = setup()
        local screen = UI.WeaponScreen{ id = "demo.tool", weapon = "gmod_tool", material = "models/weapons/v_toolgun/screen", size = { 256, 256 },
            UI.Label{ "Hello", id = "l" } }
        T.truthy(screen:IsOpen())
        T.eq(screen:GetPanel():GetWide(), 256)
        T.eq(screen:Find("l"):GetText(), "Hello")

        local tool = fakeWeapon(env, "gmod_tool")
        local material = env.Material("models/weapons/v_toolgun/screen")
        client.frame = 1
        client:ClearDrawn()
        env.hook.Run("PreDrawViewModel", {}, env.LocalPlayer(), tool)
        T.eq(paintedInto(client), "OGPUI_demo.tool_256x256", "drawn into its render target")

        -- the pistol has another screen: nothing is drawn for it
        client:ClearDrawn()
        client.frame = 2
        env.hook.Run("PreDrawViewModel", {}, env.LocalPlayer(), fakeWeapon(env, "weapon_pistol"))
        T.eq(paintedInto(client), "")
    end)

    T.test("the weapon is asked for our screen instead of its own, once a frame, and gets its own back when the surface is removed", function()
        local _, client, UI, env = setup()
        local ownCalls = 0
        local tool = fakeWeapon(env, "gmod_tool")
        tool.RenderScreen = function() ownCalls = ownCalls + 1 end
        local me = env.LocalPlayer()
        function me:GetWeapons() return { tool } end
        local original = tool.RenderScreen

        local screen = UI.WeaponScreen{ id = "demo.tool", weapon = "gmod_tool", material = "models/weapons/v_toolgun/screen", UI.Label{ "x" } }
        client.frame = 1
        env.hook.Run("PreDrawViewModel", {}, env.LocalPlayer(), tool)
        T.truthy(tool.RenderScreen ~= original, "the engine calls the screen of the surface")
        client:ClearDrawn()
        client.frame = 2
        tool.RenderScreen()   -- what the engine does
        tool.RenderScreen()   -- and again in the same frame
        env.hook.Run("PreDrawViewModel", {}, env.LocalPlayer(), tool)
        local count = 0
        for _, d in ipairs(client.drawn) do if d[1] == "paint2d" then count = count + 1 end end
        T.eq(count, 1, "drawn once for the frame")
        T.eq(ownCalls, 0, "the weapon's own drawing did not run")

        screen:Remove()
        T.eq(tool.RenderScreen, original, "removed: the weapon draws its own screen again")
        client.frame = 3
        client:ClearDrawn()
        env.hook.Run("PreDrawViewModel", {}, env.LocalPlayer(), tool)
        T.eq(paintedInto(client), "", "and nothing is drawn")
    end)

    T.test("the screen of a weapon follows its condition, can be closed, and the texture of the material is the render target", function()
        local _, client, UI, env = setup()
        local show = true
        local screen = UI.WeaponScreen{ id = "demo.tool", weapon = function(w) return w:GetClass() == "gmod_tool" end,
            material = "models/weapons/v_toolgun/screen", visible = function() return show end, UI.Label{ "x" } }
        local tool = fakeWeapon(env, "gmod_tool")
        client.frame = 1
        client:ClearDrawn()
        env.hook.Run("PreDrawViewModel", {}, env.LocalPlayer(), tool)
        T.eq(#client.drawn > 0 and paintedInto(client) ~= "", true, "a function can say which weapon")

        show = false
        client.frame = 2
        client:ClearDrawn()
        env.hook.Run("PreDrawViewModel", {}, env.LocalPlayer(), tool)
        T.eq(paintedInto(client), "", "not while its condition says no")
        show = true
        screen:Close()
        client.frame = 3
        client:ClearDrawn()
        env.hook.Run("PreDrawViewModel", {}, env.LocalPlayer(), tool)
        T.eq(paintedInto(client), "", "not while it is closed")
        screen:Open()
        client.frame = 4
        env.hook.Run("PreDrawViewModel", {}, env.LocalPlayer(), tool)
        T.eq(paintedInto(client), "OGPUI_demo.tool_256x256")
    end)

    T.test("a weapon screen needs an id, a weapon and a material", function()
        local _, _, UI = setup()
        T.raises(function() UI.WeaponScreen{ weapon = "x", material = "m" } end, "give 'id'")
        T.raises(function() UI.WeaponScreen{ id = "demo.w", material = "m" } end, "give 'weapon'")
        T.raises(function() UI.WeaponScreen{ id = "demo.w", weapon = "x" } end, "give 'material'")
        T.raises(function() UI.WeaponScreen{ id = "demo.w", weapon = 5, material = "m" } end, "class name or a function")
    end)

    T.test("the panel of a world tree is not painted by the game's own pass and takes no mouse", function()
        local _, _, UI, env = setup()
        local world = UI.World{ id = "demo.world", at = function() return env.Vector(0, 0, 0), env.Angle() end, size = { 100, 50 } }
        T.truthy(world:GetPanel():IsPaintedManually())
        T.falsy(world:GetPanel():IsMouseInputEnabled())
    end)
end
