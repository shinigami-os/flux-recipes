#!/bin/sh
# kira-sleex's %pre-build, run in the Sleex source tree with the recipe directory as $1: kept here because flux
# refuses (and before 26.12-8 silently cut) hooks past 4096 bytes, which skipped the last two lines below for weeks
recipe="$1"

# password_face.conf points at /lib/security/pam_howdy.so, but Kira keeps PAM modules
# under /usr/lib/security (kira-howdy's native pam_howdy.so lands there).
sed -i 's#/lib/security/pam_howdy.so#/usr/lib/security/pam_howdy.so#' \
    src/share/sleex/modules/lockscreen/pam/password_face.conf

# upstream sleex.desktop has Exec=sleex (raw binary, no env setup). regreet reads
# this file directly, so login never invoked kira-start-sleex, the wrapper that
# sets XDG_DATA_DIRS/DBUS_SESSION_BUS_ADDRESS - point the entry at it instead.
sed -i 's#^Exec=sleex$#Exec=/usr/bin/kira-start-sleex#' \
    src/share/wayland-sessions/sleex.desktop

# upstream throws Hyprland's own stdout/stderr away, so a crash here just
# looks like a silent bounce back to the greeter with no way to tell why
sed -i 's#start-hyprland -- --config /etc/sleex/hyprland.lua > /dev/null 2>&1#start-hyprland -- --config /etc/sleex/hyprland.lua#' \
    src/bin/sleex

# quickshell's threaded QSG render loop segfaults in libgallium on Intel iGPUs
# (crashes in its dedicated render thread right on Hyprland's own startup
# event, well before anything is on screen - the main thread gets as far as
# activating D-Bus portals fine). Forcing the single-threaded loop avoids the
# GL-context-across-threads class of bug entirely.
sed -i 's#QT_QPA_PLATFORM=wayland qs -p /usr/share/sleex#QT_QPA_PLATFORM=wayland QSG_RENDER_LOOP=basic qs -p /usr/share/sleex#' \
    src/etc/sleex/hyprland/execs.lua

# execs.lua asks Hyprland to load the cursor theme with `hyprctl setcursor` right after
# its start hook; on Kira that request segfaults Hyprland in an event-loop timer (found
# with a gdb backtrace) and the session bounces back to the greeter. The Line sets the
# theme through the environment instead, which is what this does for Sleex too.
sed -i '/hyprctl setcursor Bibata-Modern-Classic 24/d' src/etc/sleex/hyprland/execs.lua
printf '\nhl.env("XCURSOR_THEME", "Bibata-Modern-Classic")\nhl.env("XCURSOR_SIZE", "24")\n' >> src/etc/sleex/hyprland/env.lua

# every other apps.* default is a .desktop filename resolved through normal
# desktop-entry lookup, but apps.terminal is the one exception - the three
# call sites that read it (BackgroundContextMenu.qml, DesktopIconContextMenu.qml,
# SearchWidget.qml) all pass it straight to Quickshell.execDetached() as a raw
# argv[0] (plus a --working-directory flag only a real terminal binary
# understands), so the upstream default of "foot.desktop" is guaranteed ENOENT -
# it needs to be the actual binary name
sed -i 's/property string terminal: "foot\.desktop"/property string terminal: "foot"/' \
    src/share/sleex/modules/common/Config.qml

# Arch merges /usr, so /bin/fuzzel-emoji and /usr/bin/fuzzel-emoji are the same file
# there - Kira keeps /bin and /usr/bin separate, and Alpine's fuzzel only ships the
# real one at /usr/bin, so the emoji picker's hardcoded /bin path was just ENOENT
sed -i 's#/bin/fuzzel-emoji#/usr/bin/fuzzel-emoji#' \
    src/share/sleex/services/Emojis.qml

# Kira-only branding defaults - kept out of the upstream-bound fork branch so
# a PR from it stays invisible to non-Kira users
sed -i 's/property string ghUsername: "levraiardox"/property string ghUsername: "oxoghost01"/' \
    src/share/sleex/modules/common/Config.qml
sed -i 's/property string userDesc: "Today is a good day to have a good day!"/property string userDesc: "A Linux distribution you actually understand"/' \
    src/share/sleex/modules/common/Config.qml

# flameshot as the default interactive screenshot tool (kira-desktop-apps installs
# it everywhere) - a packaging-level default, not something upstream/AxOS users
# should get, so this stays a build-time patch here rather than a commit on the
# fork branch itself
sed -i "s#hl.dsp.exec_cmd('grim -g \"\$(slurp)\" - | swappy -f -')#hl.dsp.exec_cmd(\"flameshot gui\")#" \
    src/etc/sleex/hyprland/keybinds.lua
sed -i 's#hl.dsp.exec_cmd("/usr/share/sleex/scripts/grimblast.sh --freeze copy area")#hl.dsp.exec_cmd("flameshot gui")#' \
    src/etc/sleex/hyprland/keybinds.lua

# colors.json is written first, the palette and terminal work runs in the background - the
# same change as the matugen-fix PR on the fork, applied here until it reaches upstream main
grep -q 'update_wallpaper_config "$actual_wallpaper_path" &' src/share/sleex/scripts/colors/switchwall.sh \
    || patch -p1 < "$recipe/files/switchwall-speed.patch"

sh "$recipe/files/patch-palette.sh" src/share/sleex/scripts/colors
sh "$recipe/files/patch-defaults.sh" .
