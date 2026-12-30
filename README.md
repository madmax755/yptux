# yptux: YPT (Yeolpumta) study timer for Linux and Omarchy

**열품타 for Linux.** Time your study from the desktop with your existing
[YPT](https://yeolpumta.com) account: a native app, a tray icon, a mini player,
and a study-timer widget for the [Omarchy](https://omarchy.org) bar.

[![CI](https://github.com/madmax755/yptux/actions/workflows/ci.yml/badge.svg)](https://github.com/madmax755/yptux/actions/workflows/ci.yml)
[![Licence: GPL-3.0](https://img.shields.io/badge/licence-GPL--3.0-blue)](LICENSE)

![yptux on Omarchy: the app, with the study timer panel open on the bar](preview.png)

> **Unofficial and early.** Not affiliated with YPT, Yeolpumta or Pallo Inc. It
> uses an undocumented API that can change without warning, and using it may
> conflict with YPT's terms: your own account, at your own risk. It has been
> used with a real account through Google sign-in, but few people have tried it
> yet, so start with a short session and check that it shows up on your phone.
> [Reports welcome](https://github.com/madmax755/yptux/issues).

## Install

Each package is checked against its SHA-256 before anything is installed: if it
doesn't match, the install step doesn't run. Releases are
[immutable](https://docs.github.com/en/code-security/supply-chain-security/understanding-your-software-supply-chain/immutable-releases),
so a published package can't be swapped.

### Omarchy and Arch

```sh
curl -LO https://github.com/madmax755/yptux/releases/download/v0.1.2/yptux-0.1.2-1-x86_64.pkg.tar.xz
echo "4aa9e03e54228a5838aac3a222dedadd71080e6b20b7cb7acd423d3f796357e4  yptux-0.1.2-1-x86_64.pkg.tar.xz" | sha256sum -c &&
  sudo pacman -U ./yptux-0.1.2-1-x86_64.pkg.tar.xz
```

On Omarchy, then put the timer on your bar:

```sh
yptuxctl omarchy
```

### Debian and Ubuntu

```sh
curl -LO https://github.com/madmax755/yptux/releases/download/v0.1.2/yptux_0.1.2_amd64.deb
echo "3411cd248fa16887f2a2711a26854e31a4069b2f32e7ded69cecb200dd22c7c3  yptux_0.1.2_amd64.deb" | sha256sum -c &&
  sudo apt install ./yptux_0.1.2_amd64.deb
```

### Any other distribution

This installs into `~/.local`, without root:

```sh
curl -LO https://github.com/madmax755/yptux/releases/download/v0.1.2/yptux-0.1.2-linux-x64.tar.gz
echo "34eaed39ab54301a84062f115875efcd2ea4383cc8abe6613bfff00e05bc4bc1  yptux-0.1.2-linux-x64.tar.gz" | sha256sum -c &&
  tar xf yptux-0.1.2-linux-x64.tar.gz && ./yptux-0.1.2-linux-x64/install.sh
```

**Needs** an x86_64 machine, GTK 3 and glibc 2.35 or newer (Ubuntu 22.04, Debian
12, Fedora 36, Arch). `yptuxctl` uses `gdbus` or `busctl`. GNOME shows no tray
icons without the AppIndicator extension; without a tray, closing the window
quits.

## On Omarchy

![The bar widget and its panel, in a dark and a light theme](docs/screenshots/omarchy-panel.png)

The bar shows the running time. In the Quickshell bar widget:

| Do | To |
| --- | --- |
| Click | open the panel: today's goal, the clock, your subjects |
| Right-click | start or pause |
| Middle-click | open yptux |
| `↑` `↓` `Enter` | start a subject, or switch to it |
| `P` / `S` | pause or resume / stop |
| `M` / `O` | mini player / open the app |

- **Follows your theme**, colours and corners, live (Settings > Theme > System).
- **Pauses when you lock**, if you turn it on in Settings. This needs the bar
  widget, because Omarchy tells nobody else about its lock screen.
- **Mini player** floats itself on Hyprland, pinned in the top right corner.

Choose what the bar shows:

```sh
omarchy bar set yptux.timer label today        # or session, none
omarchy bar set yptux.timer showSubject true --json
```

Hotkeys go in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + Y", "Study timer: start or pause", "yptuxctl toggle")
o.bind("SUPER + CTRL + Y", "Study timer", { panel = "yptux.timer" })
```

The widget can also be added as an Omarchy plugin, from this repository:

```sh
omarchy plugin add https://github.com/madmax755/yptux.git --enable
```

That adds only the widget. It needs the app, so install the package above too.

## What the app does

![Stats: heatmap, streak and day timeline](docs/screenshots/stats.png)

- **Timer** per subject: start, switch, pause, stop. A session started on your
  phone is picked up here, and the other way round.
- **Keeps your time.** The session survives a crash. If YPT can't be reached,
  finished sessions wait on disk and are sent when you are back online.
- **Desktop integration:** tray icon, notifications, keyring, mini player, and
  pausing when the computer sleeps.
- **Stats:** 26-week heatmap, streak, week comparison, day timeline, ranking.
- **Groups:** who is studying right now, and rankings.
- **Plan:** D-days and to-dos. **Pomodoro** with long breaks.

It deliberately has no way to add study time that wasn't timed.

## Signing in

**Email** works right away. YPT accounts made with **Google** need a Google OAuth
client, because yptux doesn't ship someone else's:

1. In the [Google Cloud console](https://console.cloud.google.com/auth/clients),
   create a project and an OAuth client of type **Desktop app**. Add yourself as
   a test user if asked.
2. In yptux, choose *Continue with Google* and paste the client ID and secret.

Use the Google account that is already linked to YPT: YPT may create a new
account for one it doesn't know. Kakao, Naver and Apple are not supported.

**Privacy:** yptux talks to YPT's server, and to Google if you sign in that way.
No analytics. Your password is sent to YPT only and never stored. The login token
is kept in your keyring (GNOME Keyring, KWallet), or in a file only you can read
if there is none.

## Keyboard and scripting

In the app: `Space` start or pause, `S` stop, `1`–`9` start a subject, `Ctrl+M`
mini player, `F1` for the rest.

`yptuxctl toggle|start <id>|stop|show|mini|status` controls it from anywhere,
Wayland included; bind it to a global shortcut in your desktop's settings. It
starts yptux in the background if needed (`yptux --hidden` does the same at
login).

Status bars can watch `$XDG_RUNTIME_DIR/yptux.json`, which is rewritten whenever
the timer changes ([fields](lib/platform/status_file.dart)), or poll `yptuxctl
status`. For Waybar:

```json
"custom/yptux": {
  "exec": "yptuxctl status --waybar", "return-type": "json",
  "interval": 5, "on-click": "yptuxctl toggle"
}
```

## Remove

```sh
yptuxctl omarchy remove                  # or: omarchy plugin remove yptux.timer
sudo pacman -R yptux                     # Debian, Ubuntu: sudo apt remove yptux
~/.local/lib/yptux/uninstall.sh          # if installed from the tarball
```

Settings and unsent sessions stay in `~/.config/yptux`, `~/.local/share/yptux`
and `~/.local/state/yptux`.

## Development

Needs Flutter 3.50 or newer, plus `clang cmake ninja-build pkg-config libgtk-3-dev`.

```sh
dart run tool/fake_server.dart                       # a pretend YPT with demo data
YPTUX_API_BASE=http://127.0.0.1:8787 flutter run -d linux   # demo@example.com / demo
flutter test
packaging/build.sh                                   # packages in dist/
tool/e2e.sh                                          # drives the built app
```

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains the layers, the rules they
follow and what is known about YPT's API.

## Credits and licence

GPL-3.0. Builds on [ypt_client](https://github.com/deveworld/ypt_client) (MIT) and
[Desky](https://github.com/huneyoliv/desky) (GPL-3.0), with feature ideas from
[Mpt](https://github.com/moonkip18/Mpt). See [NOTICE](NOTICE).
