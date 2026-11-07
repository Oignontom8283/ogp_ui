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

    local function find(panel, componentName, predicate)
        local found = {}
        local function walk(p)
            if p.ComponentName == componentName and (not predicate or predicate(p)) then found[#found + 1] = p end
            for _, c in ipairs(p:GetChildren()) do walk(c) end
        end
        walk(panel)
        return found
    end

    local function mount(UI, tree)
        local panel, ctx = UI.Mount(tree)
        return panel, ctx
    end

    -- State -----------------------------------------------------------------------------------------------------------

    T.test("a state value is read, set and followed; setting the same value tells nobody", function()
        local _, _, UI = setup()
        local s = UI.State{ volume = 30, name = "a" }
        T.eq(s.volume:Get(), 30)
        local seen = {}
        s.volume:Subscribe(nil, function(v) seen[#seen + 1] = v end)
        s.volume:Set(50)
        s.volume:Set(50)
        T.eq(#seen, 1)
        T.eq(seen[1], 50)
        T.eq(s:Get("volume"), 50)
        T.eq(s.name:Get(), "a", "the other values are untouched")
    end)

    T.test("a state refuses a value it does not have and a plain assignment", function()
        local _, _, UI = setup()
        local s = UI.State{ volume = 30 }
        T.raises(function() return s.volum end, "has no value 'volum'")
        T.raises(function() s.volume = 5 end, "s.volume:Set")
        T.raises(function() s:Set("volum", 1) end, "has no value 'volum'")
    end)

    T.test("a derived value follows its source and cannot be set", function()
        local _, _, UI = setup()
        local s = UI.State{ volume = 30 }
        local text = s.volume:Map(function(v) return v .. "%" end)
        T.eq(text:Get(), "30%")
        local seen
        text:Subscribe(nil, function(v) seen = v end)
        s.volume:Set(7)
        T.eq(seen, "7%")
        T.raises(function() text:Set("x") end, "derived")
    end)

    T.test("a value computed from several others follows each of them", function()
        local _, _, UI = setup()
        local s = UI.State{ a = 1, b = 10 }
        local sum = UI.Derive({ s.a, s.b }, function(a, b) return a + b end)
        T.eq(sum:Get(), 11)
        local seen = {}
        sum:Subscribe(nil, function(v) seen[#seen + 1] = v end)
        s.a:Set(2)
        s.b:Set(20)
        T.eq(seen[1], 12)
        T.eq(seen[2], 22)
    end)

    T.test("a persistent state is kept on the computer of the player and comes back", function()
        local _, _, UI = setup()
        local s = UI.State({ volume = 30, fps = true }, { persist = "demo" })
        s.volume:Set(80)
        s.fps:Set(false)
        local again = UI.State({ volume = 30, fps = true }, { persist = "demo" })
        T.eq(again.volume:Get(), 80)
        T.eq(again.fps:Get(), false)
        local other = UI.State({ volume = "loud" }, { persist = "demo" })
        T.eq(other.volume:Get(), "loud", "a saved value of another kind is ignored")
    end)

    T.test("a subscriber whose panel is gone is dropped, and one that fails is reported and does not stop the others", function()
        local _, client, UI = setup()
        local s = UI.State{ v = 1 }
        local panel = UI.Create("Label", nil, {})
        local calls = 0
        s.v:Subscribe(panel, function() calls = calls + 1 end)
        local ok = 0
        s.v:Subscribe(nil, function() error("boom") end)
        s.v:Subscribe(nil, function() ok = ok + 1 end)
        s.v:Set(2)
        T.eq(calls, 1)
        T.eq(ok, 1, "the others ran")
        T.contains(client:Text(), "a state subscriber for 'v' failed")
        panel:Remove()
        s.v:Set(3)
        T.eq(calls, 1, "a removed panel is not told")
    end)

    -- Elements --------------------------------------------------------------------------------------------------------

    T.test("a tree of elements makes the components with their properties", function()
        local _, _, UI = setup()
        local panel, ctx = mount(UI, UI.VBox{ gap = 6, padding = 8, id = "root",
            UI.Label{ "Name", id = "name", color = "textMuted" },
            UI.HBox{ UI.Button{ "Save", style = "accent", id = "save", size = { 90, 28 } } },
            UI.Separator{},
        })
        T.eq(panel.ComponentName, "Panel")
        T.eq(ctx.ids.name:GetText(), "Name")
        T.eq(ctx.ids.name._color, "textMuted")
        T.eq(ctx.ids.save._style, "accent")
        T.eq(select(1, ctx.ids.save:GetPreferredSize()), 90)
        local layout, opts = panel:GetLayout()
        T.eq(layout, "stack")
        T.eq(opts.gap, 6)
        T.eq(opts.padding, 8)
        T.eq(opts.direction, "vertical")
        local _, hopts = ctx.ids.save:GetParent():GetLayout()
        T.eq(hopts.direction, "horizontal")
        T.eq(hopts.gap, "gap", "the gap of the theme when none is given")
    end)

    T.test("callbacks get the values, not the panel", function()
        local _, _, UI = setup()
        local got = {}
        local _, ctx = mount(UI, UI.VBox{
            UI.Button{ "Go", id = "b", on_click = function(...) got.click = select("#", ...) end },
            UI.Checkbox{ "Opt", id = "c", on_change = function(v) got.check = v end },
            UI.Slider{ id = "s", min = 0, max = 10, on_change = function(v) got.slider = v end },
            UI.Select{ id = "d", options = { "a", "b" }, on_change = function(v) got.select = v end },
        })
        ctx.ids.b:DoClick()
        ctx.ids.c:SetChecked(true)
        ctx.ids.s:SetValue(4)
        ctx.ids.d:SetValue("b")
        T.eq(got.click, 0)
        T.eq(got.check, true)
        T.eq(got.slider, 4)
        T.eq(got.select, "b")
    end)

    T.test("a bound control shows the value and changes it, whoever changes it", function()
        local _, _, UI, env = setup()
        local s = UI.State{ name = "ann", volume = 30, fps = true, theme = "a" }
        local _, ctx = mount(UI, UI.VBox{
            UI.Input{ id = "in", bind = s.name },
            UI.Slider{ id = "sl", min = 0, max = 100, bind = s.volume },
            UI.Checkbox{ "x", id = "cb", bind = s.fps },
            UI.Select{ id = "dd", options = { "a", "b" }, bind = s.theme },
            UI.Label{ id = "lb", bind = s.name },
            UI.Progress{ id = "pg", bind = s.volume:Map(function(v) return v / 100 end) },
        })
        T.eq(ctx.ids.sl:GetValue(), 30)
        T.eq(ctx.ids.cb:GetChecked(), true)
        T.eq(ctx.ids.dd:GetValue(), "a")
        T.eq(ctx.ids.lb:GetText(), "ann")
        T.eq(ctx.ids["in"]:GetValue(), "ann")
        T.eq(ctx.ids.pg:GetValue(), 0.3)

        -- the player uses the controls
        ctx.ids.sl:SetValue(55)
        ctx.ids.cb:OnMousePressed(env.MOUSE_LEFT)
        ctx.ids.dd:SetValue("b")
        ctx.ids["in"]:Type("bob") -- as the game does it: OnTextChanged() with the panel only
        T.eq(s.volume:Get(), 55)
        T.eq(s.fps:Get(), false)
        T.eq(s.theme:Get(), "b")
        T.eq(s.name:Get(), "bob")
        T.eq(ctx.ids.lb:GetText(), "bob", "what shows the value follows")
        T.eq(ctx.ids.pg:GetValue(), 0.55)

        -- the code changes the values
        s.volume:Set(10)
        s.fps:Set(true)
        s.theme:Set("a")
        s.name:Set("cy")
        T.eq(ctx.ids.sl:GetValue(), 10)
        T.eq(ctx.ids.cb:GetChecked(), true)
        T.eq(ctx.ids.dd:GetValue(), "a")
        T.eq(ctx.ids["in"]:GetValue(), "cy")
    end)

    T.test("a choice bound to a value that is not one of its options shows nothing chosen, and does not break", function()
        local _, _, UI = setup()
        local s = UI.State{ pick = "hidden", level = "nope" }
        local _, ctx = mount(UI, UI.VBox{
            UI.Select{ id = "d", options = { "a", "b" }, bind = s.pick },
            UI.Radio{ id = "r", options = { "x", "y" }, bind = s.level },
        })
        T.eq(ctx.ids.d:GetValue(), nil)
        T.eq(ctx.ids.r:GetValue(), nil)
        s.pick:Set("b")
        T.eq(ctx.ids.d:GetValue(), "b")
        s.pick:Set("hidden-again")
        T.eq(ctx.ids.d:GetValue(), nil, "a value that goes away leaves nothing chosen")
        ctx.ids.d:SetValue("a")
        T.eq(s.pick:Get(), "a", "and choosing still works")
    end)

    T.test("changing a bound value from the code does not call the callback of the control", function()
        local _, _, UI = setup()
        local s = UI.State{ volume = 30 }
        local calls = 0
        mount(UI, UI.Slider{ min = 0, max = 100, bind = s.volume, on_change = function() calls = calls + 1 end })
        s.volume:Set(60)
        T.eq(calls, 0)
    end)

    T.test("a callback and a bind on the same control both run", function()
        local _, _, UI = setup()
        local s = UI.State{ volume = 30 }
        local seen
        local _, ctx = mount(UI, UI.Slider{ id = "s", min = 0, max = 100, bind = s.volume, on_change = function(v) seen = v end })
        ctx.ids.s:SetValue(70)
        T.eq(seen, 70)
        T.eq(s.volume:Get(), 70)
    end)

    T.test("typing in an input keeps the text change of the game, and gives the text to the callbacks", function()
        local _, _, UI = setup()
        local typed, submitted
        local _, ctx = mount(UI, UI.Input{ id = "in", on_change = function(text) typed = text end, on_submit = function(text) submitted = text end })
        local native = ctx.ids["in"].OnTextChanged
        ctx.ids["in"]:Type("abc")
        T.eq(typed, "abc")
        T.eq(ctx.ids["in"].OnTextChanged, native, "the method of the panel is still there")
        ctx.ids["in"]:OnEnter()
        T.eq(submitted, "abc")
    end)

    T.test("a property given a state value follows it", function()
        local _, _, UI = setup()
        local s = UI.State{ shown = true, text = "one" }
        local _, ctx = mount(UI, UI.VBox{
            UI.Label{ s.text, id = "l", visible = s.shown },
            UI.Button{ "x", id = "b", enabled = s.shown },
        })
        T.eq(ctx.ids.l:GetText(), "one")
        s.text:Set("two")
        s.shown:Set(false)
        T.eq(ctx.ids.l:GetText(), "two")
        T.falsy(ctx.ids.l:IsVisible())
        T.falsy(ctx.ids.b:IsEnabled())
    end)

    T.test("the layout of a container can follow a value", function()
        local _, _, UI = setup()
        local s = UI.State{ mode = "vertical" }
        local panel, ctx = mount(UI, UI.Box{ direction = s.mode, gap = 3, UI.Label{ "a", grow = s.mode:Map(function(m) return m == "horizontal" and 1 or 0 end), id = "l" } })
        T.eq(select(2, panel:GetLayout()).direction, "vertical")
        s.mode:Set("horizontal")
        T.eq(select(2, panel:GetLayout()).direction, "horizontal")
        T.eq(select(2, panel:GetLayout()).gap, 3)
        T.eq(ctx.ids.l:GetFlex(), 1)
        local grid = mount(UI, UI.Grid{ columns = 3, row_height = 24 })
        local name, opts = grid:GetLayout()
        T.eq(name, "grid")
        T.eq(opts.columns, 3)
        T.eq(opts.rowHeight, 24)
        local custom = mount(UI, UI.Box{ layout = { "grid", { columns = 5 } } })
        T.eq(select(2, custom:GetLayout()).columns, 5)
    end)

    T.test("a scroll holds its children in its content", function()
        local _, _, UI = setup()
        local scroll = mount(UI, UI.Scroll{ grow = 1, UI.Label{ "in" } })
        T.eq(#find(scroll:GetContent(), "Label"), 1)
        T.eq(scroll:GetFlex(), 1)
    end)

    T.test("a list is made again when asked", function()
        local _, _, UI = setup()
        local items = { "a", "b" }
        local panel = mount(UI, UI.List{ items = function()
            local nodes = {}
            for _, name in ipairs(items) do nodes[#nodes + 1] = UI.Label{ name } end
            return nodes
        end })
        T.eq(#find(panel, "Label"), 2)
        items = { "a", "b", "c" }
        panel:Refresh()
        T.eq(#find(panel, "Label"), 3, "the old ones are gone, the new ones are there")
    end)

    T.test("a list follows the values it watches", function()
        local _, _, UI = setup()
        local s = UI.State{ n = 1 }
        local panel = mount(UI, UI.List{ watch = { s.n }, items = function()
            local nodes = {}
            for i = 1, s.n:Get() do nodes[i] = UI.Label{ tostring(i) } end
            return nodes
        end })
        T.eq(#find(panel, "Label"), 1)
        s.n:Set(3)
        T.eq(#find(panel, "Label"), 3)
    end)

    T.test("on_mount gives the real panel", function()
        local _, _, UI = setup()
        local got
        mount(UI, UI.Button{ "x", on_mount = function(panel) got = panel end })
        T.eq(got.ComponentName, "Button")
    end)

    T.test("mistakes are said at once, in words", function()
        local _, _, UI = setup()
        T.raises(function() UI.VBox{ "text" } end, "does not take a text")
        T.raises(function() UI.Label{ "a", "b" } end, "one text only")
        T.raises(function() UI.Button{ UI.Label{ "x" } } end, "cannot have children")
        T.raises(function() mount(UI, UI.Label{ "x", nonsense = 1 }) end, "no property 'Nonsense'")
        T.raises(function() mount(UI, UI.Input{ bind = "plain" }) end, "needs a value of a State")
        T.raises(function() mount(UI, UI.Button{ "x", bind = UI.State{ a = 1 }.a }) end, "cannot be bound")
        T.raises(function() UI.Mount(42) end, "give an element")
        T.raises(function() UI.Declare("Nothing", { component = "Missing" }) end, "does not exist")
    end)

    T.test("tabs are declared with their pages, and the shown tab can be bound", function()
        local _, _, UI = setup()
        local s = UI.State{ tab = 2 }
        local tabs, ctx = mount(UI, UI.Tabs{ bind = s.tab,
            UI.Tab{ "General", id = "p1", gap = 4, UI.Label{ "one", id = "l1" } },
            UI.Tab{ title = "Keys", id = "p2", UI.Label{ "two", id = "l2" } },
        })
        T.eq(tabs:GetTabCount(), 2)
        T.eq(tabs:GetSelected(), 2)
        T.eq(tabs._tabs[1].title, "General")
        T.eq(tabs._tabs[2].title, "Keys")
        T.eq(ctx.ids.l1:GetParent(), tabs:GetPage(1))
        T.eq(select(2, tabs:GetPage(1):GetLayout()).gap, 4)
        T.truthy(ctx.ids.p2:IsVisible())
        tabs:SetSelected(1)
        T.eq(s.tab:Get(), 1)
        s.tab:Set(2)
        T.eq(tabs:GetSelected(), 2)
        T.raises(function() mount(UI, UI.Tab{ "x" }) end, "goes inside Tabs")
        T.raises(function() mount(UI, UI.Tabs{ UI.Label{ "x" } }) end, "holds Tab elements")
    end)

    T.test("a collapsible section holds its children in its content", function()
        local _, _, UI = setup()
        local box, ctx = mount(UI, UI.Collapsible{ "More", gap = 2, UI.Label{ "in", id = "l" } })
        T.eq(box:GetText(), "More")
        T.eq(ctx.ids.l:GetParent(), box:GetContent())
        T.eq(select(2, box:GetContent():GetLayout()).gap, 2)
    end)

    T.test("radio buttons and a table are bound to values, and the rows can follow a value", function()
        local _, _, UI = setup()
        local s = UI.State{ level = "easy", picked = 1, rows = { { id = 1, name = "A" } } }
        local _, ctx = mount(UI, UI.VBox{
            UI.Radio{ id = "r", options = { "easy", "hard" }, bind = s.level },
            UI.Table{ id = "t", columns = { { id = "name", title = "Name" } }, rows = s.rows, bind = s.picked },
        })
        T.eq(ctx.ids.r:GetValue(), "easy")
        ctx.ids.r:SetValue("hard")
        T.eq(s.level:Get(), "hard")
        s.level:Set("easy")
        T.eq(ctx.ids.r:GetValue(), "easy")
        T.eq(#ctx.ids.t:GetRows(), 1)
        s.rows:Set({ { id = 1, name = "A" }, { id = 2, name = "B" } })
        T.eq(#ctx.ids.t:GetRows(), 2, "the table follows the rows")
    end)

    T.test("a model and a slot of items are declared", function()
        local _, _, UI = setup()
        local got
        local _, ctx = mount(UI, UI.HBox{
            UI.Model{ id = "m", model = "models/props_c17/oildrum001.mdl", spin = 10, size = { 120, 120 } },
            UI.Slot{ id = "s", group = "bag", item = { id = "x", name = "X" }, on_change = function(item) got = item end },
        })
        T.eq(ctx.ids.m:GetModel(), "models/props_c17/oildrum001.mdl")
        T.eq(ctx.ids.m:GetSpin(), 10)
        T.eq(ctx.ids.s:GetItem().id, "x")
        T.eq(ctx.ids.s:GetGroup(), "bag")
        ctx.ids.s:SetItem(nil)
        T.eq(got, nil)
    end)

    T.test("a theme of its own can be given to a part of the tree, and followed from a value", function()
        local _, _, UI = setup()
        local s = UI.State{ styled = false }
        local _, ctx = mount(UI, UI.VBox{
            UI.VBox{ id = "inside", theme = s.styled:Map(function(on) return on and "terminal" or nil end), UI.Button{ "x", id = "b" } },
            UI.Button{ "y", id = "outside" },
        })
        local _, plain = ctx.ids.b:GetPreferredSize()
        T.eq(UI.Components.ThemeOf(ctx.ids.b), nil)
        s.styled:Set(true)
        T.eq(UI.Components.ThemeOf(ctx.ids.b), "terminal")
        T.eq(UI.Components.ThemeOf(ctx.ids.outside), nil, "the rest is not touched")
        s.styled:Set(false)
        T.eq(UI.Components.ThemeOf(ctx.ids.b), nil)
        T.eq(select(2, ctx.ids.b:GetPreferredSize()), plain)
    end)

    T.test("tone gives a button or a bar a role of the theme or a color of its own", function()
        local _, _, UI, env = setup()
        local _, ctx = mount(UI, UI.VBox{
            UI.Button{ "a", id = "b", tone = "danger" },
            UI.Progress{ id = "p", tone = env.Color(9, 8, 7) },
        })
        T.eq(ctx.ids.b:GetStyle(), "danger")
        T.eq(ctx.ids.p._color.g, 8)
    end)

    T.test("sounds are given with sound_click and the other events, or with sounds", function()
        local _, client, UI, env = setup()
        local _, ctx = mount(UI, UI.VBox{
            UI.Button{ "a", id = "a", sound_click = "buttons/button14.wav", sound_hover = false },
            UI.Button{ "b", id = "b", sounds = { click = "ambient/water/drip1.wav" } },
        })
        T.eq(ctx.ids.a:GetSounds().click, "buttons/button14.wav")
        T.eq(ctx.ids.a:GetSounds().hover, false)
        T.eq(ctx.ids.b:GetSounds().click, "ambient/water/drip1.wav")
        client.sounds = {}
        ctx.ids.a:OnCursorEntered()
        T.eq(#client.sounds, 0)
        T.raises(function() mount(UI, UI.Button{ "c", sound_clik = "x.wav" }) end, "unknown sound event")
    end)

    T.test("an area is given a look, a section a tone, and a list is made of lines", function()
        local _, _, UI, env = setup()
        local s = UI.State{ chosen = false }
        local panel, ctx = mount(UI, UI.VBox{ look = "inset", id = "box",
            UI.Collapsible{ "Citizens", tone = env.Color(0, 107, 0), id = "cat",
                UI.ListItem{ "Gun Dealer", detail = "0/2", tone = "accent", id = "a", bind = s.chosen },
                UI.ListItem{ "Hobo", id = "b" },
            },
        })
        T.eq(panel:GetLook(), "inset")
        T.eq(ctx.ids.cat:GetTone().g, 107)
        T.eq(ctx.ids.a:GetDetail(), "0/2")
        T.eq(ctx.ids.a:GetTone(), "accent")
        s.chosen:Set(true)
        T.truthy(ctx.ids.a:IsSelected(), "a line follows a value")
        ctx.ids.a:SetSelected(false)
        T.eq(s.chosen:Get(), false, "and sets it")
    end)

    T.test("a tooltip is given with the tooltip property", function()
        local _, _, UI = setup()
        local panel = mount(UI, UI.Button{ "x", tooltip = "Does something" })
        T.eq(panel:GetTooltip(), "Does something")
    end)

    T.test("a component of an addon is declared and used like the others", function()
        local _, _, UI = setup()
        UI.Components.Register("Gauge", { base = "Base",
            SetValue = function(self, v) self._v = v end, GetValue = function(self) return self._v end,
            SetText = function(self, t) self._t = t end })
        UI.Declare("Gauge", { bind = { prop = "Value" } })
        local s = UI.State{ hp = 0.5 }
        local panel = mount(UI, UI.Gauge{ bind = s.hp, text = "Health" })
        T.eq(panel:GetValue(), 0.5)
        s.hp:Set(0.9)
        T.eq(panel:GetValue(), 0.9)
    end)
end
