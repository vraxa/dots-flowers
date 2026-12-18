#!/usr/bin/env bash
# dots-flowers on Arch Linux: works from a bare install (base + a user with
# sudo + network). Installs niri and everything around it, then copies the
# configs. Safe to run again. See --help for the options.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/lib/common.sh"
. "$HERE/lib/pacman.sh"

parse_args "$@"
require_distro '^arch$' "Arch Linux"
preflight

# Steam lives in multilib, which a fresh Arch install has switched off.
# Do it before the upgrade so the new repository is synced with it.
$MINIMAL || enable_multilib
system_upgrade

# Arch has no AUR helper in its repositories: build paru once with makepkg.
if ! find_aur_helper; then
    log "Building the paru AUR helper"
    run sudo pacman -S --needed --noconfirm base-devel git
    if $DRY_RUN; then
        echo "   [dry run] git clone https://aur.archlinux.org/paru-bin.git && makepkg -si"
    else
        build_dir=$(mktemp -d)
        git clone --depth 1 https://aur.archlinux.org/paru-bin.git "$build_dir/paru-bin"
        (cd "$build_dir/paru-bin" && makepkg -si --noconfirm)
        rm -rf -- "${build_dir:?}"
    fi
    AUR_HELPER=paru
fi

install_everything

deploy_files
personalise
set_login_shell
enable_login_manager
finish
