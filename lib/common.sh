#!/usr/bin/env bash
# Shared by install-cachyos.sh, install-arch.sh and install-fedora.sh.
# Not meant to be run on its own.

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Wrappers and tools this installer puts in ~/.local/bin must be found right away
PATH="$HOME/.local/bin:$PATH"

DRY_RUN=false          # --dry-run: print what would happen, change nothing
MINIMAL=false          # --minimal: desktop only, skip Steam/Discord/Spotify/Chrome/...
KEEP_SHELL=false       # --keep-shell: don't make fish the login shell
NO_LOGIN_MANAGER=false # --no-login-manager: don't enable ly
WARNINGS=()

# The personal apps the niri config starts at login. --minimal skips them, and
# any that end up missing get their startup line commented out.
AUTOSTART_APPS=(spotify steam discord google-chrome-stable corectrl easyeffects sunshine openrgb)

# Path of the polkit agent the niri config starts. Fedora overrides this.
POLKIT_AGENT_DEFAULT="/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1"
POLKIT_AGENT="$POLKIT_AGENT_DEFAULT"

if [ -t 1 ]; then
    C_BLUE=$'\e[34m'; C_GREEN=$'\e[32m'; C_YELLOW=$'\e[33m'; C_RED=$'\e[31m'; C_OFF=$'\e[0m'
else
    C_BLUE=''; C_GREEN=''; C_YELLOW=''; C_RED=''; C_OFF=''
fi

log()  { printf '%s==>%s %s\n' "$C_BLUE" "$C_OFF" "$*"; }
ok()   { printf '%s ok%s %s\n' "$C_GREEN" "$C_OFF" "$*"; }
warn() { printf '%swarning:%s %s\n' "$C_YELLOW" "$C_OFF" "$*" >&2; WARNINGS+=("$*"); }
die()  { printf '%serror:%s %s\n' "$C_RED" "$C_OFF" "$*" >&2; exit 1; }

# run CMD...: runs it, or only prints it with --dry-run
run() {
    if $DRY_RUN; then
        printf '   [dry run] %s\n' "$*"
    else
        "$@"
    fi
}

parse_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
            -n|--dry-run)        DRY_RUN=true ;;
            --minimal)           MINIMAL=true ;;
            --keep-shell)        KEEP_SHELL=true ;;
            --no-login-manager)  NO_LOGIN_MANAGER=true ;;
            -h|--help)
                cat <<EOF
Usage: $(basename "$0") [options]

  -n, --dry-run          show what would be done without changing anything
      --minimal          desktop only: skip Steam, Discord, Spotify, Chrome,
                         CoreCtrl, EasyEffects, Sunshine and OpenRGB
      --keep-shell       leave your login shell alone (default: switch to fish)
      --no-login-manager don't enable the ly login screen
  -h, --help             this text
EOF
                exit 0 ;;
            *) die "unknown option: $1 (try --help)" ;;
        esac
        shift
    done
}

# require_distro REGEX NAME: checks ID / ID_LIKE in /etc/os-release
require_distro() {
    local id="" like=""
    if [ -r /etc/os-release ]; then
        id=$(. /etc/os-release; echo "${ID:-}")
        like=$(. /etc/os-release; echo "${ID_LIKE:-}")
    fi
    if [[ "$id" =~ $1 ]]; then
        return 0
    fi
    if $DRY_RUN; then
        warn "this is '$id', not $2: continuing only because of --dry-run"
    else
        die "this script is for $2, but this system is '$id' (like: '$like')"
    fi
}

preflight() {
    [ "$(id -u)" -ne 0 ] || die "run this as your normal user, not as root (it calls sudo itself)"
    command -v sudo >/dev/null || die "sudo is needed"
    [ -d "$REPO_DIR/config" ] || die "config/ not found next to the script"
    if ! $DRY_RUN; then
        log "Asking for your sudo password once"
        sudo -v || die "sudo failed"
    fi
}

# ---------------------------------------------------------------------------
# Files
# ---------------------------------------------------------------------------

# Copies config/* into ~/.config file by file: a file that is replaced is
# backed up first, and files this repo doesn't know about are left alone.
# Then the scripts, the wallpapers and the lock-screen font.
deploy_files() {
    local stamp backup src name dest f
    stamp=$(date +%Y%m%d-%H%M%S)
    backup="$HOME/.config/dots-flowers-backup-$stamp"

    log "Copying configs to ~/.config (files that get replaced are kept in $backup)"
    while IFS= read -r -d '' src; do
        name=${src#"$REPO_DIR/config/"}
        dest="$HOME/.config/$name"
        if [ -e "$dest" ]; then
            cmp -s "$src" "$dest" && continue
            run mkdir -p "$backup/$(dirname "$name")"
            run cp -a "$dest" "$backup/$name"
        fi
        run mkdir -p "$(dirname "$dest")"
        run cp -a "$src" "$dest"
    done < <(find "$REPO_DIR/config" -type f -print0 | sort -z)

    log "Copying scripts to ~/scripts"
    run mkdir -p "$HOME/scripts"
    for f in "$REPO_DIR"/scripts/*; do
        name=$(basename "$f")
        if [ -e "$HOME/scripts/$name" ] && ! cmp -s "$f" "$HOME/scripts/$name"; then
            run mkdir -p "$backup/scripts"
            run cp -a "$HOME/scripts/$name" "$backup/scripts/"
        fi
        run install -m 755 "$f" "$HOME/scripts/$name"
    done
    run chmod +x "$HOME/.config/waybar/mediaplayer.sh"

    log "Copying wallpapers to ~/Pictures/wallpapers"
    run mkdir -p "$HOME/Pictures/wallpapers" "$HOME/Pictures/Screenshots"
    run cp -a "$REPO_DIR"/wallpapers/. "$HOME/Pictures/wallpapers/"

    log "Installing the lock-screen font (Instrument Serif)"
    run mkdir -p "$HOME/.local/share/fonts"
    run cp -a "$REPO_DIR"/fonts/*.ttf "$HOME/.local/share/fonts/"
    if command -v fc-cache >/dev/null; then
        run fc-cache -f
    fi
}

# Name of the connected monitor with the most pixels (e.g. DP-2), read from
# the kernel so it works before niri has ever started. Empty if unknown.
detect_main_output() {
    local d name mode w h best="" bestpx=-1
    for d in /sys/class/drm/card*-*; do
        [ "$(cat "$d/status" 2>/dev/null)" = "connected" ] || continue
        name=${d##*/}
        name=${name#card*-}
        mode=$(head -n1 "$d/modes" 2>/dev/null)
        w=${mode%%x*}
        h=${mode#*x}
        h=${h%%[!0-9]*}
        [[ "$w" =~ ^[0-9]+$ && "$h" =~ ^[0-9]+$ ]] || { w=0; h=0; }
        if [ $((w * h)) -gt "$bestpx" ]; then
            best=$name
            bestpx=$((w * h))
        fi
    done
    printf '%s' "$best"
}

# The configs were written on one machine (user tt, UK keyboard, main monitor
# on DP-2). This adjusts the copies in ~/.config to the machine at hand.
personalise() {
    local cfg="$HOME/.config" out layout app

    log "Adjusting the copied configs to this machine"

    if [ "$HOME" != "/home/tt" ]; then
        run sed -i "s|/home/tt|$HOME|g" \
            "$cfg/fastfetch/config.jsonc" "$cfg/hypr/hyprlock.conf" "$cfg/waybar/config"
    fi

    if [ "$POLKIT_AGENT" != "$POLKIT_AGENT_DEFAULT" ]; then
        run sed -i "s|$POLKIT_AGENT_DEFAULT|$POLKIT_AGENT|" "$cfg/niri/config.kdl"
    fi

    out=$(detect_main_output)
    if [ -z "$out" ]; then
        warn "could not tell which monitor is the main one: the bar and lock screen are set to DP-2 (change it in ~/.config/waybar/config and ~/.config/hypr/hyprlock.conf)"
    elif [ "$out" != "DP-2" ]; then
        ok "main monitor is $out: pointing the bar and the lock screen at it"
        run sed -i "s|\"output\": \"DP-2\"|\"output\": \"$out\"|" "$cfg/waybar/config"
        run sed -i "s|^\(\s*monitor = \)DP-2\s*$|\1$out|" "$cfg/hypr/hyprlock.conf"
    fi

    layout=""
    if command -v localectl >/dev/null; then
        layout=$(localectl status 2>/dev/null | sed -n 's/^\s*X11 Layout:\s*//p' | cut -d, -f1)
    fi
    if [[ "$layout" =~ ^[a-z]{2,3}$ ]]; then
        if [ "$layout" != "gb" ]; then
            ok "keyboard layout is '$layout': setting it in the niri config"
            run sed -i "s|layout \"gb\"|layout \"$layout\"|" "$cfg/niri/config.kdl"
        fi
    else
        warn "keyboard layout not detected: the niri config uses the UK layout (\"gb\"); change it at the top of ~/.config/niri/config.kdl"
    fi

    # Qt apps are styled with adwaita-qt; where that isn't packaged, fall back to Fusion
    if ! compgen -G "/usr/lib*/qt*/plugins/styles/*dwaita*" >/dev/null; then
        run sed -i 's/^style=Adwaita-Dark$/style=Fusion/' "$cfg/qt5ct/qt5ct.conf" "$cfg/qt6ct/qt6ct.conf"
        run sed -i 's/^\(\s*\)set -gx QT_STYLE_OVERRIDE Adwaita-Dark/\1# set -gx QT_STYLE_OVERRIDE Adwaita-Dark/' "$cfg/fish/conf.d/vxa-dots.fish"
    fi

    # Don't start apps at login that aren't installed
    for app in "${AUTOSTART_APPS[@]}"; do
        if ! command -v "$app" >/dev/null; then
            run sed -i -E "s|^(spawn(-sh)?-at-startup \"(sleep [0-9]+; )?$app[\" ].*)|// not installed: \1|" "$cfg/niri/config.kdl"
        fi
    done
    if ! command -v spotify >/dev/null || ! command -v discord >/dev/null; then
        run sed -i -E 's|^(spawn-sh-at-startup "~/scripts/move_discord.sh.*)|// not installed: \1|' "$cfg/niri/config.kdl"
    fi

    if command -v niri >/dev/null && ! $DRY_RUN; then
        if niri validate -c "$cfg/niri/config.kdl" >/dev/null 2>&1; then
            ok "niri config is valid"
        else
            warn "niri reports a problem in ~/.config/niri/config.kdl: run 'niri validate' to see it"
        fi
    fi
}

# flatpak_app APP_ID COMMAND: installs a Flathub app and, unless COMMAND
# already exists, a small ~/.local/bin/COMMAND that starts it, so the niri
# config can launch it under its usual name.
flatpak_app() {
    local id=$1 cmd=$2
    command -v flatpak >/dev/null || { warn "flatpak missing, skipped $id"; return 0; }
    run flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    if ! run flatpak install --user -y --noninteractive flathub "$id"; then
        warn "could not install $id from Flathub"
        return 0
    fi
    if ! command -v "$cmd" >/dev/null; then
        run mkdir -p "$HOME/.local/bin"
        if ! $DRY_RUN; then
            printf '#!/bin/sh\nexec flatpak run %s "$@"\n' "$id" > "$HOME/.local/bin/$cmd"
            chmod +x "$HOME/.local/bin/$cmd"
        else
            printf '   [dry run] write %s\n' "$HOME/.local/bin/$cmd"
        fi
    fi
}

# ---------------------------------------------------------------------------
# System
# ---------------------------------------------------------------------------

set_login_shell() {
    local fish_path current
    $KEEP_SHELL && return 0
    current=$(getent passwd "$USER" | cut -d: -f7)
    if [ "${current##*/}" = "fish" ]; then
        return 0
    fi
    # Take the path from /etc/shells: usermod and login want one that is listed there
    fish_path=$(grep -m1 -E '/fish$' /etc/shells 2>/dev/null || true)
    [ -n "$fish_path" ] || fish_path=$(command -v fish 2>/dev/null || true)
    if [ -z "$fish_path" ]; then
        $DRY_RUN || warn "fish is not installed, login shell left alone"
        return 0
    fi
    log "Making fish the login shell (it shows the rose in new terminals)"
    run sudo usermod -s "$fish_path" "$USER" || warn "could not change the login shell"
}

enable_login_manager() {
    local unit=""
    $NO_LOGIN_MANAGER && return 0
    if systemctl is-enabled display-manager.service >/dev/null 2>&1; then
        ok "a login manager is already enabled, leaving it alone (niri appears in its session list)"
        return 0
    fi
    if systemctl cat 'ly@.service' >/dev/null 2>&1; then
        unit="ly@tty1.service"
    elif systemctl cat ly.service >/dev/null 2>&1; then
        unit="ly.service"
    else
        $DRY_RUN || warn "ly is not installed: log in on the console and run 'niri-session'"
        return 0
    fi
    if systemctl is-enabled "$unit" >/dev/null 2>&1; then
        return 0
    fi
    log "Enabling the ly login screen ($unit)"
    run sudo systemctl enable "$unit" || warn "could not enable $unit"
    run sudo systemctl set-default graphical.target || true
}

finish() {
    local w
    echo
    if $DRY_RUN; then
        ok "dry run finished: nothing was changed"
    else
        ok "dots-flowers is installed"
        echo "   Reboot, pick niri at the login screen and log in."
        echo "   Super+Return terminal, Super+Space launcher, Super+Shift+/ all shortcuts."
        echo "   Monitor layout: ~/.config/niri/config.kdl (see 'niri msg outputs')."
    fi
    if [ ${#WARNINGS[@]} -gt 0 ]; then
        echo
        echo "Things that need a look:"
        for w in "${WARNINGS[@]}"; do
            echo "  - $w"
        done
    fi
}
