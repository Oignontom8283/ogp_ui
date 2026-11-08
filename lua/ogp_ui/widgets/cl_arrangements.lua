-- Arrangements of the HUD, on the client (see sh_arrangements.lua). What decides where a widget is, from the top:
--   1. the arrangement the player chose as their default (every time they play)
--   2. what the player did last: the widget they moved, resized or hid (kept as it always was, until they choose a default)
--   3. the arrangement of the server, if a player who has the right saved one for everyone
--   4. what the addon gave the widget
-- The menu "Widgets" of the context menu holds all of it: the
-- player's layouts (save the widgets under a name, load one, choose the one loaded at the start, delete one) and, for a player who has the
-- right, the server's. "Reset the widgets" goes back to 3, or to 4 without one.

local UI = OGP.UI
local Arrangements, Widgets, Prefs, Geometry = UI.Arrangements, UI.Widgets, UI.Prefs, UI.Geometry

local SECTION = "hud_arrangements"

local server           -- the arrangement of the server, clean, or nil
local mayChangeServer = false
local currentName      -- the layout that was loaded or saved last in this game (to suggest its name again)

-- Tells the windows and menus that show arrangements that something changed.
local function changed() hook.Run("OGPUI.ArrangementsChanged") end

-- The player's own ---------------------------------------------------------------------------------------------------------------------

local function mine()
    local list = Prefs.Get(SECTION, "list")
    return type(list) == "table" and list or {}
end

local function keep(list)
    Prefs.Set(SECTION, "list", next(list) ~= nil and list or nil)
end

-- The names of the player's arrangements, in alphabetical order.
function Arrangements.List()
    local names = {}
    for name in pairs(mine()) do names[#names + 1] = name end
    table.sort(names, function(a, b)
        local la, lb = string.lower(a), string.lower(b)
        if la ~= lb then return la < lb end
        return a < b
    end)
    return names
end

function Arrangements.Get(name) return mine()[name] end

-- The arrangement as the HUD is now.
function Arrangements.Capture()
    local sw, sh = ScrW(), ScrH()
    local data = { widgets = {} }
    for _, widget in ipairs(Widgets.List()) do
        local f = Geometry.ToFractions(widget:GetRect(), sw, sh)
        data.widgets[widget.id] = { x = f.x, y = f.y, w = f.w, h = f.h, shown = widget:IsEnabled() }
    end
    return Arrangements.Clean(data)
end

-- Keeps the HUD as it is under a name (the same name again replaces it). Returns the name, or nil and why.
function Arrangements.Save(name)
    name = Arrangements.CleanName(name)
    if not name then return nil, "a layout needs a name" end
    local captured, why = Arrangements.Capture()
    if not captured then return nil, why end
    local list = mine()
    list[name] = captured
    keep(list)
    currentName = name
    changed()
    return name
end

function Arrangements.Delete(name)
    local list = mine()
    if not list[name] then return false end
    list[name] = nil
    keep(list)
    if Prefs.Get(SECTION, "default") == name then Prefs.Set(SECTION, "default", nil) end
    if currentName == name then currentName = nil end
    changed()
    return true
end

-- Puts the widgets where an arrangement says (and keeps them there as what the player did last).
local function apply(arrangement)
    local sw, sh = ScrW(), ScrH()
    for _, widget in ipairs(Widgets.List()) do
        local entry = arrangement.widgets[widget.id]
        if entry then
            widget:SetRect(Geometry.ToPixels(entry, sw, sh))
            widget:Save()
            widget:SetEnabled(entry.shown ~= false)
            if widget.editor then widget.editor:Follow() end
        end
    end
end

-- Loads one of the player's arrangements. Returns true, or false and why.
function Arrangements.Load(name)
    local arrangement = mine()[name]
    if not arrangement then return false, "no layout called " .. tostring(name) end
    Widgets.History.Group("Load " .. name, function() apply(arrangement) end)
    currentName = name
    return true
end

function Arrangements.GetCurrentName() return currentName end

-- The arrangement that is loaded each time the player plays, over the server's. nil if there is none.
function Arrangements.GetDefault()
    local name = Prefs.Get(SECTION, "default")
    if name ~= nil and mine()[name] then return name end
    return nil
end

-- nil: none (what the server and the addons give).
function Arrangements.SetDefault(name)
    if name ~= nil and not mine()[name] then return false, "no layout called " .. tostring(name) end
    Prefs.Set(SECTION, "default", name)
    changed()
    return true
end

-- The server's ---------------------------------------------------------------------------------------------------------------------------

function Arrangements.GetServer() return server end

-- Whether this player may change the arrangement of the server (the server tells; it checks again when asked).
function Arrangements.MayChangeServer() return mayChangeServer end

-- Asks the server to keep the HUD as it is for everyone. Returns false and why if it cannot be asked.
function Arrangements.SaveServer()
    if not mayChangeServer then return false, "no right" end
    local captured, why = Arrangements.Capture()
    if not captured then return false, why end
    net.Start("ogp_ui_arrangement_save")
    net.WriteString(util.TableToJSON(captured))
    net.SendToServer()
    return true
end

-- Asks the server again whether this player may change the arrangement (an admin mod can answer late, or the rank of the player can
-- change while they play).
local nextAsk = 0
function Arrangements.AskRights()
    if SysTime() < nextAsk then return end
    nextAsk = SysTime() + 1
    net.Start("ogp_ui_arrangement_ask")
    net.SendToServer()
end

-- Asks the server to forget its arrangement.
function Arrangements.RemoveServer()
    if not mayChangeServer then return false, "no right" end
    net.Start("ogp_ui_arrangement_save")
    net.WriteString("")
    net.SendToServer()
    return true
end

net.Receive("ogp_ui_arrangement", function()
    server = nil
    if net.ReadBool() then
        local data = util.JSONToTable(net.ReadString())
        server = data and Arrangements.Clean(data) or nil
    end
    Widgets.Refresh()
    changed()
end)

net.Receive("ogp_ui_arrangement_rights", function()
    mayChangeServer = net.ReadBool()
    changed()
end)

net.Receive("ogp_ui_arrangement_result", function()
    local ok, message = net.ReadBool(), net.ReadString()
    notification.AddLegacy(message, ok and NOTIFY_GENERIC or NOTIFY_ERROR, 4)
    surface.PlaySound(ok and "buttons/button14.wav" or "buttons/button10.wav")
end)

-- Where the widgets are -------------------------------------------------------------------------------------------------------------------

local resolveBase = Widgets.Resolve

function Widgets.Resolve(id, default, ignoreLive)
    if not ignoreLive then
        local name = Arrangements.GetDefault()
        local arrangement = name and mine()[name]
        local entry = arrangement and type(arrangement.widgets) == "table" and arrangement.widgets[id]
        if type(entry) == "table" and entry.x and entry.w then return entry, entry.shown ~= false, "player" end
    end
    local frac, enabled, source = resolveBase(id, default, ignoreLive)
    if source == "live" then return frac, enabled, source end
    local entry = server and server.widgets[id]
    if entry then return entry, enabled and entry.shown ~= false, "server" end
    return frac, enabled, source
end

-- The menu ------------------------------------------------------------------------------------------------------------------------------
-- In the menu "Widgets" of the context menu (widgets/cl_widgets.lua builds it): "Layouts" lists the player's layouts, one click loads
-- one; then saving, the one loaded at the start, deleting. "For everyone" is there for a player who has the right.

local function say(text, error)
    notification.AddLegacy(text, error and NOTIFY_ERROR or NOTIFY_GENERIC, 3)
end

-- What the menu shows of the arrangements: when it changes the menu is built again.
function Widgets.MenuSignature()
    return table.concat(Arrangements.List(), "\1") .. "|" .. tostring(Arrangements.GetDefault()) .. "|" ..
        (server and "server" or "-") .. "|" .. (mayChangeServer and "may" or "-")
end

-- The server is asked again when the menu opens: an admin mod can answer late, and the rank of a player can change.
function Widgets.OnMenuOpen() Arrangements.AskRights() end
hook.Add("OGPUI.ContextChanged", "OGPUI.Arrangements", function(open) if open then Arrangements.AskRights() end end)

local function save(name)
    name = Arrangements.CleanName(name)
    if not name then return end
    local function doSave()
        local saved, why = Arrangements.Save(name)
        if saved then say('Layout "' .. saved .. '" saved.') else say(why, true) end
    end
    if mine()[name] then
        Derma_Query('A layout called "' .. name .. '" already exists. Replace it?', "Replace a layout", "Replace", doSave, "Cancel")
    else
        doSave()
    end
end

local function askName()
    Derma_StringRequest("Save the widgets", "Name of this layout:", currentName or "My layout", save, nil, "Save", "Cancel")
end

function Widgets.ExtendMenu(menu)
    menu:AddSpacer()
    local layouts = Widgets.SubMenu(menu, "Layouts")
    local names, default = Arrangements.List(), Arrangements.GetDefault()

    -- one click loads one
    if #names == 0 then
        layouts:AddOption("(no layout saved)"):SetEnabled(false)
    end
    for _, name in ipairs(names) do
        layouts:AddOption(name .. (name == default and "  (start)" or ""), function()
            local ok, why = Arrangements.Load(name)
            if ok then say('Layout "' .. name .. '" loaded.') else say(why, true) end
        end)
    end
    layouts:AddSpacer()
    layouts:AddOption("Save the widgets as...", askName)

    if #names > 0 then
        local start = Widgets.SubMenu(layouts, "Loaded at the start")
        local none = start:AddOption("The server's, else the addons'")
        none:SetIsCheckable(true)
        none:SetChecked(default == nil)
        none.OnChecked = function() Arrangements.SetDefault(nil) end
        for _, name in ipairs(names) do
            local option = start:AddOption(name)
            option:SetIsCheckable(true)
            option:SetChecked(default == name)
            option.OnChecked = function(_, checked) Arrangements.SetDefault(checked and name or nil) end
        end

        local delete = Widgets.SubMenu(layouts, "Delete")
        for _, name in ipairs(names) do
            delete:AddOption(name, function()
                Derma_Query('Delete the layout "' .. name .. '"?', "Delete a layout", "Delete", function() Arrangements.Delete(name) end, "Cancel")
            end)
        end
    end

    if mayChangeServer then
        local everyone = Widgets.SubMenu(menu, "For everyone")
        everyone:AddOption("Save these widgets for all players", function()
            Derma_Query("Save the widgets as they are now for every player? Players who chose a layout of their own keep it.", "For everyone",
                "Save for everyone", function() Arrangements.SaveServer() end, "Cancel")
        end)
        local remove = everyone:AddOption("Remove the layout of the server", function()
            Derma_Query("Remove the layout every player gets from the server?", "For everyone",
                "Remove it", function() Arrangements.RemoveServer() end, "Cancel")
        end)
        remove:SetEnabled(server ~= nil)
    end
end

-- The menu is built (or built again) now that its content exists.
Widgets.RefreshMenu()
