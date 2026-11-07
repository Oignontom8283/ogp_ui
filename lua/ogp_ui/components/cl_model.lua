-- Model: a 3D model shown in a frame (a player, a prop, an entity, an NPC), turning slowly. Built on the game's own model panel.
--   UI.Create("Model", parent, { Model = "models/props_c17/oildrum001.mdl", Spin = 30, Size = { 160, 160 } })

local UI = OGP.UI
local Theme, Components, Draw = UI.Theme, UI.Components, UI.Draw

local function native() return vgui.GetControlTable("DModelPanel") end

Components.Register("Model", {
    vguiBase = "DModelPanel",

    Init = function(self)
        self._spin = 30
        self:SetMouseInputEnabled(false)
        self:SetAnimated(true)
    end,

    -- The model path. The camera is put where the whole model is in view.
    SetModel = function(self, name)
        native().SetModel(self, name)
        self:_Fit()
    end,

    -- Degrees per second the model turns; 0 keeps it still.
    SetSpin = function(self, degrees) self._spin = degrees end,
    GetSpin = function(self) return self._spin end,

    -- Measures the model: where its middle is, how far it reaches sideways when it turns, and how tall it is.
    _Fit = function(self)
        local entity = self:GetEntity()
        if not IsValid(entity) then return end
        local mins, maxs = entity:GetRenderBounds()
        self._middle = { x = (mins.x + maxs.x) / 2, y = (mins.y + maxs.y) / 2, z = (mins.z + maxs.z) / 2 }
        self._reach = math.sqrt((maxs.x - mins.x) ^ 2 + (maxs.y - mins.y) ^ 2) / 2
        self._height = maxs.z - mins.z
        self._aimed = nil
        self:_Aim(self:GetWide() > 0 and self:GetWide() or 160, self:GetTall() > 0 and self:GetTall() or 160)
    end,

    -- Puts the camera where the whole model is in view in a frame of w x h: as close as it can be, whichever of the width and the
    -- height is the narrower (a tall thin frame is filled by the width of the model, a wide one by its height).
    _Aim = function(self, w, h)
        local middle = self._middle
        if not middle or self._aimed == w .. "x" .. h then return end
        self._aimed = w .. "x" .. h
        local fov = 40 -- the horizontal field of view
        local half = math.tan(math.rad(fov / 2))
        local distance = math.max(self._reach / half, (self._height / 2) / (half * h / w)) * 1.1
        self:SetFOV(fov)
        self:SetLookAt(Vector(middle.x, middle.y, middle.z))
        self:SetCamPos(Vector(middle.x + distance * 0.97, middle.y, middle.z + distance * 0.2))
    end,

    LayoutEntity = function(self, entity)
        if self.bAnimated and self.RunAnimation then self:RunAnimation() end
        entity:SetAngles(Angle(0, (SysTime() * self._spin) % 360, 0))
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        return 160, 160
    end,

    Paint = function(self, w, h)
        if not Theme.Paint("Frame", self, w, h, {}) then Draw.Box(0, 0, w, h, "surface", "border") end
        self:_Aim(w, h)
        native().Paint(self, w, h)
    end,
})
