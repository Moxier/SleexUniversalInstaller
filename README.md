# Sleex universal installer

An installer for the [Sleex](https://github.com/AxOS-project/Sleex) desktop that works on any x86_64 Linux distro. It has a window and a terminal interface, both written in [Blood](https://github.com/anomalyco/blood).

This is just few command AI Generated piece of software to test Blood language for fun
please don't expect any bug fix or update

This is also not an official installer from AxOS,Sleex developer
Use it at your own risk

```bash
./install.sh
```

This opens a window. Where no window can open (no graphical session, no Vulkan driver, glibc older than 2.35, or a musl distro such as Alpine), the same settings open in the terminal. To choose the terminal yourself:

```bash
./install.sh --tui
```

The window is animated: the Sleex logo folds itself together, moves around with you, and reacts when you click it. Click or press Space to skip the intro. **Hold still** stops all of it. It also stays still when your desktop has animations turned off, or when the computer is too slow to draw it smoothly, such as a small virtual machine.

Pick what you want and start the install on the last page. The install itself runs in the terminal, where it asks for your password and shows its progress. When it is done, log out and choose **Sleex** on the login screen. Run it again any time to change something: your choices are remembered, and existing settings are backed up first.

## How it gets onto any distro

Sleex needs very new Hyprland, Quickshell and Qt packages that most distros do not have.

| Your system | What happens |
|---|---|
| Arch, EndeavourOS, CachyOS, Garuda, Artix, ArcoLinux, AxOS | Installed natively from the AxOS and Arch repositories |
| Everything else | Installed in an Arch container (podman + distrobox) that shows up on your normal login screen |

In the container version, terminals open your real shell, your own apps are in the launcher, and the lock screen and admin prompts check your real password. Your distro's packages are left alone apart from podman.

## Options without the interface

Choices are saved in `~/.local/state/sleex-installer/sleex.conf`. To install from a file:

```bash
./install.sh --config sleex.conf
```

Every option, with its default and allowed values, is in [files/options](files/options). Adding a line there adds it to both interfaces.

## Remove it (container version)

```bash
podman rm -f sleex
sudo rm /usr/share/wayland-sessions/sleex.desktop /usr/local/bin/sleex-session
```

On systems with a read-only `/usr` the first file is in `/usr/local/share/wayland-sessions`. Your old settings are in `~/.local/state/sleex-installer/backup-*.tar.gz`.

If an install was cut off by a crash or power cut and will not resume, run the first line and install again.

## Good to know

- Sleex's own packages from AxOS are not signed; the installer accepts them because upstream asks for that. Arch's packages are signed and checked.
- Three fonts and the folder colours come from the AUR and are built on your machine. Face unlock does too, and takes long.
- Sleex and your other desktop share one home folder. Sleex recolours GTK, Qt and terminal config files, so those colours can show up in the other desktop too.
- The desktop clock starts 1395 pixels from the left, so on a small or scaled screen it begins partly off the edge. Drag it back.
- NixOS and systems without a login screen: log in on a TTY and run `sleex-session`.
- On GNOME the installer window may have no title bar. Move it with Super and drag, leave with its Quit button.
- Logs of the last session: `~/.local/state/sleex-installer/session.log`. If the window did not open, `gui.log` beside it says why.

## Rebuild the interfaces

| Folder | What it is |
|---|---|
| `settings/` | What both share: the options, the saved choices, the exit status |
| `tui/` | The terminal interface, built as the static `bin/sleex-tui` |
| `gui/` | The window, built as `bin/sleex-gui`; it uses your system's graphics libraries. `scene.blood` is the animation, `mesh.blood` the logo as triangles |

`./build.sh` runs the tests and rebuilds both. It needs `blood` 0.0.25, clang and podman; everything the window needs to compile stays in a container.

## Licence

[GPL-3.0](LICENSE), like Sleex, whose logo the window uses. The programs in `bin/` contain parts of Blood and wgpu-native; their notices are in [licenses/](licenses).
