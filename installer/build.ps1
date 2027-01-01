# Builds wincare-setup.exe: the installer, with wincare.exe inside it.
param([switch]$Dev, [switch]$EmbedOnly, [switch]$Shots, [switch]$Help)
$ErrorActionPreference = 'Stop'
if ($Help) {
    'Usage: powershell -ExecutionPolicy Bypass -File build.ps1 [-Dev] [-EmbedOnly] [-Shots]'
    '  (none)      wincare-setup.exe, which asks for administrator rights at start. Use this for a release.'
    '  -Dev        wincare-setup-dev.exe without that request. It can show the window, but not install.'
    '  -EmbedOnly  only writes script_embed.blood. "blood check" and "blood test" need that file.'
    '  -Shots      draws every screen to shots\*.png with a separate program. Nothing is installed.'
    'Takes ..\wincare.exe (build it first with ..\build.ps1), gives its copy an asInvoker manifest and'
    'puts it into the setup. Needs Blood, LLVM, the Visual Studio C++ build tools and the Windows SDK.'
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
# Sets DependentLoadFlags to 0x800 (the same step as in ..\build.ps1): Windows then loads the DLLs
# of the exe only from System32, never from the folder of the exe, such as Downloads.
function Set-SystemDllsOnly([string]$path) {
    $b = [IO.File]::ReadAllBytes($path)
    $pe = [BitConverter]::ToInt32($b, 0x3C)
    if ([BitConverter]::ToUInt16($b, $pe + 24) -ne 0x20B) { throw 'The exe is not a 64-bit program.' }
    $rva = [BitConverter]::ToUInt32($b, $pe + 24 + 112 + 10 * 8)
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
function Set-Level([string]$exe, [string]$level, [string]$work) {
    $mt = Find-Tool "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\x64\mt.exe"
    $manifest = Join-Path $work 'app.manifest'
    Invoke-Tool $mt @('-nologo', "-inputresource:$exe;#1", "-out:$manifest")
    $xml = [IO.File]::ReadAllText($manifest)
    if ($xml -notmatch 'level="(asInvoker|requireAdministrator)"') { throw "The manifest in $exe is not the expected one." }
    [IO.File]::WriteAllText($manifest, ($xml -replace 'level="(asInvoker|requireAdministrator)"', "level=`"$level`""))
    Invoke-Tool $mt @('-nologo', '-manifest', $manifest, "-outputresource:$exe;#1")
}
# The logo as plain pixels (red, green, blue, alpha), because the window cannot read PNG.
function Write-Logo([string]$png, [string]$to) {
    Add-Type -AssemblyName System.Drawing
    $source = [Drawing.Image]::FromFile($png)
    $small = New-Object Drawing.Bitmap 128, 128
    $g = [Drawing.Graphics]::FromImage($small)
    $g.InterpolationMode = 'HighQualityBicubic'
    $g.PixelOffsetMode = 'HighQuality'
    $g.DrawImage($source, 0, 0, 128, 128)
    $bytes = New-Object byte[] (128 * 128 * 4)
    for ($y = 0; $y -lt 128; $y++) {
        for ($x = 0; $x -lt 128; $x++) {
            $c = $small.GetPixel($x, $y); $i = 4 * (128 * $y + $x)
            $bytes[$i] = $c.R; $bytes[$i + 1] = $c.G; $bytes[$i + 2] = $c.B; $bytes[$i + 3] = $c.A
        }
    }
    $g.Dispose(); $small.Dispose(); $source.Dispose()
    [IO.File]::WriteAllBytes($to, $bytes)
}
# Puts files into the exe as RCDATA resources, then reads them back and compares them.
function Add-Payload([string]$exe, [hashtable]$files) {
    Add-Type -Namespace WinCare -Name Res -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] public static extern IntPtr BeginUpdateResource(string file, bool deleteExisting);
[DllImport("kernel32.dll", SetLastError = true)] public static extern bool UpdateResource(IntPtr h, IntPtr type, IntPtr name, ushort language, byte[] data, uint size);
[DllImport("kernel32.dll", SetLastError = true)] public static extern bool EndUpdateResource(IntPtr h, bool discard);
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] public static extern IntPtr LoadLibraryEx(string file, IntPtr reserved, uint flags);
[DllImport("kernel32.dll")] public static extern IntPtr FindResource(IntPtr module, IntPtr name, IntPtr type);
[DllImport("kernel32.dll")] public static extern IntPtr LoadResource(IntPtr module, IntPtr resource);
[DllImport("kernel32.dll")] public static extern IntPtr LockResource(IntPtr data);
[DllImport("kernel32.dll")] public static extern uint SizeofResource(IntPtr module, IntPtr resource);
[DllImport("kernel32.dll")] public static extern bool FreeLibrary(IntPtr module);
'@
    $rcdata = [IntPtr]10
    $h = [WinCare.Res]::BeginUpdateResource($exe, $false)
    if ($h -eq [IntPtr]::Zero) { throw "Cannot open $exe for its resources." }
    foreach ($id in $files.Keys) {
        $data = [IO.File]::ReadAllBytes($files[$id])
        if (-not [WinCare.Res]::UpdateResource($h, $rcdata, [IntPtr][int]$id, 0, $data, $data.Length)) { throw "Cannot add resource $id." }
    }
    if (-not [WinCare.Res]::EndUpdateResource($h, $false)) { throw "Cannot write the resources of $exe." }
    $module = [WinCare.Res]::LoadLibraryEx($exe, [IntPtr]::Zero, 2)    # as data, nothing runs
    if ($module -eq [IntPtr]::Zero) { throw "Cannot read $exe back." }
    try {
        foreach ($id in $files.Keys) {
            $r = [WinCare.Res]::FindResource($module, [IntPtr][int]$id, $rcdata)
            $n = [WinCare.Res]::SizeofResource($module, $r)
            $back = New-Object byte[] $n
            [Runtime.InteropServices.Marshal]::Copy([WinCare.Res]::LockResource([WinCare.Res]::LoadResource($module, $r)), $back, 0, $n)
            if ([Convert]::ToBase64String($back) -cne [Convert]::ToBase64String([IO.File]::ReadAllBytes($files[$id]))) { throw "Resource $id differs." }
        }
    } finally { [void][WinCare.Res]::FreeLibrary($module) }
}
# The script becomes a text constant, with the hash of the app and the version in it. ASCII only.
function Write-Embed([string]$hash, [string]$version, [string]$uninstallHash) {
    $script = [IO.File]::ReadAllText("$PSScriptRoot\setup.ps1").Replace("`r`n", "`n")
    $script += "`n`$script:AppHash = '$hash'`n`$script:AppVersion = '$version'`n`$script:UninstallHash = '$uninstallHash'`nInvoke-Setup `$Action `$Payload`n"
    if ($script -match '[^\x00-\x7F]') { throw 'setup.ps1 must contain only ASCII characters.' }
    if ($script.Contains('"####')) { throw 'setup.ps1 contains the end mark of the embedded text.' }
    $text = "/// Made by build.ps1 from setup.ps1. Do not edit.`nnamespace setup`n`npub const SCRIPT: str = r####`"$script`"####`n"
    $to = "$PSScriptRoot\script_embed.blood"
    if (-not [IO.File]::Exists($to) -or [IO.File]::ReadAllText($to) -cne $text) { [IO.File]::WriteAllText($to, $text) }
}
# One window program: built, set to its rights, with its files inside.
function New-Exe([string]$exe, [string]$level, [hashtable]$files, [string]$work) {
    Invoke-Tool 'blood' @('build', 'setup.main', '-o', $exe)
    $editbin = Find-Tool "${env:ProgramFiles(x86)}\Microsoft Visual Studio\2022\*\VC\Tools\MSVC\*\bin\Hostx64\x64\editbin.exe"
    Invoke-Tool $editbin @('/NOLOGO', '/SUBSYSTEM:WINDOWS', $exe)
    Set-SystemDllsOnly $exe
    Set-Level $exe $level $work
    Add-Payload $exe $files
}
$work = $null
try {
    Set-Location $PSScriptRoot
    $version = [regex]::Match([IO.File]::ReadAllText("$PSScriptRoot\..\package.blood"), '(?m)^\s*version:\s*"(\d+\.\d+\.\d+)"').Groups[1].Value
    if (-not $version) { throw 'No version in ..\package.blood.' }
    if ($EmbedOnly) { Write-Embed '' $version ''; exit 0 }

    $env:Path = "$env:LOCALAPPDATA\Programs\Blood\bin;C:\Program Files\LLVM\bin;$env:Path"
    $work = Join-Path ([IO.Path]::GetTempPath()) "wincare-setup-build-$([guid]::NewGuid().ToString('N'))"
    [void][IO.Directory]::CreateDirectory($work)
    Write-Logo "$PSScriptRoot\assets\wincare.png" "$work\logo.rgba"

    if ($Shots) {
        if (-not [IO.File]::Exists("$PSScriptRoot\script_embed.blood")) { Write-Embed '' $version '' }
        Invoke-Tool 'blood' @('build', 'setup.render.main', '-o', "$work\render.exe")
        [void][IO.Directory]::CreateDirectory("$PSScriptRoot\shots")
        $env:WCS_LOGO = "$work\logo.rgba"
        foreach ($name in 'ready', 'unticked', 'warning', 'installing', 'installed', 'error', 'remove', 'removing', 'removed') {
            $env:WCS_SHOT = $name
            $png = "$PSScriptRoot\shots\$name.png"
            if ([IO.File]::Exists($png)) { [IO.File]::Delete($png) }
            $p = Start-Process "$work\render.exe" -ArgumentList "--headless-render `"$png`" --frames 12" -PassThru -NoNewWindow -RedirectStandardOutput "$work\out.txt"
            if (-not $p.WaitForExit(30000)) { $p.Kill(); throw "The picture $name did not finish." }
            if (-not [IO.File]::Exists($png)) { throw "No picture for $name." }
            "drew $png"
        }
        exit 0
    }

    $app = "$PSScriptRoot\..\wincare.exe"
    if (-not [IO.File]::Exists($app)) { throw 'Not found: ..\wincare.exe. Build the app first with ..\build.ps1.' }
    # An exe that is older than its sources has old behaviour (the same list as in ..\package.ps1).
    $built = (Get-Item -LiteralPath $app).LastWriteTimeUtc
    $sources = @(Get-ChildItem -LiteralPath "$PSScriptRoot\.." -Filter '*.blood' | Where-Object { $_.Name -notlike '*_tests.blood' }) +
        @('engine.ps1', 'package.blood', 'package.lock', 'build.ps1' | ForEach-Object { Get-Item -LiteralPath "$PSScriptRoot\..\$_" })
    $newer = @($sources | Where-Object { $_.LastWriteTimeUtc -gt $built } | ForEach-Object { $_.Name } | Select-Object -Unique)
    if ($newer) { throw "..\wincare.exe is older than $($newer -join ', '). Run ..\build.ps1 again." }
    # The installed app asks for no rights itself. "Always run as administrator" does that.
    [IO.File]::Copy($app, "$work\wincare.exe")
    Set-Level "$work\wincare.exe" 'asInvoker' $work
    $hash = (Get-FileHash -LiteralPath "$work\wincare.exe" -Algorithm SHA256).Hash.ToLowerInvariant()

    $name = if ($Dev) { 'wincare-setup-dev.exe' } else { 'wincare-setup.exe' }
    $level = if ($Dev) { 'asInvoker' } else { 'requireAdministrator' }
    # First uninstall.exe: the same program without the app and without itself. Its hash then goes
    # into the script of the setup.
    Write-Embed $hash $version ''
    New-Exe "$work\uninstall.exe" $level @{ 102 = "$work\logo.rgba" } $work
    Write-Embed $hash $version (Get-FileHash -LiteralPath "$work\uninstall.exe" -Algorithm SHA256).Hash.ToLowerInvariant()
    $exe = "$work\$name"
    New-Exe $exe $level @{ 101 = "$work\wincare.exe"; 102 = "$work\logo.rgba"; 103 = "$work\uninstall.exe" } $work
    # Only a finished exe takes the name.
    Copy-Item -LiteralPath $exe -Destination "$PSScriptRoot\$name" -Force
    "built $name ($level), wincare $version, app SHA-256 $hash"
    exit 0
} catch {
    [Console]::Error.WriteLine("build.ps1: $($_.Exception.Message)")
    exit 1
} finally {
    if ($work -and [IO.Directory]::Exists($work)) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}
