#!/bin/sh
# Runs on the Arch side (the system itself, or the box) as the user: packages, then settings.
set -eu

CONF=$1 HOST_BROWSER=${2:-}
FILES=$(cd "$(dirname "$0")" && pwd)
STATE=$(dirname "$CONF")

# Defaults first, so a short or older sleex.conf still works.
sed -n "s/^\([A-Z_]*\)|\([^|]*\)|.*/\1='\2'/p" "$FILES/options" >"$STATE/defaults.conf"
. "$STATE/defaults.conf"
. "$CONF"

say() { printf '\n\033[1;35m  ->\033[0m %s\n' "$*"; }
on() { [ "$1" = yes ]; }
json() { on "$1" && echo true || echo false; }

# These two end up inside Lua and shell code: refuse anything that is not what it claims to be.
case $KEYBOARD in '' | *[!a-z0-9,_-]*) echo "bad keyboard layout '$KEYBOARD', using us" >&2; KEYBOARD=us ;; esac
case $ACCENT in
    '' | \#[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]) ;;
    *) echo "bad accent colour '$ACCENT', following the wallpaper" >&2; ACCENT='' ;;
esac
case $SCALE in 1 | 1.25 | 1.5 | 1.75 | 2) ;; *) SCALE=1 ;; esac

# ── packages ─────────────────────────────────────────────────────────────────

if ! grep -q '^\[axos\]' /etc/pacman.conf; then
    say "Adding the AxOS package repository"
    # On a real Arch system this repo must never replace grub, plymouth or shim during -Syu.
    usage=''
    [ "$METHOD" = box ] || usage='Usage = Sync Search Install'
    printf '\n[axos]\nSigLevel = Optional TrustedOnly\n%s\nServer = https://www.axos-project.com/AxMirrors/$arch\n' "$usage" |
        sudo tee -a /etc/pacman.conf >/dev/null
fi

# On your own system pacman asks before upgrading it; in the box there is nothing to protect.
yes=--noconfirm
[ "$METHOD" = box ] || [ ! -t 0 ] || yes=''
# A power cut or closed terminal leaves pacman's lock behind, which would block every later try.
[ "$METHOD" = native ] || pgrep -x pacman >/dev/null || sudo rm -f /var/lib/pacman/db.lck
sudo pacman -Syu --needed $yes base-devel git

want='' skip='wlogout'  # Sleex lists wlogout but ships its own session menu and never calls it
part() { # part yes|no packages...
    choice=$1; shift
    if on "$choice"; then want="$want $*"; else skip="$skip $*"; fi
}
part "$CLIPBOARD" cliphist
part "$CAPTURE" hyprshot ksnip wf-recorder swappy tesseract tesseract-data-eng
part "$CALENDAR" khal vdirsyncer python-aiohttp-oauthlib
part "$BLUETOOTH" bluedevil bluez-utils
part "$MISSION" mission-center
part "$TRANSLATE" translate-shell
part "$BRIGHTNESS" ddcutil
part "$FINGERPRINT" fprintd
part "$TOUR" sleex-welcome-screen

# Needed by Sleex's scripts but missing from its package: theming (opencv), portals, fonts, video.
want="$want python-opencv xdg-desktop-portal-gtk imagemagick qrencode noto-fonts mesa"
! on "$EFFECTS" || want="$want easyeffects"
[ "$METHOD" = box ] || pacman -Qq pulseaudio >/dev/null 2>&1 || want="$want pipewire-pulse"

case $TERMINAL in foot) term_id=foot ;; kitty) want="$want kitty" term_id=kitty ;;
    alacritty) want="$want alacritty" term_id=Alacritty ;; ghostty) want="$want ghostty" term_id=com.mitchellh.ghostty ;;
    wezterm) want="$want wezterm" term_id=org.wezfurlong.wezterm ;; *) TERMINAL=foot term_id=foot ;; esac
case $FILES_APP in nautilus) want="$want nautilus" files_id=org.gnome.Nautilus ;; dolphin) want="$want dolphin" files_id=org.kde.dolphin ;;
    thunar) want="$want thunar" files_id=thunar ;; *) FILES_APP=voxel files_id=voxel ;; esac
case $EDITOR_APP in code) want="$want code" editor_id=code-oss ;; gnome-text-editor) want="$want gnome-text-editor" editor_id=org.gnome.TextEditor ;;
    *) EDITOR_APP=kwrite editor_id=org.kde.kwrite ;; esac
browser_id='' browser_cmd=''
[ "$BROWSER" != mine ] || [ -n "$HOST_BROWSER" ] || BROWSER=firefox
case $BROWSER in
    firefox | chromium) want="$want $BROWSER" browser_id=$BROWSER browser_cmd=$BROWSER ;;
    mine) browser_id=$HOST_BROWSER browser_cmd="gtk-launch $browser_id" ;;
esac

say "Installing the parts you chose"
# shellcheck disable=SC2086
sudo pacman -S --needed --noconfirm $want

# A few dependencies only exist in the AUR. One that fails to build is left out, not fatal.
failed=''
aur() {
    # Compare names: pacman also says yes when only the stand-in package from an earlier run provides it.
    if [ "$(pacman -Qq "$1" 2>/dev/null)" != "$1" ]; then
        say "Building $1 from the AUR"
        dir=$(mktemp -d)
        # Signing keys the package names go in a throwaway keyring, not yours.
        if ! { git clone -q --depth 1 "https://aur.archlinux.org/$1.git" "$dir/$1" &&
            (cd "$dir/$1" && export GNUPGHOME="$dir/gnupg" && mkdir -m700 "$GNUPGHOME" &&
                { makepkg --printsrcinfo | sed -n 's/.*validpgpkeys = //p' | xargs -r gpg --keyserver hkps://keyserver.ubuntu.com --recv-keys || true; } &&
                makepkg -si --noconfirm --needed); }; then
            rm -rf "$dir"
            failed="$failed $1" skip="$skip $1"
            return 1
        fi
        rm -rf "$dir"
    fi
}
for font in ttf-material-design-icons-extended ttf-readex-pro ttf-twemoji; do aur $font || true; done
if on "$FOLDERS"; then aur papirus-folders || true; else skip="$skip papirus-folders"; fi
if on "$FACE"; then { aur python-dlib && aur howdy-git; } || skip="$skip howdy-git"; else skip="$skip howdy-git"; fi

# Sleex hard-depends on every part. A stand-in package answers for the ones left out, so pacman
# stays consistent now and on later upgrades.
say "Installing Sleex"
dir=$(mktemp -d)
cat >"$dir/PKGBUILD" <<EOF
pkgname=sleex-left-out
pkgver=$(date +%Y%m%d%H%M%S)
pkgrel=1
pkgdesc="Stands in for the parts of Sleex left out in the installer"
arch=(any)
provides=($skip)
EOF
(cd "$dir" && makepkg -f >/dev/null 2>&1 && sudo pacman -U --noconfirm ./*.pkg.tar*)
rm -rf "$dir"
sudo pacman -S --needed --noconfirm sleex sleex-user-config

if [ "$METHOD" = native ] && on "$SERVICES" && [ -d /run/systemd/system ]; then
    say "Enabling system services"
    on "$BLUETOOTH" && sudo systemctl enable --now bluetooth || true
    sudo systemctl enable --now power-profiles-daemon || true
    # Two network managers fight over the same card, so only fill an empty seat.
    systemctl is-active -q systemd-networkd dhcpcd iwd connman || sudo systemctl enable --now NetworkManager || true
fi

[ "$METHOD" = native ] || sh "$FILES/box/setup.sh"

# ── settings ─────────────────────────────────────────────────────────────────

say "Applying your settings"
CFG=$HOME/.config

# Everything Sleex or its theming may write to, saved before the first touch.
cd "$HOME"
old=''
for p in .sleex .config/sleex .config/hypr .config/fish .config/fuzzel .config/Kvantum .config/matugen .config/foot .config/kitty \
    .config/gtk-3.0/gtk.css .config/gtk-4.0/gtk.css .config/qt5ct .config/qt6ct .config/kdeglobals .config/starship.toml .config/zed/themes; do
    [ ! -e "$p" ] || old="$old $p"
done
if [ -n "$old" ]; then
    backup=$STATE/backup-$(date +%Y%m%d-%H%M%S).tar.gz
    # shellcheck disable=SC2086
    tar -czf "$backup" $old
    echo "     existing settings saved to $backup"
fi

mkdir -p "$CFG/sleex/custom" "$HOME/.sleex" "$HOME/.local/state/sleex/user/generated/terminal"

bar_bottom=false; [ "$BAR" != bottom ] || bar_bottom=true
clock_on=true; [ "$CLOCK" != off ] || { clock_on=false; CLOCK=digital; }
time_format='hh:mm'; [ "$TIME" != 12h ] || time_format='h:mm AP'
clock_ink=light; [ "$MODE" != light ] || clock_ink=dark
palette=$PALETTE; static=false; [ -z "$ACCENT" ] || static=true

jq -nc --arg palette "$palette" --argjson static $static --arg accent "${ACCENT:-#9141AC}" --argjson transparency "$(json "$TRANSPARENCY")" \
    --arg term "$term_id" --arg files "$files_id" --arg editor "$editor_id" --arg browser "$browser_id" \
    --argjson bottom $bar_bottom --argjson barbg "$(json "$BAR_BACKGROUND")" --argjson barclock "$(json "$BAR_CLOCK")" --argjson autohide "$(json "$BAR_AUTOHIDE")" \
    --argjson dock "$(json "$DOCK")" --argjson clock $clock_on --arg clockfmt "$CLOCK" --arg clockink $clock_ink \
    --argjson weather "$(json "$WEATHER")" --argjson media "$(json "$MEDIA")" --argjson quote "$(json "$QUOTE")" \
    --arg wall "/usr/share/backgrounds/sleex/$WALLPAPER" --arg time "$time_format" --argjson night "$(json "$NIGHTLIGHT")" '
    {
      appearance: {transparency: $transparency, palette: {type: $palette, useStaticColors: $static, accentColorHex: $accent}},
      apps: ({terminal: "\($term).desktop", fileManager: "\($files).desktop", textEditor: "\($editor).desktop"}
             + if $browser == "" then {} else {webBrowser: "\($browser).desktop"} end),
      bar: {bottom: $bottom, background: $barbg, showClock: $barclock, autoHide: $autohide},
      background: {wallpaperPath: $wall, enableClock: $clock, clockFormat: $clockfmt, clockMode: $clockink,
                   enableWeatherWidget: $weather, enableMediaWidget: $media, enableQuote: $quote},
      dock: {enabled: $dock, pinnedApps: ([$files, $term, $browser] | map(select(. != "")))},
      display: {nightLightEnabled: $night},
      time: {format: $time}
    } | to_entries[] | "\(.key)\t\(.value | tojson)"' -r | while IFS="$(printf '\t')" read -r module value; do
    value=$(printf %s "$value" | sed "s/'/''/g")
    echo "INSERT INTO sleex_settings VALUES ('$module', '$value') ON CONFLICT(module) DO UPDATE SET config_json = json_patch(config_json, excluded.config_json);"
done >"$STATE/settings.sql"
{ echo "CREATE TABLE IF NOT EXISTS sleex_settings (module TEXT PRIMARY KEY, config_json TEXT);"; cat "$STATE/settings.sql"; } |
    sqlite3 -bail "$CFG/sleex/sleex_settings.db"
rm "$STATE/settings.sql"

# Idle: dim at half the time, lock on time, suspend at three times (on battery only).
idle=$(jq -nc --argjson m "$([ "$LOCK" = never ] && echo 0 || echo "$LOCK")" '
    ($m * 60) as $s | {rules: {
      dim:     {timeout: (if $s > 0 then $s / 2 else 300 end), enabled: ($s > 0), actions: "brightnessctl -s set 10", restore: "brightnessctl -r", on_battery: false},
      lock:    {timeout: (if $s > 0 then $s else 600 end), enabled: ($s > 0), actions: "loginctl lock-session", on_battery: false},
      suspend: {timeout: (if $s > 0 then $s * 3 else 1800 end), enabled: ($s > 0), actions: "qs -p /usr/share/sleex ipc call powerAction suspend", on_battery: true}}}')
{ cat "$HOME/.sleex/hypnos.json" 2>/dev/null || echo '{"enabled": true}'; } | jq --argjson new "$idle" '. * $new' >"$HOME/.sleex/hypnos.json.new"
mv "$HOME/.sleex/hypnos.json.new" "$HOME/.sleex/hypnos.json"

case $GAPS in none) gin=0 gout=0 ;; medium) gin=5 gout=10 ;; large) gin=8 gout=18 ;; *) gin=2 gout=4 ;; esac
case $ROUNDING in none) round=0 ;; medium) round=14 ;; large) round=22 ;; *) round=7 ;; esac
cat >"$CFG/sleex/custom/installer.lua" <<EOF
-- Written by the Sleex installer; running it again replaces this file. Put your own changes in general.lua.
hl.config({
    general = { gaps_in = $gin, gaps_out = $gout },
    decoration = { rounding = $round, blur = { enabled = $(json "$BLUR") } },
    animations = { enabled = $(json "$ANIMATIONS") },
    input = { kb_layout = "$KEYBOARD", touchpad = { natural_scroll = $(json "$NATURAL_SCROLL") } }
})
hl.on("hyprland.start", function() hl.exec_cmd("sh $STATE/files/session.sh $METHOD") end)
EOF
grep -qs 'custom/installer.lua' "$CFG/sleex/custom/general.lua" ||
    printf 'dofile(HOME .. "/.config/sleex/custom/installer.lua")\n' >>"$CFG/sleex/custom/general.lua"

bind() { printf 'hl.bind("%s", hl.dsp.exec_cmd("%s"), { desc = "%s" })\n' "$@"; }
{
    bind SUPER+Return "$TERMINAL" "Launch $TERMINAL (terminal)"
    bind SUPER+C "$EDITOR_APP" "Launch $EDITOR_APP (editor)"
    bind SUPER+X "$EDITOR_APP" "Launch $EDITOR_APP (editor)"
    bind SUPER+E "$FILES_APP" "Launch $FILES_APP (file manager)"
    [ -z "$browser_cmd" ] || bind SUPER+W "$browser_cmd" "Launch your browser"
    bind SUPER+I "qs -p /usr/share/sleex/settings.qml" "Launch Sleex Settings"
    bind SUPER+CTRL+V pavucontrol-qt "Launch volume control"
    ! on "$MISSION" || bind CTRL+SHIFT+Escape missioncenter "Launch Mission Center"
} >"$CFG/sleex/apps.lua"
printf 'hl.monitor({ output = "", mode = "preferred", position = "auto", scale = %s })\n' "$SCALE" >"$CFG/sleex/monitors.lua"

# Sleex's launcher copies these only when they are missing, and never the lock listener unit.
for d in foot kitty; do [ -e "$CFG/$d" ] || cp -r "/etc/skel/.config/$d" "$CFG/$d"; done
# Undo what earlier versions of this installer wrote: a path only the box has, in settings your real system reads too.
sed -i 's|^\(shell[= ]\)/usr/local/bin/host-shell$|\1fish|' "$CFG/foot/foot.ini" "$CFG/kitty/kitty.conf" 2>/dev/null || true
if [ "$METHOD" = box ]; then
    # Sleex's settings ask for fish. Without it on your real system, its terminals would not open there.
    [ -x /run/host/usr/bin/fish ] || sed -i '/^shell[= ]fish$/d' "$CFG/foot/foot.ini" "$CFG/kitty/kitty.conf" 2>/dev/null || true
else
    install -Dm644 /etc/skel/.config/systemd/user/sleex-lock-listener.service "$CFG/systemd/user/sleex-lock-listener.service"
fi

# Sleex's own first run forces its default wallpaper and dark mode; session.sh does that step with your choices.
first=$HOME/.local/state/sleex/user/first_run.txt
if [ ! -e "$first" ]; then
    echo "greeted by the installer" >"$first"
    ! on "$TOUR" || touch "$STATE/tour-pending"
fi
touch "$STATE/look-pending"

[ -z "$failed" ] || printf '\n\033[1;33mLeft out because they failed to build:\033[0m%s\nRun the installer again to retry.\n' "$failed"
