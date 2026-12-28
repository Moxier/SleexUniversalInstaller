#!/bin/sh
# Sleex universal installer: detects the system, shows the settings, then installs what was chosen.
#   ./install.sh                  choose in a window, or in the terminal when no window can open
#   ./install.sh --tui            choose in the terminal
#   ./install.sh --config FILE    install a saved sleex.conf without asking
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
STATE=${XDG_STATE_HOME:-$HOME/.local/state}/sleex-installer
CONF=$STATE/sleex.conf
BOX=sleex

say() { printf '\n\033[1;35m==>\033[0m \033[1m%s\033[0m\n' "$*"; }
die() { printf '\n\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

screen=${WAYLAND_DISPLAY:-}${DISPLAY:-}
# Started from a file manager: the password prompt and the progress still need a terminal.
if [ $# = 0 ] && [ ! -t 0 ] && [ -n "$screen" ]; then
    for term in xdg-terminal-exec 'x-terminal-emulator -e' 'konsole -e' 'gnome-terminal --' 'kgx --' 'xfce4-terminal -x' foot kitty 'alacritty -e' 'xterm -e'; do
        # shellcheck disable=SC2086 # the terminal and its flag are two words
        # --window means nothing by itself; it keeps the copy in the terminal from coming back here.
        ! have "${term%% *}" || exec $term sh -c '"$0" --window; printf "\nPress Enter to close. "; read -r _' "$HERE/install.sh"
    done
    die "open a terminal and run $HERE/install.sh there"
fi

[ "$(id -u)" != 0 ] || die "run this as your normal user, not root (it asks for sudo when needed)"
[ "$(uname -m)" = x86_64 ] || die "Sleex is only packaged for x86_64, this machine is $(uname -m)"
have sudo || die "sudo is required"

ID=unknown ID_LIKE='' PRETTY_NAME=Linux
[ ! -r /etc/os-release ] || . /etc/os-release

# ── what is this system? ─────────────────────────────────────────────────────

# Derivatives that hold packages back break Sleex's prebuilt Qt plugins, so they get the box.
native_ok() {
    have pacman || return 1
    case $ID in
        arch | archlinux | axos | endeavouros | cachyos | garuda | artix | arcolinux) return 0 ;;
        *) return 1 ;;
    esac
}

detect_keyboard() {
    kb=''
    [ ! -r /etc/vconsole.conf ] || kb=$(sed -n 's/^XKBLAYOUT=//p' /etc/vconsole.conf | tr -d "\"'")
    [ -n "$kb" ] || [ ! -r /etc/default/keyboard ] || kb=$(sed -n 's/^XKBLAYOUT=//p' /etc/default/keyboard | tr -d "\"'")
    [ -n "$kb" ] || ! have localectl || kb=$(localectl status 2>/dev/null | sed -n 's/^ *X11 Layout: *//p')
    echo "${kb:-us}"
}

# ── choices ──────────────────────────────────────────────────────────────────

# The box cannot tell which browser you use here, so look it up on this side.
browser=$(xdg-settings get default-web-browser 2>/dev/null || true)
[ -n "$browser" ] || browser=$(grep -ls '^MimeType=.*x-scheme-handler/https' /usr/share/applications/*.desktop \
    /var/lib/flatpak/exports/share/applications/*.desktop "$HOME"/.local/share/flatpak/exports/share/applications/*.desktop | head -n1)
browser=$(basename "${browser%.desktop}")

mkdir -p "$STATE"
if [ "${1:-}" = --config ]; then
    [ -r "${2:-}" ] || die "cannot read config '${2:-}'"
    [ "$2" -ef "$CONF" ] || cp "$2" "$CONF"
else
    if [ ! -e "$CONF" ]; then
        {
            echo "METHOD='$(native_ok && echo native || echo box)'"
            echo "KEYBOARD='$(detect_keyboard)'"
            [ -n "$browser" ] || echo "BROWSER='firefox'"
        } >"$CONF"
    fi
    choose() {
        SLEEX_DISTRO=$PRETTY_NAME SLEEX_NATIVE=$(native_ok && echo 1 || echo 0) "$HERE/bin/sleex-$1" "$CONF" "$HERE/files/options"
    }
    status=2
    if [ "${1:-}" != --tui ] && [ -n "$screen" ]; then
        status=0
        echo "Opening the installer window. To stay in the terminal: $0 --tui"
        # Someone who turned animations off in their desktop gets a window that holds still.
        [ "$(gsettings get org.gnome.desktop.interface enable-animations 2>/dev/null)" != false ] || export SLEEX_STILL=1
        choose gui 2>"$STATE/gui.log" || status=$?
    fi
    # 0 is install and 3 is quit. Anything else means no window: no Vulkan, an old glibc, a missing library.
    if [ $status != 0 ] && [ $status != 3 ]; then
        status=0
        choose tui || status=$?
    fi
    [ $status = 0 ] || { echo "Nothing was installed. Your choices are kept in $CONF"; exit 0; }
fi

METHOD=$(sed -n "s/^METHOD='\(.*\)'$/\1/p" "$CONF")
[ "$METHOD" != native ] || native_ok || die "a native install needs an up-to-date Arch-based system; use METHOD='box'"

# The target half runs from here: inside the box only the home folder is certain to be shared.
rm -rf "$STATE/files"
cp -r "$HERE/files" "$STATE/files"

say "Sleex on $PRETTY_NAME (method: $METHOD)"
sudo true
# The downloads outlast sudo's memory, and nobody is there to retype the password at the end.
while sleep 60 && kill -0 $$ 2>/dev/null; do sudo -n true 2>/dev/null || break; done >/dev/null 2>&1 &
trap 'kill $! 2>/dev/null' EXIT

# ── native: this system is Arch ──────────────────────────────────────────────

if [ "$METHOD" = native ]; then
    sh "$STATE/files/target.sh" "$CONF" "$browser"
    say "Done. Log out and pick \"Sleex\" on the login screen."
    exit 0
fi

# ── box: an Arch container holds Sleex, this system shows it ─────────────────

install_podman() {
    if have apt-get; then sudo apt-get update && sudo apt-get install -y podman uidmap curl
    elif have rpm-ostree; then die "this image has no podman; add it with 'rpm-ostree install podman', reboot and run this again"
    elif have dnf; then sudo dnf install -y podman curl
    elif have zypper; then sudo zypper --non-interactive install podman curl
    elif have pacman; then sudo pacman -S --needed --noconfirm podman curl
    elif have xbps-install; then sudo xbps-install -Sy podman curl
    elif have apk; then sudo apk add podman shadow-uidmap fuse-overlayfs curl
    elif have emerge; then sudo emerge --noreplace app-containers/podman net-misc/curl
    elif have eopkg; then sudo eopkg install -y podman curl
    elif have nix-env; then die "enable it in configuration.nix: virtualisation.podman.enable = true; then run this again"
    else die "no known package manager here; install podman, then run this again"
    fi
}

say "Preparing podman and distrobox"
{ have podman && have curl; } || install_podman

# Distro packages range from too old for today's Arch image to a rewritten 2.0, so bring the tested one.
# shortcut: pinned version, raise it if a future Arch image stops starting.
DBX_VERSION=1.8.2.6
DBX_SHA256=693c85f44720f9c2be8691141eaa1dc2773ee37e63ae02fff8b838dcf54c413e
DBX=$STATE/distrobox-$DBX_VERSION/distrobox
if [ ! -x "$DBX" ]; then
    curl -fsSL "https://github.com/89luca89/distrobox/archive/refs/tags/$DBX_VERSION.tar.gz" -o "$STATE/distrobox.tar.gz"
    echo "$DBX_SHA256  $STATE/distrobox.tar.gz" | sha256sum -c - >/dev/null || die "the distrobox download is damaged, run this again"
    tar -xzf "$STATE/distrobox.tar.gz" -C "$STATE"
    rm "$STATE/distrobox.tar.gz"
fi

# Rootless containers need a range of sub-ids; some distros never assign one.
for f in /etc/subuid /etc/subgid; do
    grep -qs "^$(id -un):" $f || {
        next=$(awk -F: '{ e = $2 + $3; if (e > m) m = e } END { print (m > 100000) ? m : 100000 }' $f 2>/dev/null || echo 100000)
        echo "$(id -un):$next:65536" | sudo tee -a $f >/dev/null
        fresh_ids=1
    }
done
[ -z "${fresh_ids:-}" ] || podman system migrate

if ! podman container exists $BOX; then
    say "Creating the Arch box"
    nvidia=''
    [ ! -e /proc/driver/nvidia/version ] || nvidia=--nvidia
    # The host's cgroup view is how polkit recognises that Sleex belongs to your login session.
    DBX_CONTAINER_MANAGER=podman "$DBX" create --yes --no-entry $nvidia --additional-flags "--cgroupns host" \
        --name $BOX --image docker.io/library/archlinux:base-devel </dev/null
fi

say "Installing Sleex in the box (a few GB the first time)"
DBX_CONTAINER_MANAGER=podman "$DBX" enter --name $BOX -- sh "$STATE/files/target.sh" "$CONF" "$browser"

say "Adding Sleex to the login screen"
sed "s|@DISTROBOX@|$DBX|" "$HERE/files/sleex-session" >"$STATE/sleex-session"
if [ "$ID" = nixos ]; then
    install -Dm755 "$STATE/sleex-session" "$HOME/.local/bin/sleex-session"
    say "Done. NixOS ignores session files: log in on a TTY and run ~/.local/bin/sleex-session"
    exit 0
fi
sudo mkdir -p /usr/local/bin
sudo install -m755 "$STATE/sleex-session" /usr/local/bin/sleex-session
# Image-based systems keep /usr read-only; login managers also read /usr/local/share.
sessions=/usr/share/wayland-sessions
sudo mkdir -p $sessions 2>/dev/null && sudo test -w $sessions || sessions=/usr/local/share/wayland-sessions
sudo mkdir -p $sessions
sudo install -m644 "$HERE/files/sleex.desktop" $sessions/sleex.desktop

if [ -e /etc/systemd/system/display-manager.service ] || [ -e /etc/X11/default-display-manager ] || pgrep -x 'gdm|gdm3|sddm|lightdm|greetd|ly|lxdm|cosmic-greeter' >/dev/null 2>&1; then
    say "Done. Log out and pick \"Sleex\" on the login screen."
else
    say "Done. No login screen found here: log in on a TTY and run sleex-session"
fi
