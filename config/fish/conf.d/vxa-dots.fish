# Part of dots-flowers. Delete this file to undo.

# ~/scripts on PATH (bash gets this from ~/.bashrc)
fish_add_path -g $HOME/scripts

# The same session variables the installer puts in ~/.profile. niri-session
# starts niri through your login shell, so with fish these are what niri gets.
if status is-login
    set -gx QT_QPA_PLATFORMTHEME qt6ct
    set -gx QT_STYLE_OVERRIDE Adwaita-Dark
    set -gx XCURSOR_SIZE 24
    set -gx XDG_CURRENT_DESKTOP niri
    set -gx XDG_SESSION_TYPE wayland
    set -gx XDG_SESSION_DESKTOP niri
    # GTK_THEME is switched off (2026-12-05): with it set, GNOME apps (Files, the
    # screen-share picker, zenity boxes) lose their styling and come up see-through.
    # Arc-Dark still applies, from ~/.config/gtk-3.0, gtk-4.0 and gsettings.
    # set -gx GTK_THEME Arc-Dark
end

# Powerline prompt (the bindings live in a different place on Fedora)
if status is-interactive
    for dir in /usr/share/powerline/bindings/fish /usr/share/powerline/fish
        if test -f $dir/powerline-setup.fish
            # powerline-setup reads $fish_key_bindings, which fish only sets later in
            # startup; without this every new terminal prints a "test: Missing argument" error
            set -q fish_key_bindings; or set -g fish_key_bindings fish_default_key_bindings
            command -q powerline-daemon; and powerline-daemon -q
            set -g fish_function_path $fish_function_path $dir
            powerline-setup
            break
        end
    end
end
