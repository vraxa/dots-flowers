#!/bin/bash

# Stack Discord under Spotify on the vertical monitor: one full-width column,
# Spotify on top and as short as it will go, Discord below with the rest.
# Runs at login from the niri config (with --wait, so it does its job as soon
# as both windows have appeared) and on Super+Shift+D. Needs jq.
#
# Usage: move_discord.sh [--wait SECONDS]

# Share of the screen height Spotify is asked to take; Discord gets the rest.
# Spotify refuses to be less than 600 pixels tall, so on the 1920-tall monitor
# it stays at that minimum (about a third) for anything smaller asked here.
spotify_height="25%"

wait_for=0
[ "$1" = "--wait" ] && wait_for=${2:-60}

# Prints "id workspace column row" for the first tiled window whose app id
# matches $1, nothing if there is none. Floating windows (Discord's updater
# splash, for one) have no column and are skipped.
tiled_window() {
    niri msg --json windows | jq -r --arg re "$1" '
        first(.[] | select(((.app_id // "") | test($re; "i"))
                           and .layout.pos_in_scrolling_layout != null))
        | "\(.id) \(.workspace_id) \(.layout.pos_in_scrolling_layout[0]) \(.layout.pos_in_scrolling_layout[1])"'
}

# How many windows are in column $2 of workspace $1
column_size() {
    niri msg --json windows | jq --argjson ws "$1" --argjson col "$2" '
        [.[] | select(.workspace_id == $ws and .layout.pos_in_scrolling_layout[0] == $col)] | length'
}

# top = Spotify (or Feishin), id = Discord; all empty when a window is missing
read_state() {
    top='' top_ws='' top_col='' top_row='' id='' ws='' col='' row=''
    read -r top top_ws top_col top_row < <(tiled_window '^(spotify|feishin)$')
    read -r id ws col row < <(tiled_window '^discord$')
}

both_open() {
    [ -n "$top" ] && [ -n "$id" ]
}

# Already one column with Spotify first and Discord last?
stacked() {
    both_open && [ "$ws" = "$top_ws" ] && [ "$col" = "$top_col" ] \
        && [ "$top_row" -eq 1 ] && [ "$row" -eq "$(column_size "$ws" "$col")" ]
}

stack() {
    # Some steps below work on the focused window; put the focus back afterwards
    local focused current output index last i
    focused=$(niri msg --json focused-window | jq -r '.id // empty')

    # Discord somewhere else entirely: bring it to Spotify's workspace.
    # Workspaces are given by monitor and position here, because on the
    # command line niri reads a workspace name like "7" as "the 7th workspace".
    if [ "$ws" != "$top_ws" ]; then
        read -r output index < <(niri msg --json workspaces | jq -r --argjson ws "$top_ws" '
            .[] | select(.id == $ws) | "\(.output) \(.idx)"')
        [ -n "$index" ] || return 1
        niri msg action move-window-to-monitor --id "$id" "$output"
        niri msg action move-window-to-workspace --window-id "$id" --focus false "$index"
        read_state
        both_open && [ "$ws" = "$top_ws" ] || return 1
    fi

    # Put Discord into Spotify's column
    if [ "$col" != "$top_col" ]; then
        # Sharing a column with something else: take it out of there first
        if [ "$(column_size "$ws" "$col")" -gt 1 ]; then
            niri msg action consume-or-expel-window-right --id "$id"
            read_state
            both_open || return 1
        fi
        # Not directly to the right of Spotify: move its column there
        if [ "$col" -ne $((top_col + 1)) ]; then
            niri msg action focus-window --id "$id"
            if [ "$col" -gt "$top_col" ]; then
                niri msg action move-column-to-index $((top_col + 1))
            else
                niri msg action move-column-to-index "$top_col"
            fi
        fi
        # A window alone in its column is "consumed" into the column on its left
        niri msg action consume-or-expel-window-left --id "$id"
        read_state
        both_open && [ "$col" = "$top_col" ] || return 1
    fi

    # Spotify to the top of the column, Discord to the bottom
    if [ "$top_row" -gt 1 ]; then
        niri msg action focus-window --id "$top"
        for ((i = top_row; i > 1; i--)); do niri msg action move-window-up; done
        read_state
        both_open || return 1
    fi
    last=$(column_size "$ws" "$col")
    if [ "$row" -lt "$last" ]; then
        niri msg action focus-window --id "$id"
        for ((i = row; i < last; i++)); do niri msg action move-window-down; done
    fi

    # Full width of the monitor; Spotify gets its share of the height.
    # (Both heights are reset first: niri skips the change if a window still
    # remembers this height from before it was moved.)
    niri msg action set-window-width --id "$id" "100%"
    niri msg action reset-window-height --id "$id"
    niri msg action reset-window-height --id "$top"
    niri msg action set-window-height --id "$top" "$spotify_height"

    # Focus back to where it was
    current=$(niri msg --json focused-window | jq -r '.id // empty')
    if [ -n "$focused" ] && [ "$focused" != "$current" ]; then
        niri msg action focus-window --id "$focused"
    fi
    return 0
}

# Super+Shift+D: do it now, if both windows are open
if [ "$wait_for" -eq 0 ]; then
    read_state
    both_open || exit 0
    stack
    exit
fi

# At login: wait for the two windows and stack them. Discord's real window can
# take its time (it shows an updater first). Finished once they have stayed
# stacked for ten seconds, or when the time is up.
deadline=$((SECONDS + wait_for))
settled=0
while [ "$SECONDS" -lt "$deadline" ]; do
    read_state
    if stacked; then
        settled=$((settled + 1))
        [ "$settled" -ge 10 ] && exit 0
    else
        settled=0
        if both_open; then
            sleep 1    # let a window that has only just opened settle
            read_state
            both_open && stack
        fi
    fi
    sleep 1
done
exit 0
