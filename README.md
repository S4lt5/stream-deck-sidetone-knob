# Stream Deck Sidetone Knob

A Windows plugin that dedicates a Stream Deck + dial to headset sidetone, the sound of your own mic in your headphones. The display above the dial shows the headset name, sidetone percentage, and level bar.

## Download and install

1. Download `com.galligan.sidetone.streamDeckPlugin` from the [latest GitHub release](https://github.com/S4lt5/stream-deck-sidetone-knob/releases/latest).
2. Open the downloaded file to install it in Stream Deck.
3. Drag **Maxwell Sidetone** or **ASTRO A50 Sidetone (USB)** from the **Sidetone** category onto a dial.

Requires Windows and Stream Deck 7.1 or newer. Each detent adjusts Maxwell sidetone by about five percentage points or ASTRO sidetone by one hardware step.


## Current support

- **Audeze Maxwell 2:** Native USB HID read and write confirmed on hardware. The plugin polls the headset so it can pick up changes made with the headset controls.
- **Original Audeze Maxwell:** The native adapter recognizes its USB IDs. Hardware testing is pending.
- **ASTRO A50 Gen 5 (USB):** The native action targets base station `046D:0B1C`. The capture verified all seven positions and the response after every write. Native sidetone writes were verified on hardware. The dial remembers the last confirmed level across restarts. Before the first confirmed write, it shows `--` and uses zero as the starting point for adjustments.

## Build from source (optional)

Run from the repository root in PowerShell.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

Open the generated `.streamDeckPlugin` file in `dist/` and follow the installation steps above. Rebuilding over an existing installer requires `-Force`.

## Build or release on GitHub

- For a test installer, open **Actions → Build Stream Deck plugin → Run workflow**. Download the **stream-deck-sidetone-knob** artifact from the completed run and extract it.
- To cut a release, bump `Version` in the plugin manifest and push the change to `main`. Open **Actions → Cut Stream Deck release → Run workflow** on `main`. It builds the installer and attaches it to a draft release tagged with the manifest version, such as `v1.2.4.0`. Review and publish the draft from **Releases**.

Both workflows run on demand.


## Test the headset directly

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\audeze-scripts\sidetone-native.ps1 maxwell get
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\audeze-scripts\sidetone-native.ps1 maxwell set 35
```

## Experimental hardware

The [Arctis Nova Pro Omni prototype](prototypes/arctis-nova-pro-omni/README.md) is available in source for development and hardware testing.

## Repository layout

- `audeze-scripts/` holds the native PowerShell interface and the earlier HeadsetControl-backed prototype.
- `plugin/` holds the Stream Deck manifest, dial controller, ASTRO USB backend, and artwork.
- `build.ps1` packages the plugin with the current native interface. Generated installers go in `dist/`.

The Maxwell wire protocol is based on [HeadsetControl’s Maxwell implementation](https://github.com/Sapd/HeadsetControl/pull/591). The packaged plugin talks directly to Windows HID and has no HeadsetControl executable dependency.
