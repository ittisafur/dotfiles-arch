-- Personal Super shortcuts for the Omarchy bootstrap stack.
-- Loaded after Omarchy defaults — unbind before replacing a stock binding.
-- Cheatsheet: Super+K (Omarchy keybindings menu)

-- ---------------------------------------------------------------------------
-- Terminal is foot via Omarchy default (SUPER + RETURN). Keep as-is.
-- Docker / lazydocker already bound: SUPER + SHIFT + D
-- ---------------------------------------------------------------------------

-- Mailspring (was: Hey Email webapp)
hl.unbind("SUPER + SHIFT + E")
o.bind("SUPER + SHIFT + E", "Mailspring", {
  launch = "mailspring --password-store=gnome-libsecret",
  focus = "[Mm]ailspring",
})

-- Beekeeper Studio
o.bind("SUPER + SHIFT + K", "Beekeeper", {
  launch = "beekeeper-studio",
  focus = "[Bb]eekeeper",
})

-- Lazygit (TUI in foot)
o.bind("SUPER + SHIFT + L", "Lazygit", { tui = "lazygit", focus = true })

-- Postman (was: Google Photos)
hl.unbind("SUPER + SHIFT + P")
o.bind("SUPER + SHIFT + P", "Postman", {
  launch = "postman",
  focus = "[Pp]ostman",
})

-- Slack native (was free with ALT; SHIFT+S stays Maps unless you want it)
o.bind("SUPER + SHIFT + ALT + S", "Slack", {
  launch = "slack",
  focus = "[Ss]lack",
})

-- Discord (Omarchy webapp launcher)
o.bind("SUPER + SHIFT + ALT + D", "Discord", {
  webapp = "https://discord.com/channels/@me",
  focus = true,
})

-- Trello
o.bind("SUPER + SHIFT + T", "Trello", {
  webapp = "https://trello.com",
  focus = true,
})

-- Cloudflare WARP toggle (bar script)
o.bind("SUPER + SHIFT + R", "WARP toggle", "~/.config/omarchy/bar/scripts/warp-toggle.sh")

-- Weather °C / °F
o.bind("SUPER + SHIFT + U", "Weather unit toggle", "weather-unit-toggle")

-- Bangla (OpenBangla) <-> English (US)
o.bind("SUPER + SHIFT + I", "Input: Bangla/English", "im-toggle")
