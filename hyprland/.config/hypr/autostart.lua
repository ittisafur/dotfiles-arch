-- Extra autostart processes. Loaded after Omarchy's autostart.lua.

o.launch_on_start("mailspring --password-store=gnome-libsecret")

-- Wayland: do not inherit GTK_IM_MODULE (use text-input-v3; see fcitx Wayland Diagnose)
o.launch_on_start("env -u GTK_IM_MODULE fcitx5 -d")

-- Bidirectional clipboard with virt-manager (Spice). No-op on bare metal without a Spice channel.
o.launch_on_start("spice-vdagent")