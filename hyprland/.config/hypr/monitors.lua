-- Personal monitors and workspace pins. Loaded after Omarchy's monitors.lua.
-- Physical layout: HDMI (Redmi 27) left = display 1, DVI (V24) right = display 2.
-- Override Omarchy stock GDK_SCALE=2 — both panels are scale 1 (fixes Upwork Electron zoom).
hl.env("GDK_SCALE", "1")

local hdmi = "HDMI-A-1" -- Xiaomi Redmi 27 NF (primary)
local dvi = "DVI-D-1" -- Xiaomi V24FAB-RA (secondary)

hl.monitor({ output = hdmi, mode = "preferred", position = "0x0", scale = 1 })
hl.monitor({ output = dvi, mode = "preferred", position = "1920x0", scale = 1 })

-- HDMI / display 1: workspaces 1, 3, 4, 5, 6
for _, id in ipairs({ "1", "3", "4", "5", "6" }) do
  hl.workspace_rule({
    workspace = id,
    monitor = hdmi,
    default = (id == "1"),
    persistent = true,
  })
end

-- DVI / display 2: workspaces 2, 7, 8, 9, 10
for _, id in ipairs({ "2", "7", "8", "9", "10" }) do
  hl.workspace_rule({
    workspace = id,
    monitor = dvi,
    default = (id == "2"),
    persistent = true,
  })
end
