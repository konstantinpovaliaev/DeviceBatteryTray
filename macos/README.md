# DeviceBatteryTray for macOS (beta)

Battery levels of your wireless accessories in the macOS menu bar.

- **One icon** in the menu bar shows the device with the lowest battery, amber when low (20 % or less) and
  red when critical (10 % or less).
- **The menu** lists every device; for AirPods each bud and the case.
- **A notification** when a device drops to 20 % (turn it off in the menu). macOS asks for permission the
  first time a warning is due.
- **Private:** read-only, no internet access, no telemetry, no automatic updates.

## Install

1. macOS 14 Sonoma or later, Apple silicon or Intel.
2. Download `DeviceBatteryTray-macOS-….zip` from the newest **macOS beta** on the
   [Releases](https://github.com/konstantinpovaliaev/DeviceBatteryTray/releases) page, open it, and drag **DeviceBatteryTray** to **Applications**.
3. Open it from Applications. The beta is not notarized by Apple, so macOS blocks it the first time: open
   **System Settings > Privacy & Security**, choose **Open Anyway**, and confirm.
4. Choose **Open at Login** in its menu to start it with macOS.

To update, quit the app, replace it in Applications with the new version, and open it again.

## What it shows

| Device | Source | Tested |
|---|---|---|
| AirPods (each bud and the case) | accessory power sources of macOS | AirPods, MacBook Pro M1 |
| Magic Mouse | IORegistry `BatteryPercent` | Magic Mouse, MacBook Pro M1 |
| Magic Keyboard, Magic Trackpad | IORegistry `BatteryPercent` | not yet: expected to work like the mouse |
| Beats and other earbuds that macOS shows in its Bluetooth menu with a level | accessory power sources | not yet |

Not in the beta: game controllers, other languages than English, automatic updates.

## Known limits

- AirPods in their case keep changing how macOS reports them. The app keeps a part that macOS stops
  reporting for up to five minutes, so a device that was put away disappears from the menu after that.
- AirPods that were put away stay in the menu with their last level for up to five minutes.
- The level of a Magic device is read when something changes, when the menu opens, after sleep, and every
  30 minutes. On Macs where it is found only in the IORegistry it can be up to 30 minutes old.
- The beta is signed ad hoc, so each version is a new app for macOS. After an update, macOS may ask again for
  notifications, and Open at Login may have to be turned on again in the menu.
- While charging, the menu bar shows ⚡ next to the level.

Report problems with the [device report form](https://github.com/konstantinpovaliaev/DeviceBatteryTray/issues/new?template=device-report.yml) and name your
Mac model, macOS version and the device.

## Build it yourself

On macOS with Xcode 26 (Swift 6):

```sh
bash macos/Scripts/build-tray-app.sh --version "$(cat macos/VERSION)" --out dist
open dist/app/DeviceBatteryTray.app
```

See [docs/TECHNICAL.md](../docs/TECHNICAL.md#macos-in-progress) for how the code is organized and checked.
