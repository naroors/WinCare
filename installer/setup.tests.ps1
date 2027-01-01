# Tests for setup.ps1. No administrator rights. Everything happens in a new folder under %TEMP% and
# under HKCU\Software\WinCareSetupTest, and both are removed at the end.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File setup.tests.ps1
. "$PSScriptRoot\setup.ps1"
$ErrorActionPreference = 'Stop'

$me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
# Spaces, quote, dollar, brackets and letters outside ASCII.
$script:Root = Join-Path ([IO.Path]::GetTempPath()) ("WinCareSetupTest " + [guid]::NewGuid().ToString('N').Substring(0, 8) + " `$x [1] o'k " + [char]0x017c + [char]0x4e2d)
$script:Root = [IO.Path]::GetFullPath($script:Root)
$script:TestKey = 'Software\WinCareSetupTest'
$script:Lines = New-Object Collections.Generic.List[string]

# The real ones are replaced, so that nothing outside the fixture is touched.
function Get-Places {
    @{
        ProgramFiles = "$script:Root\Program Files"; ProgramFiles86 = "$script:Root\Program Files (x86)"
        Windows = "$script:Root\Windows"; State = "$script:Root\data\WinCare"; StartMenu = "$script:Root\menu"; Hive = 'CurrentUser'
        UninstallKey = "$script:TestKey\Uninstall\wincare"; LayersKey = "$script:TestKey\Layers"
        Writers = @($me, 'S-1-5-18')
    }
}
function Write-Line([string]$text) { $script:Lines.Add($text) }

$script:Passed = 0
$script:Failed = 0
function Test([string]$name, [scriptblock]$body) {
    Remove-Fixture
    [void][IO.Directory]::CreateDirectory("$script:Root\Program Files")
    $script:Lines.Clear()
    try { & $body; $script:Passed++; "ok   $name" }
    catch { $script:Failed++; "FAIL $name : $($_.Exception.Message)`n$($_.ScriptStackTrace)" }
}
function Assert($condition, [string]$what) { if (-not $condition) { throw "not true: $what" } }
function Assert-Refused([scriptblock]$body, [string]$like) {
    try { & $body | Out-Null } catch { if ($_.Exception.Message -like $like) { return }; throw }
    throw "was not refused, expected $like"
}
function Remove-Fixture {
    [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($script:TestKey, $false)
    if (-not [IO.Directory]::Exists($script:Root)) { return }
    foreach ($d in [IO.Directory]::GetDirectories($script:Root, '*', 'AllDirectories')) {
        if ([IO.File]::GetAttributes($d) -band [IO.FileAttributes]::ReparsePoint) { [IO.Directory]::Delete($d) }
    }
    [IO.Directory]::Delete($script:Root, $true)
}

function New-Payload([string]$text) { , [Text.Encoding]::UTF8.GetBytes($text) }
function Get-Hash([byte[]]$bytes) {
    -join ([Security.Cryptography.SHA256]::Create().ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') })
}
# The fixture is under %TEMP%, which others can change, so $warned is true unless a test says otherwise.
function Install([string]$dir, [string]$content = 'app one', [bool]$admin = $true, [string]$version = '1.0', [bool]$warned = $true) {
    $bytes = New-Payload $content
    $un = New-Payload 'uninstaller'
    Install-Wincare $dir $admin $bytes (Get-Hash $bytes) $version $un (Get-Hash $un) $warned
}
function Get-Sddl([string]$dir) { [IO.Directory]::GetAccessControl($dir, 'Access,Owner').GetSecurityDescriptorSddlForm('Access,Owner') }
# An access list that is not the setup's: Everyone may do everything.
function Open-ToEveryone([string]$dir) {
    $acl = [IO.Directory]::GetAccessControl($dir, 'Access')
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($sid in 'S-1-1-0', $me) {
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
            (New-Object Security.Principal.SecurityIdentifier $sid), 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
    }
    [IO.Directory]::SetAccessControl($dir, $acl)
}
function Get-Value([string]$key, [string]$name) {
    $v = Read-Key $key
    if ($v -and $v.ContainsKey($name)) { $v[$name][0] }
}
$places = { Get-Places }

Test 'network, device and relative paths are refused' {
    foreach ($p in '\\server\share\wincare', '\\?\C:\x\wincare', '\\.\C:\wincare', 'wincare', 'C:wincare', '\wincare', 'C:/x/wincare') {
        Assert-Refused { Test-InstallDir $p } 'Choose a folder on a drive*'
    }
}
Test 'odd names are refused' {
    foreach ($p in 'C:\a\..\wincare', 'C:\a.\wincare', 'C:\a \wincare', 'C:\NUL\wincare', 'C:\a\\wincare', 'C:\a\com1.txt') {
        Assert-Refused { Test-InstallDir $p } '*plain path*'
    }
    foreach ($p in 'C:\a:stream\wincare', 'C:\a*\wincare', 'C:\a?b', 'C:\a"b') {
        Assert-Refused { Test-InstallDir $p } '*does not allow*'
    }
}
Test 'drive root, Windows and Program Files themselves are refused' {
    Assert-Refused { Test-InstallDir 'C:\' } '*not a whole drive*'
    Assert-Refused { Test-InstallDir "$script:Root\Windows\wincare" } '*Windows folder*'
    Assert-Refused { Test-InstallDir "$script:Root\WINDOWS" } '*Windows folder*'
    Assert-Refused { Test-InstallDir "$script:Root\data\wincare" } '*keeps saved settings*'
    Assert-Refused { Test-InstallDir "$script:Root\program files\" } '*own folder inside Program Files*'
}
Test 'a short name cannot pass for another folder' {
    $short = (New-Object -ComObject Scripting.FileSystemObject).GetFolder("$script:Root\Program Files").ShortName
    if ($short -ne 'Program Files') {
        Assert-Refused { Test-InstallDir "$script:Root\$short" } '*own folder inside Program Files*'
    } else { Write-Host '     (this drive has no short names)' }
}
Test 'links anywhere in the path are refused' {
    [void][IO.Directory]::CreateDirectory("$script:Root\real")
    cmd /c "mklink /J `"$script:Root\link`" `"$script:Root\real`"" | Out-Null
    Assert ([IO.File]::GetAttributes("$script:Root\link") -band [IO.FileAttributes]::ReparsePoint) 'the junction was made'
    Assert-Refused { Test-InstallDir "$script:Root\link" } '*through a link*'
    Assert-Refused { Test-InstallDir "$script:Root\link\sub\wincare" } '*through a link*'
}
Test 'a file or a folder with other files is refused, an empty one is not' {
    [void][IO.Directory]::CreateDirectory("$script:Root\full")
    [IO.File]::WriteAllText("$script:Root\full\mine.txt", 'x')
    Assert-Refused { Test-InstallDir "$script:Root\full" } '*already has files*'
    Assert-Refused { Test-InstallDir "$script:Root\full\mine.txt" } 'A file has the name*'
    [void][IO.Directory]::CreateDirectory("$script:Root\empty")
    Assert ((Test-InstallDir "$script:Root\empty\") -ceq "$script:Root\empty") 'empty folder accepted'
}
Test 'the picker adds \wincare once' {
    Invoke-Probe '' "$script:Root\apps"
    Assert ($script:Lines -contains "dir|$script:Root\apps\wincare") 'added'
    $script:Lines.Clear()
    Invoke-Probe '' "$script:Root\apps\WinCare"
    Assert ($script:Lines -contains "dir|$script:Root\apps\WinCare") 'not added twice'
    $script:Lines.Clear()
    Invoke-Probe '' ''
    Assert ($script:Lines -contains "dir|$script:Root\Program Files\wincare") 'default'
    Assert ($script:Lines[$script:Lines.Count - 1] -eq 'ok') 'ends with ok'
}
Test 'warns only when others can change a folder above' {
    [void][IO.Directory]::CreateDirectory("$script:Root\safe")
    # Accounts that already may change the temporary folder of this PC count as writers here.
    $known = @($me, 'S-1-5-18', 'S-1-5-32-544')
    for ($f = "$script:Root\safe"; $f; $f = [IO.Path]::GetDirectoryName($f)) {
        $a = [IO.Directory]::GetAccessControl($f, 'Access,Owner')
        $known += $a.GetOwner([Security.Principal.SecurityIdentifier]).Value
        $known += $a.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]) |
            Where-Object { [int]$_.FileSystemRights -band 0xD0040 } | ForEach-Object { $_.IdentityReference.Value }
    }
    $known = @($known | Where-Object { $_ -ne 'S-1-1-0' -and $_ -ne 'S-1-5-11' -and $_ -ne 'S-1-5-32-545' } | Select-Object -Unique)
    function Get-Places { @{ ProgramFiles = "$script:Root\Program Files"; ProgramFiles86 = "$script:Root\x86"; Writers = $known } }
    Assert (-not (Test-ChangeableByOthers "$script:Root\safe\wincare")) 'safe'
    $open = "$script:Root\open"
    [void][IO.Directory]::CreateDirectory($open)
    $acl = [IO.Directory]::GetAccessControl($open, 'Access')
    $everyone = New-Object Security.Principal.SecurityIdentifier 'S-1-1-0'
    $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($everyone, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
    [IO.Directory]::SetAccessControl($open, $acl)
    Assert (Test-ChangeableByOthers "$open\wincare") 'open parent'
    Assert (Test-ChangeableByOthers "$open\a\b\wincare") 'open folder further up'
    Assert (-not (Test-ChangeableByOthers "$script:Root\Program Files\x\wincare")) 'Program Files'
}
Test 'install writes the files, access, settings, shortcut and entry' {
    $dir = "$script:Root\Program Files\wincare"
    Install $dir
    Assert ([IO.File]::ReadAllText("$dir\wincare.exe") -eq 'app one') 'app'
    Assert ([IO.File]::ReadAllText("$dir\uninstall.exe") -eq 'uninstaller') 'uninstaller from the memory of the setup'
    Assert (@([IO.Directory]::GetFiles($dir)).Count -eq 2) 'no temporary files left'
    $acl = [IO.Directory]::GetAccessControl($dir, 'Access')
    Assert $acl.AreAccessRulesProtected 'protected'
    $rules = @($acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]))
    Assert ($rules.Count -eq 3) 'three rules'
    $users = $rules | Where-Object { $_.IdentityReference.Value -eq 'S-1-5-32-545' }
    Assert (-not ([int]$users.FileSystemRights -band 0xD0156)) 'users cannot write or delete'
    Assert ([int]$users.FileSystemRights -band 0x20) 'users can run'
    Assert ((Get-Value (Get-Places).LayersKey "$dir\wincare.exe") -eq '~ RUNASADMIN') 'run as admin'
    Assert ((Get-Link "$script:Root\menu\wincare.lnk").Path -ceq "$dir\wincare.exe") 'shortcut target'
    $key = (Get-Places).UninstallKey
    Assert ((Get-Value $key 'DisplayName') -ceq 'wincare') 'name'
    Assert ((Get-Value $key 'DisplayVersion') -eq '1.0') 'version'
    Assert ((Get-Value $key 'InstallLocation') -ceq $dir) 'location'
    Assert ((Get-Value $key 'UninstallString') -ceq "`"$dir\uninstall.exe`"") 'uninstall string'
    Assert ((Get-Value $key 'DisplayIcon') -ceq "$dir\wincare.exe,0") 'icon'
    Assert ($null -ne (Get-Value $key 'EstimatedSize')) 'size'
    Assert (($script:Lines -join ';') -eq "step|1;step|2;step|3;installed|$script:Root\menu\wincare.lnk") 'real steps'
}
Test 'a wrong hash installs nothing' {
    $dir = "$script:Root\apps\wincare"
    $good = New-Payload 'good'
    Assert-Refused { Install-Wincare $dir $true (New-Payload 'bad') (Get-Hash $good) '1.0' $good (Get-Hash $good) $true } '*damaged*'
    Assert (-not [IO.Directory]::Exists($dir)) 'folder removed after a wrong app'
    Assert-Refused { Install-Wincare $dir $true $good (Get-Hash $good) '1.0' (New-Payload 'swapped') (Get-Hash $good) $true } '*damaged*'
    Assert (-not [IO.Directory]::Exists($dir)) 'folder removed'
    Assert ($null -eq (Read-Key (Get-Places).UninstallKey)) 'no entry'
    Assert (-not [IO.File]::Exists("$script:Root\menu\wincare.lnk")) 'no shortcut'
}
Test 'a failure at the end of a new install takes everything back' {
    $dir = "$script:Root\apps\wincare"
    function Set-Shortcut { throw 'no shortcut today' }
    Assert-Refused { Install $dir } '*no shortcut today*'
    Assert (-not [IO.Directory]::Exists($dir)) 'folder removed'
    Assert (-not [IO.Directory]::Exists("$script:Root\apps")) 'the parent that it made is removed'
    Assert ($null -eq (Get-Value (Get-Places).LayersKey "$dir\wincare.exe")) 'no admin setting'
    Assert ($null -eq (Read-Key (Get-Places).UninstallKey)) 'no entry'
}
Test 'a failed update keeps the old version' {
    $dir = "$script:Root\apps\wincare"
    Install $dir
    function Set-KeyValue([string]$path, [string]$name, $value, [string]$kind = 'String') {
        if ($name -eq 'NoRepair' -and -not $script:thrown) { $script:thrown = $true; throw 'registry is full' }
        $key = (Open-Hive).CreateSubKey($path); $key.SetValue($name, $value, [Microsoft.Win32.RegistryValueKind]$kind); $key.Close()
    }
    $script:thrown = $false
    $access = Get-Sddl $dir
    Assert-Refused { Install $dir 'app two' $false '2.0' } '*registry is full*'
    Assert ([IO.File]::ReadAllText("$dir\wincare.exe") -eq 'app one') 'old app'
    Assert ((Get-Sddl $dir) -ceq $access) 'access list as before'
    Assert (@([IO.Directory]::GetFiles($dir)).Count -eq 2) 'no leftovers'
    Assert ((Get-Value (Get-Places).LayersKey "$dir\wincare.exe") -eq '~ RUNASADMIN') 'old admin setting'
    Assert ((Get-Value (Get-Places).UninstallKey 'DisplayVersion') -eq '1.0') 'old version'
    Assert ((Get-Link "$script:Root\menu\wincare.lnk").Path -ceq "$dir\wincare.exe") 'old shortcut'
}
Test 'installing again updates, and an unticked box removes the setting' {
    $dir = "$script:Root\apps\wincare"
    Install $dir
    Install $dir 'app two' $false '2.0'
    Assert ([IO.File]::ReadAllText("$dir\wincare.exe") -eq 'app two') 'new app'
    Assert (@([IO.Directory]::GetFiles($dir)).Count -eq 2) 'no leftovers'
    Assert ($null -eq (Get-Value (Get-Places).LayersKey "$dir\wincare.exe")) 'setting removed'
    Assert ((Get-Value (Get-Places).UninstallKey 'DisplayVersion') -eq '2.0') 'new version'
}
Test 'a running wincare and a second folder are refused' {
    $dir = "$script:Root\apps\wincare"
    Install $dir
    $hold = [IO.File]::Open("$dir\wincare.exe", 'Open', 'Read', 'Read')
    try { Assert-Refused { Install $dir 'app two' } 'Close wincare first*' } finally { $hold.Close() }
    Assert-Refused { Install "$script:Root\other\wincare" } '*already installed in*'
}
Test 'an empty folder of somebody else is replaced, and comes back if the install fails' {
    $dir = "$script:Root\apps\wincare"
    [void][IO.Directory]::CreateDirectory($dir)
    Open-ToEveryone $dir
    $access = Get-Sddl $dir
    Assert (-not (Test-FolderAccess $dir)) 'not the access of the setup'
    Assert (-not (New-SecureDirectory $dir (New-FolderAccess))) 'creating an existing folder fails'
    Assert ((Get-Sddl $dir) -ceq $access) 'and leaves it alone'
    function Set-Shortcut { throw 'no shortcut today' }
    Assert-Refused { Install $dir } '*no shortcut today*'
    Assert (((Get-Sddl $dir) -replace 'D:PAI', 'D:P') -ceq ($access -replace 'D:PAI', 'D:P')) 'rollback puts the old owner and access list back'
    Remove-Item function:Set-Shortcut
    function Set-Shortcut([string]$path, [string]$target) { [IO.File]::WriteAllText($path, 'x') }
    [IO.Directory]::SetCreationTimeUtc($dir, [datetime]'2001-01-01')
    Install $dir
    Assert ([IO.Directory]::GetCreationTimeUtc($dir).Year -ne 2001) 'a new folder'
    Assert (Test-FolderAccess $dir) 'with the access of the setup'
}
Test 'a folder that another program creates first stops the install' {
    $dir = "$script:Root\apps\wincare"
    function New-SecureDirectory($path, $acl) { [void][IO.Directory]::CreateDirectory($path); $false }
    Assert-Refused { Install $dir } '*created it first*'
    Assert (-not [IO.File]::Exists("$dir\wincare.exe")) 'nothing written'
}
Test 'a changeable folder that the window did not warn about is refused' {
    $dir = "$script:Root\apps\new\wincare"
    Assert (Test-ChangeableByOthers $dir) 'the fixture can be changed by others'
    Assert-Refused { Install $dir 'app one' $true '1.0' $false } 'Other programs can change*'
    Assert (-not [IO.Directory]::Exists("$script:Root\apps")) 'rolled back, parents too'
    Assert ($null -eq (Read-Key (Get-Places).UninstallKey)) 'no entry'
}
Test 'an update stops when the folder access was changed' {
    $dir = "$script:Root\apps\wincare"
    Install $dir
    Open-ToEveryone $dir
    Assert-Refused { Install $dir 'app two' $true '2.0' } '*permissions of the wincare folder were changed*'
    Assert ([IO.File]::ReadAllText("$dir\wincare.exe") -eq 'app one') 'old app'
}
Test 'an older setup does not replace a newer wincare' {
    $dir = "$script:Root\apps\wincare"
    Install $dir 'app two' $true '0.10.0'
    Assert-Refused { Install $dir 'app one' $true '0.9.1' } 'A newer wincare is already installed.'
    Assert ([IO.File]::ReadAllText("$dir\wincare.exe") -eq 'app two') 'newer app stays'
    Install $dir 'same' $true '0.10.0'
}
Test 'only the word RUNASADMIN is added and removed' {
    $exe = "$script:Root\x.exe"
    $key = (Get-Places).LayersKey
    Set-KeyValue $key $exe '~ HIGHDPIAWARE'
    Set-AdminFlag $exe $true
    Assert ((Get-Value $key $exe) -ceq '~ HIGHDPIAWARE RUNASADMIN') 'added'
    Set-AdminFlag $exe $false
    Assert ((Get-Value $key $exe) -ceq '~ HIGHDPIAWARE') 'others stay'
    Set-KeyValue $key $exe '~ RUNASADMIN'
    Set-AdminFlag $exe $false
    Assert ($null -eq (Get-Value $key $exe)) 'nothing left, value gone'
}
Test 'uninstall leaves files and settings that the setup did not make' {
    $dir = "$script:Root\apps\wincare"
    Install $dir
    [IO.File]::WriteAllText("$dir\my notes.txt", 'x')
    Set-KeyValue (Get-Places).LayersKey "$dir\wincare.exe" '~ RUNASADMIN HIGHDPIAWARE'
    Set-KeyValue (Get-Places).LayersKey 'C:\other.exe' '~ RUNASADMIN'
    [IO.File]::WriteAllText("$script:Root\menu\other.lnk", 'x')
    Uninstall-Wincare "$dir\uninstall.exe"
    Assert (-not [IO.File]::Exists("$dir\wincare.exe")) 'app gone'
    Assert ([IO.File]::Exists("$dir\my notes.txt")) 'foreign file stays'
    Assert (-not [IO.File]::Exists("$script:Root\menu\wincare.lnk")) 'shortcut gone'
    Assert ([IO.File]::Exists("$script:Root\menu\other.lnk")) 'other shortcut stays'
    Assert ((Get-Value (Get-Places).LayersKey "$dir\wincare.exe") -ceq '~ HIGHDPIAWARE') 'only our word goes'
    Assert ((Get-Value (Get-Places).LayersKey 'C:\other.exe') -eq '~ RUNASADMIN') 'other setting stays'
    Assert ($null -eq (Read-Key (Get-Places).UninstallKey)) 'entry gone'
    Assert ($script:Lines -contains 'removed') 'says removed'
}
Test 'uninstall refuses a folder that has no install entry' {
    [void][IO.Directory]::CreateDirectory("$script:Root\downloads")
    [IO.File]::WriteAllText("$script:Root\downloads\wincare.exe", 'x')
    Assert-Refused { Uninstall-Wincare "$script:Root\downloads\uninstall.exe" } '*nothing was removed*'
    Assert ([IO.File]::Exists("$script:Root\downloads\wincare.exe")) 'kept'
}
Test 'the script starts no other program' {
    $text = [IO.File]::ReadAllText("$PSScriptRoot\setup.ps1")
    Assert ($text -notmatch 'Start-Process|Diagnostics\.Process|powershell\.exe|Add-Type|IO\.File\]::Copy') 'no helper, no copy of the setup file'
}
Test 'an error becomes one problem line' {
    $env:WCS_DIR = '\\server\x'; $env:WCS_PICKED = ''
    Invoke-Setup 'probe' ''
    Assert ($script:Lines.Count -eq 1 -and $script:Lines[0] -like 'problem|Choose a folder*') 'problem line'
    $env:WCS_DIR = ''
}

Remove-Fixture
"$script:Passed passed, $script:Failed failed"
if ($script:Failed) { exit 1 }
