<div align="center">

# serpantinum-KDE

**A [Quickshell](https://quickshell.org) shell for KDE Plasma 6 on Wayland** <br>
[serpantinum](https://github.com/ilyamiro/serpantinum) re-built for KDE — bar, dock, launcher,
notifications and the panels below, all coloured from your wallpaper by matugen

<br>

[![KDE Plasma](https://img.shields.io/badge/KDE%20Plasma-6-1d99f3?style=for-the-badge&labelColor=0e0e11&logo=kdeplasma&logoColor=white)](https://kde.org/plasma-desktop/)
[![Wayland](https://img.shields.io/badge/Wayland-only-ffbc00?style=for-the-badge&labelColor=0e0e11&logo=wayland&logoColor=white)](https://wayland.freedesktop.org/)
[![Arch Linux](https://img.shields.io/badge/Arch%20Linux-packaged-1793d1?style=for-the-badge&labelColor=0e0e11&logo=archlinux&logoColor=white)](https://archlinux.org/)
[![Quickshell](https://img.shields.io/badge/Quickshell-0.3.1%2B-b4a1ff?style=for-the-badge&labelColor=0e0e11&logo=qt&logoColor=white)](https://quickshell.org)
[![Licence](https://img.shields.io/badge/Licence-AGPL--3.0--or--later-c3423f?style=for-the-badge&labelColor=0e0e11)](LICENSE)

<br>

<img src="docs/screenshots/overview.webp" alt="serpantinum-KDE on the desktop" width="100%">

</div>

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/mj0x0/quickshell-rice-mj0x0/main/install.sh)"
```

No clone needed — the script fetches one into `~/.local/share/serpantinum-kde/src` and runs from
there. Use that exact form rather than `curl … | bash`: it keeps your terminal on stdin, which is
what lets the installer ask you anything. From a checkout, `./install.sh` does the same thing.

Needs Quickshell 0.3.1 or newer and a Plasma 6 Wayland session. The installer checks every
dependency and offers to install what is missing, then starts it with `qs -n -c serpantinum-kde`.

**Log out and back in afterwards.** The shell itself starts straight away, but four pieces are
read once when the session begins and cannot appear before then: the global shortcut actions, the
task switcher, the Plasma wallpaper plugin and the lock screen. A black desktop right after
installing means exactly this, and nothing worse. The installer lists them again when it finishes.

**Upgrading from an older install?** Run `migrate` first. It finds stale files from previous
versions, autostart entries that no longer point at the installed shell, and old backup
directories — then reports all of it and changes nothing until you agree:

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/mj0x0/quickshell-rice-mj0x0/main/install.sh)" _ migrate
```

The `_` stands in for `$0`; anything after it is passed to the installer. From a checkout it is
just `./install.sh migrate`. Run the plain installer afterwards.

**Updating** is **Settings → Update**: it lists the commits since the one you installed and
applies them without a terminal unless the update needs new packages.

## Not a 1:1 port

The look is [serpantinum](https://github.com/ilyamiro/serpantinum)'s, rebuilt for KDE.
These have no upstream counterpart, or exist there only in a form KDE cannot use:

| | |
|---|---|
| Wallpaper plugin | a real Plasma wallpaper plugin, 47 shader transitions, video wallpapers |
| Lock screen | a real Plasma greeter package, Classic or Dashboard, picked at install time |
| Application themes | matugen themes the apps you tick in Settings, nothing you do not |
| Theme picker | 95 palettes previewed live across the whole running shell — and KDE with it — as the selection moves; Enter applies, Escape puts it back |
| Dock previews | live window thumbnails over KWin's screencast protocol |
| Wallhaven browser | search, preview and set wallpapers without leaving the shell |
| KDE Connect | phone battery and signal in the battery panel, with actions |
| Power panel | the profile at the core, every app holding the machine awake orbiting it — revoke any of them |
| Servers | containers and systemd units you self-host, the ports they listen on, stopped from the panel |

Plus a Bluetooth panel, a VPN/Wi-Fi network panel, a calendar with KDE's holidays, a
clipboard panel, a cheat sheet built from your own KDE shortcuts, and a Settings app for
all of it.

The rest is ported closely from upstream, often verbatim, down to the same reusable
controls. Where it differs it is because the backend had to change: the lyrics, screenshot
overlay, polkit agent, dock and lock screen all sit on KDE's own services rather than the
ones upstream targets.

## Screenshots

<details>
<summary><b>Bar, dock and the desktop</b></summary>

The bar on a top or side edge, the dock and its live window thumbnails, the KWin task switcher squared into the bar, and the desktop widgets with their redactor.

<div align="center">

| | |
|:---:|:---:|
| <img src="docs/screenshots/bar-plain.webp" alt="The bar, with the dock below"> | <img src="docs/screenshots/bar-osd.webp" alt="Volume, inline in the bar"> |
| **The bar, with the dock below** | **Volume, inline in the bar** |
| <img src="docs/screenshots/bar-vertical.webp" alt="On a side edge"> | <img src="docs/screenshots/dock.webp" alt="Dock"> |
| **On a side edge** | **Dock** |
| <img src="docs/screenshots/dock-preview.webp" alt="A live window thumbnail"> | <img src="docs/screenshots/task-switcher.webp" alt="Task switcher, attached to the bar"> |
| **A live window thumbnail** | **Task switcher, attached to the bar** |
| <img src="docs/screenshots/widgets.webp" alt="Desktop widgets and the redactor"> |  |
| **Desktop widgets and the redactor** |  |

</div>

</details>
<details>
<summary><b>Launcher, panels and Settings</b></summary>

Everything reachable from the bar or a global shortcut. The power panel is our own PowerDevil front end — every app holding the machine awake orbits the profile, and any of them can be revoked. The theme picker previews all 95 palettes across the running shell, and KDE with it, as the selection moves.

<div align="center">

| | |
|:---:|:---:|
| <img src="docs/screenshots/launcher.webp" alt="Launcher"> | <img src="docs/screenshots/dashboard.webp" alt="Calendar, clock and weather"> |
| **Launcher** | **Calendar, clock and weather** |
| <img src="docs/screenshots/system-panel.webp" alt="System panel — sliders, toggles, notifications, power"> | <img src="docs/screenshots/volume.webp" alt="Volume panel"> |
| **System panel — sliders, toggles, notifications, power** | **Volume panel** |
| <img src="docs/screenshots/power-status.webp" alt="Power panel — the profile at the core, inhibitors orbiting it"> | <img src="docs/screenshots/power-apps.webp" alt="Power panel — block or allow any app that holds the machine awake"> |
| **Power panel — the profile at the core, inhibitors orbiting it** | **Power panel — block or allow what holds the machine awake** |
| <img src="docs/screenshots/clipboard.webp" alt="Clipboard"> | <img src="docs/screenshots/focustime.webp" alt="Focus Time"> |
| **Clipboard** | **Focus Time** |
| <img src="docs/screenshots/theme-picker.webp" alt="Theme picker, off the bar"> | <img src="docs/screenshots/theme-picker-vertical.webp" alt="Theme picker, off a vertical bar"> |
| **Theme picker, off the bar** | **Theme picker, off a vertical bar** |
| <img src="docs/screenshots/cheatsheet.webp" alt="Cheat sheet — the shell's own keys"> | <img src="docs/screenshots/cheatsheet-kde.webp" alt="Cheat sheet — your KDE shortcuts"> |
| **Cheat sheet — the shell's own keys** | **Cheat sheet — your KDE shortcuts** |
| <img src="docs/screenshots/settings.webp" alt="Settings"> | <img src="docs/screenshots/kde-shortcuts.webp" alt="Every shell action ships unbound; bind them in System Settings"> |
| **Settings** | **Every action ships unbound — bind them in System Settings → Keyboard → Shortcuts → Serpantinum** |

</div>

</details>
<details>
<summary><b>Wallpaper</b></summary>

Three picker layouts, the Wallhaven browser, and the Plasma wallpaper plugin that backs all of them.

<div align="center">

| | |
|:---:|:---:|
| <img src="docs/screenshots/wallpaper-hand.webp" alt="Picker — Hand"> | <img src="docs/screenshots/wallpaper-slices.webp" alt="Picker — Slices"> |
| **Picker — Hand** | **Picker — Slices** |
| <img src="docs/screenshots/wallpaper-grid.webp" alt="Picker — Wall"> | <img src="docs/screenshots/wallhaven.webp" alt="Wallhaven browser"> |
| **Picker — Wall** | **Wallhaven browser** |
| <img src="docs/screenshots/plasma-plugin.webp" alt="The Plasma wallpaper plugin"> |  |
| **The Plasma wallpaper plugin** |  |

</div>

</details>
<details>
<summary><b>Media, timers and tools</b></summary>

The music popup's three tabs, the mini player under the bar, and the floating sidebar.

<div align="center">

| | |
|:---:|:---:|
| <img src="docs/screenshots/music.webp" alt="Music — equalizer"> | <img src="docs/screenshots/music-audio.webp" alt="Music — audio"> |
| **Music — equalizer** | **Music — audio** |
| <img src="docs/screenshots/music-lyrics.webp" alt="Music — lyrics"> | <img src="docs/screenshots/miniplayer.webp" alt="Mini player"> |
| **Music — lyrics** | **Mini player** |
| <img src="docs/screenshots/timer.webp" alt="Timer, stopwatch and pomodoro"> | <img src="docs/screenshots/sysmon.webp" alt="System monitor"> |
| **Timer, stopwatch and pomodoro** | **System monitor** |
| <img src="docs/screenshots/colour-picker.webp" alt="Colour picker"> | <img src="docs/screenshots/screenshot-overlay.webp" alt="Screenshot overlay"> |
| **Colour picker** | **Screenshot overlay** |

</div>

</details>
<details>
<summary><b>In motion</b></summary>

The bar rebuilt from Settings, one radius knob moving every surface at once, and the polkit agent. Every change lands live — nothing here is a reload.

<div align="center">

| |
|:---:|
| <img src="docs/screenshots/vid-bar-styles.webp" alt="The bar rebuilt live from Settings"> |
| **The bar rebuilt live from Settings — style, then the module layout** |
| <img src="docs/screenshots/vid-corner-radius.webp" alt="One radius knob, every surface"> |
| **One radius knob, every surface** |
| <img src="docs/screenshots/vid-polkit.webp" alt="Authentication prompt"> |
| **Authentication prompt** |

</div>

</details>

> The whole shell recolours from your wallpaper, theme or shell settings, so none of the colours here will look quite like yours.


## Layout

| | |
|---|---|
| `shell.qml` | the single entry point |
| `modules/` | the UI: bar, dock, launcher, panels, settings |
| `modules/widgets/` | serpantinum v2 desktop widgets on KDE: one layer-shell window per widget, the redactor (`qs ipc call redactor toggle` or right-click a widget) lays them out; clock faces first |
| `services/` | singletons and the shared v2 controls |
| `helpers/` | the script and Python backends the QML shells out to |
| `kwin/` | KWin scripts for workspace and window events |
| `plasma/` | lock screen package and the wallpaper plugin — see [plasma/](plasma/) |
| `extra/` | everything installed outside the shell — see [extra/](extra/) |

## IPC

Every panel and action is reachable over Quickshell's IPC, which is how the KDE global shortcuts
drive the shell:

```
qs ipc -p ~/.config/quickshell/serpantinum-kde/shell.qml call <target> <function> [args]
```

`qs ipc show` lists the live targets. **`show` is a `qs ipc` subcommand, so `call <target> show`
prints the interface instead of invoking it** — use `toggle` from the CLI.

| target | functions |
|---|---|
| `launcher`, `wallpaper`, `bluetooth`, `power`, `tray`, `cheatsheet`, `clipboard`, `themes`, `calendar`, `music`, `focustime` | `toggle` `show` `hide` |
| `notifcenter` | `toggle` `show` `hide` `clearAll` `list` |
| `network` | `toggle` `show` `hide` `vpn` `wifi` `ethernet` `servers` `openTab <tab>` |
| `volume` | `toggle` `show` `hide` `openTab <tab>` |
| `settings` | `toggle` `show` `hide` `open <page>` |
| `screenshot` | `toggle` `show` `hide` `edit` `state` |
| `record` | `toggle` `stop` `pause` `status` |
| `keepawake` | `toggle` `on` `off` |
| `dnd` | `toggle` `on` `off` `forMinutes <m>` `forOneHour` `forFourHours` `forSixHours` `untilEvening` `untilMorning` `untilMonday` |
| `osd` | `peek <kind>` `state` |
| `floating` | `toggle` `show` `hide` `openTab <i>` `setIndex <i>` `forceReload` |
| `redactor` (alias `widget-redactor`) | `activate` `open <mon> <id>` `toggle` `close` |
| `widgets-<monitor>` | `add` `remove` `move` `resize` `rotate` `opacity` `variant` `imagePath` `geometry` `bringToFront` `list` `save` `reload` `clear` `setRedactMode` |
| `topbar` | `forceReload` |
| `main` | `handleCommand <cmd> <target> <arg>` `hide` `current` |
| `memprobe` | `dump` — only with `debug.memProbe` set |

`widgets-<monitor>` is one target per screen, named after the output with non-alphanumerics
replaced by `_` (`widgets-HDMI-A-1`). Every function takes strings and returns a string.

Handy ones:

```
qs ipc -p <shell.qml> call record status          # recording state as JSON
qs ipc -p <shell.qml> call notifcenter list       # notification history as JSON
qs ipc -p <shell.qml> call dnd forMinutes 30
qs ipc -p <shell.qml> call network openTab vpn
```

## Contributing

Welcome — see [CONTRIBUTING.md](CONTRIBUTING.md). Every PR is tested by hand before it
is merged.

## Licence

AGPL-3.0-or-later. See [LICENSE](LICENSE), and [NOTICE](NOTICE) for what is borrowed and
from whom.
