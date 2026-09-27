-- Personal monitors and workspace pins. Loaded after Omarchy's monitors.lua.

-- 27-inch Xiaomi (primary, physically left)
local xiaomi_27 = "desc:Xiaomi Corporation Redmi 27 NF"
-- Other Xiaomi (physically right)
local other = "desc:Xiaomi Corporation V24FAB-RA"

hl.monitor({ output = xiaomi_27, mode = "preferred", position = "0x0", scale = 1 })
hl.monitor({ output = other, mode = "preferred", position = "1920x0", scale = 1 })

-- Xiaomi 27: 1, 3, 4, 5, 6
for _, id in ipairs({ "1", "3", "4", "5", "6" }) do
  hl.workspace_rule({
    workspace = id,
    monitor = xiaomi_27,
    default = (id == "1"),
    persistent = true,
  })
end

-- Other monitor: 2, 7, 8, 9, 10
for _, id in ipairs({ "2", "7", "8", "9", "10" }) do
  hl.workspace_rule({
    workspace = id,
    monitor = other,
    default = (id == "2"),
    persistent = true,
  })
end
