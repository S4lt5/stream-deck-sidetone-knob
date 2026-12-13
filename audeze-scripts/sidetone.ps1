<#
.SYNOPSIS
Get or set headset sidetone as a percentage on Windows.
.EXAMPLE
.\sidetone.ps1 maxwell set 35 -HeadsetControlPath C:\Tools\headsetcontrol.exe
.EXAMPLE
.\sidetone.ps1 a50x get
Open the ASTRO A50 X settings page in G HUB before using the A50 X adapter.
.EXAMPLE
.\sidetone.ps1 a50x set 40
.NOTES
Maxwell requires the portable HeadsetControl 4.3.0 binary (on PATH,
beside this script, or passed with -HeadsetControlPath). Use USB or the
USB dongle. A successful write reports the requested level; use get for
hardware readback. The A50 X adapter requires an English G HUB sidetone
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
    [int]$Percent,

    [string]$HeadsetControlPath
)

$ErrorActionPreference = 'Stop'

function Invoke-HeadsetControl {
    param([string]$Executable, [string[]]$Arguments)
    $output = & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "HeadsetControl failed (exit $LASTEXITCODE). $output"
    }
    return ($output -join [Environment]::NewLine) | ConvertFrom-Json
}

function Invoke-MaxwellSidetone {
    if (-not $HeadsetControlPath) {
        $localBinary = Join-Path $PSScriptRoot 'headsetcontrol.exe'
        if (Test-Path -LiteralPath $localBinary -PathType Leaf) {
            $HeadsetControlPath = $localBinary
        } else {
            $command = Get-Command 'headsetcontrol.exe' -CommandType Application -ErrorAction SilentlyContinue
            if (-not $command) {
                throw 'Place the portable HeadsetControl executable beside this script or pass its path with -HeadsetControlPath.'
            }
            $HeadsetControlPath = $command.Source
        }
    }

    $binary = (Get-Item -LiteralPath $HeadsetControlPath).FullName
    if ([IO.Path]::GetExtension($binary) -ne '.exe') {
        throw 'HeadsetControlPath must point to a Windows executable.'
    }
    $inventory = Invoke-HeadsetControl $binary @('--caps', '-o', 'json')
    $matches = @($inventory.devices | Where-Object {
        $_.device -match '\bMaxwell\b' -and $_.capabilities -contains 'CAP_SIDETONE'
    })
    if ($matches.Count -ne 1) {
        throw "Expected one Maxwell with sidetone support, found $($matches.Count). Check the USB connection and keep only one Maxwell connection active."
    }

    $headset = $matches[0]
    $id = "$($headset.id_vendor):$($headset.id_product)"
    if ($id -notmatch '^0x[0-9a-f]{4}:0x[0-9a-f]{4}$') {
        throw 'HeadsetControl returned an unexpected USB ID.'
    }

    $arguments = @('-d', $id, '-o', 'json', '-s')
    if ($Action -eq 'set') {
        $arguments += [string][math]::Round($Percent * 128 / 100)
    }
    $response = Invoke-HeadsetControl $binary $arguments
    $targets = @($response.devices | Where-Object { $null -ne $_ })
    if ($targets.Count -ne 1 -or $targets[0].status -ne 'success' -or
        "$($targets[0].id_vendor):$($targets[0].id_product)" -ne $id) {
        throw "Maxwell sidetone command failed. $($response | ConvertTo-Json -Depth 8 -Compress)"
    }
    return @{
        device = 'maxwell'
        action = $Action
        requested_percent = if ($Action -eq 'set') { $Percent }
        backend_result = $targets[0]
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
        requested_percent = if ($Action -eq 'set') { $Percent }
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