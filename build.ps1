[CmdletBinding()]
param([switch]$Force)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

$pluginName = 'com.galligan.sidetone'
$bundleName = "$pluginName.sdPlugin"
$plugin = Join-Path $PSScriptRoot "plugin\$bundleName"
$backend = Join-Path $PSScriptRoot 'audeze-scripts\sidetone-native.ps1'
$destination = Join-Path $PSScriptRoot 'dist'
$installer = Join-Path $destination "$pluginName.streamDeckPlugin"

if ((Test-Path -LiteralPath $installer) -and -not $Force) {
    throw "Installer already exists at $installer. Use -Force to replace it."
}
if (Test-Path -LiteralPath (Join-Path $plugin 'sidetone-native.ps1')) {
    throw 'The plugin source contains a second copy of the backend. Remove it before packaging.'
}
$null = [IO.Directory]::CreateDirectory($destination)
$temporary = Join-Path $destination ([guid]::NewGuid().ToString() + '.tmp')

try {
    $archive = [IO.Compression.ZipFile]::Open($temporary, 'Create')
    try {
        foreach ($file in Get-ChildItem -LiteralPath $plugin -Recurse -File) {
            $relative = $file.FullName.Substring($plugin.Length + 1).Replace('\', '/')
            $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $archive, $file.FullName, "$bundleName/$relative"
            )
        }
        $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $archive, $backend, "$bundleName/sidetone-native.ps1"
        )
    } finally {
        $archive.Dispose()
    }

    if ($Force -and [IO.File]::Exists($installer)) {
        Move-Item -LiteralPath $temporary -Destination $installer -Force
    } else {
        [IO.File]::Move($temporary, $installer)
    }
    Write-Output $installer
} finally {
    [IO.File]::Delete($temporary)
}
