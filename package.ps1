# Makes dist/WinCare-<version>-windows-x64.zip and dist/SHA256SUMS.txt for a release.
# It packs the wincare.exe that is already there. Run build.ps1 first.
param([string]$Version, [switch]$Help)

$ErrorActionPreference = 'Stop'

if ($Help) {
    'Usage: powershell -ExecutionPolicy Bypass -File package.ps1 -Version 0.1.0'
    'Output: dist/WinCare-<version>-windows-x64.zip and dist/SHA256SUMS.txt'
    'Exit codes: 0 success, 1 failure.'
    exit 0
}

try {
    if ($Version -notmatch '^\d+\.\d+\.\d+(-[0-9A-Za-z.]+)?$') {
        throw "-Version must look like 0.1.0 or 0.1.0-beta.1 (got '$Version')."
    }

    $files = 'wincare.exe', 'engine.ps1', 'WinCare.cmd', 'README.md' |
        ForEach-Object { Join-Path $PSScriptRoot $_ }
    foreach ($file in $files) {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
            throw "Missing $(Split-Path $file -Leaf). Run build.ps1 first."
        }
    }

    $dist = Join-Path $PSScriptRoot 'dist'
    New-Item -ItemType Directory -Force -Path $dist | Out-Null
    $name = "WinCare-$Version-windows-x64.zip"
    $zip = Join-Path $dist $name

    Compress-Archive -LiteralPath $files -DestinationPath $zip -Force
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLower()
    # LF ending so that "sha256sum -c" accepts the file.
    [IO.File]::WriteAllText((Join-Path $dist 'SHA256SUMS.txt'), "$hash  $name`n")

    "dist/$name"
    "sha256 $hash"
    exit 0
} catch {
    [Console]::Error.WriteLine("package.ps1: $($_.Exception.Message)")
    exit 1
}
