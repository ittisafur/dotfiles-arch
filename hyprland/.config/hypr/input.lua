-- Personal input overrides. Loaded after Omarchy's input.lua.
-- US layout only. Bengali phonetic typing is via OpenBangla (fcitx5),
-- not the XKB Probhat layout (which maps keys, not English phonetic).

hl.config({
  input = {
    kb_layout = "us",
    kb_options = "compose:caps",
    repeat_rate = 25,
    repeat_delay = 600,
    numlock_by_default = true,
    touchpad = {
      scroll_factor = 0.4,
    },
  },
})

-- App-specific touchpad scroll speeds.
o.window("(Alacritty|kitty|foot)", { scroll_touchpad = 1.5 })
o.window("com.mitchellh.ghostty", { scroll_touchpad = 0.2 })
