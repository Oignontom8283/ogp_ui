return function(T, Mock, root, coreRoot)
    local function setup()
        local world = Mock.NewWorld(coreRoot)
        world:AddAddon(root, "ogp_ui")
        local server = world:NewServer()
        server:Boot()
        local client = world:NewClient("alice")
        client:Boot()
        return world, server, client
    end

    -- Tokens ---------------------------------------------------------------------------------------------------

    T.test("tokens are checked by kind and normalized", function()
        local _, server = setup()
        local Tokens = server.env.OGP.UI.Tokens
        local ok, color = Tokens.Check("color", { r = 10.9, g = 20, b = 30 })
        T.truthy(ok)
        T.eq(color.r, 10)
        T.eq(color.a, 255, "opaque unless said otherwise")
        T.falsy(Tokens.Check("color", { r = 300, g = 0, b = 0 }))
        T.falsy(Tokens.Check("color", "red"))
        T.falsy(Tokens.Check("color", { r = 1, g = 2, b = 3, a = -1 }))
        T.truthy(Tokens.Check("number", 4.5))
        T.falsy(Tokens.Check("number", 0 / 0))
        T.falsy(Tokens.Check("number", math.huge))
        T.falsy(Tokens.Check("number", "4"))
        local _, font = Tokens.Check("font", { name = "Tahoma", size = 15.7 })
        T.eq(font.size, 15)
        T.eq(font.weight, 500)
        T.eq(font.antialias, true)
        T.falsy(Tokens.Check("font", { name = "Tahoma", size = 2 }))
        T.falsy(Tokens.Check("font", { size = 15 }))
        T.falsy(Tokens.Check("banana", 1))
    end)

    T.test("the built-in tokens exist with a kind and a default", function()
        local _, server = setup()
        local Tokens = server.env.OGP.UI.Tokens
        for _, name in ipairs({ "background", "surface", "text", "accent", "hover", "border" }) do T.eq(Tokens.Kind(name), "color", name) end
        for _, name in ipairs({ "radius", "padding", "gap", "controlHeight", "titleHeight" }) do T.eq(Tokens.Kind(name), "number", name) end
        for _, name in ipairs({ "fontBody", "fontTitle", "fontSmall" }) do T.eq(Tokens.Kind(name), "font", name) end
        T.eq(Tokens.Default("radius"), 4)
        T.falsy(Tokens.Exists("nonsense"))
    end)

    T.test("an addon can define its own token", function()
        local _, server = setup()
        local Tokens = server.env.OGP.UI.Tokens
        Tokens.Define("gaugeFill", "color", server.env.Color(0, 200, 0), "Fill of a gauge")
        T.eq(Tokens.Kind("gaugeFill"), "color")
        T.eq(Tokens.Default("gaugeFill").g, 200)
        T.raises(function() Tokens.Define("Bad Name", "number", 1) end, "invalid token name")
        T.raises(function() Tokens.Define("size", "number", "big") end, "the default expected a number")
    end)

    -- Themes ---------------------------------------------------------------------------------------------------

    T.test("the built-in themes exist, in alphabetical order of their names", function()
        local _, server = setup()
        local Themes = server.env.OGP.UI.Themes
        local names = {}
        for _, t in ipairs(Themes.List()) do names[#names + 1] = t.id end
        T.eq(table.concat(names, ","), "darkrp,gmod,light,oignon,terminal")
        T.eq(Themes.Get("terminal").name, "Terminal")
        T.eq(Themes.Get("nothing"), nil)
    end)

    T.test("a hidden theme exists and can be shown, but is not listed for players unless asked", function()
        local _, server = setup()
        local Themes = server.env.OGP.UI.Themes
        Themes.Register("screen_only", { name = "Screen only", base = "terminal", hidden = true })
        T.truthy(Themes.Exists("screen_only"))
        T.truthy(Themes.Get("screen_only").hidden)
        local function ids(list) local out = {} for _, th in ipairs(list) do out[#out + 1] = th.id end return table.concat(out, ",") end
        T.eq(ids(Themes.List()), "darkrp,gmod,light,oignon,terminal")
        T.eq(ids(Themes.List(true)), "darkrp,gmod,light,oignon,screen_only,terminal")
    end)

    T.test("in every theme the text can be read on what it is drawn on", function()
        local _, server = setup()
        local Themes = server.env.OGP.UI.Themes
        local function lin(c) c = c / 255 return c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4 end
        local function lum(c) return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b) end
        local function ratio(a, b)
            local la, lb = lum(a), lum(b)
            if la < lb then la, lb = lb, la end
            return (la + 0.05) / (lb + 0.05)
        end
        -- text, what it is drawn on, the smallest ratio
        local pairsToCheck = {
            { "text", "background", 4.5 }, { "textMuted", "background", 3.0 }, { "heading", "background", 3.0 },
            { "surfaceText", "surface", 4.5 }, { "surfaceText", "hover", 4.5 }, { "surfaceTextMuted", "surface", 3.0 },
            { "text", "surfaceAlt", 4.5 }, { "accentText", "accent", 3.0 }, { "accentText", "danger", 3.0 },
            -- the body of a page of tabs or of a section, and a panel with the color of the controls
            { "bodyText", "bodyBackground", 4.5 }, { "bodyTextMuted", "bodyBackground", 3.0 }, { "bodyHeading", "bodyBackground", 3.0 },
            { "surfaceHeading", "surface", 3.0 },
            -- a recessed area, and the lines of a list
            { "insetText", "insetBackground", 4.5 }, { "insetTextMuted", "insetBackground", 3.0 }, { "insetHeading", "insetBackground", 3.0 },
            { "listText", "listLine", 4.5 }, { "listText", "listLineAlt", 4.5 }, { "accentText", "listSelected", 3.0 },
        }
        -- the game's own skin has its own colors, which are not ours to change
        local game = { ["gmod text background"] = true, ["gmod text surfaceAlt"] = true, ["gmod accentText accent"] = true,
            ["gmod accentText listSelected"] = true }
        local failures = {}
        for _, theme in ipairs(Themes.List(true)) do
            local tokens = Themes.Resolve(theme.id)
            for _, check in ipairs(pairsToCheck) do
                local r = ratio(tokens[check[1]], tokens[check[2]])
                if r < check[3] and not game[theme.id .. " " .. check[1] .. " " .. check[2]] then
                    failures[#failures + 1] = string.format("%s: %s on %s is %.2f", theme.id, check[1], check[2], r)
                end
            end
        end
        T.eq(table.concat(failures, "; "), "")
    end)

    T.test("a sound token is the path of a sound or nothing, and a theme gives its own", function()
        local _, server = setup()
        local Themes, Tokens = server.env.OGP.UI.Themes, server.env.OGP.UI.Tokens
        T.eq(Tokens.Kind("soundClick"), "sound")
        T.eq(Themes.Resolve("terminal").soundClick, "", "a theme that gives none has none")
        T.eq(Themes.Resolve("gmod").soundClick, "garrysmod/ui_click.wav")
        T.eq(Themes.Resolve("gmod").soundToggle, "garrysmod/ui_click.wav", "the sound of a box follows the click")
        T.raises(function() Themes.Register("bad", { tokens = { soundClick = 5 } }) end, "path of a sound")
    end)

    T.test("a theme resolves every token: its own, then its base's, then the default", function()
        local _, server = setup()
        local Themes = server.env.OGP.UI.Themes
        local Color = server.env.Color
        Themes.Register("child", { base = "terminal", tokens = { accent = Color(255, 160, 0) } })
        local child, terminal, oignon = Themes.Resolve("child"), Themes.Resolve("terminal"), Themes.Resolve("oignon")
        T.eq(child.accent.r, 255, "its own")
        T.eq(child.radius, 0, "the base's")
        T.eq(child.background.g, terminal.background.g)
        T.eq(oignon.radius, 4, "the default")
        T.eq(oignon.accent.b, 202)
        for _, name in ipairs(server.env.OGP.UI.Tokens.Names()) do
            T.truthy(child[name] ~= nil, name .. " is resolved")
        end
        T.eq(Themes.Resolve("nothing"), nil)
    end)

    T.test("the terminal theme is square and in a monospace font", function()
        local _, server = setup()
        local t = server.env.OGP.UI.Themes.Resolve("terminal")
        T.eq(t.radius, 0)
        T.eq(t.fontBody.name, "Courier New")
        T.truthy(t.text.g > 200 and t.text.r < 100, "green text")
    end)

    T.test("registering a theme validates it", function()
        local _, server = setup()
        local Themes = server.env.OGP.UI.Themes
        local Color = server.env.Color
        T.raises(function() Themes.Register("Bad Id", {}) end, "invalid theme id")
        T.raises(function() Themes.Register("x", "no") end, "expected a definition table")
        T.raises(function() Themes.Register("x", { base = "nothing" }) end, "is not registered")
        T.raises(function() Themes.Register("x", { base = "x" }) end, "is not registered")
        T.raises(function() Themes.Register("x", { tokens = { nonsense = 1 } }) end, "unknown token 'nonsense'")
        T.raises(function() Themes.Register("x", { tokens = { radius = "round" } }) end, "token 'radius': expected a number")
        T.raises(function() Themes.Register("x", { tokens = { accent = Color(1, 2, 3), padding = "wide" } }) end, "token 'padding'")
    end)

    T.test("a theme registered again replaces the old one", function()
        local _, server = setup()
        local Themes = server.env.OGP.UI.Themes
        Themes.Register("mine", { name = "One", tokens = { radius = 1 } })
        T.eq(Themes.Resolve("mine").radius, 1)
        Themes.Register("mine", { name = "Two", tokens = { radius = 9 } })
        T.eq(Themes.Resolve("mine").radius, 9)
        T.eq(Themes.Get("mine").name, "Two")
    end)

    T.test("a token defined later reaches the themes that were already registered", function()
        local _, server = setup()
        local Themes, Tokens = server.env.OGP.UI.Themes, server.env.OGP.UI.Tokens
        T.eq(Themes.Resolve("oignon").lateToken, nil)
        Tokens.Define("lateToken", "number", 7)
        T.eq(Themes.Resolve("oignon").lateToken, 7)
        Themes.Register("withlate", { tokens = { lateToken = 9 } })
        T.eq(Themes.Resolve("withlate").lateToken, 9)
    end)

    -- The theme being shown (client) -----------------------------------------------------------------------------

    T.test("the client starts on the server's theme, with its fonts ready", function()
        local _, _, client = setup()
        local Theme = client.env.OGP.UI.Theme
        T.eq(Theme.GetId(), "oignon")
        T.eq(Theme.Color("accent").b, 202)
        T.eq(Theme.Number("padding"), 8)
        T.truthy(client.fonts[Theme.Font("fontBody")], "the font was created")
        T.eq(client.fonts[Theme.Font("fontBody")].font, "Tahoma")
        T.raises(function() Theme.Color("nonsense") end, "unknown theme token 'nonsense'")
        T.raises(function() Theme.Font("nonsense") end, "unknown font token")
    end)

    T.test("switching the theme changes tokens and makes new fonts, and says so", function()
        local _, _, client = setup()
        local Theme = client.env.OGP.UI.Theme
        local seen = {}
        client.env.hook.Add("OGPUI.ThemeChanged", "test", function(id, old) seen[#seen + 1] = tostring(old) .. ">" .. id end)
        local oldFont = Theme.Font("fontBody")
        T.truthy(Theme.SetActive("terminal"))
        T.eq(Theme.GetId(), "terminal")
        T.eq(Theme.Number("radius"), 0)
        T.eq(Theme.Font("fontBody") ~= oldFont, true, "a new font name")
        T.eq(client.fonts[Theme.Font("fontBody")].font, "Courier New")
        T.eq(seen[1], "oignon>terminal")
    end)

    T.test("an unknown theme is refused and nothing changes", function()
        local _, _, client = setup()
        local Theme = client.env.OGP.UI.Theme
        local ok, err = Theme.SetActive("nothing")
        T.falsy(ok)
        T.contains(err, "unknown theme")
        T.eq(Theme.GetId(), "oignon")
    end)

    T.test("the player's choice is remembered on their computer, and the next session uses it", function()
        local world, server, client = setup()
        client.env.OGP.UI.Theme.SetActive("darkrp")
        client.env.OGP.UI.Prefs.Flush()
        T.contains(client.files["ogp_ui/client.json"], "darkrp")

        local again = world:NewClient("alice-again")
        again.files, again.dirs = client.files, client.dirs
        again:Boot()
        T.eq(again.env.OGP.UI.Theme.GetId(), "darkrp")
        T.eq(again.env.OGP.UI.Theme.GetPlayerId(), "darkrp")
    end)

    T.test("the player can go back to following the server", function()
        local _, _, client = setup()
        local Theme = client.env.OGP.UI.Theme
        Theme.SetActive("light")
        T.truthy(Theme.SetActive(nil))
        T.eq(Theme.GetId(), "oignon")
        T.eq(Theme.GetPlayerId(), nil)
    end)

    -- The server decides ------------------------------------------------------------------------------------------

    T.test("the server's theme reaches players when they join", function()
        local world, server = setup()
        server.env.OGP.UI.Theme.SetServerTheme("terminal")
        world:Flush()
        local bob = world:NewClient("bob")
        bob:Boot()
        T.eq(bob.env.OGP.UI.Theme.GetId(), "terminal")
        T.eq(bob.env.OGP.UI.Theme.GetServerId(), "terminal")
    end)

    T.test("changing the server's theme reaches everyone already connected, at once", function()
        local world, server, client = setup()
        T.eq(client.env.OGP.UI.Theme.GetId(), "oignon")
        T.truthy(server.env.OGP.UI.Theme.SetServerTheme("darkrp"))
        world:Flush()
        T.eq(client.env.OGP.UI.Theme.GetId(), "darkrp")
    end)

    T.test("the server theme is written in its configuration file", function()
        local world, server = setup()
        server.env.OGP.UI.Theme.SetServerTheme("light")
        world:Flush()
        T.contains(server.files["ogp_ui/config.txt"], 'theme = "light"')
        T.contains(server.files["ogp_ui/config.txt"], "# ogp_ui - OGP UI")
    end)

    T.test("a server theme that does not exist falls back to the default with a warning", function()
        local world, server, client = setup()
        server.env.OGP.Config.Get("ogp_ui").theme = "nonsense"
        world:Flush()
        T.contains(server:Text(), "the theme 'nonsense' does not exist")
        T.eq(client.env.OGP.UI.Theme.GetId(), "oignon")
        T.falsy(select(1, server.env.OGP.UI.Theme.SetServerTheme("nonsense")))
    end)

    T.test("a player's own theme wins when the server allows it, and not when it does not", function()
        local world, server, client = setup()
        local Theme = client.env.OGP.UI.Theme
        server.env.OGP.UI.Theme.SetServerTheme("terminal")
        world:Flush()
        T.truthy(Theme.SetActive("light"))
        T.eq(Theme.GetId(), "light")

        server.env.OGP.Config.Get("ogp_ui").allow_player_theme = false
        world:Flush()
        T.eq(Theme.GetId(), "terminal", "the server's theme is back")
        local ok, err = Theme.SetActive("darkrp")
        T.falsy(ok)
        T.contains(err, "does not let players")

        server.env.OGP.Config.Get("ogp_ui").allow_player_theme = true
        world:Flush()
        T.eq(Theme.GetId(), "light", "the player's choice was kept")
    end)

    T.test("the text on controls follows the text unless the theme gives it its own", function()
        local _, _, client = setup()
        local UI, Color = client.env.OGP.UI, client.env.Color
        UI.Themes.Register("dark_text", { tokens = { text = Color(1, 2, 3) } })
        T.eq(UI.Themes.Resolve("dark_text").surfaceText.r, 1, "follows")
        UI.Themes.Register("own_text", { tokens = { text = Color(1, 2, 3), surfaceText = Color(7, 8, 9) } })
        T.eq(UI.Themes.Resolve("own_text").surfaceText.r, 7)
        UI.Themes.Register("based", { base = "own_text" })
        T.eq(UI.Themes.Resolve("based").surfaceText.r, 7, "inherited from the base that gave it")
        T.eq(UI.Themes.Resolve("gmod").surfaceText.r, 82, "dark text on the light controls of the game")
    end)

    T.test("a font token can name a font the game already has, and none is made for it", function()
        local _, _, client = setup()
        local UI = client.env.OGP.UI
        local ok = UI.Tokens.Check("font", "DermaDefault")
        T.truthy(ok)
        T.falsy((UI.Tokens.Check("font", "")))
        UI.Theme.SetActive("gmod")
        T.eq(UI.Theme.Font("fontBody"), "DermaDefault")
        T.eq(client.fonts["DermaDefault"], nil, "the game made it, not OGP UI")
        T.truthy(string.find(UI.Theme.Font("fontSmall"), "OGPUI_", 1, true), "the other fonts are made")
    end)

    T.test("the gmod theme has the colors of the game's own skin", function()
        local _, _, client = setup()
        local UI = client.env.OGP.UI
        local t = UI.Themes.Resolve("gmod")
        T.eq(t.background.r .. "," .. t.background.g .. "," .. t.background.b, "108,111,114", "the window")
        T.eq(t.text.r, 209, "light text on it")
        T.eq(t.surface.r, 227, "the buttons")
        T.eq(t.surfaceText.r, 82, "dark text on them")
        T.eq(t.titleHeight, 24)
        T.eq(t.closeWidth, 31)
    end)

    T.test("registering the shown theme again shows the new version", function()
        local _, _, client = setup()
        local Theme = client.env.OGP.UI.Theme
        local before = Theme.Number("radius")
        client.env.OGP.UI.Themes.Register("oignon", { name = "Oignon", tokens = { radius = 11 } })
        T.eq(before, 4)
        T.eq(Theme.Number("radius"), 11)
    end)
end
