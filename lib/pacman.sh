#!/usr/bin/env bash
# Package installation shared by install-cachyos.sh and install-arch.sh
# (both use pacman and the AUR, and the package names are the same).

AUR_HELPER=""

# Everything the desktop itself needs.
DESKTOP_PKGS=(
    # compositor and what it needs around it
    niri xwayland-satellite xdg-desktop-portal-gnome xdg-desktop-portal-gtk
    gnome-keyring polkit-gnome ly
    # bar, launcher, terminal, notifications, wallpaper, lock screen
    waybar wofi kitty mako swaybg hyprlock
    # terminal look and desktop widgets
    fish fastfetch cava powerline powerline-fonts playerctl jq
    # clipboard and screenshots
    clipse wl-clipboard grim slurp satty
    # files, volume, brightness, removable drives
    thunar gvfs udiskie pavucontrol brightnessctl
    # sound
    pipewire pipewire-pulse wireplumber
    # themes and fonts
    arc-gtk-theme arc-icon-theme gnome-themes-extra qt5ct qt6ct adwaita-qt5 adwaita-qt6
    ttf-jetbrains-mono-nerd noto-fonts noto-fonts-emoji otf-font-awesome
    # used by the scripts
    neovim git curl unzip libnotify zenity
)

# The apps the niri config starts at login (skipped with --minimal).
APP_PKGS=(steam discord spotify google-chrome corectrl easyeffects sunshine openrgb)

find_aur_helper() {
    local h
    for h in paru yay; do
        if command -v "$h" >/dev/null; then
            AUR_HELPER=$h
            return 0
        fi
    done
    return 1
}

# Uncomments [multilib] in /etc/pacman.conf (Steam is a 32-bit package).
enable_multilib() {
    if grep -q '^\[multilib\]' /etc/pacman.conf; then
        return 0
    fi
    log "Enabling the multilib repository (needed for Steam)"
    run sudo cp -n /etc/pacman.conf /etc/pacman.conf.bak-dots-flowers
    run sudo sed -i '/^#\[multilib\]/,/^#Include = \/etc\/pacman.d\/mirrorlist/ s/^#//' /etc/pacman.conf
}

system_upgrade() {
    log "Updating the system (pacman -Syu)"
    run sudo pacman -Syu --noconfirm
}

# install_pkgs PKG...: packages found in the repositories go through pacman,
# the rest through the AUR helper. One failing package doesn't stop the rest.
install_pkgs() {
    local repo=() aur=() p
    for p in "$@"; do
        if pacman -Qq "$p" >/dev/null 2>&1; then
            continue
        elif pacman -Si "$p" >/dev/null 2>&1; then
            repo+=("$p")
        else
            aur+=("$p")
        fi
    done

    if [ ${#repo[@]} -gt 0 ]; then
        log "Installing from the repositories: ${repo[*]}"
        if ! run sudo pacman -S --needed --noconfirm "${repo[@]}"; then
            warn "installing them together failed, trying one at a time"
            for p in "${repo[@]}"; do
                run sudo pacman -S --needed --noconfirm "$p" || warn "could not install $p"
            done
        fi
    fi

    if [ ${#aur[@]} -gt 0 ]; then
        if [ -z "$AUR_HELPER" ]; then
            warn "no AUR helper, skipped: ${aur[*]}"
            return 0
        fi
        log "Installing from the AUR with $AUR_HELPER: ${aur[*]}"
        for p in "${aur[@]}"; do
            run "$AUR_HELPER" -S --needed --noconfirm "$p" || warn "could not build $p from the AUR"
        done
    fi
}

install_everything() {
    install_pkgs "${DESKTOP_PKGS[@]}"
    if $MINIMAL; then
        log "--minimal: skipping ${APP_PKGS[*]}"
    else
        install_pkgs "${APP_PKGS[@]}"
    fi
}
