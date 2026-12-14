#!/usr/bin/env bash
# What a terminal sends for the keys applications most often bind, in each keyboard mode it has: legacy, the kitty
# keyboard protocol (flags 3: disambiguate escape codes, report event types) and win32-input-mode (DECSET 9001,
# Windows Terminal). It first asks the terminal which modes it has and whether it keeps a 24-bit colour, then runs
# only the passes that can differ, asks you to press each key, and prints everything as one block to copy.
# Run it in the terminal to test, outside tmux or screen:
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/nicodes/loon/v0.7.1/tools/key-probe.sh)
#
# Bytes are shown in od's character notation (033 is Escape). Press space to skip a key; "(nothing)" means no
# key arrived within 5 seconds (the terminal kept it: Alt+Enter and F11 are Windows Terminal's own unless their
# bindings are removed). Press q or Ctrl+C at any prompt to stop: what was collected so far is still printed.
set -u
[ -t 0 ] || { echo "key-probe: standard input is not a terminal" >&2; exit 1; }
saved=$(stty -g)
kitty_pushed=0
win32_on=0
paste_on=0
results=()
finished=0
bytes_file=""

# Leave the terminal as it was: every mode this script turned on is turned off exactly once.
restore() {
    [ "$kitty_pushed" = 1 ] && printf '\e[<u'
    [ "$win32_on" = 1 ] && printf '\e[?9001l'
    [ "$paste_on" = 1 ] && printf '\e[?2004l'
    kitty_pushed=0 win32_on=0 paste_on=0
    stty "$saved"
}
report() {
    [ "$finished" = 1 ] && return
    finished=1
    restore
    [ -n "$bytes_file" ] && rm -f -- "$bytes_file"
    printf '\n----- key-probe result: copy from here -----\n'
    printf '%s\n' "${results[@]}"
    printf '%s\n' "----- end of key-probe result -----"
}
trap report EXIT
trap 'exit 130' INT TERM HUP
stty raw -echo

bytes_file=$(mktemp)
got=""
raw=""
# The bytes that arrive within `quiet` tenths of a second of the previous ones, waiting at most `wait` tenths for the
# first: kept in $bytes_file, shown in od's character notation in `got` and as hex in `raw`. The terminal's own timer
# does the waiting (raw mode, min 0), so nothing changes the bytes on the way.
collect() {
    local wait=$1 quiet=$2 count
    : > "$bytes_file"
    stty min 0 time "$wait"
    while :; do
        count=$(dd bs=256 count=1 2>/dev/null | tee -a "$bytes_file" | wc -c)
        [ "$count" -gt 0 ] || break
        stty min 0 time "$quiet"
    done
    got=$(od -An -c "$bytes_file" | tr -s ' \n' ' ')
    raw=" $(od -An -tx1 "$bytes_file" | tr -s ' \n' ' ' | sed 's/^ //; s/ $//') "
}

shown() { if [ -z "${raw// /}" ]; then printf '(nothing)'; else printf '%s' "${got# }"; fi; }
say() { printf '%s\r\n' "$*"; }
record() { results+=("$*"); say "$*"; }

# q, Ctrl+C or space, in any of the three modes: legacy bytes, kitty CSI u, or a win32-input-mode key-down report
# (CSI Vk;Sc;Uc;1;Cs;Rc _ with the character in Uc).
is_key() {
    local legacy=$1 kitty=$2 unit=$3 text
    # The key alone, or followed by its kitty release report.
    [ "$raw" = " $legacy " ] && return 0
    [[ "$raw" == " $legacy 1b "* ]] && return 0
    [ -n "$kitty" ] && [[ "$raw" == *" $kitty "* ]] && return 0
    text=$(tr -d '\000' < "$bytes_file")
    [[ "$text" =~ $'\e'\[[0-9]*\;[0-9]*\;$unit\;1\;[0-9]*(\;[0-9]*)?_ ]] && return 0
    return 1
}
quit_pressed() { is_key "71" "" 113 || is_key "03" "1b 5b 39 39 3b 35 75" 3; }
space_pressed() { is_key "20" "" 32; }

record "key-probe: TERM=${TERM:-} COLORTERM=${COLORTERM:-} TERM_PROGRAM=${TERM_PROGRAM:-} TERM_PROGRAM_VERSION=${TERM_PROGRAM_VERSION:-} WT_SESSION=${WT_SESSION:+set} VTE_VERSION=${VTE_VERSION:-} KITTY_WINDOW_ID=${KITTY_WINDOW_ID:+set} TMUX=${TMUX:+set} STY=${STY:+set} uname=$(uname -sr)"
# Ctrl+C pressed while the replies are collected (byte 3, which no reply contains) stops the probe.
interrupted() { [[ "$raw" == *" 03 "* ]] && { record "(stopped)"; exit 0; }; }
printf '\e[?u\e[?9001$p\e[>0q\e[c'
collect 20 3
replies=$raw
record "replies (kitty flags CSI ? u, DECRQM 9001, XTVERSION, device attributes): $(shown)"
interrupted
printf '\e[38;2;1;2;3m\eP$qm\e\\\e[0m\eP+q524742\e\\\e[c'
collect 20 3
record "24-bit colour check (DECRQSS SGR after 38;2;1;2;3, XTGETTCAP RGB): $(shown)"
interrupted

# The kitty protocol answered its query (CSI ? flags u); win32-input-mode is recognised (DECRQM 1, 2 or 3).
has_kitty=0
has_win32=0
compact=$(printf '%s' "$replies" | tr -d ' ')
[[ "$compact" =~ 1b5b3f([3][0-9])+75 ]] && has_kitty=1
[[ "$compact" =~ 1b5b3f39303031(3b)3[123]2479 ]] && has_win32=1
record "kitty keyboard protocol: $([ $has_kitty = 1 ] && echo answered || echo no answer); win32-input-mode: $([ $has_win32 = 1 ] && echo recognised || echo not recognised)"

keys=("Enter" "Ctrl+Enter" "Ctrl+Shift+Enter" "Alt+Enter" "Ctrl+." "Ctrl+/" "Ctrl+K" "Alt+m" "Alt+1" "F1" "F5" "F12"
      "Shift+Tab")
passes=(legacy)
[ $has_kitty = 1 ] && passes+=(kitty)
[ $has_win32 = 1 ] && passes+=(win32)

for mode in "${passes[@]}"; do
    case $mode in
        kitty) printf '\e[>3u'; kitty_pushed=1 ;;
        win32) printf '\e[?9001h'; win32_on=1 ;;
    esac
    say ""
    record "== $mode mode"
    say "Press each key once when asked (5 seconds each). Space skips a key; q or Ctrl+C stops."
    for key in "${keys[@]}"; do
        printf '%-18s ' "$key"
        collect 50 4
        if quit_pressed; then say "(stopped)"; results+=("$(printf '%-18s ' "$key")(stopped)"); exit 0; fi
        if space_pressed; then say "(skipped)"; results+=("$(printf '%-18s ' "$key")(skipped)"); continue; fi
        results+=("$(printf '%-18s ' "$key")$(shown)")
        say "$(shown)"
    done
    if [ "$mode" != kitty ]; then
        printf '\e[?2004h'
        paste_on=1
        printf '%-18s ' "Paste"
        say "(copy the text  Ab1  elsewhere and paste it now, 10 seconds)"
        printf '%-18s ' ""
        collect 100 5
        printf '\e[?2004l'
        paste_on=0
        if quit_pressed; then say "(stopped)"; results+=("Paste              (stopped)"); exit 0; fi
        results+=("$(printf '%-18s ' "Paste")$(shown)")
        say "$(shown)"
    fi
    case $mode in
        kitty) printf '\e[<u'; kitty_pushed=0 ;;
        win32) printf '\e[?9001l'; win32_on=0 ;;
    esac
done
record "key-probe: done"
