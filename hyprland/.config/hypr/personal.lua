-- Personal Hyprland rules from ~/dotfiles/hyprland (Quattro lua, not hyprland.conf).

-- Mailspring: old autostart used movetoworkspacesilent 8.
o.window("[Mm]ailspring", { workspace = "8 silent" })

-- Time trackers (was apps/trackers.conf)
o.window("^(TopTracker|upwork|Upwork)$", { tag = "-default-opacity", opacity = "1 1" })

-- Design/document apps (was apps/opaque.conf). Omarchy already tags
-- Vivaldi-stable; this also covers vivaldi-<site> web-app classes.
o.window("[Vv]ivaldi.*", { tag = "-default-opacity", opacity = "1.0 override 1.0 override", no_blur = true })
o.window("^(org\\.inkscape\\.Inkscape|inkscape)$", { tag = "-default-opacity", opacity = "1.0 override 1.0 override", no_blur = true })
o.window("^(libreoffice.*|soffice)$", { tag = "-default-opacity", opacity = "1.0 override 1.0 override", no_blur = true })
