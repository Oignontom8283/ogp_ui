-- The context menu (the player holds C): while it is open the mouse is free, so this is when windows and overlays can
-- be moved and when menus meant for it appear. This module knows whether it is open, keeps it open while the player works
-- in one of our windows, and tells the others.
--
-- The hook "OGPUI.ContextChanged"(open) fires when it opens or closes.
--
-- How the game's context menu (g_ContextMenu, gamemodes/sandbox) behaves, which this follows:
--   * C pressed: the hook OnContextMenuOpen runs, then the game opens the panel, then the hook ContextMenuOpened runs.
--     So when OnContextMenuOpen runs the panel is not shown yet; when ContextMenuOpened runs it is.
--   * C released: the hooks OnContextMenuClose run, then the game closes the panel, then ContextMenuClosed runs. The panel
--     stays open if it was told SetHangOpen(true): its next Close() then only clears that flag. The game does this itself
--     while a text field inside it has the keyboard. Pressing C again and releasing it closes it.
--   * ContextMenuClosed also runs when the panel hung open, and nothing runs when something else hides the panel, so
--     whether the panel is shown is what tells whether the menu is open.
--   * Without a context menu panel (a gamemode that has none) only OnContextMenuOpen and OnContextMenuClose tell.

OGP.UI.Context = OGP.UI.Context or {}
local Context = OGP.UI.Context

local open = false          -- the menu is open (it can stay open after C is released)
local kept = false          -- C was released and we kept the menu open: a window is being used
local reopened = false      -- C was pressed again while kept: the next release closes the menu
local closing = false       -- Context.Close is running
local pendingOpen           -- OnContextMenuOpen ran; ContextMenuOpened is awaited until this time
local checkFlag = false     -- the game must have used up the SetHangOpen we made: checked on the next frame

local ASK_SECONDS = 0.5

function Context.IsOpen() return open end

-- True while the menu is held open after C was released.
function Context.IsKept() return kept end

-- The game's own context menu panel, the one other addons put their menus in; nil while it does not exist.
function Context.GetPanel()
    if IsValid(g_ContextMenu) then return g_ContextMenu end
    return nil
end

-- The panel things can be put in right now: the context menu, when it is open and shown. nil otherwise.
function Context.GetHost()
    local menu = Context.GetPanel()
    if menu and open and menu:IsVisible() then return menu end
    return nil
end

-- Puts a panel inside the context menu so it is part of it (the game gives it the mouse and keeps it above the world).
-- Returns false if there is no shown menu to put it in. (A panel that was made a popup is never moved: the game loses
-- its input when a popup changes parent.)
function Context.Attach(panel)
    local menu = Context.GetPanel()
    if not menu or not menu:IsVisible() or panel:IsPopup() then return false end
    if panel:GetParent() ~= menu then panel:SetParent(menu) end
    return true
end

-- Tells OGP UI that the context menu opened or closed. The game's own hooks lead here; code can call it too, for a
-- gamemode that has no context menu.
function Context.Set(value)
    value = value == true
    if value then pendingOpen = nil end
    if value == open then return end
    open = value
    if not open then kept, reopened = false, false end
    OGP.UI.Debug.Log("context menu %s", open and "opened" or "closed")
    hook.Run("OGPUI.ContextChanged", open)
end

-- Holding the menu open -----------------------------------------------------------------------------------------------------------

-- Releasing C closes the menu, unless something that is being used asks for it to stay (a window the player works in).
-- `check` is a function that says whether the menu has to stay.
local holders = {}

function Context.AddHold(id, check) holders[id] = check end

local function holding()
    for _, check in pairs(holders) do
        if check() then return true end
    end
    return false
end

-- Closes the menu now, the way the game does when C is released, even if it was kept open.
function Context.Close()
    local menu = Context.GetPanel()
    kept, reopened = false, false
    if menu and menu.SetHangOpen then menu:SetHangOpen(false) end -- a text field may have set it: this close is meant
    closing = true
    local ok, err = pcall(hook.Run, "OnContextMenuClose")
    closing = false
    if not ok then OGP.Log.Error("closing the context menu failed: %s", tostring(err)) end
end

-- Called when what held the menu may have changed (a window lost the focus or closed): closes the menu if it was only kept
-- open and nothing holds it any more.
function Context.Recheck()
    if kept and not holding() then
        OGP.UI.Debug.Log("nothing holds the context menu any more: closing it")
        Context.Close()
    end
end

-- The game's hooks ---------------------------------------------------------------------------------------------------------------

hook.Add("OnContextMenuOpen", "OGPUI.Context", function()
    local menu = Context.GetPanel()
    if not menu then
        Context.Set(true) -- no context menu panel: the key is all there is to go by
        return
    end
    if kept then reopened = true end -- C pressed again while the menu is kept: this time the release closes it
    pendingOpen = SysTime() + ASK_SECONDS
end)

hook.Add("ContextMenuOpened", "OGPUI.Context", function()
    Context.Set(true)
end)

hook.Add("OnContextMenuClose", "OGPUI.Context", function()
    local menu = Context.GetPanel()
    if not menu then
        kept, reopened, pendingOpen = false, false, nil
        Context.Set(false)
        return
    end
    if closing or not menu:IsVisible() then return end
    if reopened then
        kept, reopened = false, false
        OGP.UI.Debug.Log("C pressed again: the context menu closes")
        return
    end
    if holding() and menu.SetHangOpen then
        -- the game's own way to keep the menu open: its next Close only clears this
        menu:SetHangOpen(true)
        kept, checkFlag = true, true
        OGP.UI.Debug.Log("C released but the context menu is kept open")
    end
end)

hook.Add("ContextMenuClosed", "OGPUI.Context", function()
    local menu = Context.GetPanel()
    if menu and menu:IsVisible() then return end -- it hangs open (ours, or a text field's)
    Context.Set(false)
end)

-- A safety net for what the hooks miss (another addon hides the menu, a gamemode that does not run ContextMenuOpened): the
-- menu is open when its panel is shown.
hook.Add("Think", "OGPUI.Context", function()
    local menu = Context.GetPanel()
    if not menu then return end
    if checkFlag then
        -- The game's close uses the flag up. If it is still set the game did not close the menu (it ignores a release that
        -- follows a press too closely when the player toggles the menu): taken back, or the next close would be lost.
        checkFlag = false
        if menu.GetHangOpen and menu:GetHangOpen() then menu:SetHangOpen(false) end
    end
    local shown = menu:IsVisible()
    if open and not shown then
        Context.Set(false)
    elseif not open and shown and pendingOpen and SysTime() < pendingOpen then
        Context.Set(true)
    end
end)
