<#
.SYNOPSIS
Get or set headset sidetone as a percentage on Windows.
.EXAMPLE
.\sidetone-native.ps1 maxwell set 35
.EXAMPLE
.\sidetone.ps1 a50x get
Open the ASTRO A50 X settings page in G HUB before using the A50 X adapter.
.EXAMPLE
.\sidetone.ps1 a50x set 40
.NOTES
Maxwell uses Windows USB HID directly. Connect through USB or the dongle.
The A50 X adapter requires an English G HUB sidetone
slider exposed via Windows UI Automation, and reads back the UI value.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position=0)]
    [ValidateSet('maxwell','a50x')]
    [string]$Device,

    [Parameter(Mandatory, Position=1)]
    [ValidateSet('get','set')]
    [string]$Action,

    [Parameter(Position=2)]
    [ValidateRange(0,100)]
    [int]$Percent

)

$ErrorActionPreference = 'Stop'

function Invoke-MaxwellSidetone {
    if (-not ('MaxwellSidetone' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32.SafeHandles;

// Protocol reference: Sapd/HeadsetControl PR #591 and audeze_maxwell_device.hpp.
public static class MaxwellSidetone
{
    [DllImport("hid.dll")] static extern void HidD_GetHidGuid(out Guid guid);
    [DllImport("cfgmgr32.dll", CharSet=CharSet.Unicode)]
    static extern int CM_Get_Device_Interface_List_SizeW(out int length, ref Guid guid, string id, int flags);
    [DllImport("cfgmgr32.dll", CharSet=CharSet.Unicode)]
    static extern int CM_Get_Device_Interface_ListW(ref Guid guid, string id, [Out] char[] paths, int length, int flags);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern SafeFileHandle CreateFile(string path, uint access, uint share, IntPtr security, uint mode, uint flags, IntPtr template);
    [DllImport("hid.dll")] static extern bool HidD_GetPreparsedData(SafeFileHandle handle, out IntPtr data);
    [DllImport("hid.dll")] static extern bool HidD_FreePreparsedData(IntPtr data);
    [DllImport("hid.dll")] static extern int HidP_GetCaps(IntPtr data, [Out] ushort[] caps);
    [DllImport("hid.dll", SetLastError=true)]
    static extern bool HidD_GetInputReport(SafeFileHandle handle, [In, Out] byte[] buffer, int length);
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool WriteFile(SafeFileHandle handle, byte[] buffer, int length, out int written, IntPtr overlapped);

    const byte LevelKey = 0x2c, MaxKey = 0x2d, EnabledParameter = 0x07;

    static SafeFileHandle Open()
    {
        Guid guid;
        HidD_GetHidGuid(out guid);
        char[] paths = null;
        for (int attempt = 0; attempt < 3; attempt++)
        {
            int length;
            int status = CM_Get_Device_Interface_List_SizeW(out length, ref guid, null, 0);
            if (status != 0) throw new IOException("HID enumeration failed: " + status);
            paths = new char[length];
            status = CM_Get_Device_Interface_ListW(ref guid, null, paths, length, 0);
            if (status == 0) break;
            paths = null;
            if (status != 0x1a) throw new IOException("HID enumeration failed: " + status);
        }
        if (paths == null) throw new IOException("HID device list kept changing.");

        string selected = null;
        foreach (string path in new string(paths).ToLowerInvariant().Split('\0'))
        {
            if (!(path.Contains("vid_3329&pid_4b18") || path.Contains("vid_3329&pid_4b19") ||
                  path.Contains("vid_3329&pid_4b1a") || path.Contains("vid_3329&pid_4b28") ||
                  path.Contains("vid_3329&pid_4b29") || path.Contains("vid_3329&pid_4b2a"))) continue;
            using (var handle = CreateFile(path, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero))
            {
                IntPtr data;
                if (handle.IsInvalid || !HidD_GetPreparsedData(handle, out data)) continue;
                try
                {
                    // HIDP_CAPS is 32 USHORTs; first four fields are usage, page, input and output length.
                    var caps = new ushort[32];
                    if (HidP_GetCaps(data, caps) != 0x00110000 || caps[0] != 1 ||
                        caps[1] != 0xff13 || caps[2] != 62 || caps[3] != 62) continue;
                    if (selected != null) throw new IOException("Connect the Maxwell through one USB path at a time.");
                    selected = path;
                }
                finally { HidD_FreePreparsedData(data); }
            }
        }
        if (selected == null) throw new IOException("No supported Maxwell or Maxwell 2 USB control interface found.");
        var result = CreateFile(selected, 0xc0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
        if (!result.IsInvalid) return result;
        var error = new Win32Exception(Marshal.GetLastWin32Error());
        result.Dispose();
        throw error;
    }

    static byte[] Input(SafeFileHandle handle)
    {
        var report = new byte[62];
        report[0] = 7;
        if (!HidD_GetInputReport(handle, report, report.Length))
            throw new Win32Exception(Marshal.GetLastWin32Error());
        if (report[0] != 7 || report[1] > 59) throw new IOException("Invalid Maxwell input report.");
        return report;
    }

    static byte Request(SafeFileHandle handle, byte command, byte family, byte id, byte? value)
    {
        bool parameter = family == 0x2c;
        byte[] body = value.HasValue
            ? new byte[] { command, family, id, 0, value.Value }
            : new byte[] { command, family, id, 0 };
        var report = new byte[62];
        report[0] = 6;
        report[1] = (byte)(4 + body.Length);
        report[2] = 0x80;
        report[3] = 5;
        report[4] = 0x5a;
        report[5] = (byte)body.Length;
        Array.Copy(body, 0, report, 7, body.Length);

        // A timed-out write may already have taken effect. Only reads can be retried.
        for (int attempt = 0; attempt < (value.HasValue ? 1 : 3); attempt++)
        {
            for (int drain = 0; drain < 16 && Input(handle)[1] != 0; drain++) { }
            int written;
            if (!WriteFile(handle, report, report.Length, out written, IntPtr.Zero))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            if (written != report.Length) throw new IOException("Incomplete Maxwell output report.");

            var stream = new List<byte>();
            var timer = Stopwatch.StartNew();
            while (timer.ElapsedMilliseconds < 1250)
            {
                Thread.Sleep(50);
                byte[] input = Input(handle);
                for (int i = 0; i < input[1]; i++) stream.Add(input[3 + i]);
                while (stream.Count >= 4)
                {
                    int length = stream[2] + 256 * stream[3];
                    if (stream[0] != 5 || length < 2 || length > 1024)
                    {
                        stream.RemoveAt(0);
                        continue;
                    }
                    if (stream.Count < length + 4) break;
                    int idOffset = parameter ? 7 : 6;
                    if (length >= 5 && stream[1] == 0x5b && stream[4] == command &&
                        stream[5] == family && stream[idOffset] == id && stream[idOffset + 1] == 0)
                    {
                        if (stream[parameter ? 6 : 8] != 0) throw new IOException("Maxwell rejected the sidetone request.");
                        if (value.HasValue) return 0;
                        if (length >= 6) return stream[9];
                        throw new IOException("Maxwell sidetone reply did not include a value.");
                    }
                    stream.RemoveRange(0, length + 4);
                }
            }
        }
        throw new TimeoutException(value.HasValue
            ? "Maxwell write was sent but not acknowledged. Read the current state before trying again."
            : "Maxwell did not answer. Check that it is awake and close Audeze HQ if it is polling the device.");
    }

    public static int[] Run(int? percent)
    {
        using (var mutex = new Mutex(false, @"Local\DirectMaxwellSidetone"))
        {
            try
            {
                if (!mutex.WaitOne(12000)) throw new TimeoutException("Another sidetone command is still running.");
            }
            catch (AbandonedMutexException) { }
            try
            {
                using (var handle = Open())
                {
                    int maximum = Request(handle, 1, 9, MaxKey, null);
                    if (maximum == 0) maximum = 31;
                    bool enabled = Request(handle, 0x83, 0x2c, EnabledParameter, null) != 0;
                    if (percent.HasValue)
                    {
                        bool target = percent.Value > 0;
                        if (enabled != target)
                        {
                            Request(handle, 0x82, 0x2c, EnabledParameter, target ? (byte)1 : (byte)0);
                            Thread.Sleep(50);
                        }
                        if (target)
                        {
                            byte level = (byte)Math.Max(1, (percent.Value * maximum + 50) / 100);
                            Request(handle, 0, 9, LevelKey, level);
                        }
                        enabled = Request(handle, 0x83, 0x2c, EnabledParameter, null) != 0;
                    }
                    int current = enabled ? Request(handle, 1, 9, LevelKey, null) : 0;
                    return new[] { current, maximum, enabled ? 1 : 0 };
                }
            }
            finally { mutex.ReleaseMutex(); }
        }
    }
}
'@
    }
    $target = if ($Action -eq 'set') { $Percent }
    $state = [MaxwellSidetone]::Run($target)
    return @{
        device = 'maxwell'
        action = $Action
        requested_percent = $target
        percent = [math]::Round(100 * $state[0] / $state[1], 1)
        enabled = [bool]$state[2]
        device_level = $state[0]
        device_max = $state[1]
    }
}

function Invoke-A50XSidetone {
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
    $sliders = @(
        foreach ($process in Get-Process -Name 'lghub' -ErrorAction SilentlyContinue) {
            if ($process.MainWindowHandle -eq [IntPtr]::Zero) { continue }
            $window = [Windows.Automation.AutomationElement]::FromHandle($process.MainWindowHandle)
            $sliderType = [Windows.Automation.PropertyCondition]::new(
                [Windows.Automation.AutomationElement]::ControlTypeProperty,
                [Windows.Automation.ControlType]::Slider
            )
            foreach ($element in $window.FindAll([Windows.Automation.TreeScope]::Descendants, $sliderType)) {
                if ($element.Current.Name -match '^\s*(mic(rophone)?\s+)?sidetone(\s+(volume|level))?\s*$' -and
                    $element.Current.IsEnabled -and -not $element.Current.IsOffscreen) {
                    $element
                }
            }
        }
    )
    if ($sliders.Count -ne 1) {
        throw "Found $($sliders.Count) visible Sidetone sliders in G HUB. Open the ASTRO A50 X settings page and leave the slider visible. Your G HUB build must expose it to Windows UI Automation."
    }
    $slider = $sliders[0]
    $range = $null
    if (-not $slider.TryGetCurrentPattern([Windows.Automation.RangeValuePattern]::Pattern, [ref]$range)) {
        throw 'The G HUB slider does not expose a numeric range through Windows UI Automation.'
    }
    $state = $range.Current
    $width = $state.Maximum - $state.Minimum
    if ($width -le 0) {
        throw 'G HUB returned an invalid sidetone range.'
    }
    if ($Action -eq 'set') {
        if ($state.IsReadOnly) { throw 'The G HUB slider is read-only.' }
        $target = $state.Minimum + $width * $Percent / 100
        $range.SetValue($target)
    }
    return @{
        device = 'a50x'
        action = $Action
        requested_percent = $(if ($Action -eq 'set') { $Percent })
        ui_percent = [math]::Round(100 * ($range.Current.Value - $state.Minimum) / $width, 1)
    }
}

try {
    if (($Action -eq 'set') -ne $PSBoundParameters.ContainsKey('Percent')) {
        throw 'Pass a percentage from 0 to 100 for set. Omit the percentage for get.'
    }
    $result = if ($Device -eq 'maxwell') { Invoke-MaxwellSidetone } else { Invoke-A50XSidetone }
    $result | ConvertTo-Json -Depth 8 -Compress
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
