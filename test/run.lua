-- Test entry point. The runner sets OGP_ROOT (this addon) and OGP_CORE_ROOT (ogp_core, which provides
-- the fake Garry's Mod environment in test/support/).

local root = assert(OGP_ROOT, "OGP_ROOT is not set")
local coreRoot = assert(OGP_CORE_ROOT, "OGP_CORE_ROOT is not set")
package.path = coreRoot .. "/test/support/?.lua;" .. package.path

local T = require("framework")
local Mock = require("gmod_mock")

-- One folder per module under test/, mirroring lua/ogp_ui/.
local suites = {
    "loader/test_loader",
    "theme/test_themes",
    "geometry/test_geometry",
    "layout/test_layout",
    "components/test_components",
    "components/test_keybinder",
    "components/test_widgets",
    "components/test_tooltips",
    "windows/test_windows",
    "widgets/test_widgets",
    "widgets/test_arrangements",
    "mouse/test_mouse",
    "declare/test_declare",
    "declare/test_surfaces",
    "declare/test_dialogs",
}

for _, name in ipairs(suites) do
    print(name)
    dofile(root .. "/test/" .. name .. ".lua")(T, Mock, root, coreRoot)
end

return T.run()
