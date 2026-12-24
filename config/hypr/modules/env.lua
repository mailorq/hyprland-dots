hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")

hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")

-- Гибридная графика AMD + NVIDIA: рабочий стол рисует встроенная Radeon,
-- поэтому глобальных NVIDIA-переменных здесь нет. Отдельное приложение на
-- RTX запускается командой prime-run.

-- Интерфейс всегда на английском, какой бы язык ни выбрали в установщике.
hl.env("LANG", "en_US.UTF-8")
hl.env("LANGUAGE", "en_US")
