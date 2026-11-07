return function(T, Mock, root, coreRoot)
    local MODULES = { "debug", "prefs", "theme", "geometry", "layout", "mouse", "components", "context", "windows", "overlays", "declare" }

    local function load(realm)
        local world = Mock.NewWorld(coreRoot)
        world:AddAddon(root, "ogp_ui")
        local server = world:NewServer()
        server:Boot()
        local client = realm == "client" and world:NewClient("alice") or nil
        if client then client:Boot() end
        return world, server, client
    end

    T.test("the addon declares itself to the core without problems", function()
        local _, server = load()
        local Addon = server.env.OGP.Addon
        T.truthy(Addon.Has("ogp_ui", ">=0.1"))
        T.eq(#Addon.Problems, 0)
        T.falsy(string.find(server:Text(), "PROBLEMS", 1, true))
    end)

    T.test("without OGP Core the addon says so loudly and does nothing", function()
        local world = Mock.NewWorld(coreRoot)
        world:AddAddon(root, "ogp_ui")
        local server = world:NewServer()
        server:LoadAutorun("ogp_ui")
        T.contains(server:Text(), "OGP Core is not installed")
        T.eq(server.env.OGP, nil)
    end)

    T.test("every module lists files with a realm prefix, and the right ones are sent to clients", function()
        local world = Mock.NewWorld(coreRoot)
        world:AddAddon(root, "ogp_ui")
        local server = world:NewServer()
        server:Load()
        for _, module in ipairs(MODULES) do
            T.truthy(server.sentToClient["ogp_ui/" .. module .. "/module.lua"], module .. "/module.lua")
            local files = dofile(root .. "/lua/ogp_ui/" .. module .. "/module.lua")
            T.truthy(#files > 0, module .. " lists no files")
            for _, name in ipairs(files) do
                local prefix = string.sub(name, 1, 3)
                T.truthy(prefix == "sh_" or prefix == "sv_" or prefix == "cl_", name .. " has no realm prefix")
                local path = "ogp_ui/" .. module .. "/" .. name
                if prefix == "sv_" then T.falsy(server.sentToClient[path], name .. " must stay on the server")
                else T.truthy(server.sentToClient[path], name .. " is not sent") end
            end
        end
    end)

    T.test("a client loads everything, and the server loads no client file", function()
        local _, server, client = load("client")
        local UI = client.env.OGP.UI
        for _, name in ipairs({ "Tokens", "Themes", "Theme", "Geometry", "Layouts", "Mouse", "Components", "Windows", "Overlays", "Context", "Prefs", "Draw", "Create" }) do
            T.truthy(UI[name], "client: OGP.UI." .. name)
        end
        local S = server.env.OGP.UI
        T.truthy(S.Tokens and S.Themes and S.Geometry and S.Layouts)
        for _, name in ipairs({ "Components", "Windows", "Overlays", "Mouse", "Prefs", "Create" }) do T.eq(S[name], nil, "server: OGP.UI." .. name) end
    end)
end
