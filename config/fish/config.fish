# CachyOS ships its own fish setup (aliases, and fastfetch as the greeting).
# On other distros only the greeting is recreated here.
if test -f /usr/share/cachyos-fish-config/cachyos-config.fish
    source /usr/share/cachyos-fish-config/cachyos-config.fish
else
    function fish_greeting
        command -q fastfetch; and fastfetch
    end
end

fish_add_path -g $HOME/.local/bin
