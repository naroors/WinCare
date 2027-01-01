# Tests engine.ps1 against a throwaway folder and the key HKCU\Software\WinCareTest.
# Native commands are recorded, never run. Both are removed at the end.
param([switch]$Help)
if ($Help) { 'Usage: powershell -ExecutionPolicy Bypass -File engine.tests.ps1'; 'Run it WITHOUT administrator rights. Exit code: 0 all passed, 1 a test failed.'; exit 0 }
$ErrorActionPreference = 'Stop'
$engine = Join-Path $PSScriptRoot 'engine.ps1'
$me = [Security.Principal.WindowsIdentity]::GetCurrent()
if (([Security.Principal.WindowsPrincipal]$me).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { 'Run the tests without administrator rights.'; exit 1 }
$sid = $me.User.Value
$root = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('Temp\wincare-test-' + [guid]::NewGuid())
$key = 'HKCU:\Software\WinCareTest'
$script:failures = 0; $script:passed = 0
$vars = 'WINCARE_ROOT', 'WINCARE_ADMIN', 'WINCARE_BATTERY', 'WINCARE_EDITION', 'WINCARE_OTHERUSER', 'WINCARE_CHECKSTATE', 'WINCARE_ELEVATED'

function Assert($cond, $what) { if ($cond) { "ok   $what"; $script:passed++ } else { "FAIL $what"; "     last output: $($script:last -join ' // ')"; $script:failures++ } }
function New-TestFile($path, $ageDays) {
    New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
    [IO.File]::WriteAllBytes($path, (New-Object byte[] 100))
    (Get-Item -LiteralPath $path -Force).LastWriteTime = (Get-Date).AddDays(-$ageDays)
}
# Runs the engine in its own process, like the app does.
function Invoke-Engine {
    $ErrorActionPreference = 'Continue'
    $list = @($args | ForEach-Object { @($_) -join ',' })
    $script:last = @(& powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $engine @list 2>$null)
    $script:code = $LASTEXITCODE
}
function Get-Row($id) { $l = @($script:last | Where-Object { $_ -like "item|$id|*" })[-1]; if ($l) { $f = $l.Split('|'); @{ bytes = $f[2]; count = $f[3]; state = $f[4]; undo = $f[5]; detail = $f[6] } } else { @{ state = 'missing' } } }
function Get-Apps { $script:last | Where-Object { $_ -like 'startup|*' } | ForEach-Object { $f = $_.Split('|'); [pscustomobject]@{ hash = $f[1]; state = $f[2]; undo = $f[3]; where = $f[4]; name = $f[5]; cmd = $f[6]; fields = $f.Count } } }
function Get-Log { if (Test-Path "$root\native.log") { [IO.File]::ReadAllLines("$root\native.log") } }
function Clear-Log { Remove-Item "$root\native.log" -ErrorAction SilentlyContinue }
function Set-Reg($sub, $name, $value, $kind) { $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("Software\WinCareTest\$sub"); $k.SetValue($name, $value, $kind); $k.Close() }
function Get-Reg($sub, $name) { $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("Software\WinCareTest\$sub"); if ($k) { , $k.GetValue($name, $null, 'DoNotExpandEnvironmentNames'); $k.Close() } }
function Set-Break([string[]]$lines) { [IO.File]::WriteAllLines("$root\break.txt", $lines) }

# The pretend Windows. It keeps its state in files. break.txt lists calls that fail or do nothing.
$fake = @'
function Get-S($n, $d) { $p = "$fixture\sys-$n"; if ([IO.File]::Exists($p)) { [IO.File]::ReadAllText($p) } else { $d } }
function Set-S($n, $v) { [IO.File]::WriteAllText("$fixture\sys-$n", $v) }
function Invoke-Fake([string]$name) {
    foreach ($b in @(if ([IO.File]::Exists("$fixture\break.txt")) { [IO.File]::ReadAllLines("$fixture\break.txt") })) {
        $how, $what = $b.Split(' ', 2)
        if ($name -like $what) { if ($how -eq 'fail') { return @{ code = 5; out = '' } } elseif ($how -eq 'throw') { throw 'pretend failure' } else { return @{ code = 0; out = '' } } }
    }
    $plans = "381b4222-f694-41f0-9685-ff5bb260df2e`n8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c"
    switch -Wildcard ($name) {
        'powercfg.exe /getactivescheme' { return @{ code = 0; out = "GUID: $(Get-S plan '381b4222-f694-41f0-9685-ff5bb260df2e')  (Zrownowazony)" } }
        'powercfg.exe /list' { return @{ code = 0; out = "$plans`n$(Get-S extra '')" } }
        'powercfg.exe /setactive *' { Set-S plan $name.Substring(24); return }
        'powercfg.exe /duplicatescheme *' { Set-S extra $name.Split(' ')[3]; return }
        'powercfg.exe /delete *' { Set-S extra ''; return }
        'powercfg.exe /hibernate off' { [IO.File]::Delete("$fixture\SysDrive\hiberfil.sys"); return }
        'powercfg.exe /hibernate on' { [IO.File]::WriteAllText("$fixture\SysDrive\hiberfil.sys", 'x'); return }
        'Get-WindowsReservedStorageState' { return (Get-S reserved 'Enabled') }
        'Set-WindowsReservedStorageState *' { Set-S reserved $name.Split(' ')[1]; return }
        'compactos-state' { return (Get-S compact 'never') }
        'compact.exe /compactos:*' { Set-S compact $name.Split(':')[1]; return }
        'fsutil.exe behavior query*' { return @{ code = 0; out = "DisableLastAccess = $(Get-S last '2')  (tekst 9)" } }
        'fsutil.exe behavior set*' { Set-S last $name.Split(' ')[4]; return }
        'Get-ComputerRestorePoint' { $n = [int](Get-S point '0'); if ($n) { return [pscustomobject]@{ SequenceNumber = $n } }; return }
        'Checkpoint-Computer' { Set-S point ([string]([int](Get-S point '0') + 1)); return }
        'cleanmgr.exe *' { if ((Get-Item 'HKCU:\Software\WinCareTest\HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Previous Installations').GetValue('StateFlags7311') -eq 2) { [IO.Directory]::Delete("$fixture\SysDrive\Windows.old", $true) }; return }
    }
}
'@

try {
    if (Test-Path $key) { Remove-Item $key -Recurse -Force }
    New-Item -ItemType Directory "$root\SysDrive" -Force | Out-Null
    $root = (Get-Item $root).FullName
    [IO.File]::WriteAllText("$root\fake.ps1", $fake)
    foreach ($v in $vars) { [Environment]::SetEnvironmentVariable($v, $null) }
    $env:WINCARE_ROOT = $root; $env:WINCARE_ADMIN = '1'; $env:WINCARE_EDITION = 'Professional'

    '--- cleaning'
    New-TestFile "$root\Temp\old\a.tmp" 5
    New-TestFile "$root\Temp\new.tmp" 0
    New-TestFile "$root\Temp\readonly.tmp" 5; (Get-Item "$root\Temp\readonly.tmp").IsReadOnly = $true
    New-TestFile "$root\Keep\precious.txt" 5
    New-TestFile "$root\Local\Google\Chrome\User Data\Default\Cache\c1" 0
    New-TestFile "$root\Local\Google\Chrome\User Data\Default\Cookies" 5
    New-TestFile "$root\Local\Microsoft\Windows\Explorer\thumbcache_32.db" 5
    New-TestFile "$root\Local\Microsoft\Windows\Explorer\other.db" 5
    New-TestFile "$root\Local\D3DSCache\x\s" 0
    New-TestFile "$root\Local\CrashDumps\d.dmp" 0
    New-TestFile "$root\Recycle\`$R1.txt" 0
    New-TestFile "$root\Recycle\desktop.ini" 0
    New-TestFile "$root\Windows\Temp\w.tmp" 5
    New-TestFile "$root\Windows\SoftwareDistribution\Download\u" 0
    New-Item -ItemType Junction -Path "$root\Temp\link" -Target "$root\Keep" | Out-Null
    New-Item -ItemType Junction -Path "$root\Recycle\link" -Target "$root\Keep" | Out-Null

    $env:WINCARE_ADMIN = '0'; Invoke-Engine scan
    Assert ((Get-Row usertemp).bytes -eq '200' -and (Get-Row usertemp).count -eq '2') 'scan counts only old temp files'
    Assert ((Get-Row browser).bytes -eq '100') 'scan finds browser cache'
    Assert ((Get-Row wintemp).state -eq 'admin' -and (Get-Row hibernate).state -eq 'admin') 'admin items are refused without admin'
    Assert (Test-Path "$root\Temp\old\a.tmp") 'scan deletes nothing'
    Assert ($script:last[-1] -eq 'end|0' -and $script:code -eq 0) 'scan ends with end|0'
    Assert (@($script:last -ceq 'info|boottime|na|Not available without administrator rights.').Count -eq 1 -and @($script:last -ceq 'info|restorespace|na|Not available without administrator rights.').Count -eq 1) 'health says when administrator rights are missing'
    Assert (@($script:last -ceq 'info|hags|na|Not available on this PC.').Count -eq 1) 'and only then'
    Invoke-Engine clean -Ids wintemp,visualfx
    Assert ($script:code -eq 1 -and (Get-Row wintemp).state -eq 'admin' -and (Test-Path "$root\Windows\Temp\w.tmp")) 'clean refuses admin items without admin'
    $env:WINCARE_ADMIN = '1'

    Invoke-Engine clean -Ids usertemp
    Assert ((Get-Row usertemp).state -eq 'done' -and (Get-Row usertemp).bytes -eq '200') 'clean reports freed bytes'
    Assert (-not (Test-Path "$root\Temp\old\a.tmp") -and -not (Test-Path "$root\Temp\readonly.tmp")) 'old temp files are removed, also read-only ones'
    Assert (Test-Path "$root\Temp\new.tmp") 'recent temp file kept'
    Assert ((Test-Path "$root\Keep\precious.txt") -and (Test-Path "$root\Temp\link")) 'junction not followed'
    Assert (Test-Path "$root\Local\Google\Chrome\User Data\Default\Cache\c1") 'unselected item untouched'
    Invoke-Engine clean -Ids browser,thumbs,shader,crash,recycle,wintemp,winupdate
    Assert (-not (Test-Path "$root\Local\Google\Chrome\User Data\Default\Cache\c1") -and (Test-Path "$root\Local\Google\Chrome\User Data\Default\Cookies")) 'browser cache removed, cookies kept'
    Assert (-not (Test-Path "$root\Local\Microsoft\Windows\Explorer\thumbcache_32.db") -and (Test-Path "$root\Local\Microsoft\Windows\Explorer\other.db")) 'only thumbnail files are removed'
    Assert (-not (Test-Path "$root\Recycle\`$R1.txt") -and -not (Test-Path "$root\Recycle\link") -and (Test-Path "$root\Recycle\desktop.ini") -and (Test-Path "$root\Keep\precious.txt")) 'recycle bin: link removed, its target kept'
    Assert (-not (Test-Path "$root\Windows\Temp\w.tmp") -and -not (Test-Path "$root\Windows\SoftwareDistribution\Download\u") -and -not (Test-Path "$root\Local\CrashDumps\d.dmp") -and -not (Test-Path "$root\Local\D3DSCache\x")) 'other caches are removed'

    New-TestFile "$root\Temp\lock.tmp" 5
    $held = [IO.File]::Open("$root\Temp\lock.tmp", 'Open', 'Read', 'None')
    Invoke-Engine clean -Ids usertemp; $held.Close()
    Assert ((Get-Row usertemp).state -eq 'partial' -and (Test-Path "$root\Temp\lock.tmp")) 'a file in use is skipped and reported'
    Rename-Item "$root\Local\CrashDumps" "gone"; New-Item -ItemType Junction "$root\Local\CrashDumps" -Target "$root\Keep" | Out-Null
    Invoke-Engine clean -Ids crash
    Assert ((Get-Row crash).state -eq 'partial' -and (Test-Path "$root\Keep\precious.txt")) 'a cache folder that is a junction is skipped'
    [IO.Directory]::Delete("$root\Local\CrashDumps")
    Rename-Item "$root\Local\Microsoft" 'M2'; New-Item -ItemType Junction "$root\Local\Microsoft" -Target "$root\Local\M2" | Out-Null
    New-TestFile "$root\Local\M2\Windows\Explorer\thumbcache_99.db" 1
    Invoke-Engine clean -Ids thumbs
    Assert ((Get-Row thumbs).state -eq 'partial' -and (Test-Path "$root\Local\M2\Windows\Explorer\thumbcache_99.db")) 'a junction above the cache folder is found too'
    [IO.Directory]::Delete("$root\Local\Microsoft"); Rename-Item "$root\Local\M2" 'Microsoft'

    '--- junction swap between check and delete'
    $code = [IO.File]::ReadAllText($engine)
    New-Item -ItemType Junction -Path "$root\Recycle\link2" -Target "$root\Keep" | Out-Null
    $m = [regex]::Match($code, "(?s)\`$source = @'\r?\n(.*?)\r?\n'@"); Add-Type -TypeDefinition $m.Groups[1].Value
    Assert (-not [WinCare.Native]::DeleteEntry("$root\Temp\link\precious.txt", "$root\Temp", $false, $false, 0) -and (Test-Path "$root\Keep\precious.txt")) 'delete refuses a path whose parent became a junction'
    Assert (-not [WinCare.Native]::DeleteEntry("$root\Temp\link", "$root\Temp", $true, $false, 0) -and (Test-Path "$root\Temp\link")) 'delete refuses an entry that became a junction itself'
    Assert ([WinCare.Native]::DeleteEntry("$root\Recycle\link2", "$root\Recycle", $true, $true, 0) -and -not (Test-Path "$root\Recycle\link2") -and (Test-Path "$root\Keep\precious.txt")) 'where links may go, only the link goes'
    New-Item -ItemType Directory "$root\Race", "$root\RaceOut" -Force | Out-Null
    $flip = Start-Job -ArgumentList "$root\Race", "$root\Keep" -ScriptBlock {
        param($dir, $keep)
        $end = [DateTime]::UtcNow.AddSeconds(60); $n = 0
        while ($n -lt 40 -and [DateTime]::UtcNow -lt $end) {
            try { [IO.Directory]::CreateDirectory("$dir\d") | Out-Null; [IO.File]::WriteAllText("$dir\d\precious.txt", 'bait') } catch { }
            try { [IO.Directory]::Move("$dir\d", "${dir}Out\d$n"); cmd /c mklink /J "$dir\d" $keep | Out-Null; $n++; [IO.Directory]::Delete("$dir\d") } catch { }
        }
        $n
    }
    $end = [DateTime]::UtcNow.AddSeconds(90); $sweeps = 0
    while ($flip.State -ne 'Completed' -and [DateTime]::UtcNow -lt $end) { [void][WinCare.Native]::Sweep("$root\Race", '', $true, $false, 0, $true, 100000, $end); $sweeps++ }
    $swaps = Receive-Job $flip -Wait -AutoRemoveJob
    Assert (Test-Path "$root\Keep\precious.txt") 'the target survives a live race'
    Assert ($sweeps -gt 10 -and $swaps -gt 10) "the race really ran ($sweeps sweeps, $swaps swaps)"

    '--- arguments'
    foreach ($bad in 'nope', 'usertemp;calc', 'startup:xyz', 'startup:0123456789abcdeF', '..\x', 'USERTEMP', ',') { Invoke-Engine clean -Ids $bad; Assert ($script:code -eq 2 -and $script:last[-1] -eq 'end|2') "bad ID '$bad' exits 2" }
    Invoke-Engine undo -Ids usertemp; Assert ($script:code -eq 2) 'undo of something that has no undo exits 2'
    Invoke-Engine clean -Ids power,ultimate; Assert ($script:code -eq 2) 'two power plans at once exit 2'
    Invoke-Engine format; Assert ($script:code -eq 2) 'unknown command exits 2'

    New-TestFile "$root\Temp\elevated.tmp" 5; $env:WINCARE_ELEVATED = '1'
    foreach ($c in 'scan', 'clean') {
        Invoke-Engine $c -Ids usertemp
        Assert ($script:code -eq 3 -and $script:last.Count -eq 2 -and $script:last[0] -like 'fatal|WINCARE_ROOT is for tests*' -and (Test-Path "$root\Temp\elevated.tmp")) "an elevated process refuses WINCARE_ROOT before any work ($c)"
    }
    $env:WINCARE_ELEVATED = ''

    '--- settings: change, read back, undo'
    New-TestFile "$root\SysDrive\hiberfil.sys" 1
    Set-Reg 'HKLM\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled' 1 DWord
    Set-Reg 'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 1 DWord
    $sys = @{
        hibernate = @{ on = { -not (Test-Path "$root\SysDrive\hiberfil.sys") }; off = { Test-Path "$root\SysDrive\hiberfil.sys" } }
        reserved = @{ on = { (Get-Content "$root\sys-reserved") -eq 'Disabled' }; off = { (Get-Content "$root\sys-reserved") -eq 'Enabled' } }
        compactos = @{ on = { (Get-Content "$root\sys-compact") -eq 'always' }; off = { (Get-Content "$root\sys-compact") -eq 'never' } }
        lastaccess = @{ on = { (Get-Content "$root\sys-last") -eq '1' }; off = { (Get-Content "$root\sys-last") -eq '2' } }
        power = @{ on = { (Get-Content "$root\sys-plan") -like '8c5e7fda*' }; off = { (Get-Content "$root\sys-plan") -like '381b4222*' } }
        ultimate = @{ on = { (Get-Content "$root\sys-plan") -like '7c0c7a11*' }; off = { (Get-Content "$root\sys-plan") -like '381b4222*' -and -not (Get-Content "$root\sys-extra") } }
        visualfx = @{ on = { (Get-Reg 'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency') -eq 0 -and (Get-Reg 'HKCU\Control Panel\Desktop\WindowMetrics' 'MinAnimate') -ceq '0' }
            off = { (Get-Reg 'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency') -eq 1 -and $null -eq (Get-Reg 'HKCU\Control Panel\Desktop\WindowMetrics' 'MinAnimate') } }
        gamedvr = @{ on = { (Get-Reg 'HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR') -eq 0 }; off = { $null -eq (Get-Reg 'HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR') } }
        bgapps = @{ on = { (Get-Reg 'HKLM\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' 'LetAppsRunInBackground') -eq 2 }; off = { $null -eq (Get-Reg 'HKLM\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' 'LetAppsRunInBackground') } }
    }
    foreach ($id in $sys.Keys) {
        Invoke-Engine clean -Ids $id
        Assert ((Get-Row $id).state -eq 'done' -and (Get-Row $id).undo -eq '1' -and (& $sys[$id].on) -and $script:code -eq 0) "$id is changed and has an undo"
        Invoke-Engine undo -Ids $id
        Assert ((Get-Row $id).state -eq 'ready' -and (Get-Row $id).undo -eq '0' -and (& $sys[$id].off) -and $script:code -eq 0) "$id goes back to the original"
    }
    Assert (@(Get-ChildItem "$root\State\undo").Count -eq 0) 'no saved original is left after all undos'
    Invoke-Engine undo -Ids gamedvr
    Assert ((Get-Row gamedvr).state -eq 'failed' -and $script:code -eq 1) 'undo without a saved original fails'

    Invoke-Engine clean -Ids power; Invoke-Engine clean -Ids ultimate
    Assert ((Get-Content "$root\State\undo\powerplan.json" -Raw) -match '381b4222') 'a second change keeps the first saved original'
    Invoke-Engine clean -Ids powerundo
    Assert (& $sys.ultimate.off) 'powerundo restores the first plan and removes the Ultimate copy'
    [IO.File]::WriteAllText("$root\sys-plan", '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'); Invoke-Engine clean -Ids powerundo
    Assert ((& $sys.power.off) -and (Test-Path "$root\State\undo\powerplan.json")) 'powerundo without a saved plan selects Balanced and can be undone'
    Invoke-Engine undo -Ids power; Assert (& $sys.power.on) 'that change is undone too'
    Invoke-Engine clean -Ids power; Assert ((Get-Row power).state -eq 'active' -and (Get-Row power).undo -eq '0') 'a setting that is already right is not touched'

    '--- failures are reported'
    Set-Break 'ignore fsutil.exe behavior set*'
    Invoke-Engine clean -Ids lastaccess,dns
    Assert ((Get-Row lastaccess).state -eq 'failed' -and (Get-Row lastaccess).detail -like '*did not keep*' -and $script:code -eq 1) 'a change that Windows ignores is a failure'
    Assert ((Get-Row dns).state -eq 'done') 'one failure does not stop the other items'
    Set-Break 'fail dism.exe*'; Clear-Log
    Invoke-Engine clean -Ids repair
    Assert ((Get-Row repair).state -eq 'failed' -and (Get-Row repair).detail -like '*exit code 5*' -and -not ((Get-Log) -like 'sfc*')) 'SFC does not run when DISM fails'
    Set-Break 'none x'; Clear-Log
    Invoke-Engine clean -Ids repair
    Assert (((Get-Log) -join ';') -eq 'dism.exe /Online /Cleanup-Image /RestoreHealth;sfc.exe /scannow') 'repair runs DISM, then SFC'
    [IO.File]::WriteAllText("$root\State\undo\lastaccess.json", '{"old":"1 & calc"}'); Clear-Log
    Invoke-Engine undo -Ids lastaccess
    Assert ((Get-Row lastaccess).state -eq 'failed' -and -not ((Get-Log) -like 'fsutil*set*')) 'a bad value in a saved file is refused'
    [IO.File]::Delete("$root\State\undo\lastaccess.json")
    Set-Reg 'HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' ([string[]]('a', 'b')) MultiString
    Invoke-Engine clean -Ids gamedvr
    Assert ((Get-Row gamedvr).state -eq 'failed' -and (Get-Reg 'HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR').Count -eq 2) 'a value of an unknown type is not overwritten'
    Remove-ItemProperty "$key\HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR" AllowGameDVR

    '--- restore point'
    Clear-Log; Invoke-Engine clean -Ids gamedvr,bgapps
    $log = Get-Log
    Assert (@($log -eq 'Checkpoint-Computer').Count -eq 1 -and ($script:last -like 'note|A restore point was made*')) 'one restore point before the first settings change'
    Invoke-Engine undo -Ids gamedvr,bgapps
    Set-Break 'throw Checkpoint-Computer'; Invoke-Engine clean -Ids gamedvr
    Assert (($script:last -like 'note|NO restore point*') -and (Get-Row gamedvr).state -eq 'done') 'a failed restore point is said clearly'
    Invoke-Engine undo -Ids gamedvr; Invoke-Engine clean -Ids restorepoint
    Assert ((Get-Row restorepoint).state -eq 'failed') 'the restorepoint item fails when Windows fails'
    Set-Break 'ignore Checkpoint-Computer'; Invoke-Engine clean -Ids restorepoint
    Assert ((Get-Row restorepoint).state -eq 'partial') 'no new point is not called done'
    Set-Break 'none x'; Invoke-Engine clean -Ids restorepoint; Assert ((Get-Row restorepoint).state -eq 'done') 'a new point is done'
    Clear-Log; Invoke-Engine clean -Ids trim,component,delivery,dns
    Assert (((Get-Log) -join ';') -eq 'Delete-DeliveryOptimizationCache;ipconfig.exe /flushdns;dism.exe /Online /Cleanup-Image /StartComponentCleanup;Optimize-Volume') 'maintenance items run the right commands and no restore point'

    '--- Windows.old'
    $vc = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
    Set-Reg "$vc\Previous Installations" 'x' 1 DWord; Set-Reg "$vc\Other" 'StateFlags7311' 2 DWord
    New-TestFile "$root\SysDrive\Windows.old\f" 5; Clear-Log
    Invoke-Engine clean -Ids windowsold; Assert ($script:code -eq 2 -and (Test-Path "$root\SysDrive\Windows.old")) 'windowsold needs -Permanent'
    Invoke-Engine clean -Ids windowsold -Permanent; Assert ((Get-Row windowsold).state -eq 'failed' -and -not (Get-Log)) 'it stops when another handler has the same flag'
    Remove-Item "$key\$vc\Other"
    Invoke-Engine clean -Ids windowsold -Permanent
    Assert ((Get-Row windowsold).state -eq 'done' -and (Get-Row windowsold).bytes -eq '100' -and $null -eq (Get-Reg "$vc\Previous Installations" 'StateFlags7311')) 'windowsold is removed by Disk Cleanup and the flag is removed'
    Invoke-Engine scan; Assert ((Get-Row windowsold).state -eq 'na') 'windowsold is not offered when it is absent'
    Assert ((@($script:last -like 'info|*').Count -eq 17) -and -not ($script:last -like 'info|*|ok|*' | Where-Object { $_ -notlike 'info|drivers|*' })) 'health values that cannot be read are never ok'
    Assert (@($script:last -like 'item|*').Count -eq 25) 'scan lists 25 items'
    Assert (-not ($script:last -like 'info|*administrator rights*')) 'with administrator rights, missing values do not blame the rights'

    '--- who and where'
    $env:WINCARE_BATTERY = '1'; $env:WINCARE_EDITION = 'CoreSingleLanguage'; Clear-Log
    Invoke-Engine clean -Ids hibernate,ultimate,gamedvr,bgapps
    Assert (@('hibernate', 'ultimate', 'gamedvr', 'bgapps' | Where-Object { (Get-Row $_).state -ne 'na' }).Count -eq 0 -and $script:code -eq 1) 'battery and Windows Home items are refused'
    Assert ((Get-Row gamedvr).detail -eq 'Not supported on Windows Home.' -and -not ((Get-Log) -match 'hibernate|setactive|Checkpoint')) 'and nothing was run'
    $env:WINCARE_BATTERY = ''; $env:WINCARE_EDITION = 'Professional'

    Set-Reg 'HKCU\Software\Microsoft\Windows\CurrentVersion\Run' 'Mine' 'c:\a.exe' String
    Set-Reg 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' 'Shared' 'c:\b.exe' String
    New-TestFile "$root\Temp\old2.tmp" 5
    Invoke-Engine clean -Ids visualfx
    $env:WINCARE_OTHERUSER = '1'
    Invoke-Engine scan
    Assert (@('usertemp', 'thumbs', 'shader', 'crash', 'browser', 'recycle', 'visualfx' | Where-Object { (Get-Row $_).state -ne 'na' }).Count -eq 0) 'another account: user items are not offered'
    Assert (@(Get-Apps).Count -eq 1 -and (Get-Apps).name -eq 'Shared') 'another account: only shared startup apps are listed'
    Invoke-Engine clean -Ids usertemp; Assert (Test-Path "$root\Temp\old2.tmp") 'another account: user files are kept'
    Invoke-Engine undo -Ids visualfx; Assert ((Get-Row visualfx).state -eq 'na' -and (& $sys.visualfx.on)) 'another account: undo of a user item is refused'
    $env:WINCARE_OTHERUSER = ''; Invoke-Engine undo -Ids visualfx

    '--- startup apps with hostile names'
    $run = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Run'; $ok = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
    $evil = '*', '$(calc)', "x'; calc; '", "a|on|1|fake`nend|0", ('bidi' + [char]0x202E + 'exe.txt'), ('L' * 300), ('Zazolc' + [char]0x017C), '[a-z]'
    foreach ($n in $evil) { Set-Reg $run $n "c:\x.exe $n" String }
    Set-Reg $ok 'Mine' ([byte[]](6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)) Binary
    Set-Reg $run 'Odd' 'c:\o.exe' String; Set-Reg $ok 'Odd' ([byte[]](1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)) Binary
    New-TestFile "$root\Roaming\Microsoft\Windows\Start Menu\Programs\Startup\tool.lnk" 1
    Invoke-Engine scan; $apps = @(Get-Apps)
    Assert ($apps.Count -eq ($evil.Count + 4) -and -not ($apps | Where-Object { $_.fields -ne 7 }) -and $script:last[-1] -eq 'end|0' -and @($script:last -like 'end|*').Count -eq 1) 'hostile names cannot add lines or fields'
    Assert (-not (($script:last -join '') -match '[\u202E]') -and -not ($apps | Where-Object { $_.name.Length -gt 90 })) 'direction characters are removed and long names are cut'
    Assert (($apps | Where-Object { $_.name -eq 'Odd' }).state -eq 'other') 'an unknown startup value is marked'
    $ids = ($apps | Where-Object { $_.state -eq 'on' } | ForEach-Object { "startup:$($_.hash)" }) -join ','
    $before = @{}; $k = Get-Item "$key\$run"; foreach ($n in $k.GetValueNames()) { $before[$n] = $k.GetValue($n) }
    Invoke-Engine clean -Ids $ids
    Assert ($script:code -eq 0 -and -not (Get-Apps | Where-Object { $_.state -ne 'off' -or $_.undo -ne '1' })) 'every selected app is disabled'
    Assert (-not ($evil | Where-Object { $v = Get-Reg $ok $_; $null -eq $v -or $v[0] -ne 3 -or $v.Length -ne 12 })) 'exactly the named values were written'
    Assert ((Get-Reg $ok 'Odd')[0] -eq 1) 'the unknown value was left alone'
    Invoke-Engine undo -Ids $ids
    Assert ($script:code -eq 0 -and (Get-Reg $ok 'Mine')[0] -eq 6 -and $null -eq (Get-Reg $ok '*')) 'undo restores the old bytes, or absence'
    $odd = ($apps | Where-Object { $_.name -eq 'Odd' }).hash
    Invoke-Engine clean -Ids "startup:$odd"; Assert ($script:code -eq 1 -and ($script:last -like 'note|A startup app was not changed*')) 'an app in an unknown state is not changed'
    Invoke-Engine clean -Ids startup:0123456789abcdef; Assert ($script:code -eq 1) 'an app that is not in the list is refused'

    '--- state folder'
    $env:WINCARE_CHECKSTATE = '1'
    Invoke-Engine clean -Ids dns; Assert ($script:code -eq 3 -and $script:last[0] -like 'fatal|*not safe*not trusted*') 'a state folder of a normal user is refused'
    Rename-Item "$root\State" 'State2'; New-Item -ItemType Junction "$root\State" -Target "$root\State2" | Out-Null
    Invoke-Engine clean -Ids dns; Assert ($script:code -eq 3 -and $script:last[0] -like 'fatal|*link*') 'a state folder that is a junction is refused'
    [IO.Directory]::Delete("$root\State"); Rename-Item "$root\State2" 'State'; $env:WINCARE_CHECKSTATE = ''
    $acl = New-Object Security.AccessControl.DirectorySecurity; $acl.SetSecurityDescriptorSddlForm("O:${sid}D:P(A;OICI;FA;;;$sid)")
    [void][IO.Directory]::CreateDirectory("$root\good", $acl)
    Assert ([WinCare.Native]::CheckFolder("$root\good", @($sid)) -eq '') 'a folder with a trusted owner and list is accepted'
    $moved = $true; try { [IO.Directory]::Move("$root\good", "$root\good2") } catch { $moved = $false }
    Assert (-not $moved) 'the checked folder cannot be swapped while it is in use'
    $acl.SetSecurityDescriptorSddlForm("O:${sid}D:P(A;OICI;FA;;;$sid)(A;OICI;0x1200a9;;;BU)"); [void][IO.Directory]::CreateDirectory("$root\open", $acl)
    Assert ([WinCare.Native]::CheckFolder("$root\open", @($sid)) -like 'other accounts*') 'a folder that others can use is refused'
    $hold = [IO.File]::Open("$root\State\lock", 'OpenOrCreate', 'ReadWrite', 'None')
    Invoke-Engine clean -Ids dns; $hold.Close(); Assert ($script:code -eq 3 -and $script:last[0] -like '*already working*') 'two runs at the same time are refused'

    '--- registry links'
    Add-Type -Namespace T -Name Reg -MemberDefinition '[DllImport("advapi32.dll",CharSet=CharSet.Unicode)] public static extern int RegCreateKeyExW(IntPtr h,string s,int r,string c,int o,int a,IntPtr sa,out IntPtr k,out int d); [DllImport("advapi32.dll",CharSet=CharSet.Unicode)] public static extern int RegSetValueExW(IntPtr k,string n,int r,int t,byte[] b,int c); [DllImport("ntdll.dll")] public static extern int NtDeleteKey(IntPtr k); [DllImport("advapi32.dll")] public static extern int RegCloseKey(IntPtr k);'
    Remove-Item "$key\HKCU\Control Panel" -Recurse -Force -ErrorAction SilentlyContinue
    Set-Reg 'Victim' 'x' 1 DWord; Set-Reg 'HKCU\Control Panel\Desktop' 'x' 1 DWord
    [IntPtr]$h = 0; $d = 0
    $rc = [T.Reg]::RegCreateKeyExW([IntPtr]([int]0x80000001), 'Software\WinCareTest\HKCU\Control Panel\Desktop\WindowMetrics', 0, $null, 2, 0xF003F, 0, [ref]$h, [ref]$d)
    $t = [Text.Encoding]::Unicode.GetBytes("\REGISTRY\USER\$sid\Software\WinCareTest\Victim")
    $rc2 = [T.Reg]::RegSetValueExW($h, 'SymbolicLinkValue', 0, 6, $t, $t.Length)
    Invoke-Engine clean -Ids visualfx
    Assert ($rc -eq 0 -and $rc2 -eq 0 -and (Get-Row visualfx).state -eq 'failed' -and $null -eq (Get-Reg 'Victim' 'MinAnimate')) 'a registry link to another key is refused'
    [void][T.Reg]::NtDeleteKey($h); [void][T.Reg]::RegCloseKey($h)
} finally {
    foreach ($v in $vars) { [Environment]::SetEnvironmentVariable($v, $null) }
    if (Test-Path $key) { Remove-Item $key -Recurse -Force }
    foreach ($j in 'Temp\link', 'Recycle\link', 'State', 'Local\CrashDumps', 'Local\Microsoft', 'Race\d') {
        $i = Get-Item -LiteralPath "$root\$j" -Force -ErrorAction SilentlyContinue
        if ($i -and $i.Attributes -band [IO.FileAttributes]::ReparsePoint) { [IO.Directory]::Delete($i.FullName) }
    }
    # The checked folder stays open in this process, so the last piece can need a second process.
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path $root) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -Command Start-Sleep 3; Remove-Item -LiteralPath '$root' -Recurse -Force" }
}
"$script:passed passed, $script:failures failed"
if ($script:failures) { exit 1 }
