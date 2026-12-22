-- Fata Morgana · Hyprland 0.57+
require("modules.env")
require("modules.monitors")
require("modules.input")
require("modules.appearance")
require("modules.rules")
require("modules.keybinds")
require("modules.autostart")

-- local.lua принадлежит конкретной машине и не хранится в git.
if package.searchpath("local", package.path) then
    require("local")
end
