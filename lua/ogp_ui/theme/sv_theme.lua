-- The server decides which theme every player sees, through its configuration file (garrysmod/data/ogp_ui/config.txt):
--   theme               the id of a registered theme
--   allow_player_theme  whether players may pick another one for themselves
-- Changing either, in the file or with ogp_config, reaches every player at once.

local UI = OGP.UI

util.AddNetworkString("ogp_ui_theme")

local Config = OGP.Config.File("ogp_ui")

Config.Add("theme", UI.Themes.DEFAULT, "Theme every player sees: oignon, gmod, darkrp, light, terminal, or the id of a theme an addon registered",
    { category = "theme", maxLength = 40 })
Config.Add("allow_player_theme", true, "Players may choose their own theme instead of this one",
    { category = "theme" })

local warned

-- The theme to send: the configured one, or the default with a warning if it does not exist.
function UI.Theme.GetServerId()
    local id = Config.theme
    if UI.Themes.Exists(id) then
        warned = nil
        return id
    end
    if warned ~= id then
        warned = id
        OGP.Log.Warn("ogp_ui: the theme '%s' does not exist; players get '%s'. Themes: %s", id, UI.Themes.DEFAULT, table.concat((function()
            local ids = {}
            for _, t in ipairs(UI.Themes.List()) do ids[#ids + 1] = t.id end
            return ids
        end)(), ", "))
    end
    return UI.Themes.DEFAULT
end

function UI.Theme.AllowsPlayerTheme() return Config.allow_player_theme == true end

local function send(target)
    net.Start("ogp_ui_theme")
    net.WriteString(UI.Theme.GetServerId())
    net.WriteBool(UI.Theme.AllowsPlayerTheme())
    if target then net.Send(target) else net.Broadcast() end
end

-- Sets the theme of the whole server (and saves it in the configuration file). Returns true, or false and a message.
function UI.Theme.SetServerTheme(id)
    if not UI.Themes.Exists(id) then return false, "unknown theme '" .. tostring(id) .. "'" end
    return Config.Set("theme", id)
end

OGP.Net.OnReady("ogp_ui_theme", function(ply) send(ply) end)
Config.OnChange("theme", function() send() end)
Config.OnChange("allow_player_theme", function() send() end)
