local color = require("modules.palette")

hl.config({
    general = {
        gaps_in = 6,
        gaps_out = 12,
        border_size = 2,
        layout = "dwindle",
        resize_on_border = true,
        allow_tearing = false,
        col = {
            active_border = { colors = { color.moon, color.tide }, angle = 45 },
            inactive_border = color.stone,
        },
    },
    decoration = {
        rounding = 16,
        rounding_power = 2.4,
        active_opacity = 1.0,
        inactive_opacity = 1.0,
        shadow = { enabled = true, range = 12, render_power = 3, color = color.shadow },
        blur = {
            enabled = true,
            size = 8,
            passes = 3,
            noise = 0.06,
            contrast = 0.95,
            brightness = 0.85,
            vibrancy = 0.12,
            popups = true,
        },
    },
    animations = { enabled = true },
    dwindle = { preserve_split = true },
    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        force_default_wallpaper = 0,
        -- Виден, когда обоев нет.
        background_color = color.ink,
        mouse_move_enables_dpms = true,
        key_press_enables_dpms = true,
    },
    xwayland = { force_zero_scaling = true },
    ecosystem = { no_update_news = true, no_donation_nag = true },
})

-- Легкое плавное движение без отскока.
hl.curve("fm_settle", { type = "bezier", points = { { 0.16, 1.0 }, { 0.3, 1.0 } } })
hl.curve("fm_mist", { type = "bezier", points = { { 0.37, 0.0 }, { 0.63, 1.0 } } })

hl.animation({ leaf = "global", enabled = true, speed = 3.5, bezier = "fm_settle" })
hl.animation({ leaf = "windows", enabled = true, speed = 3.5, bezier = "fm_settle" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.5, bezier = "fm_settle", style = "popin 94%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 2.2, bezier = "fm_mist", style = "popin 94%" })
hl.animation({ leaf = "border", enabled = true, speed = 4, bezier = "fm_mist" })
hl.animation({ leaf = "fade", enabled = true, speed = 2.5, bezier = "fm_mist" })
hl.animation({ leaf = "layers", enabled = true, speed = 2.5, bezier = "fm_mist", style = "fade" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 4, bezier = "fm_settle", style = "slidefade 10%" })
