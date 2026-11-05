-- Diagnostics for the interface, which cannot be seen from the server: what is open, where, and why something closed.
--
--   ogp_ui_debug 1     writes what the windows, the mouse and the context menu do in the console (0 to stop)
--   ogp_ui_status      lists the windows, the context menu panel and the mouse

OGP.UI.Debug = OGP.UI.Debug or {}
local Debug = OGP.UI.Debug

local enabled = false

function Debug.IsEnabled() return enabled end
function Debug.Set(on) enabled = on == true end

-- Writes a line when debugging is on.
function Debug.Log(message, ...)
    if enabled then OGP.Log.Info("[ui] " .. message, ...) end
end

local function describe(panel)
    if not IsValid(panel) then return "none" end
    return string.format("%s %dx%d at %d,%d", tostring(panel.ClassName or "panel"), panel:GetWide(), panel:GetTall(), panel:GetPos())
end

function Debug.Status()
    local UI = OGP.UI
    local lines = {
        string.format("theme: %s, context menu: %s%s (panel: %s)", UI.Theme.GetId(), UI.Context.IsOpen() and "open" or "closed",
            UI.Context.IsKept() and ", kept open after C" or "", describe(UI.Context.GetPanel())),
        string.format("mouse: %s, %d asking", UI.Mouse.IsActive() and "shown" or "hidden", UI.Mouse.Count()),
    }
    local failed = UI.Theme.FailedPainters()
    if #failed > 0 then lines[#lines + 1] = "painters that failed: " .. table.concat(failed, ", ") end
    for _, window in ipairs(UI.Windows.List()) do
        lines[#lines + 1] = string.format("window %s: %s, %s", tostring(window:GetId()), window:IsOpen() and "open" or "closed", describe(window))
    end
    return lines
end

concommand.Add("ogp_ui_debug", function(_, _, args)
    Debug.Set(args[1] ~= "0")
    OGP.Log.Info("ogp_ui debug is %s", enabled and "on" or "off")
end)

concommand.Add("ogp_ui_status", function()
    for _, line in ipairs(Debug.Status()) do OGP.Log.Info("%s", line) end
end)
