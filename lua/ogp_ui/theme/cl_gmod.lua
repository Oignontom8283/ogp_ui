-- The themes "gmod" and "darkrp" draw the controls with a Derma skin of the game, so they look exactly like the game's own
-- interface: "gmod" with the skin every standard panel uses, "darkrp" with the skin DarkRP made for its menus (F1, F4...), which
-- exists while DarkRP is the gamemode. The textures come from the game (gwenskin/GModDefault, darkrp/darkrpderma); nothing is
-- copied here. Without the skin of a theme (DarkRP is not the gamemode) its controls are drawn with the tokens of the theme.
--
-- The skin's functions (SKIN:PaintButton...) ask the panel they draw whether it is hovered, down, disabled...; a panel of
-- ours is not a Derma panel, so a stand-in answers from the state the component gives. The skin also decides the color of the
-- text on each kind of control (SKIN.Colours): the painters hand it back so that the component writes with it.

local Themes = OGP.UI.Themes

local current -- the state of the control being drawn, read by the stand-in below
local activeSkin -- the skin of the theme that is being drawn

-- Where each theme finds its skin
local SKINS = {
    gmod = function() return derma and derma.GetDefaultSkin and derma.GetDefaultSkin() or nil end,
    darkrp = function() return derma and derma.GetNamedSkin and derma.GetNamedSkin("DarkRP") or nil end,
}

local function no() return false end

local function skin() return activeSkin end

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
    -- a tab, a line of a list, a section that opens (vgui/dpropertysheet.lua, dlistview_line.lua, dcollapsiblecategory.lua)
    if key == "IsActive" then return function() return current.active == true end end
    if key == "IsSelected" then return function() return current.selected == true end end
    if key == "m_bAlt" then return current.alt == true end
    if key == "GetHeaderHeight" then return function() return current.header or 22 end end
    if key == "GetExpanded" then return function() return current.expanded == true end end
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

-- Gives a painter to every theme that draws with a skin; the painter finds the skin of the theme it is called for.
local function define(kind, painter)
    for id, getSkin in pairs(SKINS) do
        Themes.SetPaint(id, kind, function(...)
            activeSkin = getSkin()
            if not activeSkin then return false end
            return painter(...)
        end)
    end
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
    define(kind, function(_, w, h, state)
        if not use(name, nil, w, h, state) then return false end
        return true, textOf and textOf(state or {}) or nil
    end)
end

-- A window: the frame texture (with the shadow), and the color the skin gives to the title.
define("Window", function(_, w, h, state)
    if not use("PaintFrame", nil, w, h, state) then return false end
    local s = skin()
    local colours = s.Colours and s.Colours.Window
    return true, colours and (state.focus and colours.TitleActive or colours.TitleInactive) or nil
end)

-- A progress bar, with dark text over it
define("Progress", function(_, w, h, state)
    if not use("PaintProgress", nil, w, h, state) then return false end
    return true, labelColor("Dark")
end)

-- A text field is a real DTextEntry: the skin draws it, text included.
define("TextEntry", function(panel, w, h, state)
    panel:SetPaintBackground(true)
    return use("PaintTextEntry", panel, w, h, state)
end)

-- Tabs (vgui/dpropertysheet.lua): the frame under the tabs, and each tab, with the text color of the skin for an active or inactive tab.
define("TabControl", function(_, w, h)
    local s = skin()
    local texture = s and s.tex and s.tex.Tab_Control
    if not texture then return false end
    texture(0, 0, w, h)
    return true
end)

define("Tab", function(_, w, h, state)
    if not use("PaintTab", nil, w, h, state) then return false end
    local s = skin()
    local tab = s.Colours and s.Colours.Tab
    local set = tab and (state.active and tab.Active or tab.Inactive)
    if not set then return true end
    return true, (state.disabled and set.Disabled) or (state.down and set.Down) or (state.hovered and set.Hover) or set.Normal
end)

-- A section that opens (vgui/dcollapsiblecategory.lua): the header, and the body under it when it is open.
define("Collapsible", function(_, w, h, state)
    if not use("PaintCollapsibleCategory", nil, w, h, state) then return false end
    local s = skin()
    local category = s.Colours and s.Colours.Category
    return true, category and (state.expanded and category.Header or category.Header_Closed) or nil
end)

-- A table (vgui/dlistview.lua): the box, a line (lighter every other one, lit when chosen) with the text colors of the skin, and a
-- header that is a button.
define("TableBackground", function(_, w, h, state) return use("PaintListView", nil, w, h, state) end)
define("TableRow", function(_, w, h, state)
    if not use("PaintListViewLine", nil, w, h, state) then return false end
    return true, labelColor(state.selected and "Bright" or "Dark")
end)
define("TableHeader", function(_, w, h, state)
    if not use("PaintButton", nil, w, h, state) then return false end
    return true, buttonText(state or {})
end)

-- A radio button: the round box of the skin.
define("Radio", function(_, w, h, state) return use("PaintRadioButton", nil, w, h, state) end)

-- An area of content, like a DPanel, and a square for an item (drawn like a line of a list that can be lit).
define("Frame", function(_, w, h, state) return use("PaintPanel", nil, w, h, state) end)
define("Slot", function(_, w, h, state)
    local s = skin()
    local box = s and s.tex and s.tex.Input and s.tex.Input.ListBox
    if not box then return false end
    box.Background(0, 0, w, h)
    if state and (state.hovered or state.target) then box.Hovered(0, 0, w, h) end
    return true, labelColor("Dark")
end)
