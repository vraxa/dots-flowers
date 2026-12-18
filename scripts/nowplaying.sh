#!/usr/bin/env bash
# Now-playing widget: artist, title, a progress bar and the time, drawn in a
# terminal. niri starts it in a small floating kitty window on workspace 1
# (see "Desktop widgets" in ~/.config/niri/config.kdl).
# It shows whichever player playerctl finds first (Spotify, a browser tab, ...).
# The layout follows the size of the window, so the window can be resized.

accent=$'\e[38;2;82;148;226m'   # blue #5294e2: artist and the played part of the bar
track=$'\e[38;2;90;96;104m'     # the part of the bar still to play
grey=$'\e[38;2;158;158;162m'    # time
bold=$'\e[1m'
reset=$'\e[0m'
eol=$'\e[K'                     # clear to the end of the line

sep=$'\x1f'                     # field separator that cannot appear in a title

restore() { printf '\e[?25h\e[?7h\e[0m'; }
trap restore EXIT
trap 'exit 0' INT TERM HUP
trap 'last=' WINCH              # redraw after a resize

# microseconds -> m:ss
clock() {
    local s=$(( $1 / 1000000 ))
    printf '%d:%02d' $(( s / 60 )) $(( s % 60 ))
}

# Cut a string to fit in $2 cells
fit() {
    local text=$1 max=$2
    if (( ${#text} > max )); then
        (( max > 1 )) && text="${text:0:max-1}…" || text=${text:0:max}
    fi
    printf '%s' "$text"
}

# Hide the cursor, don't wrap long lines, start with an empty screen
printf '\e[?25l\e[?7l\e[2J'

last=
while :; do
    status='' artist='' title='' pos='' len=''
    IFS=$sep read -r status artist title pos len < <(
        playerctl metadata --format "{{status}}${sep}{{artist}}${sep}{{title}}${sep}{{position}}${sep}{{mpris:length}}" 2>/dev/null
    )
    [[ $pos =~ ^[0-9]+$ ]] || pos=0
    [[ $len =~ ^[0-9]+$ ]] || len=0
    if [[ -z $status ]]; then
        artist=''
        title='Nothing playing'
    fi

    read -r rows cols < <(stty size 2>/dev/null)
    [[ $rows =~ ^[0-9]+$ ]] && (( rows > 0 )) || rows=8
    [[ $cols =~ ^[0-9]+$ ]] && (( cols > 0 )) || cols=44

    # Same proportions as the old 44x8 widget: text 3 cells in, bar 5 cells in
    indent=$(( cols * 3 / 44 ))
    (( indent < 1 )) && indent=1
    bar_indent=$(( indent + 2 ))
    bar_width=$(( cols - bar_indent - indent ))
    (( bar_width < 4 )) && bar_width=4
    top=$(( (rows - 6) / 2 ))
    (( top < 0 )) && top=0

    played=0
    (( len > 0 )) && played=$(( pos * bar_width / len ))
    (( played > bar_width )) && played=$bar_width
    printf -v done_part '%*s' "$played" ''
    printf -v left_part '%*s' $(( bar_width - played )) ''
    done_part=${done_part// /█}
    left_part=${left_part// /░}

    printf -v pad '%*s' "$indent" ''
    printf -v bar_pad '%*s' "$bar_indent" ''
    text_width=$(( cols - 2 * indent ))

    frame=$'\e[H'
    for (( i = 0; i < top; i++ )); do frame+="$eol"$'\n'; done
    frame+="$pad$bold$accent$(fit "$artist" "$text_width")$reset$eol"$'\n'
    if [[ -z $status ]]; then
        frame+="$pad$grey$(fit "$title" "$text_width")$reset$eol"$'\n'
    else
        frame+="$pad$(fit "$title" "$text_width")$eol"$'\n'
    fi
    frame+="$eol"$'\n'
    frame+="$bar_pad$accent$done_part$track$left_part$reset$eol"$'\n'
    frame+="$eol"$'\n'
    frame+="$pad$grey$(clock "$pos") / $(clock "$len")$reset$eol"
    frame+=$'\e[J'

    # Only write to the terminal when something changed
    if [[ $frame != "$last" ]]; then
        printf '%s' "$frame"
        last=$frame
    fi
    sleep 1
done
