# Без английского приветствия fish; приветствие CachyOS это не отключает.
set -g fish_greeting

# Каждый вызов fastfetch в kitty берет случайный арт.
function fastfetch --wraps fastfetch --description "fastfetch with Fata Morgana art"
    if test "$TERM" = xterm-kitty; and isatty stdout; and set -l art (~/.local/bin/fata-art pick logo)
        command fastfetch --kitty $art $argv
    else
        command fastfetch $argv
    end
end
