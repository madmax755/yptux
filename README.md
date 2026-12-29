# yptux

A fast, native-feeling study timer for the Linux desktop that works with your
existing [YPT (Yeolpumta)](https://yeolpumta.com) account.

![Timer](docs/screenshots/timer-dark.png)

> **Unofficial.** Not affiliated with YPT, Yeolpumta or Pallo Inc. It uses an
> undocumented API, which can change without warning, and using it may conflict
> with YPT's terms. Use your own account, at your own risk.

## What it does

- **Timer** per subject: start, switch, pause, stop. A session started on your
  phone is picked up here, and the other way round.
- **Never loses time.** The session survives a crash. If YPT can't be reached,
  finished sessions wait on disk and are sent once, when you are back online.
- **Linux integration:** tray icon, notifications, keyring, mini player on top
  of other windows, and pausing when the computer sleeps or (optionally) locks.
- **Stats:** 26-week heatmap, streak, week comparison, day timeline, ranking.
- **Groups:** who is studying right now, and rankings.
- **Plan:** D-days and to-dos. **Pomodoro** with long breaks.

It deliberately has no way to add study time that wasn't timed.

## Install

Needs glibc 2.34 or newer (Debian 12, Ubuntu 22.04, Fedora 35, or later) and
GTK 3. Build the packages (below), then:

```sh
sudo apt install ./dist/yptux_0.1.0_amd64.deb                  # Debian, Ubuntu
sudo pacman -U dist/yptux-0.1.0-1-x86_64.pkg.tar.xz            # Arch, Omarchy
# or, on any distribution, into ~/.local:
tar xf dist/yptux-0.1.0-linux-x64.tar.gz && ./yptux-0.1.0-linux-x64/install.sh
```

GNOME shows no tray icons unless you install the AppIndicator extension. Without
a tray, closing the window quits.

## Signing in

**Email** works right away. YPT accounts made with **Google** need a Google OAuth
client, because yptux doesn't ship someone else's:

1. In the [Google Cloud console](https://console.cloud.google.com/auth/clients),
   create a project and an OAuth client of type **Desktop app**. Add yourself as
   a test user if asked.
2. In yptux, choose *Continue with Google* and paste the client ID and secret.

Use the Google account that is already linked to YPT: YPT may create a new
account for one it doesn't know. Kakao, Naver and Apple are not supported.

Your password is sent to YPT only and never stored. The login token is kept in
your keyring (GNOME Keyring, KWallet), or in a file only you can read if there is
none.

## Keyboard and scripting

`Space` start or pause, `S` stop, `1`–`9` start a subject, `Ctrl+M` mini player,
`F1` for the rest.

`yptuxctl toggle|start <id>|stop|show|mini|status` controls the app from anywhere,
Wayland included; bind it to a global shortcut in your desktop's settings. It
starts yptux in the background if needed (`yptux --hidden` does the same at login).

Status bars can watch `$XDG_RUNTIME_DIR/yptux.json`, which is rewritten whenever
the timer changes ([fields](lib/platform/status_file.dart)), or poll `yptuxctl
status`. For Waybar:

```json
"custom/yptux": {
  "exec": "yptuxctl status --waybar", "return-type": "json",
  "interval": 5, "on-click": "yptuxctl toggle"
}
```

## Omarchy

```sh
yptuxctl omarchy          # puts the timer on the bar; "yptuxctl omarchy remove" takes it off
```

The bar shows the running time. Click it for a panel with today's goal and your
subjects, right-click to start or pause, middle-click to open yptux. In the panel:
arrows and `Enter` start or switch to a subject, `P` pauses, `S` stops, `M` is the
mini player, `O` opens yptux. To choose what the bar shows:

```sh
omarchy bar set yptux.timer label today        # or session, none
omarchy bar set yptux.timer showSubject true --json
```

Hotkeys go in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + Y", "Study timer: start or pause", "yptuxctl toggle")
o.bind("SUPER + CTRL + Y", "Study timer", { panel = "yptux.timer" })
```

yptux follows the desktop theme live, colours and corners (Settings > Theme >
System). The mini player floats itself, pinned in the top right corner. Pausing on
lock needs the bar widget, because Omarchy tells nobody else about its lock screen.

## Development

Needs Flutter 3.50 or newer, plus `clang cmake ninja-build pkg-config libgtk-3-dev`.

```sh
dart run tool/fake_server.dart                       # a pretend YPT with demo data
YPTUX_API_BASE=http://127.0.0.1:8787 flutter run -d linux   # demo@example.com / demo
flutter test
packaging/build.sh                                   # .deb and .tar.gz in dist/
tool/e2e.sh                                          # drives the built app
```

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains the layers, the rules they
follow and what is known about YPT's API.

## Credits and licence

GPL-3.0. Builds on [ypt_client](https://github.com/deveworld/ypt_client) (MIT) and
[Desky](https://github.com/huneyoliv/desky) (GPL-3.0), with feature ideas from
[Mpt](https://github.com/moonkip18/Mpt). See [NOTICE](NOTICE).
