<#
.SYNOPSIS
WinCare engine: scan (read-only) or clean selected Windows maintenance items.
.DESCRIPTION
  engine.ps1 scan  [-Out file]                 read-only, reports every item
  engine.ps1 clean -Ids a,b,c [-Out file]      cleans or runs ONLY the named items
  engine.ps1 -Help

Output, one line per item:  id|bytes|files|state
state: ready, done, partial (some files locked or limit hit), admin (needs administrator),
       failed. bytes = reclaimable (scan) or freed (clean).
Exit code: 0 ok, 1 an item failed, 2 bad arguments.

Set WINCARE_ROOT to a folder to run against a fixture; system commands are then skipped.
#>
param(
    [Parameter(Position = 0)][string]$Command,
    [string]$Ids = '',
    [string]$Out = '',
    [switch]$Help
)
$ErrorActionPreference = 'Stop'
$MaxFiles = 500000
$fixture = $env:WINCARE_ROOT

if ($Help -or -not $Command) { Get-Help $PSCommandPath -Full; exit 0 }
if ($Command -notin 'scan', 'clean') { [Console]::Error.WriteLine("unknown command: $Command"); exit 2 }

if ($fixture) {
    $local = Join-Path $fixture 'Local'
    $temp = Join-Path $fixture 'Temp'
    $win = Join-Path $fixture 'Windows'
    $isAdmin = $env:WINCARE_ADMIN -eq '1'
} else {
    $local = $env:LOCALAPPDATA
    $temp = $env:TEMP
    $win = $env:windir
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-Subfolders([string]$pattern) {
    @(Get-Item -Path $pattern -Force -ErrorAction SilentlyContinue | Where-Object { $_.PSIsContainer } | ForEach-Object { $_.FullName })
}

function Get-Roots([string]$id) {
    switch ($id) {
        'usertemp' { @($temp) }
        'thumbs' { @("$local\Microsoft\Windows\Explorer") }
        'shader' { @("$local\D3DSCache", "$local\NVIDIA\DXCache", "$local\AMD\DxCache") }
        'crash' { @("$local\CrashDumps", "$local\Microsoft\Windows\WER\ReportArchive", "$local\Microsoft\Windows\WER\ReportQueue") }
        'browser' {
            foreach ($b in 'Google\Chrome', 'Microsoft\Edge', 'BraveSoftware\Brave-Browser') {
                foreach ($p in 'Default', 'Profile *') {
                    foreach ($c in 'Cache', 'Code Cache', 'GPUCache') { Get-Subfolders "$local\$b\User Data\$p\$c" }
                }
            }
            Get-Subfolders "$local\Mozilla\Firefox\Profiles\*\cache2"
        }
        'wintemp' { @("$win\Temp") }
        'winupdate' { @("$win\SoftwareDistribution\Download") }
        'recycle' { if ($fixture) { @("$fixture\Recycle") } }
    }
}

# Lists files under the item's folders. Never follows junctions or symlinks.
function Get-Targets([string]$id) {
    $files = New-Object System.Collections.Generic.List[object]
    $dirs = New-Object System.Collections.Generic.List[string]
    $cutoff = (Get-Date).AddHours(-24)
    $partial = $false
    foreach ($root in @(Get-Roots $id)) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        if ((Get-Item -LiteralPath $root -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        $stack = New-Object System.Collections.Generic.Stack[string]
        $stack.Push($root)
        while ($stack.Count -gt 0 -and $files.Count -lt $MaxFiles) {
            foreach ($e in @(Get-ChildItem -LiteralPath $stack.Pop() -Force -ErrorAction SilentlyContinue)) {
                if ($e.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                if ($e.PSIsContainer) {
                    if ($id -ne 'thumbs') { $stack.Push($e.FullName); $dirs.Add($e.FullName) }
                    continue
                }
                if ($id -eq 'thumbs' -and $e.Name -notmatch '^(thumbcache|iconcache)_.*\.db$') { continue }
                if ($id -in 'usertemp', 'wintemp' -and $e.LastWriteTime -gt $cutoff) { continue }
                if ($files.Count -ge $MaxFiles) { $partial = $true; break }
                $files.Add($e)
            }
        }
        if ($stack.Count -gt 0) { $partial = $true }
    }
    @{ files = $files; dirs = $dirs; partial = $partial }
}

function Invoke-Native([string]$exe, [string[]]$arguments) {
    & $exe @arguments | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "$exe exited with $LASTEXITCODE" }
}

$actions = @{
    dns       = { Invoke-Native ipconfig.exe @('/flushdns') }
    trim      = { Optimize-Volume -DriveLetter $env:SystemDrive.TrimEnd(':') }
    component = { Invoke-Native dism.exe @('/Online', '/Cleanup-Image', '/StartComponentCleanup') }
    power     = { Invoke-Native powercfg.exe @('/setactive', 'SCHEME_MIN') }
    delivery  = { Delete-DeliveryOptimizationCache -Force }
}
$adminOnly = 'wintemp', 'winupdate', 'delivery', 'trim', 'component'
$all = 'usertemp', 'thumbs', 'shader', 'crash', 'browser', 'recycle', 'wintemp', 'winupdate', 'delivery', 'dns', 'trim', 'component', 'power'

$selected = $all
if ($Command -eq 'clean') {
    $selected = @($Ids -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $bad = @($selected | Where-Object { $_ -notin $all })
    if ($selected.Count -eq 0 -or $bad.Count -gt 0) { [Console]::Error.WriteLine("bad -Ids: $Ids"); exit 2 }
}

$failed = $false
$lines = foreach ($id in $selected) {
    [long]$bytes = 0; [long]$count = 0; $state = 'ready'
    try {
        if ($id -in $adminOnly -and -not $isAdmin) {
            $state = 'admin'
        } elseif ($id -eq 'recycle' -and -not $fixture) {
            $bin = (New-Object -ComObject Shell.Application).Namespace(10)
            foreach ($i in @($bin.Items())) { $bytes += [long]$i.ExtendedProperty('Size'); $count++ }
            if ($Command -eq 'clean') {
                if ($count -gt 0) { Clear-RecycleBin -Force }
                $state = 'done'
            }
        } elseif ($actions.ContainsKey($id)) {
            if ($Command -eq 'clean') {
                if (-not $fixture) { & $actions[$id] | Out-Null }
                $state = 'done'
            }
        } else {
            $t = Get-Targets $id
            foreach ($f in $t.files) {
                if ($Command -eq 'clean') {
                    try { Remove-Item -LiteralPath $f.FullName -Force } catch { $t.partial = $true; continue }
                }
                $bytes += $f.Length; $count++
            }
            if ($Command -eq 'clean') {
                # Deepest first, and only folders that are now empty.
                foreach ($d in @($t.dirs | Sort-Object Length -Descending)) {
                    try { [IO.Directory]::Delete($d, $false) } catch { }
                }
                $state = 'done'
            }
            if ($t.partial) { $state = 'partial' }
        }
    } catch {
        [Console]::Error.WriteLine("${id}: $($_.Exception.Message)")
        $state = 'failed'; $failed = $true
    }
    "$id|$bytes|$count|$state"
}

if ($Out) {
    # Write then rename, so the app never reads a half-written result.
    [IO.File]::WriteAllText("$Out.tmp", (($lines -join "`n") + "`n"))
    Move-Item -LiteralPath "$Out.tmp" -Destination $Out -Force
} else {
    $lines
}
if ($failed) { exit 1 }
