return function(T, Mock, root, coreRoot)
    local function G()
        local world = Mock.NewWorld(coreRoot)
        world:AddAddon(root, "ogp_ui")
        local server = world:NewServer()
        server:Boot()
        return server.env.OGP.UI.Geometry
    end

    local SW, SH = 1000, 600
    local LIMITS = { minW = 100, minH = 60, maxW = 400, maxH = 300 }

    local function r(x, y, w, h) return { x = x, y = y, w = w, h = h } end

    local function same(a, b, msg)
        T.eq(a.x .. "," .. a.y .. "," .. a.w .. "," .. a.h, b.x .. "," .. b.y .. "," .. b.w .. "," .. b.h, msg)
    end

    T.test("sizes stay inside the limits and the screen", function()
        local Geometry = G()
        local w, h = Geometry.ClampSize(50, 500, LIMITS, SW, SH)
        T.eq(w, 100)
        T.eq(h, 300)
        w, h = Geometry.ClampSize(5000, 5000, nil, SW, SH)
        T.eq(w, SW)
        T.eq(h, SH)
        w, h = Geometry.ClampSize(5, 5, nil)
        T.eq(w, 5)
    end)

    T.test("a rect is kept on the screen", function()
        local Geometry = G()
        same(Geometry.ClampToScreen(r(-50, -20, 200, 100), SW, SH), r(0, 0, 200, 100))
        same(Geometry.ClampToScreen(r(950, 590, 200, 100), SW, SH), r(800, 500, 200, 100))
        same(Geometry.ClampToScreen(r(10, 10, 2000, 100), SW, SH), r(0, 10, SW, 100), "bigger than the screen is cut to it")
    end)

    T.test("moving keeps the rect on the screen", function()
        local Geometry = G()
        same(Geometry.Move(r(100, 100, 200, 100), 30, -20, SW, SH), r(130, 80, 200, 100))
        same(Geometry.Move(r(100, 100, 200, 100), 5000, 5000, SW, SH), r(800, 500, 200, 100))
        same(Geometry.Move(r(100, 100, 200, 100), -5000, -5000, SW, SH), r(0, 0, 200, 100))
    end)

    T.test("dragging the right and bottom edges", function()
        local Geometry = G()
        same(Geometry.Resize(r(100, 100, 200, 100), "e", 50, 0, LIMITS, SW, SH), r(100, 100, 250, 100))
        same(Geometry.Resize(r(100, 100, 200, 100), "s", 0, 40, LIMITS, SW, SH), r(100, 100, 200, 140))
        same(Geometry.Resize(r(100, 100, 200, 100), "se", 20, 30, LIMITS, SW, SH), r(100, 100, 220, 130))
    end)

    T.test("dragging the left and top edges moves the position and keeps the opposite side", function()
        local Geometry = G()
        same(Geometry.Resize(r(100, 100, 200, 100), "w", -50, 0, LIMITS, SW, SH), r(50, 100, 250, 100))
        same(Geometry.Resize(r(100, 100, 200, 100), "n", 0, -40, LIMITS, SW, SH), r(100, 60, 200, 140))
        same(Geometry.Resize(r(100, 100, 200, 100), "nw", -10, -10, LIMITS, SW, SH), r(90, 90, 210, 110))
    end)

    T.test("the minimum size stops the drag, with the far side staying put", function()
        local Geometry = G()
        same(Geometry.Resize(r(100, 100, 200, 100), "e", -500, 0, LIMITS, SW, SH), r(100, 100, 100, 100))
        same(Geometry.Resize(r(100, 100, 200, 100), "w", 500, 0, LIMITS, SW, SH), r(200, 100, 100, 100), "the right side is still at 300")
        same(Geometry.Resize(r(100, 100, 200, 100), "n", 0, 500, LIMITS, SW, SH), r(100, 140, 200, 60), "the bottom is still at 200")
    end)

    T.test("the maximum size stops the drag", function()
        local Geometry = G()
        same(Geometry.Resize(r(100, 100, 200, 100), "e", 900, 0, LIMITS, SW, SH), r(100, 100, 400, 100))
        same(Geometry.Resize(r(300, 100, 200, 100), "w", -900, 0, LIMITS, SW, SH), r(100, 100, 400, 100), "the right side is still at 500")
        same(Geometry.Resize(r(100, 100, 200, 100), "s", 0, 900, LIMITS, SW, SH), r(100, 100, 200, 300))
    end)

    T.test("a resize never goes off the screen", function()
        local Geometry = G()
        same(Geometry.Resize(r(800, 500, 100, 60), "se", 500, 500, { minW = 50, minH = 50 }, SW, SH), r(800, 500, 200, 100))
        same(Geometry.Resize(r(50, 50, 100, 60), "nw", -500, -500, { minW = 50, minH = 50 }, SW, SH), r(0, 0, 150, 110))
    end)

    T.test("a resize with no limits still keeps a size above zero", function()
        local Geometry = G()
        local rect = Geometry.Resize(r(100, 100, 200, 100), "e", -9999, 0, nil, SW, SH)
        T.eq(rect.w, 1)
    end)

    T.test("the edge under a point", function()
        local Geometry = G()
        T.eq(Geometry.EdgeAt(200, 100, 100, 50, 8), nil, "the middle")
        T.eq(Geometry.EdgeAt(200, 100, 100, 3, 8), "n")
        T.eq(Geometry.EdgeAt(200, 100, 100, 97, 8), "s")
        T.eq(Geometry.EdgeAt(200, 100, 3, 50, 8), "w")
        T.eq(Geometry.EdgeAt(200, 100, 197, 50, 8), "e")
        T.eq(Geometry.EdgeAt(200, 100, 3, 3, 8), "nw")
        T.eq(Geometry.EdgeAt(200, 100, 197, 3, 8), "ne")
        T.eq(Geometry.EdgeAt(200, 100, 3, 97, 8), "sw")
        T.eq(Geometry.EdgeAt(200, 100, 197, 97, 8), "se")
        T.eq(Geometry.EdgeAt(200, 100, -1, 50, 8), nil, "outside")
        T.eq(Geometry.EdgeAt(200, 100, 200, 50, 8), nil, "outside")
    end)

    T.test("fractions of the screen and back", function()
        local Geometry = G()
        local frac = Geometry.ToFractions(r(100, 60, 500, 300), SW, SH)
        T.eq(frac.x, 0.1)
        T.eq(frac.h, 0.5)
        same(Geometry.ToPixels(frac, SW, SH), r(100, 60, 500, 300))
        same(Geometry.ToPixels(frac, 2000, 1200), r(200, 120, 1000, 600), "another resolution keeps the proportions")
    end)

    T.test("copy makes an independent rect", function()
        local Geometry = G()
        local a = r(1, 2, 3, 4)
        local b = Geometry.Copy(a)
        b.x = 99
        T.eq(a.x, 1)
    end)
end
