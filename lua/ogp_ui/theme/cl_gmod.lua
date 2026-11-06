-- The "gmod" theme draws the controls with the game's own Derma skin (the one every standard panel uses), so they look
-- exactly like the game's own interface and follow whatever the player's game shows. The textures come from the game
-- (gwenskin/GModDefault); nothing is copied here.
--
-- The skin's functions (SKIN:PaintButton...) ask the panel they draw whether it is hovered, down, disabled...; a panel of
-- ours is not a Derma panel, so a stand-in answers from the state the component gives. The skin also decides the color of the
-- text on each kind of control (SKIN.Colours): the painters hand it back so that the component writes with it.

local Themes = OGP.UI.Themes

local current -- the state of the control being drawn, read by the stand-in below

local function no() return false end

local function skin()
    return derma and derma.GetDefaultSkin and derma.GetDefaultSkin() or nil
end

local function labelColor(which)
    local s = skin()
    local colours = s and s.Colours
    return colours and colours.Label and colours.Label[which]
end

local stand = setmetatable({}, { __index = function(self, key)
    if key == "Hovered" then return current.hovered end
    if key == "Depressed" then return current.down end
    -- fields the skin reads that are not methods (a capitalized name is otherwise taken for a method, which is true)
    if key == "Highlight" or key == "AltLine" then return false end
    if key == "m_bBackground" or key == "m_bPaintShadow" then return true end
    if key == "ComboBox" then return self end
    if key == "IsHovered" then return function() return current.hovered == true end end
    if key == "IsDown" then return function() return current.down == true end end
    if key == "GetDisabled" then return function() return current.disabled == true end end
    if key == "IsEnabled" then return function() return current.disabled ~= true end end
    if key == "GetChecked" then return function() return current.checked == true end end
    if key == "IsMenuOpen" then return function() return current.open == true end end
    if key == "HasFocus" or key == "HasHierarchicalFocus" then return function() return current.focus == true end end
    if key == "GetFraction" then return function() return current.fraction or 0 end end
    -- a slider's notches are drawn in the color of its label, faded (vgui/dnumslider.lua)
    if key == "GetNotchColor" then
        return function()
            local c = labelColor("Default") or { r = 255, g = 255, b = 255 }
            return Color(c.r, c.g, c.b, 100)
        end
    end
    if key == "GetNotches" then return function() return nil end end
    if type(key) == "string" and string.match(key, "^[A-Z]") then return no end
    return nil
end })

-- Draws with a function of the skin. False if this game's skin does not have it.
local function use(name, panel, w, h, state)
    local s = skin()
    local paint = s and s[name]
    if not paint then return false end
    current = state or {}
    paint(s, panel or stand, w, h)
    return true
end

-- The color the skin gives to the text of a button, by what it is doing (vgui/dbutton.lua, UpdateColours)
local function buttonText(state)
    local s = skin()
    local colours = s and s.Colours and s.Colours.Button
    if not colours then return nil end
    if state.disabled then return colours.Disabled end
    if state.down or state.open then return colours.Down end
    if state.hovered then return colours.Hover end
    return colours.Normal
end

-- Kinds drawn by a skin function; the ones with text give the text color back
local SIMPLE = {
    Button = { "PaintButton", buttonText },
    Dropdown = { "PaintComboBox", buttonText },
    MenuOption = { "PaintMenuOption", buttonText },
    WindowClose = { "PaintWindowCloseButton" },
    Checkbox = { "PaintCheckBox" },
    SliderTrack = { "PaintNumSlider" },
    SliderKnob = { "PaintSliderKnob" },
    DropdownArrow = { "PaintComboDownArrow" },
    Menu = { "PaintMenu" },
    ScrollBar = { "PaintVScrollBar" },
    ScrollGrip = { "PaintScrollBarGrip" },
}

for kind, entry in pairs(SIMPLE) do
    local name, textOf = entry[1], entry[2]
    Themes.SetPaint("gmod", kind, function(_, w, h, state)
        if not use(name, nil, w, h, state) then return false end
        return true, textOf and textOf(state or {}) or nil
    end)
end

-- A window: the frame texture (with the shadow), and the color the skin gives to the title.
Themes.SetPaint("gmod", "Window", function(_, w, h, state)
    if not use("PaintFrame", nil, w, h, state) then return false end
    local s = skin()
    local colours = s.Colours and s.Colours.Window
    return true, colours and (state.focus and colours.TitleActive or colours.TitleInactive) or nil
end)

-- A progress bar, with dark text over it
Themes.SetPaint("gmod", "Progress", function(_, w, h, state)
    if not use("PaintProgress", nil, w, h, state) then return false end
    return true, labelColor("Dark")
end)

-- A text field is a real DTextEntry: the skin draws it, text included.
Themes.SetPaint("gmod", "TextEntry", function(panel, w, h, state)
    panel:SetPaintBackground(true)
    return use("PaintTextEntry", panel, w, h, state)
end)
