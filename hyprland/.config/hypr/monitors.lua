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

-- Omarchy's monitor-workspaces.lua remaps Super+N into per-monitor blocks and
-- reconciles on reload/plug. Re-assert classic global pins after every reconcile.
local pins = {
  ["1"] = hdmi,
  ["3"] = hdmi,
  ["4"] = hdmi,
  ["5"] = hdmi,
  ["6"] = hdmi,
  ["2"] = dvi,
  ["7"] = dvi,
  ["8"] = dvi,
  ["9"] = dvi,
  ["10"] = dvi,
}

local function pin_workspaces()
  for id, mon in pairs(pins) do
    hl.dispatch(hl.dsp.workspace.move({ workspace = id, monitor = mon }))
  end
end

if o.workspaces and type(o.workspaces.reconcile) == "function" then
  local original_reconcile = o.workspaces.reconcile
  o.workspaces.reconcile = function(...)
    original_reconcile(...)
    pin_workspaces()
  end
end

local function pin_soon()
  hl.timer(pin_workspaces, { type = "oneshot", timeout = 50 })
end

hl.on("hyprland.start", pin_soon)
hl.on("config.reloaded", pin_soon)
-- Apply once for the current session after this file loads.
pin_soon()
