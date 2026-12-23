-- hyprland.start срабатывает один раз: reload не плодит копии процессов.
hl.on("hyprland.start", function()
    for _, command in ipairs({
        "systemctl --user start hyprpolkitagent",
        "waybar",
        "mako",
        "hypridle",
        "~/.local/bin/fata-art sync",
        "~/.local/bin/fata-wallpaper random",
        "wl-paste --type text --watch cliphist store",
        "wl-paste --type image --watch cliphist store",
    }) do
        hl.exec_cmd(command)
    end
end)
