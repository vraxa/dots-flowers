#!/usr/bin/env bash
# dots-flowers on CachyOS: installs niri and everything around it, then copies
# the configs. Safe to run again. See --help for the options.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/lib/common.sh"
. "$HERE/lib/pacman.sh"

parse_args "$@"
require_distro '^cachyos$' "CachyOS"
preflight

system_upgrade

# CachyOS has paru in its own repository, and multilib is on out of the box.
if ! find_aur_helper; then
    log "Installing the paru AUR helper"
    run sudo pacman -S --needed --noconfirm paru
    AUR_HELPER=paru
fi
$MINIMAL || enable_multilib

install_everything

deploy_files
personalise
set_login_shell
enable_login_manager
finish
