#!/usr/bin/env bash
# Установщик и скрипты на временном HOME; системные команды подменены заглушками.
# Запуск в Linux: bash tests/run.sh
set -u
source_repo=$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fails=0

ok() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fails=$((fails + 1)); }
check() { local name=$1; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }
refused() { ! "$@"; }

stubs=$work/stubs
log=$work/calls.log
mkdir -p "$stubs"
real_paru=$(command -v paru || true)
real_rofi=$(command -v rofi || true)
for name in sudo pacman paru systemctl hyprpaper hyprlock rofi slurp wl-copy cliphist notify-send loginctl hyprctl pkill Hyprland; do
    printf '#!/bin/sh\necho "%s $*" >>"%s"\n' "$name" "$log" >"$stubs/$name"
done
printf '#!/bin/sh\nexit 1\n' >"$stubs/pidof"
cat >"$stubs/grim" <<EOF
#!/bin/sh
echo "grim \$*" >>"$log"
for last; do :; done
: >"\$last"
EOF
cat >"$stubs/gsettings" <<'EOF'
#!/bin/sh
dir=$HOME/.gsettings-stub
case $1 in
    get) cat "$dir/$3" 2>/dev/null || echo "''" ;;
    set)
        # Без шины сеанса настоящий gsettings ничего не пишет и возвращает 0.
        [ -z "${NO_DBUS:-}" ] || exit 0
        mkdir -p "$dir"
        case $4 in \'*) printf '%s\n' "$4" ;; *) printf "'%s'\n" "$4" ;; esac >"$dir/$3"
        ;;
esac
EOF
# Обрывает установщик сразу после переноса нужного файла или не дает его перенести.
cat >"$stubs/mv" <<'EOF'
#!/bin/sh
if [ -n "${FAIL_MV:-}" ]; then
    case "$*" in *"$FAIL_MV"*) exit 1 ;; esac
fi
/bin/mv "$@"
status=$?
if [ -n "${KILL_AFTER_MV:-}" ]; then
    case "$*" in *"$KILL_AFTER_MV"*) kill -9 "$PPID" ;; esac
fi
exit $status
EOF
chmod +x "$stubs"/*
export PATH=$stubs:$PATH
unset XDG_CONFIG_HOME
export FATA_OS_RELEASE=$work/os-release
printf 'ID=cachyos\nID_LIKE=arch\n' >"$FATA_OS_RELEASE"

# fresh <имя>: чистый HOME с прежними конфигами и копия репозитория.
fresh() {
    case_dir=$work/$1
    repo=$case_dir/repo
    export HOME=$case_dir/home XDG_RUNTIME_DIR=$case_dir/run
    mkdir -p "$repo" "$HOME/.config/hypr" "$HOME/.config/kitty" "$HOME/.config/gtk-3.0" "$XDG_RUNTIME_DIR"
    cp -r "$source_repo/assets" "$source_repo/bin" "$source_repo/config" \
        "$source_repo/packages" "$source_repo/install.sh" "$source_repo/README.md" "$repo/"
    rm -f "$repo/config/hypr/local.lua"
    echo old-hypr >"$HOME/.config/hypr/hyprland.lua"
    echo old-kitty >"$HOME/.config/kitty/kitty.conf"
    echo old-gtk >"$HOME/.config/gtk-3.0/settings.ini"
}

setup() { timeout 120 bash "$repo/install.sh" --no-packages "$@" >"$case_dir/out.log" 2>&1; }
originals_back() {
    grep -qx old-hypr "$HOME/.config/hypr/hyprland.lua" &&
        grep -qx old-kitty "$HOME/.config/kitty/kitty.conf" &&
        grep -qx old-gtk "$HOME/.config/gtk-3.0/settings.ini" &&
        [[ ! -L $HOME/.config/hypr && ! -L $HOME/.config/kitty && ! -L $HOME/.config/gtk-3.0/settings.ini ]]
}
snapshot() { (cd "$HOME" && { find . -printf '%y %p %l\n' && find . -type f -exec md5sum {} +; } | sort); }
backup_count() { find "$HOME/.local/state/fata-morgana/backups" -mindepth 1 -maxdepth 1 -type d | wc -l; }
data=.local/share/fata-morgana

for script in "$source_repo"/install.sh "$source_repo"/bin/*; do
    case $(head -n 1 "$script") in
        *bash*) check "синтаксис ${script##*/}" bash -n "$script" ;;
        *) check "синтаксис ${script##*/}" sh -n "$script" ;;
    esac
done

# Все, что видно пользователю, на английском; комментарии не в счет.
check "в интерфейсе нет кириллицы" bash -c '! grep -rhvE "^[[:space:]]*(#|--|/\*)" "$0/bin" "$0/config" "$0/install.sh" | LC_ALL=C grep -q $'\''[\xd0\xd1]'\''' "$source_repo"

# Ошибка в теме молча ломает лаунчер и меню, а заглушка rofi ее не видит.
if [[ -n $real_rofi ]]; then
    for theme in config theme list power; do
        check "rofi разбирает тему $theme" env HOME="$work" XDG_CONFIG_HOME="$source_repo/config" \
            bash -c 'cd "$1" && "$0" -rasi-validate "$2.rasi"' "$real_rofi" "$source_repo/config/rofi" "$theme"
    done
fi

fresh basic
printf 'ID=ubuntu\nID_LIKE=debian\n' >"$case_dir/foreign"
check "чужая система отклоняется" refused env FATA_OS_RELEASE="$case_dir/foreign" bash "$repo/install.sh" --dry-run

before=$(snapshot)
setup --dry-run
check "dry-run завершается успешно" test $? = 0
check "dry-run ничего не меняет" test "$before" = "$(snapshot)"

: >"$log"
timeout 120 bash "$repo/install.sh" --optional >"$case_dir/out.log" 2>&1
check "установка проходит" test $? = 0
check "пакеты идут через paru" grep -q '^paru -S --needed hyprland .*nvidia-prime' "$log"
# Ветка pacman проверяется там, где настоящего paru нет.
if [[ -z $real_paru ]]; then
    mv "$stubs/paru" "$work/paru"
    : >"$log"
    timeout 120 bash "$repo/install.sh" --optional >"$case_dir/out.log" 2>&1
    check "без paru пакеты идут через pacman" grep -q '^sudo pacman -S --needed hyprland .*nvidia-prime' "$log"
    mv "$work/paru" "$stubs/paru"
fi
check "hypr стал относительной ссылкой" bash -c '[[ -L $HOME/.config/hypr && $(readlink "$HOME/.config/hypr") != /* ]]'
check "нет битых ссылок" test -z "$(find "$HOME" -xtype l)"
check "прежний файл в бэкапе" grep -rqx old-hypr "$HOME/.local/state/fata-morgana/backups"
check "btop.conf и qt6ct.conf созданы" test -f "$HOME/.config/btop/btop.conf" -a -f "$HOME/.config/qt6ct/qt6ct.conf"
for place in fetch lock menu power; do
    check "арт для $place читается" test -s "$HOME/$data/current/$place.jpg"
done
first=$(backup_count)
sleep 1
setup
check "повторный запуск не плодит бэкапы" test "$first" = "$(backup_count)"

art=$HOME/.local/bin/fata-art
pool=$(find "$repo/assets/art/fata-morgana" -name '*.jpg' | wc -l)
seen=$(for _ in $(seq 300); do "$art" pick; done | sort -u | wc -l)
check "в ротации все арты ($pool)" test "$pool" = "$seen"

wall=$HOME/.local/bin/fata-wallpaper
"$wall" random
first_wall=$(cat "$HOME/.local/state/fata-morgana/wallpaper")
check "hyprpaper получает конфиг" grep -q "path = $first_wall" "$XDG_RUNTIME_DIR/fata-hyprpaper.conf"
"$wall" next
check "next меняет обои" test "$first_wall" != "$(cat "$HOME/.local/state/fata-morgana/wallpaper")"
cp "$repo/assets/art/fata-morgana/"*008* "$HOME/Pictures/Wallpapers/fata-morgana/zz.jpg"
walls=$(find "$HOME/Pictures/Wallpapers/fata-morgana/" -name '*.jpg' | wc -l)
seen=$(for _ in $(seq $((walls * 2))); do "$wall" next && cat "$HOME/.local/state/fata-morgana/wallpaper"; done)
check "next идет по кругу" test "$(printf '%s\n' "$seen" | sed -n "1,${walls}p")" = "$(printf '%s\n' "$seen" | sed -n "$((walls + 1)),$((walls * 2))p")"
check "next обходит все обои" test "$(printf '%s\n' "$seen" | sort -u | wc -l)" = "$walls"
rm "$HOME/Pictures/Wallpapers/fata-morgana/zz.jpg"
mv "$HOME/Pictures/Wallpapers/fata-morgana" "$case_dir/walls"
: >"$log"
check "без обоев скрипт завершается чисто" "$wall" random
check "без обоев hyprpaper не стартует" refused grep -q '^hyprpaper' "$log"
mv "$case_dir/walls" "$HOME/Pictures/Wallpapers/fata-morgana"

"$HOME/.local/bin/fata-lock"
check "fata-lock запускает hyprlock" grep -q '^hyprlock' "$log"
check "фон блокировки выбран из обоев" test -s "$HOME/$data/current/lock-bg.jpg"
mv "$HOME/Pictures/Wallpapers/fata-morgana" "$case_dir/walls"
mkdir "$HOME/Pictures/Wallpapers/fata-morgana"
cp "$repo/assets/art/fata-morgana/"*.jpg "$HOME/Pictures/Wallpapers/fata-morgana/"
for image in "$HOME/Pictures/Wallpapers/fata-morgana/"*.jpg; do mv "$image" "${image%.jpg}.png"; done
"$HOME/.local/bin/fata-lock"
check "фон блокировки берет и png" test -s "$HOME/$data/current/lock-bg.jpg"
rm -r "$HOME/Pictures/Wallpapers/fata-morgana"
mv "$case_dir/walls" "$HOME/Pictures/Wallpapers/fata-morgana"
"$HOME/.local/bin/fata-menu"
check "fata-menu открывает rofi" grep -q '^rofi -show drun' "$log"

"$HOME/.local/bin/fata-screenshot" screen
"$HOME/.local/bin/fata-screenshot" screen
check "два снимка подряд не затирают друг друга" test "$(find "$HOME/Pictures/Screenshots" -type f | wc -l)" = 2

# Ответ меню выключения задается переменной, отсутствие юнита UWSM ее же.
printf '#!/bin/sh\ncat >/dev/null\nprintf "%%s\\n" "$CHOICE"\n' >"$case_dir/rofi"
printf '#!/bin/sh\necho "uwsm $*" >>"%s"\n' "$log" >"$case_dir/uwsm"
printf '#!/bin/sh\necho "systemctl $*" >>"%s"\ncase "$*" in *is-active*) exit "${NO_UWSM:-0}" ;; esac\n' "$log" >"$case_dir/systemctl"
chmod +x "$case_dir/rofi" "$case_dir/uwsm" "$case_dir/systemctl"
power() { PATH=$case_dir:$PATH "$HOME/.local/bin/fata-power"; }
: >"$log"
CHOICE='Log out' power
check "выход из сеанса UWSM идет через uwsm stop" grep -q '^uwsm stop' "$log"
: >"$log"
CHOICE='Log out' NO_UWSM=3 power
check "выход без UWSM идет через Hyprland" grep -q '^hyprctl dispatch hl.dsp.exit()' "$log"
while IFS='|' read -r choice expected; do
    : >"$log"
    CHOICE=$choice power
    check "пункт $choice вызывает $expected" grep -qx "$expected" "$log"
done <<'EOF'
Lock|loginctl lock-session
Sleep|systemctl suspend
Restart|systemctl reboot
Shut down|systemctl poweroff
EOF
rm "$case_dir/systemctl" "$case_dir/uwsm"

printf '#!/bin/sh\nexit 0\n' >"$case_dir/pidof"
chmod +x "$case_dir/pidof"
: >"$log"
PATH=$case_dir:$PATH "$HOME/.local/bin/fata-lock"
check "второй hyprlock не запускается" refused grep -q '^hyprlock' "$log"
rm "$case_dir/pidof"
mv "$HOME/.local/bin/fata-art" "$case_dir/fata-art"
: >"$log"
"$HOME/.local/bin/fata-lock" 2>/dev/null
check "сбой артов не мешает заблокировать" grep -q '^hyprlock' "$log"
mv "$case_dir/fata-art" "$HOME/.local/bin/fata-art"
check "сон ждет блокировку" grep -qx '    inhibit_sleep = 3' "$repo/config/hypr/hypridle.conf"

osd=$HOME/.local/bin/fata-osd
cat >"$case_dir/wpctl" <<EOF
#!/bin/sh
echo "wpctl \$*" >>"$log"
[ "\$1" != get-volume ] || echo "\${VOLUME:-Volume: 0.45}"
EOF
cat >"$case_dir/brightnessctl" <<EOF
#!/bin/sh
echo "brightnessctl \$*" >>"$log"
case "\$*" in *-m*) echo amdgpu_bl1,backlight,120,47%,255 ;; esac
EOF
chmod +x "$case_dir/wpctl" "$case_dir/brightnessctl"
: >"$log"
PATH=$case_dir:$PATH "$osd" volume up
check "osd громкости меняет и показывает" grep -q 'wpctl set-volume -l 1 .* 5%+' "$log"
check "osd громкости показывает уровень" grep -q '^notify-send .* Volume .*45%$' "$log"
check "osd рисует шкалу по уровню" grep -qF '">━━━━━━━━━</span><span' "$log"
: >"$log"
VOLUME='Volume: 0.30 [MUTED]' PATH=$case_dir:$PATH "$osd" volume mute
check "osd сообщает о выключенном звуке" grep -q '^notify-send .* Muted .*30%$' "$log"
: >"$log"
PATH=$case_dir:$PATH "$osd" brightness down
check "osd яркости" grep -q '^notify-send .* Brightness .*47%$' "$log"
check "osd без аргументов отклоняется" refused "$osd"
check "osd называет себя" grep -q '^notify-send -a fata-osd ' "$log"
check "полоса osd не попадает в историю" \
    test "$(grep -A1 -x '\[app-name=fata-osd\]' "$repo/config/mako/config" | tail -n 1)" = history=0

printf '#!/bin/sh\ncat >"%s"\n' "$case_dir/keys.txt" >"$case_dir/rofi"
chmod +x "$case_dir/rofi"
PATH=$case_dir:$PATH "$HOME/.local/bin/fata-keys"
check "шпаргалка показывает список клавиш" grep -q '^Super + Q  *Terminal' "$case_dir/keys.txt"
check "в шпаргалке столько строк, сколько в таблице README" \
    test "$(wc -l <"$case_dir/keys.txt")" = "$(sed -n '/^## Клавиши/,/^## Арты/p' "$repo/README.md" | grep -c '^| [^С]')"
for bound in V "SHIFT + V" slash N "SHIFT + N"; do
    check "сочетание Super + $bound объявлено" grep -qF "\" + $bound\"" "$repo/config/hypr/modules/keybinds.lua"
done
for action in 'fata-osd volume up' 'fata-osd volume down' 'fata-osd volume mute' \
    'fata-osd brightness up' 'fata-osd brightness down' fata-power fata-clipboard fata-keys; do
    check "клавиша для $action объявлена" grep -qF "$action" "$repo/config/hypr/modules/keybinds.lua"
done

printf '\377\330\377\340\000\020JFIF\000\001\001\000\000\001\000\001\000\000\377\300\000\021\010\002\130\001\220\003\001\042\000\002\021\001\003\021\001\377\331' >"$case_dir/narrow.jpg"
mv "$repo/assets/art/fata-morgana" "$case_dir/pool"
mkdir "$repo/assets/art/fata-morgana"
cp "$case_dir/narrow.jpg" "$repo/assets/art/fata-morgana/"
"$art" sync
check "арт 2:3 идет на блокировку" test -e "$HOME/$data/current/lock.jpg"
check "арт 2:3 не идет в лаунчер" test ! -e "$HOME/$data/current/menu.jpg"
check "арт 2:3 не идет в меню выключения" test ! -e "$HOME/$data/current/power.jpg"
printf '\377\330\377\340\000\020JFIF\000\001\001\000\000\001\000\001\000\000\377\300\000\021\010\002\130\002\130\003\001\042\000\002\021\001\003\021\001\377\331' >"$repo/assets/art/fata-morgana/square.jpg"
seen=$(for _ in $(seq 20); do "$art" link fetch && readlink "$HOME/$data/current/fetch.jpg"; done | sort -u)
check "квадратный арт не идет в fastfetch, пока есть узкий" test "$(basename "$seen")" = narrow.jpg
rm "$repo/assets/art/fata-morgana/square.jpg"
printf '\377\330\377\340\000\020JFIF\000\001\001\000\000\001\000\001\000\000\377\300\000\021\010\001\220\002\130\003\001\042\000\002\021\001\003\021\001\377\331' >"$repo/assets/art/fata-morgana/narrow.jpg"
"$art" sync
check "широкий арт не идет на блокировку" test ! -e "$HOME/$data/current/lock.jpg"
check "широкий арт идет в fastfetch" test -e "$HOME/$data/current/fetch.jpg"
: >"$repo/assets/art/fata-morgana/narrow.jpg"
"$art" sync
check "поврежденный арт не идет на блокировку" test ! -e "$HOME/$data/current/lock.jpg"
rm -r "$repo/assets/art/fata-morgana"
mv "$case_dir/pool" "$repo/assets/art/fata-morgana"
"$art" sync

# Отмена в истории буфера не должна трогать буфер.
printf '#!/bin/sh\nexit 1\n' >"$case_dir/rofi"
chmod +x "$case_dir/rofi"
: >"$log"
PATH=$case_dir:$PATH "$HOME/.local/bin/fata-clipboard"
check "отмена не очищает буфер" test $? = 0 -a -z "$(grep '^wl-copy' "$log")"
printf '#!/bin/sh\nprintf "7\\tзапись\\n"\n' >"$case_dir/rofi"
PATH=$case_dir:$PATH "$HOME/.local/bin/fata-clipboard"
check "выбранная запись уходит в буфер" grep -q '^wl-copy' "$log"
printf '#!/bin/sh\necho "rofi $*" >>"%s"\n' "$log" >"$case_dir/rofi"
PATH=$case_dir:$PATH "$HOME/.local/bin/fata-clipboard"
check "набранный текст не заменяет запись" grep -q '^rofi .*-no-custom' "$log"

mv "$repo/assets/art/fata-morgana" "$case_dir/arts"
mkdir "$repo/assets/art/fata-morgana"
"$art" sync
cp "$case_dir/arts"/*.jpg "$repo/assets/art/fata-morgana/"
check "в kitty нет картинки поверх текста" refused grep -rq window_logo "$repo/config/kitty" "$repo/bin"

timeout 120 bash "$repo/install.sh" --restore >"$case_dir/out.log" 2>&1
check "restore завершается успешно" test $? = 0
check "restore возвращает прежние конфиги" originals_back
check "ссылок на репозиторий не осталось" test -z "$(find "$HOME" -type l -lname '*repo/*' -not -path "*/$data/current/*")"
check "созданный btop.conf убран" test ! -e "$HOME/.config/btop/btop.conf"

fresh moved
setup
mv "$repo" "$case_dir/elsewhere"
repo=$case_dir/elsewhere
setup --restore
check "restore после переноса репозитория" originals_back

fresh moved-again
setup
mv "$repo" "$case_dir/elsewhere"
repo=$case_dir/elsewhere
sleep 1
setup
check "свои старые ссылки не попали в бэкап" \
    test -z "$(find "$HOME/.local/state/fata-morgana/backups" -type l)"
setup --restore
check "restore после переноса и переустановки" originals_back

fresh clone
setup
cp -r "$repo" "$case_dir/clone"
repo=$case_dir/clone
sleep 1
setup
setup --restore
check "restore после установки из второго клона" originals_back

fresh interrupted
{ KILL_AFTER_MV=/.config/hypr setup; } 2>/dev/null
status=$?
unset KILL_AFTER_MV
check "обрыв действительно случился" test "$status" = 137
setup --restore
check "restore после обрыва установки" grep -qx old-hypr "$HOME/.config/hypr/hyprland.lua"

fresh settings
gsettings set org.gnome.desktop.interface gtk-theme MyTheme
gsettings set org.gnome.desktop.interface color-scheme prefer-dark
setup
setup
setup --restore
check "restore возвращает тему GTK" test "$(gsettings get org.gnome.desktop.interface gtk-theme)" = "'MyTheme'"
check "restore возвращает схему цветов" test "$(gsettings get org.gnome.desktop.interface color-scheme)" = "'prefer-dark'"

fresh inside
mkdir -p "$HOME/.local"
ln -s "$repo/bin" "$HOME/.local/bin"
check "цель внутри репозитория отклоняется" refused setup
check "файлы репозитория целы" test -f "$repo/bin/fata-art" -a ! -L "$repo/bin/fata-art"
check "при отказе конфиги не тронуты" grep -qx old-hypr "$HOME/.config/hypr/hyprland.lua"

fresh noparent
setup
rm -rf "$HOME/.config/gtk-3.0"
setup --restore
check "restore переживает удаленный каталог" originals_back

fresh dangling
mkdir -p "$HOME/.config/btop"
ln -s /nonexistent/btop.conf "$HOME/.config/btop/btop.conf"
setup
check "битая ссылка btop.conf не срывает установку" test $? = 0
check "установка дошла до конца" test -s "$HOME/$data/current/menu.jpg"

fresh reinstall
setup
rm "$HOME/.config/gtk-3.0/settings.ini"
echo later-gtk >"$HOME/.config/gtk-3.0/settings.ini"
sleep 1
setup
setup --restore
check "restore возвращает конфиг до первой установки" originals_back
check "поздняя версия осталась в бэкапе" grep -rqx later-gtk "$HOME/.local/state/fata-morgana/backups"

fresh preview
setup
before=$(snapshot)
setup --restore --dry-run
check "restore --dry-run ничего не меняет" test "$before" = "$(snapshot)"
check "restore --dry-run показывает возврат" grep -q '+ mv ' "$case_dir/out.log"
check "restore --dry-run не говорит о выполненном" refused grep -q 'are restored' "$case_dir/out.log"

fresh pkgfail
printf '#!/bin/sh\nexit 1\n' >"$case_dir/paru"
chmod +x "$case_dir/paru"
check "сбой пакетов останавливает установку" \
    refused env PATH="$case_dir:$PATH" timeout 120 bash "$repo/install.sh"
check "после сбоя пакетов конфиги не тронуты" originals_back

fresh edited
setup
echo mine >"$HOME/.config/btop/btop.conf"
setup --restore
check "измененный btop.conf остается" grep -qx mine "$HOME/.config/btop/btop.conf"

# Занятая цель: откат неполный, повтор после освобождения доводит его до конца.
fresh occupied
setup
rm "$HOME/.config/kitty"
mkdir "$HOME/.config/kitty"
echo new-kitty >"$HOME/.config/kitty/kitty.conf"
check "занятая цель дает ненулевой код" refused setup --restore
check "файл в занятой цели цел" grep -qx new-kitty "$HOME/.config/kitty/kitty.conf"
rm -r "$HOME/.config/kitty"
setup --restore
check "повторный откат возвращает пропущенное" originals_back

fresh cycle
gsettings set org.gnome.desktop.interface gtk-theme First
setup
rm "$HOME/.config/kitty"
mkdir "$HOME/.config/kitty"
echo mid-kitty >"$HOME/.config/kitty/kitty.conf"
setup
setup --restore
check "первый цикл возвращает первое" originals_back
check "повторный откат без новой установки не ошибка" setup --restore
echo second-kitty >"$HOME/.config/kitty/kitty.conf"
gsettings set org.gnome.desktop.interface gtk-theme Second
setup
setup --restore
check "второй цикл возвращает свои файлы" grep -qx second-kitty "$HOME/.config/kitty/kitty.conf"
check "второй цикл возвращает свою тему" test "$(gsettings get org.gnome.desktop.interface gtk-theme)" = "'Second'"
check "копии первого цикла не удалены" grep -rqx mid-kitty "$HOME/.local/state/fata-morgana/backups"

fresh settings-twice
gsettings set org.gnome.desktop.interface gtk-theme First
setup
gsettings set org.gnome.desktop.interface gtk-theme Middle
sleep 1
setup
setup --restore
check "из двух прежних тем возвращается первая" test "$(gsettings get org.gnome.desktop.interface gtk-theme)" = "'First'"

fresh nodbus
gsettings set org.gnome.desktop.interface gtk-theme Mine
NO_DBUS=1 setup
check "без шины установка предупреждает о теме" grep -q 'could not set gtk-theme' "$case_dir/out.log"
setup
check "без шины откат не говорит об успехе" refused env NO_DBUS=1 timeout 120 bash "$repo/install.sh" --no-packages --restore
setup --restore
check "с шиной тема возвращается" test "$(gsettings get org.gnome.desktop.interface gtk-theme)" = "'Mine'"

# Репозиторий внутри каталога, который установщик заменяет.
for place in hypr kitty/dots; do
    fresh "self-${place%/*}"
    rm -rf "$HOME/.config/${place:?}"
    mv "$repo" "$HOME/.config/$place"
    repo=$HOME/.config/$place
    check "репозиторий в ~/.config/$place: dry-run отказывает" refused setup --dry-run
    # Без отказа установщик зациклится на ссылке в себя, поэтому предел памяти.
    (ulimit -v 500000 && timeout 20 bash "$repo/install.sh" --no-packages) >"$case_dir/out.log" 2>&1
    check "репозиторий в ~/.config/$place остается на месте" \
        test -f "$repo/install.sh" -a ! -L "$repo" -a ! -L "$HOME/.config/${place%/*}"
done

fresh relative
(cd "$case_dir" && XDG_CONFIG_HOME=rel setup)
check "относительный XDG_CONFIG_HOME не используется" test -L "$HOME/.config/hypr" -a ! -e "$case_dir/rel"

# Занята цель, копия которой есть только во втором бэкапе.
fresh partial
gsettings set org.gnome.desktop.interface gtk-theme First
setup
rm "$HOME/.config/waybar" "$HOME/.config/kitty"
mkdir "$HOME/.config/waybar" "$HOME/.config/kitty"
echo mid-kitty >"$HOME/.config/kitty/kitty.conf"
gsettings set org.gnome.desktop.interface gtk-theme Middle
setup
rm "$HOME/.config/waybar"
mkdir "$HOME/.config/waybar"
check "откат с занятой целью неполный" refused setup --restore
rm -r "$HOME/.config/waybar"
check "повтор после освобождения цели проходит" setup --restore
check "повтор возвращает исходные файлы, а не промежуточные" originals_back
check "повтор оставляет первую тему" test "$(gsettings get org.gnome.desktop.interface gtk-theme)" = "'First'"

# После неполного отката поставили заново: исходное все равно возвращается целиком.
fresh partial-reinstall
gsettings set org.gnome.desktop.interface gtk-theme First
setup
rm "$HOME/.config/kitty"
mkdir "$HOME/.config/kitty"
echo new-kitty >"$HOME/.config/kitty/kitty.conf"
check "откат с занятой kitty неполный" refused setup --restore
setup
setup --restore
check "переустановка поверх неполного отката возвращает все" originals_back
check "и первую тему" test "$(gsettings get org.gnome.desktop.interface gtk-theme)" = "'First'"
check "занимавший цель файл остался в бэкапе" grep -rqx new-kitty "$HOME/.local/state/fata-morgana/backups"

fresh chosen
gsettings set org.gnome.desktop.interface gtk-theme First
setup
rm "$HOME/.config/kitty"
mkdir "$HOME/.config/kitty"
setup --restore
gsettings set org.gnome.desktop.interface gtk-theme Chosen
rm -r "$HOME/.config/kitty"
setup --restore
check "повтор не меняет уже возвращенную тему" test "$(gsettings get org.gnome.desktop.interface gtk-theme)" = "'Chosen'"

fresh restore-killed
setup
rm "$HOME/.config/kitty"
mkdir "$HOME/.config/kitty"
echo mid-kitty >"$HOME/.config/kitty/kitty.conf"
setup
{ KILL_AFTER_MV=/.config/kitty setup --restore; } 2>/dev/null
status=$?
unset KILL_AFTER_MV
check "обрыв отката действительно случился" test "$status" = 137
check "повтор после обрыва отката проходит" setup --restore
check "после обрыва отката исходное на месте" originals_back
setup
setup --restore
check "следующий цикл после обрыва чистый" originals_back

fresh restore-mvfail
setup
rm "$HOME/.config/kitty"
mkdir "$HOME/.config/kitty"
echo mid-kitty >"$HOME/.config/kitty/kitty.conf"
setup
first=$(find "$HOME/.local/state/fata-morgana/backups" -mindepth 1 -maxdepth 1 -type d | sort | head -n 1)
FAIL_MV=$first setup --restore
check "сбой переноса дает ненулевой код" test $? = 1
check "промежуточный файл не выдается за исходный" test ! -e "$HOME/.config/kitty"
setup --restore
check "повтор после сбоя переноса возвращает исходное" originals_back

fresh nogsettings
gsettings set org.gnome.desktop.interface gtk-theme Mine
setup
mkdir "$case_dir/tools"
ln -s "$stubs"/* /usr/bin/* "$case_dir/tools/" 2>/dev/null
rm "$case_dir/tools/gsettings"
check "без gsettings откат не говорит об успехе" \
    refused env PATH="$case_dir/tools" timeout 120 bash "$repo/install.sh" --no-packages --restore
setup --restore
check "с gsettings тема возвращается" test "$(gsettings get org.gnome.desktop.interface gtk-theme)" = "'Mine'"

fresh clock
setup
rm "$HOME/.config/kitty"
mkdir "$HOME/.config/kitty"
echo mid-kitty >"$HOME/.config/kitty/kitty.conf"
printf '#!/bin/sh\necho 19990101-000000\n' >"$case_dir/date"
chmod +x "$case_dir/date"
PATH=$case_dir:$PATH setup
setup --restore
check "переведенные назад часы не меняют порядок бэкапов" originals_back

fresh linked-state
setup
mv "$HOME/.local/state/fata-morgana/backups" "$case_dir/store"
ln -s "$case_dir/store" "$HOME/.local/state/fata-morgana/backups"
setup --restore
check "каталог бэкапов может быть ссылкой" originals_back

fresh linked-config
mv "$HOME/.config" "$HOME/dotconfig"
ln -s dotconfig "$HOME/.config"
rm -r "$HOME/dotconfig/hypr"
mv "$repo" "$HOME/dotconfig/hypr"
repo=$HOME/dotconfig/hypr
check "репозиторий под ~/.config-ссылкой отклоняется" refused setup --dry-run
check "restore не принимает каталог" refused setup --restore /tmp

# Бэкапы прежних установщиков: имя по дате, свой формат манифеста.
fresh foreign
other=$HOME/.local/state/fata-morgana/backups
mkdir -p "$other/20250101T000000Z-1" "$other/20250101-000000-000000001"
: >"$other/20250101T000000Z-1/targets.tsv"
printf '%s\tfiles/kitty\n' "$HOME/.config/kitty" >"$other/20250101-000000-000000001/manifest.tsv"
check "чужой формат бэкапа не выдается за откат" refused setup --restore
check "чужие бэкапы не помечаются" test -z "$(find "$other" -name restored)"
setup
setup --restore
check "рядом с чужими бэкапами откат работает" originals_back

# Скобки и пробелы в пути не должны читаться как шаблон.
fresh 'path [1]'
setup
setup --restore
check "откат в пути со скобками" originals_back
check "повторный откат в пути со скобками не ошибка" setup --restore

fresh locked
mkdir -p "$HOME/.local/state/fata-morgana"
exec 8>"$HOME/.local/state/fata-morgana/install.lock"
flock 8
check "второй одновременный запуск отклоняется" refused setup
exec 8>&-

printf 'провалов: %s\n' "$fails"
exit $((fails > 0))
