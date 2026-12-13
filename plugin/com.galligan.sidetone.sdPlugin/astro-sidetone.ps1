[CmdletBinding()]
param([Parameter(Mandatory, Position=0)][ValidateRange(0,6)][int]$Level)
$ErrorActionPreference = 'Stop'

try {
    $paths = @(
        pnputil.exe /enum-interfaces /enabled | ForEach-Object {
            if ($_ -match '(?i)(\\\\\?\\HID#VID_046D&PID_0B1C&MI_08#[^\s]+)') { $Matches[1] }
        }
    )
    if ($paths.Count -ne 1) {
        throw "Expected one ASTRO A50 Gen 5 USB control interface. Found $($paths.Count)."
    }
    Add-Type -TypeDefinition @"
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class AstroSidetone
{
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFile(string path, uint access, uint share,
        IntPtr security, uint mode, uint flags, IntPtr template);

    public static void Set(string path, byte level)
    {
        using (var handle = CreateFile(path, 0xc0000000, 3, IntPtr.Zero, 3, 0x40000000, IntPtr.Zero))
        {
            if (handle.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
            using (var stream = new FileStream(handle, FileAccess.ReadWrite, 1, true))
            {
                // The captured command uses handle 1a and positions 0 through 6.
                byte[] command = { 2, 12, 6, 0, 9, 0x1a, 1, 0xff, level };
                var report = new byte[64];
                Array.Copy(command, report, command.Length);
                if (!stream.WriteAsync(report, 0, report.Length).Wait(1500))
                    throw new TimeoutException("ASTRO sidetone write timed out.");

                // The short ACK is followed by a separate report with the applied level.
                var input = new byte[64];
                var timer = Stopwatch.StartNew();
                while (timer.ElapsedMilliseconds < 1800)
                {
                    var read = stream.ReadAsync(input, 0, input.Length);
                    if (!read.Wait(Math.Max(1, 1800 - (int)timer.ElapsedMilliseconds))) break;
                    if (read.Result == 0) break;
                    if (read.Result >= 10 && input[0] == 2 && input[1] == 12 &&
                        input[2] == 7 && input[3] == 0 && input[4] == 9 && input[5] == 0 &&
                        input[6] == 1 && input[7] == 1 && input[8] == 0xff && input[9] == level)
                        return;
                }
                throw new TimeoutException("ASTRO write sent, but no matching level report arrived.");
            }
        }
    }
}
"@
    [AstroSidetone]::Set($paths[0], [byte]$Level)
    $labels = @(0,17,34,51,68,85,100)
    @{ device_level = $Level; percent = $labels[$Level] } | ConvertTo-Json -Compress
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}