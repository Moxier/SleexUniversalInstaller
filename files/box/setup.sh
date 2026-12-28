#!/bin/sh
# Connects the Arch box to the host: apps, shell, password checks, fonts. Runs as the user, inside the box.
set -eu
cd "$(dirname "$0")"
sudo install -Dm755 -t /usr/local/bin sleex-box host-run host-pipe host-shell host-auth host-apps foot kitty dbus-update-activation-environment systemctl pkexec

# The box has no copy of your password, so the lock screen and admin prompts ask the host.
pam=usr/share/sleex/modules/lockscreen/pam/password.conf helper=usr/lib/polkit-1/polkit-agent-helper-1
echo 'auth required pam_exec.so quiet expose_authtok /usr/local/bin/host-auth' | sudo tee /$pam >/dev/null
sudo install -m755 polkit-agent-helper-1 /$helper
grep -q "^NoUpgrade = $pam" /etc/pacman.conf || sudo sed -i "/^\[options\]/a NoUpgrade = $pam $helper" /etc/pacman.conf

printf '<?xml version="1.0"?>\n<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">\n<fontconfig><dir>/run/host/usr/share/fonts</dir></fontconfig>\n' |
    sudo tee /etc/fonts/conf.d/99-host-fonts.conf >/dev/null
