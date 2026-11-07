-- Text types: what a piece of text IS, not how it looks. An interface says "this is a title", "this is a note", "this is an error",
-- and the theme decides the font and the color (a note is small and muted in one theme, in another it is italic...). A color is
-- never written in an interface: the text types are the way to say it.
--
--   ui.Label{ "Your profile", type = "title" }
--   ui.Label{ "Saved a minute ago", type = "caption" }
--
-- A type is a font token and a color role. The roles "text", "textMuted" and "heading" follow the ground the text is written on (dark
-- on a light list, light on a dark window); "accent", "danger", "success" and "warning" are the colors of those roles in the theme.
-- An addon adds its own: OGP.UI.TextTypes.Define("price", { font = "fontTitle", color = "success" }).

local UI = OGP.UI

UI.TextTypes = UI.TextTypes or {}
local TextTypes = UI.TextTypes
local defs = {}

local ROLES = { text = true, textMuted = true, heading = true, accent = true, danger = true, success = true, warning = true }

function TextTypes.Define(name, def)
    if type(name) ~= "string" or name == "" then error("OGP.UI.TextTypes.Define: a name is required", 2) end
    if type(def) ~= "table" or type(def.font) ~= "string" or type(def.color) ~= "string" then
        error("OGP.UI.TextTypes.Define('" .. name .. "'): give { font = <font token>, color = <color role> }", 2)
    end
    if not ROLES[def.color] then
        error("OGP.UI.TextTypes.Define('" .. name .. "'): the color must be a role (text, textMuted, heading, accent, danger, success, warning)", 2)
    end
    defs[name] = { font = def.font, color = def.color }
end

function TextTypes.Get(name) return defs[name] end

function TextTypes.Names()
    local list = {}
    for name in pairs(defs) do list[#list + 1] = name end
    table.sort(list)
    return list
end

TextTypes.Define("body", { font = "fontBody", color = "text" })
TextTypes.Define("small", { font = "fontSmall", color = "text" })
TextTypes.Define("muted", { font = "fontBody", color = "textMuted" })
TextTypes.Define("caption", { font = "fontSmall", color = "textMuted" })
TextTypes.Define("heading", { font = "fontBody", color = "heading" })
TextTypes.Define("title", { font = "fontTitle", color = "heading" })
TextTypes.Define("value", { font = "fontTitle", color = "text" })
TextTypes.Define("highlight", { font = "fontTitle", color = "accent" })
TextTypes.Define("accent", { font = "fontBody", color = "accent" })
TextTypes.Define("danger", { font = "fontBody", color = "danger" })
TextTypes.Define("success", { font = "fontBody", color = "success" })
TextTypes.Define("warning", { font = "fontBody", color = "warning" })
TextTypes.Define("code", { font = "fontSmall", color = "text" })
