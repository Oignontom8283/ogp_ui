-- The mouse cursor. Something that needs the player to be able to move the mouse asks for it; the cursor stays as long
-- as at least one asker is left. Several windows and overlays can ask at the same time without taking it from each other.

OGP.UI.Mouse = OGP.UI.Mouse or {}
local Mouse = OGP.UI.Mouse

local askers = {}
local count = 0
local shown = false

-- While the context menu is open the game owns the cursor: we do not touch it, and we give it back when the menu closes.
local function apply()
    if OGP.UI.Context and OGP.UI.Context.IsOpen() then return end
    local want = count > 0
    if want ~= shown then
        shown = want
        gui.EnableScreenClicker(want)
    end
end

-- `owner` is anything that identifies who asks (a panel, a name). Asking twice with the same owner counts once.
function Mouse.Request(owner)
    if owner == nil then error("OGP.UI.Mouse.Request: say who asks", 2) end
    if not askers[owner] then
        askers[owner] = true
        count = count + 1
        apply()
    end
end

function Mouse.Release(owner)
    if askers[owner] then
        askers[owner] = nil
        count = count - 1
        apply()
    end
end

hook.Add("OGPUI.ContextChanged", "OGPUI.Mouse", function(open)
    if open then return end
    -- the game turned the cursor off with the menu; put it back if someone still needs it
    shown = false
    apply()
end)

function Mouse.IsActive() return count > 0 end
function Mouse.Count() return count end
