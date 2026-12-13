# Arctis Nova Pro Omni sidetone prototype

This Windows prototype lives outside the installer. It constructs the Omni's 64-byte HID Output report and can send it explicitly when the base station is in **USB-1** mode. It targets only USB ID `1038:2290` and interface 3.

[Arctis Sound Manager's hardware investigation](https://github.com/loteran/Arctis-Sound-Manager/pull/147) identifies report ID `0x01`, opcode `0x38`, a state byte, and levels **1–10**. The prototype requires an explicit state byte because its meaning still needs verification for this implementation.

From the repository root, preview a report without opening the device:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\prototypes\arctis-nova-pro-omni\sidetone.ps1 -Level 5 -StateByte 1
```

Here `1` is a preview example. On hardware, note the original sidetone setting, identify the state byte used by the target firmware, and add `-Send` with that value. Compare the DAC display and audible sidetone, then restore the original setting. A successful send means Windows accepted the report. The script has no current-level readback, off mode, or hardware confirmation yet.