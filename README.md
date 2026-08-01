# Axol

A tiny always-on-top desktop axolotl for macOS that reminds you to stand up, drink water, eat, and get your chores done.

Axol lives in the corner of your screen in a transparent, borderless window that floats above every other window, on every desktop Space, including over full-screen apps. The transparent area around the pet passes clicks straight through to whatever is underneath, so it never gets in your way.

## Features

- **Interactive**: click for random reactions (jump, spin, wiggle, squish), drag to move anywhere (position is remembered), right-click for the menu.
- **Alive**: blinking, breathing, gill flutters, glancing around, occasional hops, and it falls asleep with floating z's if you ignore it for 5+ minutes.
- **Reminders as speech bubbles**: stand/stretch every 50 minutes, water every 60, lunch at 12:00, dinner at 18:00, a chores nudge at 17:00 — all configurable. Click the pet to acknowledge; queued reminders show one at a time. Snooze for 30 minutes or 2 hours from the menu.
- **Color picker**: five presets (Iridescent Blue, Axolotl Pink, Seafoam, Lavender, Sunset Gold), a Custom option that opens the standard macOS color panel with live preview, and a Shimmer toggle for the animated iridescent effect. Your choice persists, and the Dock icon recolors to match.
- **Personalized greeting** from your macOS account name — nothing is hardcoded.
- **Polite**: Hide for 1 Hour (comes back on its own), Minimize to Dock (click the Dock icon to bring it back), optional Start at Login, quiet pop sound you can disable.
- Single Swift file, AppKit only, zero dependencies.

## Requirements

- macOS 13 or later
- Xcode Command Line Tools (`xcode-select --install`) for `swiftc`

## Install

```bash
git clone <this-repo>
cd axol
./build.sh
open ~/Applications/Axol.app
```

`build.sh` compiles into `~/Applications/Axol.app` by default; pass a different `.app` path as the first argument to override.

## Configuration

Config file: `~/Library/Application Support/Axol/config.json` (created on first run, editable from the right-click menu via Edit Settings, applied via Reload Settings or relaunch).

| Key | Default | Meaning |
|---|---|---|
| `standEveryMinutes` | `50` | Minutes between stand/stretch reminders |
| `waterEveryMinutes` | `60` | Minutes between water reminders |
| `lunchTime` | `"12:00"` | Daily lunch reminder, 24-hour `HH:MM` |
| `dinnerTime` | `"18:00"` | Daily dinner reminder |
| `choresTime` | `"17:00"` | Daily chores nudge |
| `soundEnabled` | `true` | Soft pop sound on reminders |
| `petHue` | `0.55` | Base color hue, 0–1 around the color wheel |
| `petSaturation` | `0.55` | Color intensity, 0–1 |
| `shimmer` | `true` | Animated iridescent hue shift and sheen |

Daily reminders have a 90-minute window; if the machine is asleep through the whole window, that day's reminder is skipped rather than firing late. Interval timers reset when the Mac wakes from sleep.

## Uninstall

```bash
osascript -e 'quit app "Axol"'
rm -rf ~/Applications/Axol.app "$HOME/Library/Application Support/Axol"
defaults delete dev.axol.pet
```

Remove it from System Settings → General → Login Items if you enabled Start at Login.

## License

MIT — see [LICENSE](LICENSE).
