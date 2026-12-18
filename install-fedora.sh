#!/usr/bin/env bash
# dots-flowers on Fedora (Workstation, a spin or a minimal install with a sudo
# user). Installs niri and everything around it, then copies the configs.
# Safe to run again. See --help for the options.
#
# Fedora doesn't package everything this desktop uses, so a few pieces come
# from elsewhere:
#   hyprlock, satty   Fedora if it has them, else the solopasha/hyprland COPR
#   clipse            built with "go install"
#   JetBrainsMono Nerd Font, Arc icons   downloaded from their GitHub projects
#   polkit-gnome      replaced by mate-polkit
#   adwaita-qt        not available: Qt apps use the Fusion style instead
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/lib/common.sh"

POLKIT_AGENT="/usr/libexec/polkit-mate-authentication-agent-1"

DESKTOP_PKGS=(
    # compositor and what it needs around it
    niri xwayland-satellite xdg-desktop-portal-gnome xdg-desktop-portal-gtk
    gnome-keyring mate-polkit ly
    # bar, launcher, terminal, notifications, wallpaper
    waybar wofi kitty mako swaybg
    # terminal look and desktop widgets
    fish fastfetch cava powerline powerline-fonts playerctl jq
    # clipboard and screenshots
    wl-clipboard grim slurp
    # files, volume, brightness, removable drives
    Thunar gvfs udiskie pavucontrol brightnessctl
    # sound
    pipewire pipewire-pulseaudio wireplumber
    # themes and fonts
    arc-theme qt5ct qt6ct
    google-noto-sans-fonts google-noto-color-emoji-fonts fontawesome-fonts-all
    # used by the scripts and by this installer
    neovim git curl unzip tar xz libnotify zenity golang flatpak
)

dnf_install() {
    log "Installing: $*"
    if run sudo dnf install -y "$@"; then
        return 0
    fi
    warn "installing them together failed, trying one at a time"
    local p
    for p in "$@"; do
        run sudo dnf install -y "$p" || warn "could not install $p"
    done
}

# Fedora first, then the COPR that carries the Hyprland tools.
install_from_fedora_or_copr() {
    local p=$1
    if rpm -q "$p" >/dev/null 2>&1; then
        return 0
    fi
    log "Installing $p"
    if run sudo dnf install -y "$p"; then
        return 0
    fi
    run sudo dnf install -y dnf-plugins-core || true
    if run sudo dnf copr enable -y solopasha/hyprland && run sudo dnf install -y "$p"; then
        return 0
    fi
    return 1
}

install_clipse() {
    if command -v clipse >/dev/null; then
        return 0
    fi
    log "Building clipse (clipboard manager) with go"
    if $DRY_RUN; then
        echo "   [dry run] go install github.com/savedra1/clipse@latest"
        return 0
    fi
    if GOBIN="$HOME/.local/bin" go install github.com/savedra1/clipse@latest; then
        ok "clipse installed to ~/.local/bin"
    else
        warn "could not build clipse: Super+V (clipboard history) won't work"
    fi
}

install_nerd_font() {
    if fc-list 2>/dev/null | grep -qi "JetBrainsMono Nerd Font"; then
        return 0
    fi
    log "Downloading the JetBrainsMono Nerd Font"
    if $DRY_RUN; then
        echo "   [dry run] download JetBrainsMono.tar.xz from the nerd-fonts releases"
        return 0
    fi
    local dir="$HOME/.local/share/fonts/JetBrainsMonoNerd" tmp
    tmp=$(mktemp -d)
    if curl -fL --retry 3 -o "$tmp/font.tar.xz" \
        https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.tar.xz; then
        mkdir -p "$dir"
        tar -xJf "$tmp/font.tar.xz" -C "$dir"
        fc-cache -f
    else
        warn "could not download the Nerd Font: icons in the bar and prompt will be missing"
    fi
    rm -rf -- "${tmp:?}"
}

install_arc_icons() {
    if [ -d "$HOME/.local/share/icons/Arc" ] || [ -d /usr/share/icons/Arc ]; then
        return 0
    fi
    log "Downloading the Arc icon theme"
    if $DRY_RUN; then
        echo "   [dry run] git clone https://github.com/horst3180/arc-icon-theme"
        return 0
    fi
    local tmp
    tmp=$(mktemp -d)
    if git clone --depth 1 https://github.com/horst3180/arc-icon-theme "$tmp/arc"; then
        mkdir -p "$HOME/.local/share/icons"
        cp -a "$tmp/arc/Arc" "$HOME/.local/share/icons/"
    else
        warn "could not download the Arc icons: the default icon theme is used"
    fi
    rm -rf -- "${tmp:?}"
}

# Chrome and Steam come from the extra repositories Fedora ships switched off;
# Spotify, Discord and Sunshine come from Flathub.
install_apps() {
    dnf_install fedora-workstation-repositories
    local repo
    for repo in google-chrome rpmfusion-nonfree-steam; do
        run sudo dnf config-manager setopt "$repo.enabled=1" 2>/dev/null \
            || run sudo dnf config-manager --set-enabled "$repo" \
            || warn "could not enable the $repo repository"
    done
    dnf_install google-chrome-stable steam corectrl easyeffects openrgb
    flatpak_app com.spotify.Client spotify
    flatpak_app com.discordapp.Discord discord
    flatpak_app dev.lizardbyte.app.Sunshine sunshine
}

parse_args "$@"
require_distro '^fedora$' "Fedora"
preflight

log "Updating the system (dnf upgrade)"
run sudo dnf upgrade -y --refresh

dnf_install "${DESKTOP_PKGS[@]}"

install_from_fedora_or_copr hyprlock \
    || warn "hyprlock (lock screen) is not available for this Fedora release: Super+L won't lock until you install it"
install_from_fedora_or_copr satty \
    || warn "satty is not available for this Fedora release: Super+Ctrl+Shift+S (annotate a screenshot) won't work; Super+Shift+S still copies one"
install_clipse
install_nerd_font
install_arc_icons

if $MINIMAL; then
    log "--minimal: skipping the personal apps"
else
    install_apps
fi

deploy_files
personalise
set_login_shell
enable_login_manager
finish
