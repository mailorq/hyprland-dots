-- Все сочетания клавиш. После правки: hyprctl reload.
local mod = "SUPER"
local bin = "~/.local/bin/"

local function run(keys, command, opts)
    hl.bind(keys, hl.dsp.exec_cmd(command), opts or {})
end

-- Приложения и сеанс
run(mod .. " + Q", bin .. "fata-art link kitty; kitty")
run(mod .. " + Escape", "kitty btop")
run(mod .. " + F", bin .. "fata-menu")
run(mod .. " + V", bin .. "fata-clipboard")
run(mod .. " + SHIFT + V", "cliphist wipe && notify-send 'История буфера очищена'")
run(mod .. " + slash", bin .. "fata-keys")
run(mod .. " + N", "makoctl dismiss --all")
run(mod .. " + SHIFT + N", "makoctl restore")
run(mod .. " + L", "loginctl lock-session")
run(mod .. " + SHIFT + E", bin .. "fata-power")
run(mod .. " + W", bin .. "fata-wallpaper next")
run(mod .. " + B", "pkill -SIGUSR1 waybar")
run("Print", bin .. "fata-screenshot area")
run("SHIFT + Print", bin .. "fata-screenshot screen")

-- Окна
hl.bind(mod .. " + SHIFT + C", hl.dsp.window.close())
hl.bind(mod .. " + Space", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mod .. " + M", hl.dsp.window.fullscreen({ action = "toggle", mode = "fullscreen" }))
hl.bind(mod .. " + J", hl.dsp.layout("togglesplit"))
hl.bind(mod .. " + Tab", hl.dsp.focus({ last = true }))
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Стрелки: фокус, с Shift перемещение, с Ctrl размер.
for direction, step in pairs({ left = { -40, 0 }, right = { 40, 0 }, up = { 0, -40 }, down = { 0, 40 } }) do
    hl.bind(mod .. " + " .. direction, hl.dsp.focus({ direction = direction }))
    hl.bind(mod .. " + SHIFT + " .. direction, hl.dsp.window.move({ direction = direction }))
    hl.bind(mod .. " + CTRL + " .. direction,
        hl.dsp.window.resize({ x = step[1], y = step[2], relative = true }), { repeating = true })
end

-- Рабочие пространства 1-10 открываются на текущем мониторе.
for id = 1, 10 do
    local key = tostring(id % 10)
    hl.bind(mod .. " + " .. key, hl.dsp.focus({ workspace = id, on_current_monitor = true }))
    hl.bind(mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = id }))
end
hl.bind(mod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mod .. " + mouse_up", hl.dsp.focus({ workspace = "e-1" }))

-- Мониторы: запятая и точка.
hl.bind(mod .. " + comma", hl.dsp.focus({ monitor = "-1" }))
hl.bind(mod .. " + period", hl.dsp.focus({ monitor = "+1" }))
hl.bind(mod .. " + SHIFT + comma", hl.dsp.window.move({ monitor = "-1" }))
hl.bind(mod .. " + SHIFT + period", hl.dsp.window.move({ monitor = "+1" }))

-- Звук, яркость, медиа
local held = { locked = true, repeating = true }
run("XF86AudioRaiseVolume", bin .. "fata-osd volume up", held)
run("XF86AudioLowerVolume", bin .. "fata-osd volume down", held)
run("XF86AudioMute", bin .. "fata-osd volume mute", { locked = true })
run("XF86AudioMicMute", "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle", { locked = true })
run("XF86MonBrightnessUp", bin .. "fata-osd brightness up", held)
run("XF86MonBrightnessDown", bin .. "fata-osd brightness down", held)
run("XF86AudioPlay", "playerctl play-pause", { locked = true })
run("XF86AudioPause", "playerctl play-pause", { locked = true })
run("XF86AudioNext", "playerctl next", { locked = true })
run("XF86AudioPrev", "playerctl previous", { locked = true })
