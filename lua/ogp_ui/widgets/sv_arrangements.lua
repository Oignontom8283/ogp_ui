-- The arrangement of the server: the HUD as a player who has the right (OGP.Permissions, which asks DarkRP's admin layer) arranged it
-- and kept for everyone. It is a file (garrysmod/data/ogp_ui/arrangement.json), sent to every player who joins and again when it changes.
-- A player who has no arrangement of their own gets it, over what the addons gave their widgets; the button that resets the HUD goes back to it.

local UI = OGP.UI
local Arrangements = UI.Arrangements

local FILE = "ogp_ui/arrangement.json"
local FORMAT = 1

util.AddNetworkString("ogp_ui_arrangement")        -- server to client: whether there is one, and which
util.AddNetworkString("ogp_ui_arrangement_rights") -- server to client: whether this player may change it
util.AddNetworkString("ogp_ui_arrangement_save")   -- client to server: a new one (or an empty text to remove it)
util.AddNetworkString("ogp_ui_arrangement_ask")    -- client to server: may I? (asked again when the window opens: an admin mod can answer late)
util.AddNetworkString("ogp_ui_arrangement_result") -- server to client: what happened

-- admins have it unless the admin mod of the server says otherwise (it is a right of CAMI, so it can be given and taken like the others)
OGP.Permissions.Register("ogp_ui.arrangement", { description = "Save the arrangement of the widgets that every player gets", min = "admin" })

local current -- the arrangement, nil if there is none

local function load()
    local stored = OGP.Files.ReadJSON(FILE, FORMAT)
    current = stored and Arrangements.Clean(stored) or nil
end
load()

function Arrangements.GetServer() return current end

local function sendState(target)
    net.Start("ogp_ui_arrangement")
    if current then
        net.WriteBool(true)
        net.WriteString(util.TableToJSON(current))
    else
        net.WriteBool(false)
    end
    if target then net.Send(target) else net.Broadcast() end
end

local function sendRights(ply)
    OGP.Permissions.Check(ply, "ogp_ui.arrangement", function(allowed)
        if not IsValid(ply) then return end
        net.Start("ogp_ui_arrangement_rights")
        net.WriteBool(allowed == true)
        net.Send(ply)
    end)
end

local function reply(ply, ok, message)
    if not IsValid(ply) then return end
    net.Start("ogp_ui_arrangement_result")
    net.WriteBool(ok)
    net.WriteString(message)
    net.Send(ply)
end

-- Changes the arrangement (nil removes it) and tells everyone. Returns true, or false and why.
function Arrangements.SetServer(data)
    if data == nil then
        current = nil
        file.Delete(FILE)
        file.Delete((string.gsub(FILE, "%.json$", "_backup.json")))
    else
        local clean, why = Arrangements.Clean(data)
        if not clean then return false, why end
        current = clean
        OGP.Files.WriteJSON(FILE, { format = FORMAT, widgets = clean.widgets })
    end
    sendState()
    return true
end

local lastSave, lastAsk = {}, {}

net.Receive("ogp_ui_arrangement_ask", function(_, ply)
    if not IsValid(ply) then return end
    local now = SysTime()
    if lastAsk[ply] and now - lastAsk[ply] < 1 then return end
    lastAsk[ply] = now
    sendRights(ply)
end)

net.Receive("ogp_ui_arrangement_save", function(len, ply)
    if not IsValid(ply) then return end
    local text = net.ReadString()
    local now = SysTime()
    if lastSave[ply] and now - lastSave[ply] < 1 then return end -- one a second is plenty
    lastSave[ply] = now

    if #text > Arrangements.MAX_BYTES then reply(ply, false, "That arrangement is too big.") return end
    OGP.Permissions.Check(ply, "ogp_ui.arrangement", function(allowed)
        if not IsValid(ply) then return end
        if not allowed then reply(ply, false, "You do not have the right to change the server's arrangement.") return end
        if text == "" then
            Arrangements.SetServer(nil)
            OGP.Log.Info("%s removed the arrangement of the HUD", ply:Nick())
            reply(ply, true, "The server's arrangement is removed.")
            return
        end
        local data = util.JSONToTable(text)
        local ok, why = Arrangements.SetServer(data)
        if not ok then reply(ply, false, "That arrangement is not valid (" .. tostring(why) .. ").") return end
        OGP.Log.Info("%s saved the arrangement of the HUD for everyone", ply:Nick())
        reply(ply, true, "Saved for everyone.")
    end)
end)

OGP.Net.OnReady("ogp_ui_arrangement", function(ply)
    sendState(ply)
    sendRights(ply)
end)

hook.Add("PlayerDisconnected", "OGPUI.Arrangements", function(ply) lastSave[ply], lastAsk[ply] = nil, nil end)
