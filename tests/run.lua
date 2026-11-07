-- Test entry point. The runner sets OGP_ROOT (this addon) and OGP_CORE_ROOT (ogp_core, which provides
-- the fake Garry's Mod environment in tests/support/).

local root = assert(OGP_ROOT, "OGP_ROOT is not set")
local coreRoot = assert(OGP_CORE_ROOT, "OGP_CORE_ROOT is not set")
package.path = coreRoot .. "/tests/support/?.lua;" .. package.path

local T = require("framework")
local Mock = require("gmod_mock")

-- One folder per module under tests/, mirroring lua/ogp_ui/.
local suites = {
    "loader/test_loader",
    "theme/test_themes",
    "geometry/test_geometry",
    "layout/test_layout",
    "components/test_components",
    "components/test_keybinder",
    "components/test_widgets",
    "windows/test_windows",
    "overlays/test_overlays",
    "mouse/test_mouse",
    "declare/test_declare",
    "declare/test_surfaces",
}

for _, name in ipairs(suites) do
    print(name)
    dofile(root .. "/tests/" .. name .. ".lua")(T, Mock, root, coreRoot)
end

return T.run()
