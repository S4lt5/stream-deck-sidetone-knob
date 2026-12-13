# Stream Deck Sidetone Knob

A Windows plugin that dedicates a Stream Deck + dial to headset sidetone, the sound of your own mic in your headphones. The display above the dial shows a centered Maxwell Sidetone title above the current percentage and level bar.

## Current support

- **Audeze Maxwell 2:** Native USB HID read and write confirmed on hardware. The plugin polls the headset so it can pick up changes made with the headset controls.
- **Original Audeze Maxwell:** The native adapter recognizes its USB IDs. Hardware testing is pending.
- **Logitech ASTRO A50 X:** A standalone G HUB UI Automation prototype exists. Hardware testing and Stream Deck integration are pending.

The plugin needs Windows and Stream Deck 7.1 or newer. Connect the Maxwell via its USB dongle or USB cable.

## Build and install

Run from the repository root in PowerShell.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

Open the generated installer in `dist\` and drag **Sidetone → Maxwell Sidetone** onto a dial in Stream Deck. Turn the dial to adjust sidetone by about five percentage points per detent. Rebuilding over an existing installer requires `-Force`.

## Test the headset directly

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\audeze-scripts\sidetone-native.ps1 maxwell get
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\audeze-scripts\sidetone-native.ps1 maxwell set 35
```

## Repository layout

- `audeze-scripts/` holds the native PowerShell interface and the earlier HeadsetControl-backed prototype.
- `plugin/` holds the Stream Deck manifest, touch-strip layout, controller, and artwork.
- `build.ps1` packages the plugin with the current native interface. Generated installers go in `dist/`.

The Maxwell wire protocol is based on [HeadsetControl’s Maxwell implementation](https://github.com/Sapd/HeadsetControl/pull/591). The packaged plugin talks directly to Windows HID and has no HeadsetControl executable dependency.
