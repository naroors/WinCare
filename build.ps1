# Builds wincare.exe: a window app with the engine inside it.
param([switch]$Dev, [switch]$EmbedOnly, [switch]$Help)
$ErrorActionPreference = 'Stop'
if ($Help) {
    'Usage: powershell -ExecutionPolicy Bypass -File build.ps1 [-Dev] [-EmbedOnly]'
    '  (none)      wincare.exe, which asks for administrator rights at start. Use this for a release.'
    '  -Dev        wincare-dev.exe without that request. It can scan, but not change settings.'
    '  -EmbedOnly  only writes engine_embed.blood. "blood check" and "blood test" need that file.'
    'Needs Blood, LLVM, the Visual Studio C++ build tools and the Windows SDK.'
    'Exit codes: 0 success, 1 failure.'
    exit 0
}
function Invoke-Tool([string]$exe, [string[]]$arguments) {
    & $exe @arguments
    if ($LASTEXITCODE -ne 0) { throw "$(Split-Path $exe -Leaf) failed with exit code $LASTEXITCODE" }
}
function Find-Tool([string]$pattern) {
    $f = Get-Item $pattern -ErrorAction SilentlyContinue | Sort-Object FullName | Select-Object -Last 1
    if (-not $f) { throw "Not found: $pattern" }
    $f.FullName
}
# Sets DependentLoadFlags to 0x800 in the load configuration of a 64-bit exe. Windows then loads the
# DLLs of the app only from System32, never from the folder of the exe. Blood has no option for this.
function Set-SystemDllsOnly([string]$path) {
    $b = [IO.File]::ReadAllBytes($path)
    $pe = [BitConverter]::ToInt32($b, 0x3C)
    if ([BitConverter]::ToUInt16($b, $pe + 24) -ne 0x20B) { throw 'The exe is not a 64-bit program.' }
    $rva = [BitConverter]::ToUInt32($b, $pe + 24 + 112 + 10 * 8)   # data directory 10: load configuration
    $table = $pe + 24 + [BitConverter]::ToUInt16($b, $pe + 20)
    for ($i = 0; $i -lt [BitConverter]::ToUInt16($b, $pe + 6); $i++) {
        $s = $table + 40 * $i
        $start = [BitConverter]::ToUInt32($b, $s + 12)
        if ($rva -ge $start -and $rva -lt $start + [BitConverter]::ToUInt32($b, $s + 16)) {
            $at = $rva - $start + [BitConverter]::ToUInt32($b, $s + 20)
            if ([BitConverter]::ToUInt32($b, $at) -lt 80) { break }
            $b[$at + 78] = 0; $b[$at + 79] = 8
            [IO.File]::WriteAllBytes($path, $b)
            return
        }
    }
    throw 'The exe has no usable load configuration.'
}
try {
    Set-Location $PSScriptRoot

    # The engine becomes a text constant. ASCII only, because PowerShell reads it from a pipe.
    $engine = [IO.File]::ReadAllText("$PSScriptRoot\engine.ps1").Replace("`r`n", "`n")
    if ($engine -match '[^\x00-\x7F]') { throw 'engine.ps1 must contain only ASCII characters.' }
    if ($engine.Contains('"####')) { throw 'engine.ps1 contains the end mark of the embedded text.' }
    $text = "/// Made by build.ps1 from engine.ps1. Do not edit.`nnamespace wincare`n`npub const ENGINE: str = r####`"$engine`"####`n"
    # Written only when it changed, because package.ps1 compares the times of the source files.
    $embed = "$PSScriptRoot\engine_embed.blood"
    if (-not [IO.File]::Exists($embed) -or [IO.File]::ReadAllText($embed) -cne $text) { [IO.File]::WriteAllText($embed, $text) }
    if ($EmbedOnly) { exit 0 }

    $env:Path = "$env:LOCALAPPDATA\Programs\Blood\bin;C:\Program Files\LLVM\bin;$env:Path"
    $exe = if ($Dev) { 'wincare-dev.exe' } else { 'wincare.exe' }
    Invoke-Tool 'blood' @('build', 'wincare.main', '-o', $exe)
    # Window app, so no console opens.
    $editbin = Find-Tool "${env:ProgramFiles(x86)}\Microsoft Visual Studio\2022\*\VC\Tools\MSVC\*\bin\Hostx64\x64\editbin.exe"
    Invoke-Tool $editbin @('/NOLOGO', '/SUBSYSTEM:WINDOWS', $exe)
    Set-SystemDllsOnly "$PSScriptRoot\$exe"

    # Blood's own manifest has the DPI settings, so only the level in it changes.
    $level = 'asInvoker'
    if (-not $Dev) {
        $level = 'requireAdministrator'
        $mt = Find-Tool "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\x64\mt.exe"
        $manifest = Join-Path ([IO.Path]::GetTempPath()) "wincare-$([guid]::NewGuid()).manifest"
        try {
            Invoke-Tool $mt @('-nologo', "-inputresource:$exe;#1", "-out:$manifest")
            $xml = [IO.File]::ReadAllText($manifest)
            if (-not $xml.Contains('level="asInvoker"')) { throw 'The manifest in the exe is not the expected one.' }
            [IO.File]::WriteAllText($manifest, $xml.Replace('level="asInvoker"', "level=`"$level`""))
            Invoke-Tool $mt @('-nologo', '-manifest', $manifest, "-outputresource:$exe;#1")
        } finally { [IO.File]::Delete($manifest) }
    }
    "built $exe ($level)"
    exit 0
} catch {
    [Console]::Error.WriteLine("build.ps1: $($_.Exception.Message)")
    exit 1
}
