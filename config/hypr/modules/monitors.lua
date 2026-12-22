-- Внешние экраны (QHD 27" и FHD 23"): родное разрешение без масштабирования.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })

-- Встроенная панель Legion 5 (2560x1600). Для панели 1920x1200 install.sh
-- записывает меньший масштаб в local.lua.
for _, output in ipairs({ "eDP-1", "eDP-2" }) do
    hl.monitor({ output = output, mode = "highrr", position = "auto", scale = 1.6 })
end

local function connected()
    local internal, external = nil, false
    for _, monitor in ipairs(hl.get_monitors()) do
        if monitor.name:match("^eDP") then
            internal = monitor.name
        else
            external = true
        end
    end
    return internal, external
end

-- Крышка закрыта при подключенном внешнем экране: гасим только встроенную
-- панель. Без внешнего экрана засыпанием управляет logind.
hl.bind("switch:on:Lid Switch", function()
    local internal, external = connected()
    if internal and external then
        hl.monitor({ output = internal, disabled = true })
    end
end, { locked = true })

hl.bind("switch:off:Lid Switch", hl.dsp.exec_cmd("hyprctl reload"), { locked = true })
