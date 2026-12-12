-- Dialogs: a small window in the middle of the screen that asks something and goes away. Each is a declared window (a tree like any other)
-- with its own id, removed when closed.
--
--   OGP.UI.Dialog.Message{ title = "Done", text = "The server restarts." }
--   OGP.UI.Dialog.Confirm{ title = "Delete the rank?", text = "Players of this rank lose it.", yes = "Delete", danger = true, on_yes = function() end }
--   OGP.UI.Dialog.Prompt{ title = "Reason", label = "Why?", value = "", on_submit = function(text) end }
--   OGP.UI.Dialog.Code{ title = "Move the data", text = "...", on_yes = function() end }   asks to type a code that is shown, then runs
--   OGP.UI.Dialog.Form{ title = "Ban", submit = "Ban", on_submit = function(values) end, fields = {
--       { id = "length", label = "Length", value = "7d" },                       a line of text (the default)
--       { id = "reason", label = "Reason", kind = "text", max = 120 },
--       { id = "silent", label = "Without telling", kind = "bool", value = false },
--       { id = "where", label = "Where", kind = "choice", options = { { id = "a", label = "A" } }, value = "a" },
--   } }
-- Each returns the window (:Close() closes it). Escape and the close button cancel; Enter in a text field submits.

local UI = OGP.UI

local Dialog = {}
UI.Dialog = Dialog

local counter = 0

-- A window around `children`. width/height in pixels.
local function open(props, children, width, height)
    counter = counter + 1
    local args = { id = "ogp_ui.dialog." .. counter, title = props.title or "", size = { width or 380, height or 170 }, min = { 260, 120 },
        resizable = false, keyboard = true, persist = false, close_on_escape = true, open = true }
    local window
    args.on_close = function()
        timer.Simple(0, function() if window and window.Remove then window:Remove() end end)
        if props.on_cancel and not props._done then props.on_cancel() end
    end
    args[1] = UI.VBox{ gap = 8, padding = 4, children }
    window = UI.Window(args)
    return window
end

-- The buttons need the window, which is made after them: a small box holds it.
local function make(props, body, labels, width, height)
    local box = {}
    local list = {}
    for _, b in ipairs(labels) do
        list[#list + 1] = UI.Button{ b.text, style = b.style, grow = 1, on_click = function()
            if b.run and b.run() == false then return end
            props._done = true
            if box.window then box.window:Close() end
        end }
    end
    local children = {}
    for _, node in ipairs(body) do children[#children + 1] = node end
    children[#children + 1] = UI.HBox{ gap = 6, list }
    box.window = open(props, children, width, height)
    return box.window
end

function Dialog.Message(props)
    return make(props, { UI.Paragraph{ props.text or "", max_width = 340 } }, { { text = props.ok or "OK", style = "accent" } }, 380, 150)
end

function Dialog.Confirm(props)
    return make(props, { UI.Paragraph{ props.text or "", max_width = 340 } }, {
        { text = props.no or "Cancel" },
        { text = props.yes or "OK", style = props.danger and "danger" or "accent", run = function() if props.on_yes then props.on_yes() end end },
    }, 380, 150)
end

function Dialog.Prompt(props)
    local s = UI.State({ v = tostring(props.value or "") })
    local function submit()
        local text = s.v:Get()
        if props.required and text == "" then return false end
        props._done = true
        if props.on_submit then props.on_submit(text) end
    end
    local body = { UI.Paragraph{ props.label or props.text or "", max_width = 340 }, UI.Input{ bind = s.v, on_submit = function() submit() end } }
    return make(props, body, { { text = "Cancel" }, { text = props.submit or "OK", style = "accent", run = submit } }, 380, 160)
end

-- Typing the digits that are shown proves it is not an accident.
function Dialog.Code(props)
    local code = props.code or string.format("%04d", math.random(0, 9999))
    local s = UI.State({ v = "" })
    local function check()
        if s.v:Get() ~= code then return false end
        if props.on_yes then props.on_yes() end
    end
    local body = { UI.Paragraph{ props.text or "", max_width = 340 }, UI.Paragraph{ "Type " .. code .. " to confirm.", type = "highlight" },
        UI.Input{ bind = s.v, on_submit = function() end } }
    local window = make(props, body, { { text = "Cancel" }, { text = props.yes or "Confirm", style = "danger", run = check } }, 380, 200)
    window.code = code
    return window
end

function Dialog.Form(props)
    local initial, nodes, kinds = {}, {}, {}
    for _, f in ipairs(props.fields or {}) do
        local kind = f.kind or "text"
        kinds[f.id] = kind
        if kind == "bool" then initial[f.id] = f.value == true
        else initial[f.id] = tostring(f.value or (kind == "choice" and f.options and f.options[1] and f.options[1].id) or "") end
    end
    local s = UI.State(initial)
    local function submit()
        local values = {}
        for _, f in ipairs(props.fields or {}) do
            local v = s[f.id]:Get()
            if f.required and (v == "" or v == nil) then return false end
            values[f.id] = v
        end
        props._done = true
        if props.on_submit then props.on_submit(values) end
    end
    for _, f in ipairs(props.fields or {}) do
        local kind = kinds[f.id]
        local control
        if kind == "bool" then control = UI.Checkbox{ "", bind = s[f.id], grow = 1 }
        elseif kind == "choice" then control = UI.Select{ bind = s[f.id], options = f.options or {}, grow = 1 }
        else control = UI.Input{ bind = s[f.id], grow = 1, on_submit = function() end } end
        nodes[#nodes + 1] = UI.HBox{ gap = 6, UI.Label{ f.label or f.id, size = { 110, 24 } }, control }
    end
    if props.text then table.insert(nodes, 1, UI.Paragraph{ props.text, max_width = 380 }) end
    return make(props, nodes, { { text = "Cancel" }, { text = props.submit or "OK", style = "accent", run = submit } }, 440, 90 + 34 * #nodes)
end
