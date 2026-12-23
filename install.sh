#!/usr/bin/env bash
# Установка Fata Morgana на CachyOS / Arch Linux.
set -euo pipefail

repo=$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
config=${XDG_CONFIG_HOME:-}
# Относительный путь по спецификации XDG не учитывается.
[[ $config == /* ]] || config=$HOME/.config
data=$HOME/.local/share/fata-morgana
state=$HOME/.local/state/fata-morgana
backups=$state/backups

dry_run=0
with_packages=1
with_optional=0
restore_mode=0
backup_dir=
skipped=0

usage() {
    cat <<'EOF'
Использование: ./install.sh [параметры]
  --dry-run        показать действия, ничего не меняя
  --no-packages    только конфиги, без установки пакетов
  --optional       поставить и необязательные пакеты
  --restore        вернуть то, что было до установки
EOF
}

die() { printf 'install.sh: %s\n' "$*" >&2; exit 1; }
say() { printf '%s\n' "$*"; }

run() {
    if ((dry_run)); then
        printf '  + %s\n' "$*"
    else
        "$@"
    fi
}

check_system() {
    ((EUID != 0)) || die "запускайте от обычного пользователя, sudo спросит пароль сам"
    local release=${FATA_OS_RELEASE:-/etc/os-release} family
    [[ -r $release ]] || die "не найден $release"
    # shellcheck disable=SC1090
    family=$(. "$release" && printf '%s %s' "${ID:-}" "${ID_LIKE:-}")
    [[ " $family " == *" arch "* || " $family " == *" cachyos "* ]] ||
        die "поддерживаются CachyOS, Arch Linux и производные (найдено: $family)"
}

read_list() { sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$1"; }

install_packages() {
    local -a list
    mapfile -t list < <(read_list "$repo/packages/required.txt")
    if ((with_optional)); then
        mapfile -t -O "${#list[@]}" list < <(read_list "$repo/packages/optional.txt")
    fi

    local -a manager=(sudo pacman)
    if command -v paru >/dev/null; then
        manager=(paru)
    fi
    run "${manager[@]}" -S --needed "${list[@]}" ||
        die "пакеты не установлены: обновите систему (sudo pacman -Syu) и повторите"
}

# each_link <команда>: вызвать ее для каждой пары «файл репозитория, цель».
each_link() {
    local action=$1 name version script image
    for name in hypr waybar rofi mako kitty fastfetch; do
        "$action" "$repo/config/$name" "$config/$name"
    done
    "$action" "$repo/config/fish/fata-morgana.fish" "$config/fish/conf.d/fata-morgana.fish"
    for version in gtk-3.0 gtk-4.0; do
        "$action" "$repo/config/gtk/settings.ini" "$config/$version/settings.ini"
        "$action" "$repo/config/gtk/gtk.css" "$config/$version/gtk.css"
    done
    "$action" "$repo/config/btop/fata-morgana.theme" "$config/btop/themes/fata-morgana.theme"
    "$action" "$repo/config/qt6ct/fata-morgana.conf" "$config/qt6ct/colors/fata-morgana.conf"
    for script in "$repo"/bin/*; do
        "$action" "$script" "$HOME/.local/bin/${script##*/}"
    done
    "$action" "$repo/assets/art/fata-morgana" "$data/art"
    for image in "$repo"/assets/wallpapers/fata-morgana/*.jpg; do
        [[ -e $image ]] || continue
        "$action" "$image" "$HOME/Pictures/Wallpapers/fata-morgana/${image##*/}"
    done
}

# Каталог цели не должен вести в репозиторий, а заменяемая цель содержать его:
# ссылка подменила бы файл репозитория или замкнулась на себя.
check_target() {
    local parent
    parent=$(realpath -m -- "$(dirname -- "$2")")
    [[ $parent/ != "$repo"/* ]] ||
        die "каталог $(dirname -- "$2") ведет внутрь репозитория, уберите эту ссылку"
    [[ $repo/ != "$parent/${2##*/}"/* ]] ||
        die "репозиторий лежит в $2, который будет заменен: перенесите его, например в $HOME/hyprland-dots"
}

# Номер задает порядок отката: часам при двойной загрузке с Windows верить нельзя.
new_backup() {
    [[ -z $backup_dir ]] || return 0
    local dir name last=0
    for dir in "$backups"/*/; do
        name=${dir%/}
        name=${name##*/}
        [[ $name =~ ^([0-9]{4})- ]] && ((10#${BASH_REMATCH[1]} > last)) && last=$((10#${BASH_REMATCH[1]}))
    done
    printf -v name '%04d-%s' $((last + 1)) "$(date +%Y%m%d-%H%M%S)"
    backup_dir=$backups/$name
    run mkdir -p "$backup_dir"
}

# Строка манифеста: цель, текст ссылки или seed, копия в бэкапе.
record() {
    ((dry_run)) || printf '%s\t%s\t%s\n' "$1" "$2" "$3" >>"$backup_dir/manifest.tsv"
}

# Свои бэкапы (имя начинается с номера), которые еще не откатывали целиком.
pending_backups() {
    local dir
    while read -r dir; do
        [[ ${dir##*/} == [0-9][0-9][0-9][0-9]-* ]] || continue
        [[ -e $dir/restored ]] || printf '%s\n' "$dir"
    done < <(find "$backups/" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort)
}

# Ссылка в этот репозиторий или поставленная прежним запуском из другой копии.
ours() {
    [[ -L $1 ]] || return 1
    [[ $(readlink -f -- "$1") != "$repo"/* ]] || return 0
    cat "$backups"/*/manifest.tsv 2>/dev/null |
        target=$1 text=$(readlink -- "$1") awk -F '\t' '
            $1 == ENVIRON["target"] && $2 == ENVIRON["text"] { found = 1 }
            END { exit !found }'
}

# link <файл репозитория> <цель>: прежняя цель уезжает в бэкап.
link() {
    local source=$1 target=$2 text saved=
    if [[ -L $target && $(readlink -f -- "$target") == "$(readlink -f -- "$source")" ]]; then
        return 0
    fi
    text=$(realpath -m --relative-to="$(dirname -- "$target")" -- "$source")
    new_backup
    if ours "$target"; then
        run rm -- "$target"
    elif [[ -e $target || -L $target ]]; then
        saved=files/${target#/}
        run mkdir -p "$(dirname -- "$backup_dir/$saved")"
    fi
    # Сначала запись, потом перенос: после обрыва откат найдет файл.
    record "$target" "$text" "$saved"
    if [[ -n $saved ]]; then
        run mv -- "$target" "$backup_dir/$saved"
    fi
    run mkdir -p "$(dirname -- "$target")"
    run ln -sT -- "$text" "$target"
}

# seed <файл>: создать из stdin, только если на этом месте ничего нет.
seed() {
    local target=$1 saved
    if [[ -e $target || -L $target ]]; then
        cat >/dev/null
    elif ((dry_run)); then
        cat >/dev/null
        say "  + создать $target"
    else
        new_backup
        saved=seeded/${target#/}
        mkdir -p "$(dirname -- "$backup_dir/$saved")" "$(dirname -- "$target")"
        cat >"$backup_dir/$saved"
        record "$target" seed "$saved"
        cp -- "$backup_dir/$saved" "$target"
    fi
}

warn_own_file() {
    [[ ! -e $1 && ! -L $1 ]] || grep -qs fata-morgana "$1" ||
        say "предупреждение: оставлен ваш $1, тема fata-morgana в нем не выбрана"
}

# Эти файлы программы переписывают сами, поэтому не ссылки.
seed_files() {
    warn_own_file "$config/btop/btop.conf"
    seed "$config/btop/btop.conf" <<'EOF'
color_theme = "fata-morgana"
EOF
    warn_own_file "$config/qt6ct/qt6ct.conf"
    seed "$config/qt6ct/qt6ct.conf" <<EOF
[Appearance]
color_scheme_path=$config/qt6ct/colors/fata-morgana.conf
custom_palette=true
icon_theme=Papirus
style=Fusion
EOF

    # Панели уже 2560 px нужен меньший масштаб, чем в monitors.lua.
    local modes width output
    for modes in /sys/class/drm/card*-eDP-*/modes; do
        [[ -r $modes ]] || continue
        width=$(head -n 1 "$modes" | cut -d x -f 1)
        [[ $width =~ ^[0-9]+$ ]] || continue
        output=${modes%/modes}
        output=eDP-${output##*eDP-}
        if ((width < 2560)); then
            seed "$repo/config/hypr/local.lua" <<EOF
hl.monitor({ output = "$output", mode = "highrr", position = "auto", scale = 1.25 })
EOF
        fi
    done
}

# gsettings без шины сеанса ничего не пишет, но возвращает 0: проверяем чтением.
set_setting() {
    gsettings set org.gnome.desktop.interface "$1" "$2" </dev/null 2>/dev/null &&
        [[ $(gsettings get org.gnome.desktop.interface "$1" </dev/null 2>/dev/null) == "$2" ]]
}

apply_theme() {
    command -v gsettings >/dev/null || return 0
    local key value old
    while read -r key value; do
        old=$(gsettings get org.gnome.desktop.interface "$key" </dev/null 2>/dev/null) || old=
        [[ $old != "'$value'" ]] || continue
        if [[ -n $old ]]; then
            new_backup
            ((dry_run)) || printf '%s\t%s\n' "$key" "$old" >>"$backup_dir/gsettings.tsv"
        fi
        if ((dry_run)); then
            say "  + gsettings set org.gnome.desktop.interface $key $value"
        elif ! set_setting "$key" "'$value'"; then
            say "предупреждение: не удалось задать $key"
        fi
    done <<'EOF'
gtk-theme adw-gtk3
icon-theme Papirus
color-scheme prefer-light
font-name Noto Sans 10
EOF
}

check_result() {
    run systemctl --user enable pipewire.socket pipewire-pulse.socket wireplumber.service ||
        say "предупреждение: службы звука не включены"

    command -v systemctl >/dev/null && ! systemctl --quiet is-enabled NetworkManager 2>/dev/null &&
        say "предупреждение: NetworkManager не включен: sudo systemctl enable --now NetworkManager"

    if grep -qs 0x10de /sys/bus/pci/devices/*/vendor && ! command -v nvidia-smi >/dev/null; then
        say "предупреждение: драйвер NVIDIA не найден, выполните: sudo chwd -a"
    fi

    if ((!dry_run)) && command -v Hyprland >/dev/null; then
        Hyprland --verify-config -c "$config/hypr/hyprland.lua" ||
            say "предупреждение: Hyprland нашел ошибки в конфиге. Откат: ./install.sh --restore"
    fi
}

# Снять свои ссылки и созданные файлы, которые никто не менял.
remove_ours() {
    local dir=$1 target text saved
    [[ -f $dir/manifest.tsv ]] || return 0
    while IFS=$'\t' read -r target text saved; do
        if [[ $text == seed ]]; then
            [[ -f $target && ! -L $target && $(<"$target") == "$(<"$dir/$saved")" ]] || continue
        elif [[ ! -L $target ]]; then
            continue
        elif [[ $(readlink -- "$target") != "$text" && $(readlink -f -- "$target") != "$repo"/* ]]; then
            continue
        fi
        [[ -z ${removed[$target]:-} ]] || continue
        removed[$target]=1
        run rm -- "$target"
    done <"$dir/manifest.tsv"
}

# Что из бэкапа откат уже отработал: отложенные копии и возвращенные настройки.
handled() { grep -qxF -- "$2" "$1/handled" 2>/dev/null; }
mark_handled() { ((dry_run)) || printf '%s\n' "$2" >>"$1/handled"; }

# Для каждой цели берется самая ранняя копия. Более поздние откладываются до
# первого переноса, чтобы повтор после сбоя или обрыва не принял их за исходные.
return_originals() {
    local dir target text saved
    local -A copy=()
    local -a order=()
    for dir in "$@"; do
        [[ -f $dir/manifest.tsv ]] || continue
        while IFS=$'\t' read -r target text saved; do
            [[ $text != seed && -n $saved ]] || continue
            [[ -e $dir/$saved || -L $dir/$saved ]] || continue
            ! handled "$dir" "$saved" || continue
            if [[ -z ${copy[$target]:-} ]]; then
                copy[$target]=$dir/$saved
                order+=("$target")
            else
                mark_handled "$dir" "$saved"
                say "более поздняя копия оставлена в бэкапе: $dir/$saved"
            fi
        done <"$dir/manifest.tsv"
    done
    for target in "${order[@]}"; do
        saved=${copy[$target]}
        if [[ -z ${removed[$target]:-} ]] && [[ -e $target || -L $target ]]; then
            say "пропуск, цель занята: $target (копия в $saved)"
            skipped=1
        elif ! { run mkdir -p "$(dirname -- "$target")" && run mv -- "$saved" "$target"; }; then
            say "не удалось вернуть: $target (копия в $saved)"
            skipped=1
        fi
    done
}

# То же для настроек. Возвращенную повтор не трогает: ее могли сменить вручную.
restore_settings() {
    local dir key value
    local -A from=() first=()
    for dir in "$@"; do
        [[ -f $dir/gsettings.tsv ]] || continue
        while IFS=$'\t' read -r key value; do
            ! handled "$dir" "$key" || continue
            if [[ -z ${from[$key]:-} ]]; then
                from[$key]=$dir
                first[$key]=$value
            else
                mark_handled "$dir" "$key"
            fi
        done <"$dir/gsettings.tsv"
    done
    for key in "${!from[@]}"; do
        if ((dry_run)); then
            say "  + gsettings set org.gnome.desktop.interface $key ${first[$key]}"
        elif set_setting "$key" "${first[$key]}"; then
            mark_handled "${from[$key]}" "$key"
        else
            say "не удалось вернуть настройку $key"
            skipped=1
        fi
    done
}

restore() {
    local dir
    local -a dirs
    local -A removed=()
    mapfile -t dirs < <(pending_backups)
    if ((!${#dirs[@]})); then
        local -a closed=("$backups"/*/restored)
        [[ -e ${closed[0]} ]] || die "бэкапов нет в $backups"
        say "Откатывать нечего: прежние бэкапы уже возвращены."
        exit 0
    fi
    for dir in "${dirs[@]}"; do
        remove_ours "$dir"
    done
    return_originals "${dirs[@]}"
    restore_settings "${dirs[@]}"
    # Полный откат закрывает цикл: следующая установка запоминает все заново.
    ((dry_run || skipped)) && return 0
    for dir in "${dirs[@]}"; do
        : >"$dir/restored"
    done
}

while (($#)); do
    case $1 in
        --dry-run) dry_run=1 ;;
        --no-packages) with_packages=0 ;;
        --optional) with_optional=1 ;;
        --restore) restore_mode=1 ;;
        -h | --help)
            usage
            exit 0
            ;;
        *)
            usage >&2
            exit 64
            ;;
    esac
    shift
done

check_system

if ((!dry_run)); then
    mkdir -p "$state"
    exec 9>"$state/install.lock"
    flock -n 9 || die "установка уже выполняется"
fi

if ((restore_mode)); then
    restore
    if ((dry_run)); then
        say "Пробный прогон отката: ничего не изменено."
    elif ((skipped)); then
        die "откат неполный, смотрите строки выше"
    else
        say "Прежние конфиги возвращены."
    fi
    exit 0
fi

if ((with_packages)); then
    install_packages
fi
each_link check_target
run chmod +x "$repo"/bin/*
each_link link
seed_files
run "$repo/bin/fata-art" sync
apply_theme
check_result

if ((dry_run)); then
    say "Пробный прогон: ничего не изменено."
    exit 0
fi
if [[ -n $backup_dir ]]; then
    say "Прежние файлы: $backup_dir"
fi
say "Готово. Выйдите из сеанса и войдите в Hyprland заново."
