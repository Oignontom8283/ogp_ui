-- The button a player clicks, then presses a key, to choose the key of an action. It is built on OGP Core's keys:
--
--   OGP.UI.Create("KeyBinder", parent, { Action = "my_addon.open_menu" })    -- changes the player's key for that action
--   OGP.UI.Create("KeyBinder", parent, { Value = KEY_F6, OnChange = function(binder, code) end })   -- just chooses a key
--
-- While it waits for a key, OGP's keys are paused so that the key it captures does not also do its job. Escape cancels,
-- Backspace removes the key. A key that another action already uses is refused, unless AllowConflict is set.

local UI = OGP.UI
local Theme, Components, Draw = UI.Theme, UI.Components, UI.Draw

local NOTICE_SECONDS = 3

local function keyName(code)
    if not code or code == 0 then return "None" end
    return string.upper(input.GetKeyName(code) or tostring(code))
end

local capturing -- the binder waiting for a key

local function stopCapture(binder)
    if capturing ~= binder then return end
    capturing = nil
    hook.Remove("PlayerButtonDown", "OGPUI.KeyBinder")
    binder._capturing = false
    -- The key that ended the capture is still being handed to the other hooks of this frame, and the game does not say in
    -- which order they run: the keys of OGP stay paused until the next frame, so that this press does not also do what it is
    -- bound to.
    timer.Simple(0, function()
        if not binder._capturing then OGP.Keys.Resume(binder) end
    end)
end

local function isMouseButton(code) return code >= MOUSE_LEFT and code <= MOUSE_MIDDLE + 4 end

Components.Register("KeyBinder", {
    base = "Button",

    Init = function(self)
        self._code, self._action, self._capturing, self._allowConflict, self._notice = 0, nil, false, false, nil
        self:SetCursor("hand")
    end,

    OnRemove = function(self) stopCapture(self) end,

    -- The id of an OGP key (an action): the binder shows and changes the player's key for it.
    SetAction = function(self, id) self._action = id end,
    GetAction = function(self) return self._action end,

    -- Without an action: the key code the binder holds. `silent` does not call OnChange.
    SetValue = function(self, code, silent)
        if code == self._code then return end
        self._code = code
        if not silent then Components.Fire(self, "OnChange", code) end
    end,

    -- The code of the key shown.
    GetValue = function(self)
        if self._action then return OGP.Keys.GetBinding(self._action) or 0 end
        return self._code
    end,

    SetAllowConflict = function(self, allow) self._allowConflict = allow == true end,

    GetDisplayText = function(self)
        if self._capturing then return "Press a key..." end
        if self._notice then return self._notice.text end
        return keyName(self:GetValue())
    end,

    IsCapturing = function(self) return self._capturing end,

    StartCapture = function(self)
        if capturing and capturing ~= self then capturing:CancelCapture() end
        capturing = self
        self._capturing, self._notice = true, nil
        OGP.Keys.Suspend(self)
        hook.Add("PlayerButtonDown", "OGPUI.KeyBinder", function(_, button)
            if not IsFirstTimePredicted() or not IsValid(self) then return end
            self:Capture(button)
        end)
    end,

    CancelCapture = function(self) stopCapture(self) end,

    DoClick = function(self)
        Components.Sound(self, "click")
        if self._capturing then self:CancelCapture() else self:StartCapture() end
    end,

    -- A key was pressed while waiting.
    Capture = function(self, button)
        if isMouseButton(button) then return end -- the click that started the capture, or a click elsewhere
        if button == KEY_ESCAPE then self:CancelCapture() return end
        self:CancelCapture()
        self:Choose(button == KEY_BACKSPACE and 0 or button)
    end,

    -- Gives the binder a key (as if the player had pressed it).
    Choose = function(self, code)
        if not self._action then
            self:SetValue(code)
            return
        end

        local ok, others, err = OGP.Keys.Rebind(self._action, code, self._allowConflict)
        if ok then return end
        local text = err or ("Used by " .. table.concat(others or {}, ", "))
        self._notice = { text = text }
        timer.Simple(NOTICE_SECONDS, function()
            if IsValid(self) then self._notice = nil end
        end)
        Components.Fire(self, "OnRefused", code, others or {})
    end,

    Paint = function(self, w, h)
        local fill, border = "surface", "border"
        if self._capturing then fill, border = "pressed", "accent"
        elseif self._notice then border = "danger"
        elseif self:IsOver() then fill = "hover" end
        local native, nativeText = Theme.Paint("Button", self, w, h, { hovered = self:IsOver(), down = self._capturing })
        if not native then Draw.Box(0, 0, w, h, fill, border) end
        local textColor = nativeText or (self._capturing and not native and "accent" or "surfaceText")
        Draw.Text(self:GetDisplayText(), "fontBody", w / 2, h / 2, self._notice and "danger" or textColor, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        return 120, Theme.Number("controlHeight")
    end,
})

-- Clicking anywhere else while waiting cancels.
hook.Add("VGUIMousePressed", "OGPUI.KeyBinder", function(panel)
    if capturing and panel ~= capturing then capturing:CancelCapture() end
end)

-- The key shown follows changes made elsewhere (the console, another menu).
hook.Add("OGP.KeyBindingChanged", "OGPUI.KeyBinder", function()
    for panel in pairs(Components._instances) do
        if IsValid(panel) and panel.ComponentName == "KeyBinder" then panel._notice = nil end
    end
end)
