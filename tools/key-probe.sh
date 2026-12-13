#!/usr/bin/env bash
# What a terminal sends for the keys applications most often bind, in three keyboard modes: legacy, the kitty
# keyboard protocol (flags 3: disambiguate escape codes, report event types) and win32-input-mode (DECSET 9001,
# Windows Terminal). It first asks the terminal which of these it supports and whether it keeps a 24-bit colour,
# then asks you to press each key, and prints the bytes that arrived in od's character notation (033 is Escape).
# Run it in the terminal to test, outside tmux or screen:
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/nicodes/loon/main/tools/key-probe.sh)
#
# A key printed as "(nothing)" did not reach the program: the terminal kept it (Alt+Enter toggles full screen in
# Windows Terminal unless that binding is removed), or you skipped it. Paste the whole output back.
set -u
[ -t 0 ] || { echo "key-probe: standard input is not a terminal" >&2; exit 1; }
saved=$(stty -g)
restore() { printf '\e[<u\e[?9001l'; stty "$saved"; }
trap restore EXIT
trap 'exit 130' INT TERM
stty raw -echo

got=""
# The bytes that arrive within `quiet` tenths of a second of the previous ones, waiting at most `wait` tenths for the
# first, as od's character notation (033 is Escape). The terminal's own timer does the waiting (raw mode, min 0), so
# nothing changes the bytes on the way.
collect() {
    local wait=$1 quiet=$2 part
    got=""
    stty min 0 time "$wait"
    while :; do
        part=$(dd bs=256 count=1 2>/dev/null | od -An -c | tr -s ' \n' ' ')
        [ -n "${part// /}" ] || break
        got+="$part"
        stty min 0 time "$quiet"
    done
}

shown() { if [ -z "${got// /}" ]; then printf '(nothing)'; else printf '%s' "${got# }"; fi; }
line() { printf '%s\r\n' "$*"; }

line "key-probe: TERM=${TERM:-} COLORTERM=${COLORTERM:-} TERM_PROGRAM=${TERM_PROGRAM:-} WT_SESSION=${WT_SESSION:+set}"
printf '\e[?u\e[?9001$p\e[>0q\e[c'
collect 20 3
line "replies (kitty flags CSI ? u, DECRQM 9001, XTVERSION, device attributes): $(shown)"
printf '\e[38;2;1;2;3m\eP$qm\e\\\e[0m'
collect 10 3
line "24-bit colour check (DECRQSS SGR after 38;2;1;2;3): $(shown)"

keys=("Enter" "Ctrl+Enter" "Ctrl+Shift+Enter" "Alt+Enter" "Ctrl+." "Ctrl+/" "Ctrl+K" "Alt+m" "Alt+1" "F1" "F5" "F12"
      "Shift+Tab")
for mode in legacy kitty win32; do
    case $mode in
        kitty) printf '\e[>3u' ;;
        win32) printf '\e[<u\e[?9001h' ;;
    esac
    line ""
    line "== $mode mode: press each key once when asked (8 seconds each; wait to skip)"
    for key in "${keys[@]}"; do
        printf '%-18s ' "$key"
        collect 80 4
        line "$(shown)"
    done
done
printf '\e[?9001l'
line ""
line "key-probe: done"
