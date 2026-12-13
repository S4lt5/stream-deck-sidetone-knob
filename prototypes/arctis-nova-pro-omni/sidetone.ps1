[CmdletBinding(DefaultParameterSetName='Preview')]
param(
    [Parameter(Mandatory, Position=0)]
    [ValidateRange(1,10)]
    [int]$Level,

    [Parameter(Mandatory)]
    [byte]$StateByte,

    [Parameter(Mandatory, ParameterSetName='Send')]
    [switch]$Send
)

$ErrorActionPreference = 'Stop'

# USB-1, HID interface 3, Output report 1. See Arctis Sound Manager PR #147.
$report = [byte[]]::new(64)
$report[0] = 0x01
$report[1] = 0x38
$report[2] = $StateByte
$report[3] = [byte]$Level

if ($Send) {
    $paths = @(
        pnputil.exe /enum-interfaces /enabled | ForEach-Object {
            if ($_ -match '(?i)(\\\\\?\\HID#VID_1038&PID_2290&MI_03(?:&COL[0-9A-F]+)?#[^\s#]+#\{4d1e55b2-f16f-11cf-88cb-001111000030\})') {
                $Matches[1]
            }
        }
    )
    if ($LASTEXITCODE -ne 0) { throw 'Windows HID enumeration failed.' }
    if ($paths.Count -ne 1) {
        throw "Expected one Nova Pro Omni control interface in USB-1 mode. Found $($paths.Count)."
    }

    if (-not ('OmniSidetoneOutput' -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class OmniSidetoneOutput
{
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFile(string path, uint access, uint share,
        IntPtr security, uint mode, uint flags, IntPtr template);

    [DllImport("hid.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.U1)]
    static extern bool HidD_SetOutputReport(SafeFileHandle handle, byte[] report, int length);

    public static void Send(string path, byte[] report)
    {
        using (var handle = CreateFile(path, 0x40000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero))
        {
            if (handle.IsInvalid || !HidD_SetOutputReport(handle, report, report.Length))
                throw new Win32Exception(Marshal.GetLastWin32Error());
        }
    }
}
"@
    }
    [OmniSidetoneOutput]::Send($paths[0], $report)
}

[pscustomobject]@{
    device = 'Arctis Nova Pro Omni (1038:2290)'
    level = $Level
    state_byte = $StateByte
    report_hex = [BitConverter]::ToString($report).Replace('-', ' ')
    sent = $Send.IsPresent
    confirmed = $false
} | ConvertTo-Json -Compress