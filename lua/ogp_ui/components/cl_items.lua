-- ItemSlot: a square that holds one item, which the player can drag to another slot of the same group. The drag and drop is
-- the game's own (Panel:Droppable and Panel:Receiver), so it behaves like the drag and drop of the rest of the game: the item
-- follows the cursor, and the slot under it lights up. Dropping on a slot that holds an item swaps the two.
--
--   local slot = UI.Create("ItemSlot", parent, { Group = "bag", Item = { id = "medkit", name = "Medkit", icon = "icon16/heart.png" } })
--
-- An item is a table with at least an `id` and a `name`; `icon` (a material path), `count` and anything else is kept as it is.
--   Group              slots of the same group exchange items
--   Item               what the slot holds (nil: empty)
--   Accept             function(item) -> true if this slot takes that item (all of them by default)
--   OnChange(slot, item)    the item of this slot changed because of a drop

local UI = OGP.UI
local Theme, Components, Draw = UI.Theme, UI.Components, UI.Draw

local function icon(path)
    return Material(path)
end

-- What happens while an item is over a slot, and when it is let go.
local function receive(slot, dragged, doDrop)
    local from = dragged and dragged[1]
    if not from or not from.IsItemSlot or from == slot then return end
    local mine, theirs = slot:GetItem(), from:GetItem()
    if not slot:CanTake(theirs) or not from:CanTake(mine) then
        slot._refuse = true
        return
    end
    slot._refuse, slot._target = false, true
    if not doDrop then return end
    Components.Sound(slot, "drop")
    slot._target = false
    slot:_Put(theirs)
    from:_Put(mine)
    Components.Fire(slot, "OnChange", theirs)
    Components.Fire(from, "OnChange", mine)
end

Components.Register("ItemSlot", {
    Init = function(self)
        self._item, self._group = nil, nil
        self.IsItemSlot = true
        self:SetMouseInputEnabled(true)
    end,

    -- Slots of the same group exchange items.
    SetGroup = function(self, group)
        self._group = group
        self:Droppable(group)
        self:Receiver(group, receive)
    end,
    GetGroup = function(self) return self._group end,

    SetAccept = function(self, accept) self._accept = accept end,
    CanTake = function(self, item)
        return item == nil or self._accept == nil or self._accept(item) == true
    end,

    -- Puts an item in the slot (nil empties it). `silent` does not call OnChange.
    SetItem = function(self, item, silent)
        self:_Put(item)
        if not silent then Components.Fire(self, "OnChange", item) end
    end,
    GetItem = function(self) return self._item end,
    IsEmpty = function(self) return self._item == nil end,

    _Put = function(self, item)
        self._item = item
        self._icon = item and item.icon and icon(item.icon) or nil
        self:SetTooltip(item and item.name or nil)
    end,

    -- The game calls these on the panel under a dragged item that stops being over it.
    DragHoverEnd = function(self) self._target, self._refuse = false, false end,

    OnMousePressed = function(self, code)
        if self._item and self:IsDraggable() and not Components.VirtualRoot(self) then
            Components.Sound(self, "click")
            self:CaptureMouse(true)
            self:DragMousePress(code)
        end
    end,

    OnMouseReleased = function(self, code)
        self:CaptureMouse(false)
        self:DragMouseRelease(code)
    end,

    GetPreferredSize = function(self)
        if self._prefW then return self._prefW, self._prefH end
        local size = Theme.Number("controlHeight") * 2
        return size, size
    end,

    Paint = function(self, w, h)
        local drawn, native = Theme.Paint("Slot", self, w, h, { hovered = self:IsOver(), target = self._target })
        if not drawn then
            local border = self._refuse and "danger" or ((self._target or self:IsOver()) and "accent" or "border")
            Draw.Box(0, 0, w, h, "surface", border)
        end
        local textColor = native or "surfaceText"
        local item = self._item
        -- the item that is being dragged is drawn by the game under the cursor; here the slot looks empty meanwhile
        if not item or (self.Dragging and not self.PaintingDragging) then return end
        if self._icon then
            local size = math.min(32, math.min(w, h) - 2 * Theme.Number("padding") - 12) -- the icons are 16 pixels: twice that
            surface.SetMaterial(self._icon)
            surface.SetDrawColor(255, 255, 255, 255)
            surface.DrawTexturedRect((w - size) / 2, Theme.Number("padding"), size, size)
        end
        Draw.Text(item.name or item.id, "fontSmall", w / 2, h - Theme.Number("padding") - 2, textColor, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM)
        if item.count and item.count > 1 then
            Draw.Text("x" .. item.count, "fontSmall", w - Theme.Number("padding"), Theme.Number("padding"), "accent", TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP)
        end
    end,
})
