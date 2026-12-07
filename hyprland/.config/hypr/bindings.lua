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

-- Neovide (SUPER + SHIFT + N stays the terminal editor)
o.bind("SUPER + ALT + N", "Neovide", {
  launch = "neovide",
  focus = "^(neovide)$",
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

-- Freelance trackers (AUR binaries — TopTracker is Toptal's desktop tracker)
o.bind("SUPER + SHIFT + ALT + U", "Upwork", {
  launch = "upwork",
  focus = "[Uu]pwork",
})
o.bind("SUPER + SHIFT + ALT + T", "TopTracker", {
  launch = "toptracker",
  focus = "[Tt]op[Tt]racker",
})

-- Password managers (SUPER+SHIFT+/ stays Omarchy Passwords)
hl.unbind("SUPER + SHIFT + B") -- was: Browser
o.bind("SUPER + SHIFT + B", "Bitwarden", {
  launch = "bitwarden",
  focus = "[Bb]itwarden",
})
o.bind("SUPER + SHIFT + ALT + P", "1Password", {
  launch = "1password",
  focus = "1[Pp]assword",
})

-- Hermes Agent (desktop)
o.bind("SUPER + SHIFT + H", "Hermes", {
  launch = "hermes-desktop",
  focus = "[Hh]ermes",
})
-- Hermes TUI / CLI in foot
o.bind("SUPER + SHIFT + ALT + H", "Hermes CLI", { tui = "hermes", focus = true })

-- Smart paste into WSL tmux (wslp): text → paste-buffer; real image → Image:/path
-- Prefer this over Ctrl+V / SUPER+V in SSH agent TUIs (those often no-op).
o.bind("SUPER + ALT + V", "Paste clipboard to WSL", "~/.local/bin/wslp")

-- SUPER+/ was "Monitor scaling up" (easy to hit by accident → looks like zoom/resolution change).
-- Unbind Omarchy defaults; rebind scale + zoom reset to harder chords.
hl.unbind("SUPER + SLASH")
hl.unbind("SUPER + ALT + SLASH")
-- Safer replacements (harder to fat-finger)
o.bind("SUPER + CTRL + ALT + EQUAL", "Monitor scaling up", "omarchy-hyprland-monitor-scaling up")
o.bind("SUPER + CTRL + ALT + MINUS", "Monitor scaling down", "omarchy-hyprland-monitor-scaling down")
o.bind("SUPER + CTRL + ALT + 0", "Reset cursor zoom", function()
  hl.config({ cursor = { zoom_factor = 1 } })
end)
o.bind("SUPER + CTRL + ALT + R", "Reset monitor scale", "omarchy-hyprland-monitor-scaling 1")

-- Classic global workspaces (override Omarchy per-monitor Super+N blocks).
-- HDMI owns 1/3–6, DVI owns 2/7–10 — see hypr/monitors.lua pins.
for n = 1, 10 do
  local key = "code:" .. tostring(n + 9)
  o.rebind("SUPER + " .. key, "Switch to workspace " .. n, hl.dsp.focus({ workspace = tostring(n) }))
  o.rebind(
    "SUPER + SHIFT + " .. key,
    "Move window to workspace " .. n,
    hl.dsp.window.move({ workspace = tostring(n) })
  )
  o.rebind(
    "SUPER + SHIFT + ALT + " .. key,
    "Move window silently to workspace " .. n,
    hl.dsp.window.move({ workspace = tostring(n), follow = false })
  )
end
