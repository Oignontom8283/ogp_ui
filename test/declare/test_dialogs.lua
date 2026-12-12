return function(T, Mock, root, coreRoot)
    local function setup()
        local world = Mock.NewWorld(coreRoot)
        world:AddAddon(root, "ogp_ui")
        local server = world:NewServer()
        server:Boot()
        local client = world:NewClient("alice")
        client:Boot()
        return world, client, client.env.OGP.UI, client.env
    end

    local function find(panel, componentName, out)
        out = out or {}
        if panel.ComponentName == componentName then out[#out + 1] = panel end
        for _, c in ipairs(panel:GetChildren()) do find(c, componentName, out) end
        return out
    end

    local function button(window, text)
        for _, b in ipairs(find(window, "Button")) do if b:GetText() == text then return b end end
    end

    T.test("a confirmation says what it asks, runs on yes and not on cancel, and goes away", function()
        local world, client, UI = setup()
        local yes = 0
        local window = UI.Dialog.Confirm{ title = "Delete?", text = "This cannot be undone.", yes = "Delete", danger = true, on_yes = function() yes = yes + 1 end }
        T.truthy(window:IsOpen())
        T.truthy(button(window, "Delete"))
        button(window, "Cancel"):DoClick()
        T.eq(yes, 0)
        T.falsy(window:IsOpen())
        local again = UI.Dialog.Confirm{ title = "Delete?", text = "x", yes = "Delete", on_yes = function() yes = yes + 1 end }
        button(again, "Delete"):DoClick()
        T.eq(yes, 1)
        T.falsy(again:IsOpen())
        world:Flush() -- removed a moment later
    end)

    T.test("a prompt gives the text, and keeps open while a required text is empty", function()
        local _, _, UI = setup()
        local got
        local window = UI.Dialog.Prompt{ title = "Reason", label = "Why?", value = "rude", required = true, on_submit = function(t) got = t end }
        local input = find(window, "TextEntry")[1]
        input:Type("")
        button(window, "OK"):DoClick()
        T.eq(got, nil, "nothing to say")
        T.truthy(window:IsOpen())
        input:Type("spam")
        button(window, "OK"):DoClick()
        T.eq(got, "spam")
        T.falsy(window:IsOpen())
    end)

    T.test("a code dialog runs only when the shown digits are typed", function()
        local _, _, UI = setup()
        local ran = 0
        local window = UI.Dialog.Code{ title = "Move", text = "Everything is copied.", code = "4821", on_yes = function() ran = ran + 1 end }
        T.eq(window.code, "4821")
        local input = find(window, "TextEntry")[1]
        input:Type("1111")
        button(window, "Confirm"):DoClick()
        T.eq(ran, 0)
        T.truthy(window:IsOpen())
        input:Type("4821")
        button(window, "Confirm"):DoClick()
        T.eq(ran, 1)
        T.falsy(window:IsOpen())
        T.eq(#UI.Dialog.Code{ title = "x" }.code, 4, "a code of four digits by default")
    end)

    T.test("a form gives every field, with the kind of control each needs", function()
        local _, _, UI, env = setup()
        local got
        local window = UI.Dialog.Form{ title = "Ban", submit = "Ban", on_submit = function(v) got = v end, fields = {
            { id = "length", label = "Length", value = "7d" },
            { id = "reason", label = "Reason", required = true },
            { id = "silent", label = "Silent", kind = "bool" },
            { id = "where", label = "Where", kind = "choice", options = { { id = "a", label = "A" }, { id = "b", label = "B" } } },
        } }
        T.eq(#find(window, "TextEntry"), 2)
        T.eq(#find(window, "Checkbox"), 1)
        button(window, "Ban"):DoClick()
        T.eq(got, nil, "the reason is required")
        find(window, "TextEntry")[2]:Type("cheating")
        find(window, "Checkbox")[1]:OnMousePressed(env.MOUSE_LEFT)
        button(window, "Ban"):DoClick()
        T.eq(got.length, "7d") T.eq(got.reason, "cheating") T.eq(got.silent, true) T.eq(got.where, "a")
    end)

    T.test("a message has one button, and a cancelled dialog tells on_cancel", function()
        local _, _, UI = setup()
        local window = UI.Dialog.Message{ title = "Done", text = "It is done." }
        button(window, "OK"):DoClick()
        T.falsy(window:IsOpen())
        local cancelled = 0
        local c = UI.Dialog.Confirm{ title = "x", text = "y", on_cancel = function() cancelled = cancelled + 1 end }
        c:Close()
        T.eq(cancelled, 1)
    end)

    T.test("paragraphs, tags and stats can be declared", function()
        local _, _, UI = setup()
        local panel = UI.Mount(UI.VBox{ UI.Paragraph{ "Hello there", max_width = 100 }, UI.Tag{ "Open", style = "success" }, UI.Stat{ label = "Players", value = "12" } })
        T.eq(#find(panel, "Paragraph"), 1)
        T.eq(find(panel, "Tag")[1]:GetText(), "Open")
        T.eq(find(panel, "Stat")[1]:GetValue(), "12")
    end)
end
