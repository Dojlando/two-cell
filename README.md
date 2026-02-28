# two-cell

A macOS menu bar app that shows the battery level of both halves of a ZMK split keyboard.

## Why

macOS only shows the battery level of the primary half of a Bluetooth split keyboard. If you run a ZMK-powered board like an Aurora Sweep, Corne, or Sofle, the peripheral (right) half's battery is invisible.

two-cell reads both Battery Level characteristics that ZMK exposes over the standard BLE Battery Service and displays them side by side in your menu bar — e.g. `85%  72%`.

## Features

- Shows left and right battery percentages directly in the menu bar
- Dropdown menu to select which keyboard to monitor (any BLE device exposing the Battery Service)
- Remembers your selection across app restarts
- Auto-reconnects on disconnect
- Polls every 60 seconds

## Requirements

- macOS 15.4+
- A ZMK keyboard with [peripheral battery monitoring](https://zmk.dev/docs/config/battery#peripheral-battery-monitoring) enabled

## Building

Open `two-cell.xcodeproj` in Xcode, build, and run. On first launch, grant the Bluetooth permission when prompted.

## Credits

Inspired by [Mighty Mitts](https://github.com/codyd51/Mighty-Mitts)
