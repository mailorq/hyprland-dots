#!/usr/bin/env bash
# Установка Fata Morgana на CachyOS / Arch Linux.
set -euo pipefail

repo=$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
config=${XDG_CONFIG_HOME:-$HOME/.config}
data=$HOME/.local/share/fata-morgana
backups=$HOME/.local/state/fata-morgana/backups

dry_run=0
with_packages=1
with_optional=0
restore_mode=0
restore_dir=
backup_dir=

usage() {
    cat <<'EOF'
Использование: ./install.sh [параметры]
  --dry-run        показать действия, ничего не меняя
  --no-packages    только конфиги, без установки пакетов
  --optional       поставить и необязательные пакеты
  --restore [DIR]  вернуть прежние конфиги (без DIR из всех бэкапов)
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
        die "поддерживаются только CachyOS и Arch Linux (найдено: $family)"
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

new_backup() {
    [[ -z $backup_dir ]] || return 0
    backup_dir=$backups/$(date +%Y%m%d-%H%M%S)-$$
    run mkdir -p "$backup_dir"
}

# link <путь в репозитории> <цель>: прежняя цель уезжает в бэкап.
link() {
    local source=$1 target=$2 saved=
    if [[ -L $target && $(readlink -f -- "$target") == "$(readlink -f -- "$source")" ]]; then
        return 0
    fi
    new_backup
    if [[ -e $target || -L $target ]]; then
        saved=files/${target#/}
        run mkdir -p "$(dirname -- "$backup_dir/$saved")"
        run mv -- "$target" "$backup_dir/$saved"
    fi
    if ((!dry_run)); then
        printf '%s\t%s\n' "$target" "$saved" >>"$backup_dir/manifest.tsv"
    fi
    run mkdir -p "$(dirname -- "$target")"
    run ln -s --relative -- "$source" "$target"
}

link_all() {
    local name version script image
    for name in hypr waybar rofi mako kitty fastfetch; do
        link "$repo/config/$name" "$config/$name"
    done
    link "$repo/config/fish/fata-morgana.fish" "$config/fish/conf.d/fata-morgana.fish"
    for version in gtk-3.0 gtk-4.0; do
        link "$repo/config/gtk/settings.ini" "$config/$version/settings.ini"
        link "$repo/config/gtk/gtk.css" "$config/$version/gtk.css"
    done
    link "$repo/config/btop/fata-morgana.theme" "$config/btop/themes/fata-morgana.theme"
    link "$repo/config/qt6ct/fata-morgana.conf" "$config/qt6ct/colors/fata-morgana.conf"

    run chmod +x "$repo"/bin/*
    for script in "$repo"/bin/*; do
        link "$script" "$HOME/.local/bin/${script##*/}"
    done

    link "$repo/assets/art/fata-morgana" "$data/art"
    for image in "$repo"/assets/wallpapers/fata-morgana/*.jpg; do
        link "$image" "$HOME/Pictures/Wallpapers/fata-morgana/${image##*/}"
    done
}

# seed <файл>: создать из stdin, только если файла еще нет.
seed() {
    if [[ -e $1 ]]; then
        cat >/dev/null
    elif ((dry_run)); then
        cat >/dev/null
        say "  + создать $1"
    else
        mkdir -p "$(dirname -- "$1")"
        cat >"$1"
    fi
}

# Эти файлы программы переписывают сами, поэтому не ссылки.
seed_files() {
    seed "$config/btop/btop.conf" <<'EOF'
color_theme = "fata-morgana"
EOF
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

apply_theme() {
    command -v gsettings >/dev/null || return 0
    local key value
    while read -r key value; do
        run gsettings set org.gnome.desktop.interface "$key" "$value" ||
            say "предупреждение: не удалось задать $key"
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

    if grep -qs 0x10de /sys/bus/pci/devices/*/vendor && ! command -v nvidia-smi >/dev/null; then
        say "предупреждение: драйвер NVIDIA не найден, выполните: sudo chwd -a"
    fi

    if ((!dry_run)) && command -v Hyprland >/dev/null; then
        Hyprland --verify-config -c "$config/hypr/hyprland.lua" ||
            say "предупреждение: Hyprland нашел ошибки в конфиге. Откат: ./install.sh --restore"
    fi
}

restore_from() {
    local dir=$1 target saved
    [[ -f $dir/manifest.tsv ]] || return 0
    while IFS=$'\t' read -r target saved; do
        if [[ -L $target && $(readlink -f -- "$target") == "$repo"/* ]]; then
            run rm -- "$target"
        fi
        [[ -n $saved ]] || continue
        [[ -e $dir/$saved || -L $dir/$saved ]] || continue
        if [[ -e $target || -L $target ]]; then
            ((dry_run)) || say "пропуск, цель занята: $target (копия в $dir/$saved)"
            continue
        fi
        run mv -- "$dir/$saved" "$target"
    done <"$dir/manifest.tsv"
}

restore() {
    if [[ -n $restore_dir ]]; then
        [[ -f $restore_dir/manifest.tsv ]] || die "это не бэкап: $restore_dir"
        restore_from "$restore_dir"
        return
    fi
    local dir found=0
    while read -r dir; do
        found=1
        restore_from "$dir"
    done < <(find "$backups" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -r)
    ((found)) || die "бэкапов нет в $backups"
}

while (($#)); do
    case $1 in
        --dry-run) dry_run=1 ;;
        --no-packages) with_packages=0 ;;
        --optional) with_optional=1 ;;
        --restore)
            restore_mode=1
            if [[ -n ${2:-} && $2 != --* ]]; then
                restore_dir=$2
                shift
            fi
            ;;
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

if ((restore_mode)); then
    restore
    say "Прежние конфиги возвращены."
    exit 0
fi

if ((with_packages)); then
    install_packages
fi
link_all
seed_files
run "$repo/bin/fata-art" sync
apply_theme
check_result

if [[ -n $backup_dir ]]; then
    say "Прежние файлы: $backup_dir"
fi
say "Готово. Выйдите из сеанса и войдите в Hyprland заново."
