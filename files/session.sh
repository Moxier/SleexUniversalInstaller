#!/bin/sh
# Started by Hyprland at every Sleex login (see ~/.config/sleex/custom/installer.lua). $1 is box or native.
STATE=$(cd "$(dirname "$0")/.." && pwd)
. "$STATE/sleex.conf"

if [ "$1" = box ]; then
    # Host apps start through systemd or D-Bus on the host: tell those where this session's screen is.
    /usr/local/bin/dbus-update-activation-environment

    # Claim the portals first, or the host starts its own, which cannot talk to Hyprland.
    /usr/lib/xdg-desktop-portal-hyprland &
    /usr/lib/xdg-desktop-portal-gtk -r &
    [ ! -x /usr/bin/voxel ] || /usr/bin/voxel --portal &
    sleep 1
    /usr/lib/xdg-desktop-portal -r &

    # The box has no systemd of its own to run these two services.
    pkill -x hypnos
    hypnos daemon &
    lock="type='signal',interface='org.freedesktop.login1.Session',member='Lock'"
    pkill -f "member='Lock'"
    dbus-monitor --system "$lock" | while read -r line; do
        case $line in *member=Lock*) qs -p /usr/share/sleex ipc call lock lock ;; esac
    done &
fi

if [ -e "$STATE/look-pending" ]; then
    # The shell has to be up to repaint itself.
    n=0
    until qs -p /usr/share/sleex ipc show >/dev/null 2>&1 || [ $n -ge 30 ]; do sleep 1; n=$((n + 1)); done
    [ "$1" = box ] || { hypnos install && hypnos enable && hypnos start; }
    switch=/usr/share/sleex/scripts/colors/switchwall.sh
    bash $switch "/usr/share/backgrounds/sleex/${WALLPAPER:-twentySix.jpg}" --mode "${MODE:-dark}"
    [ -z "${ACCENT:-}" ] || { sleep 2; bash $switch --noswitch --color "$ACCENT" --mode "${MODE:-dark}"; }
    rm -f "$STATE/look-pending"
fi

if [ -e "$STATE/tour-pending" ]; then
    rm -f "$STATE/tour-pending"
    sleex-welcome-screen
fi
wait
