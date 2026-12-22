-- Мягкое размытие под полупрозрачными слоями.
for _, namespace in ipairs({ "waybar", "rofi", "notifications" }) do
    hl.layer_rule({
        name = "blur-" .. namespace,
        match = { namespace = "^" .. namespace .. "$" },
        blur = true,
        ignore_alpha = 0.2,
    })
end

hl.window_rule({
    name = "suppress-maximize",
    match = { class = ".*" },
    suppress_event = "maximize",
})

hl.window_rule({
    name = "xwayland-drag",
    match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
    no_focus = true,
})

hl.window_rule({
    name = "float-utilities",
    match = { class = "^(fata-float|org\\.pulseaudio\\.pavucontrol)$" },
    float = true,
    center = true,
    size = { 900, 600 },
})

hl.window_rule({
    name = "float-dialogs",
    match = { title = "^(Open File|Open Folder|Save File|Save As)$" },
    float = true,
    center = true,
})

hl.window_rule({
    name = "picture-in-picture",
    match = { title = "^Picture-in-Picture$" },
    float = true,
    pin = true,
})

hl.window_rule({
    name = "idle-inhibit-fullscreen",
    match = { class = ".*" },
    idle_inhibit = "fullscreen",
})

for id = 1, 10 do
    hl.workspace_rule({ workspace = tostring(id), persistent = true })
end
