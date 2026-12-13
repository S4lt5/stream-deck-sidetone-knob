# Stream Deck Sidetone Knob

A Windows plugin that dedicates a Stream Deck + dial to headset sidetone, the sound of your own mic in your headphones. The display above the dial shows the headset name, sidetone percentage, and level bar.

## Current support

- **Audeze Maxwell 2:** Native USB HID read and write confirmed on hardware. The plugin polls the headset so it can pick up changes made with the headset controls.
- **Original Audeze Maxwell:** The native adapter recognizes its USB IDs. Hardware testing is pending.
- **ASTRO A50 Gen 5 (USB):** The native action targets base station `046D:0B1C`. The capture verified all seven positions and the response after every write. Native sidetone writes were verified on hardware. The dial remembers the last confirmed level across restarts. Before the first confirmed write, it shows `--` and uses zero as the starting point for adjustments.

The plugin needs Windows and Stream Deck 7.1 or newer. Connect the Maxwell via its USB dongle or USB cable.

## Build and install

Run from the repository root in PowerShell.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

Open the generated installer in `dist\` and drag **Sidetone → Maxwell Sidetone** or **Sidetone → ASTRO A50 Sidetone (USB)** onto a dial in Stream Deck. Each detent adjusts Maxwell sidetone by about five percentage points or ASTRO sidetone by one hardware step. Rebuilding over an existing installer requires `-Force`.

## GitHub Actions builds

The **Build Stream Deck plugin** workflow runs on pushes and pull requests targeting `main`, and can also be run manually from the **Actions** tab. Open a successful run, download the **stream-deck-sidetone-knob** artifact, extract it, and open the `.streamDeckPlugin` file.


## Test the headset directly

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\audeze-scripts\sidetone-native.ps1 maxwell get
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\audeze-scripts\sidetone-native.ps1 maxwell set 35
```

## Repository layout

- `audeze-scripts/` holds the native PowerShell interface and the earlier HeadsetControl-backed prototype.
- `plugin/` holds the Stream Deck manifest, dial controller, ASTRO USB backend, and artwork.
- `build.ps1` packages the plugin with the current native interface. Generated installers go in `dist/`.

The Maxwell wire protocol is based on [HeadsetControl’s Maxwell implementation](https://github.com/Sapd/HeadsetControl/pull/591). The packaged plugin talks directly to Windows HID and has no HeadsetControl executable dependency.
