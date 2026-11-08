-- Design tokens: the named values a theme gives (colors, sizes, fonts). Components never hold a color or a size of their
-- own; they ask for a token, so the same component looks different in every theme.
--
-- A token has a name, a kind (color, number, font or sound) and a default. Addons that write their own components can define
-- their own tokens with Tokens.Define; every theme then gives them a value or falls back to the default.

OGP.UI = OGP.UI or {}
OGP.UI.Tokens = OGP.UI.Tokens or {}
OGP.UI.Theme = OGP.UI.Theme or {}
local Tokens = OGP.UI.Tokens

Tokens._defs = Tokens._defs or {}
Tokens._version = Tokens._version or 0 -- changes whenever a token is defined, so that what depends on the tokens can tell

local NAME_PATTERN = "^[a-z][A-Za-z0-9]*$"

-- Is the value right for the kind? Returns true and the value to keep, or false and a message.
--   color  { r, g, b [, a] } with values from 0 to 255          font  { name = "Tahoma", size = 15 [, weight, italic, antialias] },
--                                                                      or the name of a font the game already has ("DermaDefault")
--   number any finite number
--   sound  the path of a sound the game has ("garrysmod/ui_click.wav"), or "" for none
function Tokens.Check(kind, value)
    if kind == "number" then
        if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then return false, "expected a number" end
        return true, value
    elseif kind == "sound" then
        if type(value) ~= "string" then return false, "expected the path of a sound, such as \"garrysmod/ui_click.wav\" (or \"\" for none)" end
        return true, value
    elseif kind == "color" then
        if type(value) ~= "table" then return false, "expected a color such as Color(255, 255, 255)" end
        for _, channel in ipairs({ "r", "g", "b" }) do
            local v = value[channel]
            if type(v) ~= "number" or v < 0 or v > 255 then return false, "a color needs r, g and b from 0 to 255" end
        end
        local a = value.a == nil and 255 or value.a
        if type(a) ~= "number" or a < 0 or a > 255 then return false, "the alpha of a color goes from 0 to 255" end
        return true, Color(math.floor(value.r), math.floor(value.g), math.floor(value.b), math.floor(a))
    elseif kind == "font" then
        if type(value) == "string" and value ~= "" then return true, value end
        if type(value) ~= "table" or type(value.name) ~= "string" or value.name == "" then return false, "a font needs a name, such as { name = \"Tahoma\", size = 15 }" end
        if type(value.size) ~= "number" or value.size < 6 or value.size > 120 then return false, "the size of a font goes from 6 to 120" end
        local weight = value.weight == nil and 500 or value.weight
        if type(weight) ~= "number" or weight < 100 or weight > 1000 then return false, "the weight of a font goes from 100 to 1000" end
        return true, {
            name = value.name, size = math.floor(value.size), weight = math.floor(weight),
            italic = value.italic == true, antialias = value.antialias ~= false,
        }
    end
    return false, "unknown kind of token '" .. tostring(kind) .. "'"
end

-- Defines a token. Defining it again replaces it. `follows` names another token of the same kind: a theme that does not
-- give this one gets that one's value (instead of the default).
function Tokens.Define(name, kind, default, description, follows)
    if type(name) ~= "string" or not string.match(name, NAME_PATTERN) then
        error("OGP.UI.Tokens.Define: invalid token name '" .. tostring(name) .. "' (letters and digits, starting with a lowercase letter)", 2)
    end
    local ok, value = Tokens.Check(kind, default)
    if not ok then error("OGP.UI.Tokens.Define('" .. name .. "'): the default " .. value, 2) end
    Tokens._version = Tokens._version + 1
    Tokens._defs[name] = { name = name, kind = kind, default = value, follows = follows, description = type(description) == "string" and description or "" }
    hook.Run("OGPUI.TokenDefined", name)
end

function Tokens.Exists(name) return Tokens._defs[name] ~= nil end
function Tokens.Kind(name) local d = Tokens._defs[name]; return d and d.kind end
function Tokens.Default(name) local d = Tokens._defs[name]; return d and d.default end
function Tokens.Follows(name) local d = Tokens._defs[name]; return d and d.follows end

-- Every token name, sorted.
function Tokens.Names()
    local names = {}
    for name in pairs(Tokens._defs) do names[#names + 1] = name end
    table.sort(names)
    return names
end

-- The tokens every theme can set ----------------------------------------------------------------------------------

local function rgb(r, g, b, a) return Color(r, g, b, a or 255) end

-- Colors
Tokens.Define("background", "color", rgb(45, 45, 45), "Behind everything: the body of a window")
Tokens.Define("surface", "color", rgb(60, 60, 60), "Controls: buttons, fields, lists")
Tokens.Define("surfaceAlt", "color", rgb(75, 75, 75), "Title bars and secondary surfaces")
Tokens.Define("border", "color", rgb(25, 25, 25), "Outlines")
Tokens.Define("text", "color", rgb(235, 235, 235), "Normal text")
Tokens.Define("surfaceText", "color", rgb(235, 235, 235), "Text on controls (buttons, fields, lists): the text color unless the theme says otherwise", "text")
Tokens.Define("textMuted", "color", rgb(160, 160, 160), "Secondary text and disabled controls")
Tokens.Define("surfaceTextMuted", "color", rgb(130, 130, 130), "Secondary text on controls (a disabled button, the legend of a chart): the muted text color unless the theme says otherwise", "textMuted")
Tokens.Define("heading", "color", rgb(66, 139, 202), "Titles of sections, on the background of a window: the accent color unless the theme says otherwise", "accent")
-- The text of a window is written on one of three grounds: the dark window itself, the body of a page or a section (which a theme can
-- make lighter), or a control (the lightest). Each ground has its text, its muted text and its heading, so that the text can be read
-- on all of them; a theme that does not give them has the ones of the window.
Tokens.Define("bodyBackground", "color", rgb(45, 45, 45), "The ground of the body of a page of tabs and of a section that opens, as it looks (to check the text on it)", "background")
Tokens.Define("bodyText", "color", rgb(235, 235, 235), "Normal text on the body of a page or a section", "text")
Tokens.Define("bodyTextMuted", "color", rgb(160, 160, 160), "Secondary text on the body of a page or a section", "textMuted")
Tokens.Define("bodyHeading", "color", rgb(66, 139, 202), "Titles of sections on the body of a page or a section", "heading")
Tokens.Define("surfaceHeading", "color", rgb(66, 139, 202), "Titles of sections on a control or a panel of the surface color", "heading")
-- The looks of an area (see Panel:SetLook): "inset" (a recessed area, like the text of the game's console), "glass" (a translucent dark
-- area, like the frame of the spawn menu) and "list" (a light list with lines that alternate, like the tool menu). The text on an inset
-- area has its own colors, and the lines of a list as well.
Tokens.Define("insetBackground", "color", rgb(20, 20, 24), "A recessed area: the text of a console, a log")
Tokens.Define("insetText", "color", rgb(235, 235, 235), "Normal text on a recessed area", "text")
Tokens.Define("insetTextMuted", "color", rgb(160, 160, 160), "Secondary text on a recessed area", "textMuted")
Tokens.Define("insetHeading", "color", rgb(66, 139, 202), "Titles on a recessed area", "heading")
Tokens.Define("glassBackground", "color", rgb(0, 0, 0, 150), "A translucent area over the game")
Tokens.Define("listLine", "color", rgb(60, 60, 60), "A line of a list", "surface")
Tokens.Define("listLineAlt", "color", rgb(75, 75, 75), "Every other line of a list", "surfaceAlt")
Tokens.Define("listSelected", "color", rgb(66, 139, 202), "The line of a list that is chosen", "accent")
Tokens.Define("listText", "color", rgb(235, 235, 235), "The text of a line of a list", "surfaceText")
Tokens.Define("listItemHeight", "number", 26, "The height of a line of a list", "controlHeight")
Tokens.Define("categoryHeight", "number", 26, "The height of the title of a category of a list", "controlHeight")
Tokens.Define("cursorSize", "number", 6, "The size of the cursor drawn where the player points at a surface in the world")
Tokens.Define("cursorColor", "color", rgb(240, 240, 240), "The color of that cursor", "text")
Tokens.Define("cursorOutline", "color", rgb(10, 10, 10), "The outline of that cursor", "background")
Tokens.Define("guideColor", "color", rgb(255, 0, 130), "The guide lines that show while an element of the HUD is moved or resized, and the size written under it")
Tokens.Define("listTextAlign", "number", 0, "Where the text of a line of a list is: 0 on the left, 1 in the middle")
Tokens.Define("accent", "color", rgb(66, 139, 202), "Highlights: the filled part of a slider, the focus, the main button")
Tokens.Define("accentText", "color", rgb(255, 255, 255), "Text on top of the accent color")
Tokens.Define("hover", "color", rgb(88, 88, 88), "A control under the mouse")
Tokens.Define("pressed", "color", rgb(48, 48, 48), "A control being pressed")
Tokens.Define("danger", "color", rgb(217, 83, 79), "Warnings and destructive actions")
Tokens.Define("success", "color", rgb(92, 184, 92), "Good news")
Tokens.Define("warning", "color", rgb(240, 173, 78), "Cautions")
Tokens.Define("overlay", "color", rgb(0, 0, 0, 140), "The background of overlays drawn over the game")
Tokens.Define("shadow", "color", rgb(0, 0, 0, 110), "The shadow under windows")
Tokens.Define("editOutline", "color", rgb(255, 0, 130, 150), "The very thin line around every widget while the HUD is edited (transparent: none)")
Tokens.Define("editFrame", "color", rgb(255, 255, 255, 210), "The box around a widget while the HUD is edited (transparent: no box)")

-- Sizes, in pixels
Tokens.Define("radius", "number", 4, "How round the corners are")
Tokens.Define("borderWidth", "number", 1, "The thickness of outlines")
Tokens.Define("padding", "number", 8, "Space inside windows and panels")
Tokens.Define("gap", "number", 6, "Space between neighbours")
Tokens.Define("controlHeight", "number", 26, "The height of a button, a field, a row")
Tokens.Define("titleHeight", "number", 28, "The height of a window's title bar")
Tokens.Define("handleSize", "number", 8, "The width of the edge you grab to resize")
Tokens.Define("closeWidth", "number", 0, "The width of a window's close button (0: as wide as the title bar is high)")
Tokens.Define("closeInset", "number", 0, "The space between a window's close button and its right edge")
Tokens.Define("titleInset", "number", 8, "The space between the left edge of a window and its title")
Tokens.Define("controlInset", "number", 8, "The space between the edge of a control and its text")
Tokens.Define("checkGap", "number", 6, "The space between a checkbox and its text")
Tokens.Define("scrollWidth", "number", 8, "The width of a scroll bar")
Tokens.Define("tabHeight", "number", 26, "The height of the tab that is shown", "controlHeight")
Tokens.Define("tabLift", "number", 0, "How much shorter the other tabs are than the one that is shown (the frame of the tabs starts under them)")
Tokens.Define("tabOverlap", "number", 0, "How much neighbouring tabs overlap")
Tokens.Define("tabPadding", "number", 8, "The space on each side of the text of a tab", "padding")
Tokens.Define("tabTextTop", "number", 0, "Where the text of a tab starts, from its top (0: the text is centered)")
Tokens.Define("tabsInset", "number", 0, "The space between the frame of the tabs and the page inside it")

-- Sounds: played by the components when the player uses them. A theme gives its own (the game's themes give the sounds of the game's
-- menus); a component or a window can say another sound, or none, for its own use (see Components.Sound).
Tokens.Define("soundClick", "sound", "", "A button pressed")
Tokens.Define("soundHover", "sound", "", "The mouse goes over a button")
Tokens.Define("soundToggle", "sound", "", "A box checked or unchecked, a section opened or closed", "soundClick")
Tokens.Define("soundSelect", "sound", "", "An option, a line or a radio button chosen", "soundClick")
Tokens.Define("soundTab", "sound", "", "Another tab shown", "soundClick")
Tokens.Define("soundDrop", "sound", "", "An item dropped in a slot", "soundClick")
Tokens.Define("soundOpen", "sound", "", "A window opens")
Tokens.Define("soundClose", "sound", "", "A window closes")
Tokens.Define("soundError", "sound", "", "Something refused")

-- Fonts
Tokens.Define("fontBody", "font", { name = "Tahoma", size = 15, weight = 500 }, "Normal text")
Tokens.Define("fontTitle", "font", { name = "Tahoma", size = 17, weight = 700 }, "Window titles")
Tokens.Define("fontSmall", "font", { name = "Tahoma", size = 12, weight = 500 }, "Small print")
