# Runs engine.ps1 against a throwaway fixture. Nothing outside it is touched.
$ErrorActionPreference = 'Stop'
$engine = Join-Path $PSScriptRoot 'engine.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ("wincare-test-" + [guid]::NewGuid())
$script:failures = 0
function Assert($cond, $what) { if ($cond) { "ok   $what" } else { "FAIL $what"; $script:failures++ } }
function New-Fixture($path, $ageDays) {
    New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
    [IO.File]::WriteAllBytes($path, (New-Object byte[] 100))
    (Get-Item -LiteralPath $path).LastWriteTime = (Get-Date).AddDays(-$ageDays)
}
try {
    New-Fixture "$root\Temp\old\a.tmp" 5
    New-Fixture "$root\Temp\new.tmp" 0
    New-Fixture "$root\Keep\precious.txt" 5
    New-Fixture "$root\Local\Google\Chrome\User Data\Default\Cache\c1" 0
    New-Fixture "$root\Local\Google\Chrome\User Data\Default\Cookies" 5
    New-Item -ItemType Junction -Path "$root\Temp\link" -Target "$root\Keep" | Out-Null
    $env:WINCARE_ROOT = $root; $env:WINCARE_ADMIN = '0'

    $scan = & $engine scan
    Assert ($scan -contains 'usertemp|100|1|ready') 'scan counts only old temp files'
    Assert ($scan -contains 'browser|100|1|ready') 'scan finds browser cache'
    Assert ($scan -contains 'wintemp|0|0|admin') 'admin item is refused without admin'
    Assert (Test-Path "$root\Temp\old\a.tmp") 'scan deletes nothing'

    $clean = & $engine clean -Ids usertemp
    Assert ($clean -contains 'usertemp|100|1|done') 'clean reports freed bytes'
    Assert (-not (Test-Path "$root\Temp\old\a.tmp")) 'old temp file removed'
    Assert (Test-Path "$root\Temp\new.tmp") 'recent temp file kept'
    Assert (Test-Path "$root\Keep\precious.txt") 'junction not followed'
    Assert (Test-Path "$root\Local\Google\Chrome\User Data\Default\Cache\c1") 'unselected item untouched'

    & $engine clean -Ids browser | Out-Null
    Assert (Test-Path "$root\Local\Google\Chrome\User Data\Default\Cookies") 'cookies kept'

    $ErrorActionPreference = 'Continue'
    & powershell -NoProfile -ExecutionPolicy Bypass -File $engine clean -Ids nope 2>$null
    Assert ($LASTEXITCODE -eq 2) 'unknown id exits 2'
    $ErrorActionPreference = 'Stop'
    & powershell -NoProfile -ExecutionPolicy Bypass -File $engine scan -Out "$root\r.txt"
    Assert ((Get-Content "$root\r.txt").Count -eq 13) 'result file lists 13 items'
} finally {
    $env:WINCARE_ROOT = $null; $env:WINCARE_ADMIN = $null
    if (Test-Path "$root\Temp\link") { [IO.Directory]::Delete("$root\Temp\link") }
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
if ($script:failures) { "$script:failures failed"; exit 1 } else { 'all passed' }
