<p align="center">
  <img src="Resources/AppIcon-preview.png" width="128" height="128" alt="MacLoad Icon">
</p>

<h1 align="center">MacLoad</h1>

<p align="center">
  Minimalist, ultra-lightweight macOS menu bar system monitor for Apple Silicon.
</p>

## Features

- **Menu bar speedometer icon** aligned with native macOS tray glyphs:
  - **Normal** — template icon (white on dark menu bar, adapts automatically to light menu bar)
  - **Elevated** (`≥ 65%` load, `≥ 82°C`, or `≥ 90%` RAM) — amber
  - **Max** (`≥ 85%` load, `≥ 93°C`, or `≥ 96%` RAM) — red
  - Smoothed with EMA and hysteresis so brief spikes never cause flickering.
- **Text menu bar mode** — toggle in the popover switches the speedometer for a compact
  two-row readout with left-aligned labels **CPU**, **GPU**, **RAM** and **DISK** fill
  percentages, each color-coded amber/red by its own thresholds. The choice is saved
  between launches.
- **Compact popover dashboard** on click:
  - **CPU** and **GPU** load gauges, temperatures (`°C`), ~2-minute sparkline history, `avg` / `max`
  - **RAM** and **Swap** usage
  - **Disk** usage and available space
  - **Launch at Login** toggle (`SMAppService.mainApp`) and **Quit**
- **English and Russian localization** — automatically follows the system language (Russian → Russian, all other languages → English).
- **Near-zero footprint** — adaptive polling (`3s` background / `1s` popover open), zero third-party dependencies, no root privileges, no background daemons, no disk writes.

## Requirements

- **Apple Silicon Mac** (M1 or newer)
- **macOS 13.0+**

> **Note on temperatures:** CPU and GPU temperatures are read without root using Apple Silicon HID sensors (`IOHIDEventSystemClient`). On Intel Macs or if a future macOS version restricts these symbols, MacLoad gracefully displays `—` instead of crashing.

## Installation

1. Download the latest `MacLoad-<version>-arm64.dmg` from [Releases](https://github.com/Zhigalove/macload/releases).
2. Open the `.dmg` and drag **MacLoad.app** into **Applications**.
3. Launch **MacLoad** from Applications (required for **Launch at Login** to register properly).

### Gatekeeper Note (ad-hoc signed builds)

Community builds without an Apple Developer ID are ad-hoc signed. If macOS warns that the app cannot be verified on first launch:

- Open **System Settings → Privacy & Security** and click **Open Anyway**, or run:
  ```sh
  xattr -dr com.apple.quarantine /Applications/MacLoad.app
  ```

## Build from Source

Requires Xcode Command Line Tools (`swift`). Full Xcode is not required.

```sh
swift test
./scripts/build-app.sh
./scripts/build-dmg.sh
```

Build outputs are created in `build/`:
- `build/MacLoad.app`
- `build/MacLoad-<version>-arm64.dmg`
- `build/MacLoad-<version>-arm64.dmg.sha256`

To build with your own Developer ID certificate:

```sh
MACLOAD_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
MACLOAD_BUNDLE_ID="com.example.macload" \
./scripts/build-dmg.sh
```

## License

MIT — see [LICENSE](LICENSE).
