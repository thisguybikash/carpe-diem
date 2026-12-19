# Carpe Diem

Your age, ticking in real time. A macOS screen saver, remade from
[Motivation](https://github.com/soffes/motivation).

<img src="docs/screenshot.png" width="640" alt="Carpe Diem showing an age of 25.63 years with the caption YEARS LIVED">

## Why I remade Motivation as Carpe Diem

I've used Motivation as my screen saver for years. The original repo hasn't been
updated since 2015, and on my Apple Silicon MacBook it had become laggy and jittery.
So I decided to remake it for modern macOS and gave it a new name, Carpe Diem.

All credit for the original app goes to [Sam Soffes](https://github.com/soffes/motivation),
and to Alex MacCaw for the Chrome extension that inspired it. This remake is a fork of
the original and keeps its MIT license.

## Features

- Smooth on Apple Silicon: native arm64, synced to your display's refresh rate, around 1–2% CPU.
- Digits tick exactly like Motivation. An odometer-style roll is available in Options.
- Five counters: age, time remaining, percent of life lived, percent of life remaining, days alive.
- Birth date, time and time zone, so the count is exact wherever you are.
- 2 to 10 decimals, with the Light, Moderate and Terrifying presets from Motivation.
- Fonts (SF Pro, SF Mono, New York), weights, a size slider, text color, true black or gradient backgrounds.
- A caption under the number, aligned left, center or right of it.
- Optional slow drift to protect OLED and mini-LED screens from burn-in.
- Saves energy on battery and in Low Power Mode.
- Your Motivation settings carry over automatically.
- No network access, no tracking. Everything stays on your Mac.

## Installation

Carpe Diem needs a Mac with Apple Silicon (M1 or later) running macOS 14 Sonoma or later.

1. **[Download the latest release](https://github.com/thisguybikash/carpe-diem/releases/latest)** (`Carpe-Diem-x.y.z.zip`).
2. Unzip it and double-click **Carpe Diem.saver**. Choose **Install for this user only**.
3. macOS blocks it the first time. Click **Done**, not *Move to Trash*.
4. Open **System Settings → Privacy & Security**, scroll to **Security** and click **Open Anyway**.
   Confirm with Touch ID or your password.
5. In **System Settings → Wallpaper → Screen Saver…**, pick **Carpe Diem** and click **Options…** to set your birthday.

macOS asks because Carpe Diem isn't notarized by Apple, which needs a paid developer account.
You only allow it once per version.

### Updating

Repeat steps 1–4 with the new version. macOS asks to replace the old one.

### Coming from Motivation?

Your birthday and level carry over automatically. Once Carpe Diem is working, you can delete
the old `Motivation.saver` from `~/Library/Screen Savers` (installed for you) or
`/Library/Screen Savers` (installed for all users, asks for your password).

### Uninstalling

Delete `~/Library/Screen Savers/Carpe Diem.saver`. To clear it from memory immediately, log out and back in.

### Prefer not to trust a download?

Build it yourself (see below). Locally built copies don't show the warning.

## Building

You need the Xcode Command Line Tools (or Xcode) with Swift 6.

```bash
git clone https://github.com/thisguybikash/carpe-diem
cd carpe-diem
swift test
scripts/build.sh
```

This produces `build/Carpe Diem.saver`. Double-click it to install.

To try it without installing, run it in a window:

```bash
swift run CarpeDiemPreview "build/Carpe Diem.saver" --birthday 2001-05-03 --hud
```

Press ⌘, for the Options sheet. All preview flags are listed at the top of
`Sources/CarpeDiemPreview/main.swift`, including `--measure 10` for frame rate and CPU numbers.

### Project layout

| Path | What's there |
|---|---|
| `Sources/CarpeDiemCore` | Age math, counter formatting, settings and Motivation migration. Pure Foundation, unit tested. |
| `Sources/CarpeDiemSaver` | The screen saver view, Core Animation renderer, options sheet and macOS lifecycle fixes. |
| `Sources/CarpeDiemPreview` | A small app that loads the built `Carpe Diem.saver` in a window. |
| `Tests/CarpeDiemCoreTests` | Swift Testing tests. |
| `scripts/build.sh` | Builds, wraps and ad-hoc signs `build/Carpe Diem.saver`. |

Releases are built by GitHub Actions when a `vX.Y.Z` tag matching `VERSION` is pushed.

## License

MIT. See [LICENSE](LICENSE).
