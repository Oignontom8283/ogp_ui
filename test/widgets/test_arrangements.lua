return function(T, Mock, root, coreRoot)
    local DEFAULT = { x = 0.1, y = 0.2, w = 0.1, h = 0.2 } -- 192,216,192,216 on 1920x1080

    -- A server and clients who join it; `group` is the group of the first player, set before the game starts (the server asks what
    -- they may do when they are ready).
    -- rank: the OGP rank of alice ("admin" has the permission ogp_ui.arrangement, "superadmin" inherits from it), or nil
    local function setup(rank)
        local world = Mock.NewWorld(coreRoot)
        world:AddAddon(root, "ogp_ui")
        local server = world:NewServer()
        server:Boot()
        server.env.OGP.Ranks.Create("admin", { permissions = { "ogp_ui.arrangement" } })
        server.env.OGP.Ranks.Create("superadmin", { inherits = "admin" })
        local client = world:NewClient("alice")
        if rank then server.env.OGP.Permissions.SetRank(client.localPlayer, rank) end
        client:Boot()
        return world, server, client, client.env.OGP.UI, client.env
    end

    local function rect(o) local r = o:GetRect(); return r.x .. "," .. r.y .. "," .. r.w .. "," .. r.h end

    local function widgetsOf(UI)
        return UI.Widgets.Register("demo.a", { title = "A", default = DEFAULT }),
            UI.Widgets.Register("demo.b", { title = "B", default = { x = 0.5, y = 0.5, w = 0.1, h = 0.1 } })
    end

    local function entry(x, y, w, h, shown) return { x = x, y = y, w = w, h = h, shown = shown } end

    local function arrangement(a, b)
        return { widgets = { ["demo.a"] = a, ["demo.b"] = b } }
    end

    -- What is accepted -------------------------------------------------------------------------------------------------------------

    T.test("an arrangement is rebuilt from what is known and in range, and anything else is refused", function()
        local _, _, _, UI = setup()
        local A = UI.Arrangements
        local clean = A.Clean({ widgets = { ["demo.a"] = { x = 0.123456, y = -3, w = 9, h = 0.5, extra = "x", shown = false } }, evil = true })
        T.eq(clean.widgets["demo.a"].x, 0.1235, "rounded")
        T.eq(clean.widgets["demo.a"].y, 0, "kept on the screen")
        T.eq(clean.widgets["demo.a"].w, 1)
        T.eq(clean.widgets["demo.a"].shown, false)
        T.eq(clean.widgets["demo.a"].extra, nil)
        T.eq(clean.evil, nil)
        T.eq(A.Clean({ widgets = { ["demo.a"] = { x = 0.1, y = 0.1, w = 0.1, h = 0.1 } } }).widgets["demo.a"].shown, true, "shown unless it says no")

        T.eq(A.Clean(nil), nil)
        T.eq(A.Clean({ widgets = {} }), nil, "no widget")
        T.eq(A.Clean({ widgets = { ["Bad Id"] = { x = 0, y = 0, w = 0.1, h = 0.1 } } }), nil)
        T.eq(A.Clean({ widgets = { ["demo.a"] = { x = "a", y = 0, w = 0.1, h = 0.1 } } }), nil)
        T.eq(A.Clean({ widgets = { ["demo.a"] = { x = 0 / 0, y = 0, w = 0.1, h = 0.1 } } }), nil, "not a number")
        local many = { widgets = {} }
        for i = 1, 65 do many.widgets["demo.w" .. i] = { x = 0, y = 0, w = 0.1, h = 0.1 } end
        T.eq(A.Clean(many), nil, "too many")
    end)

    T.test("a name is cleaned: control characters out, spaces trimmed, not too long, not empty", function()
        local _, _, _, UI = setup()
        local A = UI.Arrangements
        T.eq(A.CleanName("  My layout \t"), "My layout")
        T.eq(A.CleanName("a\nb"), "ab")
        T.eq(#A.CleanName(string.rep("x", 100)), 40)
        T.eq(A.CleanName("   "), nil)
        T.eq(A.CleanName(42), nil)
    end)

    -- The server's ---------------------------------------------------------------------------------------------------------------------

    local function send(world, client, text)
        local env = client.env
        env.net.Start("ogp_ui_arrangement_save")
        env.net.WriteString(text)
        env.net.SendToServer()
        world:Flush()
    end

    T.test("a player who has the right saves the arrangement for everyone: a file, sent to all, and a new player gets it", function()
        local world, server, alice, UI, env = setup("superadmin")
        T.truthy(UI.Arrangements.MayChangeServer(), "the server told alice she may")
        local a, b = widgetsOf(UI)
        a:SetRect({ x = 700, y = 300, w = 200, h = 100 })
        b:SetEnabled(false)

        local bob = world:NewClient("bob")
        bob:Boot()
        local bobUI = bob.env.OGP.UI
        T.falsy(bobUI.Arrangements.MayChangeServer(), "bob may not")
        local bobA = bobUI.Widgets.Register("demo.a", { default = DEFAULT })
        T.eq(rect(bobA), "192,216,192,216", "nothing from the server yet")

        T.truthy(UI.Arrangements.SaveServer())
        world:Flush()
        T.contains(server.files["ogp_ui/arrangement.json"], "demo.a")
        T.truthy(server.env.OGP.UI.Arrangements.GetServer().widgets["demo.a"])
        T.contains(alice.notifications[1].text, "Saved for everyone")

        T.eq(rect(bobA), "700,300,200,100", "bob has it, he had not placed it himself")
        T.eq(bobUI.Widgets.Register("demo.b", { default = DEFAULT }):IsEnabled(), false, "hidden as the server says")

        local carol = world:NewClient("carol")
        carol:Boot()
        T.eq(rect(carol.env.OGP.UI.Widgets.Register("demo.a", { default = DEFAULT })), "700,300,200,100", "a player who joins later too")
    end)

    T.test("the server's arrangement is kept in its file and loaded again when the server starts", function()
        local world, server, alice, UI = setup("superadmin")
        local a = widgetsOf(UI)
        a:SetRect({ x = 960, y = 540, w = 192, h = 108 })
        UI.Arrangements.SaveServer()
        world:Flush()

        local world2 = Mock.NewWorld(coreRoot)
        world2:AddAddon(root, "ogp_ui")
        local server2 = world2:NewServer()
        server2.files, server2.dirs = server.files, server.dirs
        server2:Boot()
        local saved = server2.env.OGP.UI.Arrangements.GetServer()
        T.eq(saved.widgets["demo.a"].x, 0.5)
    end)

    T.test("a player who has not the right is refused, and the file does not change", function()
        local world, server, alice, UI = setup(nil)
        widgetsOf(UI)
        T.falsy(UI.Arrangements.MayChangeServer())
        T.eq(UI.Arrangements.SaveServer(), false)
        -- even by sending the message by hand
        send(world, alice, alice.env.util.TableToJSON(arrangement(entry(0.1, 0.1, 0.1, 0.1), entry(0.3, 0.3, 0.1, 0.1))))
        T.eq(server.files["ogp_ui/arrangement.json"], nil)
        T.contains(alice.notifications[#alice.notifications].text, "do not have the right")
    end)

    T.test("the server refuses what is too big, not valid, or sent too fast; and an empty message removes the arrangement", function()
        local world, server, alice, UI = setup("superadmin")
        widgetsOf(UI)
        UI.Arrangements.SaveServer()
        world:Flush()
        local good = server.env.OGP.UI.Arrangements.GetServer()
        T.truthy(good)

        local function later() world.time = world.time + 2 end
        later()
        send(world, alice, string.rep("x", 20000))
        T.contains(alice.notifications[#alice.notifications].text, "too big")
        later()
        send(world, alice, "{\"widgets\":{\"Bad Id\":{}}}")
        T.contains(alice.notifications[#alice.notifications].text, "not valid")
        T.eq(server.env.OGP.UI.Arrangements.GetServer(), good, "nothing changed")

        local count = #alice.notifications
        send(world, alice, "")
        T.eq(#alice.notifications, count, "a second message in the same second is ignored")
        later()
        send(world, alice, "")
        T.eq(server.env.OGP.UI.Arrangements.GetServer(), nil, "removed")
        T.eq(server.files["ogp_ui/arrangement.json"], nil, "and the file too")
        T.eq(UI.Arrangements.GetServer(), nil, "everyone knows")
    end)

    -- Where the widgets are -------------------------------------------------------------------------------------------------------------

    T.test("the player's default, what they did, the server's and the addon's are tried in that order", function()
        local world, server, alice, UI = setup("superadmin")
        local a, b = widgetsOf(UI)
        local A = UI.Arrangements

        -- the addon's
        T.eq(rect(a), "192,216,192,216")
        -- the server's, over it
        a:SetRect({ x = 100, y = 100, w = 200, h = 100 })
        UI.Arrangements.SaveServer()
        world:Flush()
        a:ResetPosition()
        T.eq(rect(a), "100,100,200,100", "the reset goes to the server's, not the addon's")

        -- what the player did, over the server's
        a:SetRect({ x = 500, y = 500, w = 200, h = 100 })
        a:Save()
        local again = UI.Widgets.Register("demo.a", { default = DEFAULT })
        T.eq(rect(again), "500,500,200,100")

        -- the player's default, over what they did
        A.Save("Mine")
        again:SetRect({ x = 900, y = 900, w = 200, h = 100 })
        again:Save()
        T.truthy(A.SetDefault("Mine"))
        local third = UI.Widgets.Register("demo.a", { default = DEFAULT })
        T.eq(rect(third), "500,500,200,100", "the default arrangement wins")

        -- and the reset ignores the default too
        third:ResetPosition()
        T.eq(rect(third), "100,100,200,100")
    end)

    T.test("a new arrangement of the server moves the widgets the player did not place, and leaves the others", function()
        local world, server, alice, UI = setup("superadmin")
        local bob = world:NewClient("bob")
        bob:Boot()
        local bobUI = bob.env.OGP.UI
        local a, b = widgetsOf(bobUI)
        b:SetRect({ x = 1000, y = 100, w = 150, h = 90 })
        b:Save() -- bob placed B himself

        widgetsOf(UI)
        UI.Arrangements.SaveServer()
        world:Flush()
        T.eq(rect(a), "192,216,192,216", "this one follows the server (the server's has it at its addon's place)")
        T.eq(rect(b), "1000,100,150,90", "and bob's own stays")
    end)

    T.test("the player's arrangements: saved under a name, listed in order, loaded, deleted, one chosen for the start; kept between games", function()
        local world, server, alice, UI = setup(nil)
        local a, b = widgetsOf(UI)
        local A = UI.Arrangements
        a:SetRect({ x = 300, y = 300, w = 200, h = 100 })
        T.eq(A.Save("  zebra "), "zebra")
        a:SetRect({ x = 600, y = 600, w = 200, h = 100 })
        b:SetEnabled(false)
        T.eq(A.Save("Alpha"), "Alpha")
        T.eq(A.Save("beta"), "beta")
        T.eq(table.concat(A.List(), ","), "Alpha,beta,zebra", "alphabetical, whatever the capitals")
        T.eq(A.Save("   "), nil)

        T.truthy(A.Load("zebra"))
        T.eq(rect(a), "300,300,200,100")
        T.eq(b:IsEnabled(), true, "it was shown then")
        T.truthy(A.Load("Alpha"))
        T.eq(rect(a), "600,600,200,100")
        T.eq(b:IsEnabled(), false)
        T.eq(A.Load("nothing"), false)

        T.eq(A.GetDefault(), nil)
        T.truthy(A.SetDefault("zebra"))
        T.eq(A.GetDefault(), "zebra")
        T.eq(A.SetDefault("nothing"), false)
        T.truthy(A.Delete("zebra"))
        T.eq(A.GetDefault(), nil, "the default goes with the layout")
        T.eq(A.Delete("zebra"), false)
        T.eq(table.concat(A.List(), ","), "Alpha,beta")

        A.SetDefault("Alpha")
        UI.Prefs.Flush()
        local again = world:NewClient("alice-again")
        again.files, again.dirs = alice.files, alice.dirs
        again:Boot()
        local UI2 = again.env.OGP.UI
        T.eq(table.concat(UI2.Arrangements.List(), ","), "Alpha,beta")
        T.eq(UI2.Arrangements.GetDefault(), "Alpha")
        local a2 = UI2.Widgets.Register("demo.a", { default = DEFAULT })
        T.eq(rect(a2), "600,600,200,100", "the default is loaded when the game starts")
    end)

    -- The menu ----------------------------------------------------------------------------------------------------------------------------

    local function menuOf(env) return env.menubar.Control.Menus["Widgets"] end

    local function option(menu, text)
        for _, o in ipairs(menu.options) do
            if o.text == text then return o end
        end
    end

    local function texts(menu)
        local out = {}
        for _, o in ipairs(menu.options) do out[#out + 1] = o.spacer and "-" or o.text end
        return table.concat(out, "|")
    end

    -- the player clicks the button "Widgets" of the bar and moves the mouse onto an option: the sub menu that opens
    local function hover(env, ...)
        local menu = menuOf(env)
        env.menubar.Control:OpenMenu("Widgets")
        local shown
        for _, text in ipairs({ ... }) do
            local o = option(menu, text)
            if not o then return nil, "no option " .. text end
            shown = o:Hover()
            if not shown then return nil, "the sub menu of " .. text .. " does not open" end
            menu = shown
        end
        return shown
    end

    T.test("the menu Widgets has the layouts, one hover away, and nothing is a window", function()
        local _, _, client, UI, env = setup(nil)
        widgetsOf(UI)
        client:Frame()
        T.eq(texts(menuOf(env)), "A|B|-|Snap to guides|-|Undo  (Ctrl+Z)|Redo  (Ctrl+Y)|-|Layouts|-|Reset the widgets")
        local layouts = hover(env, "Layouts")
        T.eq(texts(layouts), "(no layout saved)|-|Save the widgets as...", "nothing saved yet")
        T.eq(layouts.options[1].enabled, false)
        T.eq(UI.Windows.Get("ogp_ui.layouts"), nil, "no window to open")
    end)

    T.test("a layout is loaded with one click in the menu, and the menu still works after that", function()
        local world, _, client, UI, env = setup(nil)
        local a = widgetsOf(UI)
        a:SetRect({ x = 400, y = 400, w = 200, h = 100 })
        UI.Arrangements.Save("One")
        a:SetRect({ x = 800, y = 800, w = 200, h = 100 })
        UI.Arrangements.Save("Two")
        client:Frame()

        local layouts = hover(env, "Layouts")
        T.eq(texts(layouts), "One|Two|-|Save the widgets as...|Loaded at the start|Delete")
        option(layouts, "One"):Click()
        T.eq(rect(a), "400,400,200,100")
        T.contains(client.notifications[#client.notifications].text, 'Layout "One" loaded')

        -- the game closed its menus after the click: the sub menus must still be there when the mouse comes back
        for round = 1, 3 do
            layouts = hover(env, "Layouts")
            T.truthy(layouts, "round " .. round .. ": the sub menu opens again")
            option(layouts, round % 2 == 1 and "Two" or "One"):Click()
        end
        T.eq(rect(a), "800,800,200,100", "the last click loaded Two")
        local start = hover(env, "Layouts", "Loaded at the start")
        T.truthy(start, "and so do the sub menus of the sub menu")
    end)

    T.test("a menu that is open is not built again under the mouse", function()
        local _, _, client, UI, env = setup(nil)
        local a, b = widgetsOf(UI)
        client:Frame()
        local menu = menuOf(env)
        env.menubar.Control:OpenMenu("Widgets")
        local before = menu.options[1]
        UI.Arrangements.Save("Late") -- something changes while it is open
        b:SetEnabled(false)
        T.eq(menu.options[1], before, "the options are the same: nothing was rebuilt")
        menu:Hide()
        env.menubar.Control:OpenMenu("Widgets")
        T.truthy(menu.options[1] ~= before, "it is built again when it opens")
        T.eq(texts(hover(env, "Layouts")), "Late|-|Save the widgets as...|Loaded at the start|Delete")
    end)

    T.test("save as asks a name with the game's own window, and asks before replacing one", function()
        local _, _, client, UI, env = setup(nil)
        local a = widgetsOf(UI)
        client:Frame()
        option(hover(env, "Layouts"), "Save the widgets as..."):Click()
        local dialog = client.dialogs[#client.dialogs]
        T.eq(dialog.kind, "string")
        T.eq(dialog.default, "My layout", "a name is suggested")
        a:SetRect({ x = 400, y = 400, w = 200, h = 100 })
        dialog.enter("  Night  ")
        T.eq(table.concat(UI.Arrangements.List(), ","), "Night")
        T.contains(client.notifications[#client.notifications].text, 'Layout "Night" saved')

        option(hover(env, "Layouts"), "Save the widgets as..."):Click()
        T.eq(client.dialogs[#client.dialogs].default, "Night", "the last name is suggested again")
        a:SetRect({ x = 800, y = 800, w = 200, h = 100 })
        client.dialogs[#client.dialogs].enter("Night")
        local query = client.dialogs[#client.dialogs]
        T.eq(query.kind, "query")
        T.contains(query.text, "already exists")
        query.choose(2)
        T.eq(UI.Arrangements.Get("Night").widgets["demo.a"].x, 0.2083, "cancelled: the old one stays")
        query.choose(1)
        T.truthy(UI.Arrangements.Get("Night").widgets["demo.a"].x > 0.4, "replaced")

        option(hover(env, "Layouts"), "Save the widgets as..."):Click()
        client.dialogs[#client.dialogs].enter("   ")
        T.eq(#UI.Arrangements.List(), 1, "an empty name saves nothing")
    end)

    T.test("the menu chooses the layout for the start, and deletes after a question", function()
        local _, _, client, UI, env = setup(nil)
        local a = widgetsOf(UI)
        UI.Arrangements.Save("One")
        UI.Arrangements.Save("Two")
        client:Frame()

        local start = hover(env, "Layouts", "Loaded at the start")
        T.eq(texts(start), "The server's, else the addons'|One|Two")
        T.truthy(start.options[1].checked, "none chosen")
        option(start, "Two"):Click()
        T.eq(UI.Arrangements.GetDefault(), "Two")
        start = hover(env, "Layouts", "Loaded at the start")
        T.truthy(option(start, "Two").checked and not start.options[1].checked, "the check follows")
        T.eq(texts(hover(env, "Layouts")), "One|Two  (start)|-|Save the widgets as...|Loaded at the start|Delete", "and the list says which one")
        option(start, "Two"):Click() -- again: back to none
        T.eq(UI.Arrangements.GetDefault(), nil)

        option(hover(env, "Layouts", "Delete"), "One"):Click()
        local query = client.dialogs[#client.dialogs]
        T.contains(query.text, 'Delete the layout "One"')
        query.choose(2)
        T.eq(#UI.Arrangements.List(), 2, "cancelled")
        query.choose(1)
        T.eq(table.concat(UI.Arrangements.List(), ","), "Two")
        T.eq(texts(hover(env, "Layouts")), "Two|-|Save the widgets as...|Loaded at the start|Delete")
    end)

    T.test("for everyone: the sub menu is there for a player who has the right (their rank gives it), asks before acting, and is not there for the others", function()
        local world, server, client, UI, env = setup("admin")
        widgetsOf(UI)
        client:Frame()
        world:Flush()
        local everyone = hover(env, "For everyone")
        T.truthy(everyone, "alice's rank gives the right")
        T.eq(texts(everyone), "Save these widgets for all players|Remove the layout of the server")
        T.eq(everyone.options[2].enabled, false, "nothing to remove yet")

        everyone.options[1]:Click()
        local query = client.dialogs[#client.dialogs]
        T.contains(query.text, "every player")
        query.choose(2)
        T.eq(server.files["ogp_ui/arrangement.json"], nil, "cancelled")
        query.choose(1)
        world:Flush()
        T.contains(server.files["ogp_ui/arrangement.json"], "demo.a")

        everyone = hover(env, "For everyone")
        T.eq(everyone.options[2].enabled, true, "now it can be removed")
        world.time = world.time + 2
        everyone.options[2]:Click()
        client.dialogs[#client.dialogs].choose(1)
        world:Flush()
        T.eq(server.files["ogp_ui/arrangement.json"], nil)

        local bob = world:NewClient("bob")
        bob:Boot()
        bob.env.OGP.UI.Widgets.Register("demo.a", { default = DEFAULT })
        bob:Frame()
        world:Flush()
        T.eq(option(bob.env.menubar.Control.Menus["Widgets"], "For everyone"), nil, "bob has no such menu")
    end)

    T.test("the menu knows when the rank of a player changes: the server is asked again each time the context menu opens", function()
        local world, server, client, UI, env = setup(nil)
        widgetsOf(UI)
        client:Frame()
        world:Flush()
        T.eq(option(menuOf(env), "For everyone"), nil)
        server.env.OGP.Permissions.SetRank(client.localPlayer, "admin") -- promoted while playing
        world.time = world.time + 2
        client:CreateContextMenu()
        client:PressContextKey() -- the context menu opens: the question goes to the server
        world:Flush()
        client:ReleaseContextKey()
        env.menubar.Control:OpenMenu("Widgets")
        T.truthy(option(menuOf(env), "For everyone"), "the menu has it now")
    end)

    T.test("the rights come from OGP.Permissions: with permissions_source = cami the admin mod of DarkRP can give them to anyone", function()
        local world, server, _, _, _ = setup(nil)
        server.env.OGP.Permissions.Config.permissions_source = "cami"
        local seen = {}
        server.env.CAMI = {
            RegisterPrivilege = function(p) seen[#seen + 1] = p.Name end,
            PlayerHasAccess = function(ply, name, callback) callback(ply.granted == true) end,
        }
        server.env.OGP.Permissions.Register("ogp_ui.arrangement", { description = "again" })
        T.eq(seen[1], "OGP_ogp_ui_arrangement")
        local bob = world:NewClient("bob")
        bob.localPlayer.granted = true
        bob:Boot()
        T.truthy(bob.env.OGP.UI.Arrangements.MayChangeServer(), "granted by the admin mod")
    end)
end
