# The work of wincare-setup.exe: checking the folder, installing and removing.
# build.ps1 puts this text inside the exe and adds one line that calls Invoke-Setup.
# Paths come in as environment variables, never as script text. There are no test switches:
# setup.tests.ps1 loads the functions and replaces Get-Places and Write-Line.
param([string]$Action, [string]$Payload)
$ErrorActionPreference = 'Stop'

function Get-Places {
    @{
        ProgramFiles    = [Environment]::GetFolderPath('ProgramFiles')
        ProgramFiles86  = [Environment]::GetFolderPath('ProgramFilesX86')
        Windows         = [Environment]::GetFolderPath('Windows')
        StartMenu       = [Environment]::GetFolderPath('CommonPrograms')
        State           = [Environment]::GetFolderPath('CommonApplicationData') + '\WinCare'
        Hive            = 'LocalMachine'
        UninstallKey    = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\wincare'
        LayersKey       = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
        Writers         = @('S-1-5-32-544', 'S-1-5-18')    # Administrators, SYSTEM
    }
}

# One answer line for the window, as UTF-8.
function Write-Line([string]$text) {
    if (-not $script:Out) { $script:Out = [Console]::OpenStandardOutput() }
    $b = [Text.Encoding]::UTF8.GetBytes(($text -replace '[\r\n]+', ' ') + "`n")
    $script:Out.Write($b, 0, $b.Length)
    $script:Out.Flush()
}

# An error that already is in words for the person at the PC.
function Stop-Setup([string]$message) { throw (New-Object ApplicationException $message) }

function Open-Hive { [Microsoft.Win32.RegistryKey]::OpenBaseKey((Get-Places).Hive, 'Registry64') }

# All values of a key as a table, or $null when the key does not exist.
function Read-Key([string]$path) {
    $key = (Open-Hive).OpenSubKey($path)
    if (-not $key) { return $null }
    $values = @{}
    foreach ($n in $key.GetValueNames()) { $values[$n] = @($key.GetValue($n), $key.GetValueKind($n)) }
    $key.Close()
    $values
}

function Set-KeyValue([string]$path, [string]$name, $value, [string]$kind = 'String') {
    $key = (Open-Hive).CreateSubKey($path)
    $key.SetValue($name, $value, [Microsoft.Win32.RegistryValueKind]$kind)
    $key.Close()
}

function Remove-KeyValue([string]$path, [string]$name) {
    $key = (Open-Hive).OpenSubKey($path, $true)
    if ($key) { $key.DeleteValue($name, $false); $key.Close() }
}

# The folder of the wincare that is installed now, or ''.
function Get-InstalledDir {
    $v = Read-Key (Get-Places).UninstallKey
    if ($v -and $v['InstallLocation']) { [string]$v['InstallLocation'][0] } else { '' }
}

function Test-Inside([string]$path, [string]$folder) {
    if (-not $folder) { return $false }
    $f = $folder.TrimEnd('\')
    $path -ieq $f -or $path.StartsWith("$f\", [StringComparison]::OrdinalIgnoreCase)
}

# The path in its one true spelling, or an error in plain words.
function Resolve-Dir([string]$text) {
    if ($text -notmatch '^[A-Za-z]:\\') { Stop-Setup 'Choose a folder on a drive of this PC, such as C:\. Network and device paths are not accepted.' }
    $rest = $text.Substring(3).TrimEnd('\')
    if ($rest -match '[<>:"/|?*\x00-\x1F]') { Stop-Setup 'The folder name has a character that Windows does not allow.' }
    $parts = @()
    if ($rest) { $parts = $rest.Split('\') }
    foreach ($part in $parts) {
        if (-not $part -or $part -match '[. ]$' -or $part -match '^(CON|PRN|AUX|NUL|COM\d|LPT\d)(\.|$)') {
            Stop-Setup 'The folder path is not a plain path. Choose another folder.'
        }
    }
    $full = $text.Substring(0, 1).ToUpperInvariant() + ':\'
    if (([IO.DriveInfo]$full).DriveType -ne 'Fixed') { Stop-Setup 'Choose a folder on a drive that is built into this PC, not a network or removable drive.' }
    foreach ($part in $parts) {
        $next = [IO.Path]::Combine($full, $part)
        if ([IO.File]::Exists($next)) { Stop-Setup 'A file has the name of that folder. Choose another folder.' }
        if ([IO.Directory]::Exists($next)) {
            if ([IO.File]::GetAttributes($next) -band [IO.FileAttributes]::ReparsePoint) {
                Stop-Setup 'The path goes through a link to another place. Choose a normal folder.'
            }
            # The real name, so that a short name such as PROGRA~1 cannot pass the checks below.
            $real = ([IO.DirectoryInfo]$full).GetDirectories($part)
            if ($real.Count -eq 1) { $next = [IO.Path]::Combine($full, $real[0].Name) }
        }
        $full = $next
    }
    $full
}

# Checks every rule for the folder and returns its true spelling.
function Test-InstallDir([string]$text) {
    $places = Get-Places
    $dir = Resolve-Dir $text
    if ($dir.Length -le 3) { Stop-Setup 'wincare needs its own folder, not a whole drive.' }
    if (Test-Inside $dir $places.Windows) { Stop-Setup 'wincare cannot be installed in the Windows folder.' }
    if (Test-Inside $dir $places.State) { Stop-Setup 'wincare keeps saved settings in that folder. Choose another folder.' }
    if ($dir -ieq $places.ProgramFiles -or $dir -ieq $places.ProgramFiles86) { Stop-Setup 'wincare needs its own folder inside Program Files.' }
    $installed = Get-InstalledDir
    if ($installed -and $installed -ine $dir -and [IO.File]::Exists([IO.Path]::Combine($installed, 'wincare.exe'))) {
        Stop-Setup "wincare is already installed in $installed. Remove it first, or keep that folder."
    }
    if ([IO.Directory]::Exists($dir) -and $installed -ine $dir -and @([IO.Directory]::GetFileSystemEntries($dir)).Count -gt 0) {
        Stop-Setup 'That folder already has files in it. Choose an empty folder.'
    }
    $dir
}

# Whether a normal program could rename, delete or take over a folder above $dir.
function Test-ChangeableByOthers([string]$dir) {
    $places = Get-Places
    if ((Test-Inside $dir $places.ProgramFiles) -or (Test-Inside $dir $places.ProgramFiles86)) { return $false }
    # TrustedInstaller and "creator owner" are no normal program.
    $trusted = @($places.Writers) + @('S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464', 'S-1-3-0')
    $danger = 0x10000 -bor 0x40 -bor 0x40000 -bor 0x80000 -bor 0x10000000 -bor 0x40000000
    $folder = [IO.Path]::GetDirectoryName($dir)
    $missing = $false
    while ($folder) {
        if (-not [IO.Directory]::Exists($folder)) { $missing = $true; $folder = [IO.Path]::GetDirectoryName($folder); continue }
        $root = $folder.Length -le 3
        $acl = [IO.Directory]::GetAccessControl($folder, 'Access,Owner')
        if ($trusted -notcontains $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value) { return $true }
        foreach ($rule in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
            if ($rule.AccessControlType -ne 'Allow' -or $trusted -contains $rule.IdentityReference.Value) { continue }
            # Folders that do not exist yet get the rules that this one hands down.
            $handsDown = $missing -and ($rule.InheritanceFlags -band [Security.AccessControl.InheritanceFlags]::ContainerInherit)
            $here = -not ($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly)
            if (-not ($here -or $handsDown)) { continue }
            $rights = [int]$rule.FileSystemRights -band $danger
            if ($root -and -not $handsDown) { $rights = $rights -band (-bnot 0x10000) }    # a drive cannot be deleted
            if ($rights) { return $true }
        }
        $missing = $false
        $folder = [IO.Path]::GetDirectoryName($folder)
    }
    $false
}

# Only the writers can change the folder; users can read and run.
function New-FolderAccess {
    $writers = (Get-Places).Writers
    $acl = New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner((New-Object Security.Principal.SecurityIdentifier $writers[0]))
    $rights = @{}
    $rights['S-1-5-32-545'] = 'ReadAndExecute'    # Users
    foreach ($sid in $writers) { $rights[$sid] = 'FullControl' }
    foreach ($sid in $rights.Keys) {
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
            (New-Object Security.Principal.SecurityIdentifier $sid), $rights[$sid], 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
    }
    $acl
}

function Get-AccessText($acl) {
    $sid = [Security.Principal.SecurityIdentifier]
    $rules = @($acl.GetAccessRules($true, $true, $sid) | ForEach-Object {
        "$($_.IdentityReference.Value) $([int]$_.FileSystemRights) $($_.InheritanceFlags) $($_.PropagationFlags) $($_.AccessControlType)"
    } | Sort-Object)
    "$($acl.GetOwner($sid).Value) $($acl.AreAccessRulesProtected) $($rules -join ';')"
}

# Whether the folder has exactly the owner and the access list that the setup gives.
function Test-FolderAccess([string]$dir) {
    (Get-AccessText ([IO.Directory]::GetAccessControl($dir, 'Access,Owner'))) -ceq (Get-AccessText (New-FolderAccess))
}

# Creates a folder that has its access list from the first moment. False when it exists already.
# (.NET's CreateDirectory succeeds on an existing folder and leaves its access list as it was.)
# The Windows call is declared in memory: nothing is compiled or written to disk.
function New-SecureDirectory([string]$path, $acl) {
    if (-not $script:CreateDirectory) {
        $assembly = [AppDomain]::CurrentDomain.DefineDynamicAssembly((New-Object Reflection.AssemblyName 'wincare.native'), 'Run')
        $type = $assembly.DefineDynamicModule('wincare.native').DefineType('Native', 'Public')
        $method = $type.DefinePInvokeMethod('CreateDirectoryW', 'kernel32.dll', 'Public,Static,PinvokeImpl', 'Standard',
            [bool], [Type[]]@([string], [IntPtr]), 'Winapi', 'Unicode')
        $method.SetImplementationFlags('PreserveSig')
        $script:CreateDirectory = $type.CreateType().GetMethod('CreateDirectoryW')
    }
    $m = [Runtime.InteropServices.Marshal]
    $bytes = $acl.GetSecurityDescriptorBinaryForm()
    $descriptor = $m::AllocHGlobal($bytes.Length)
    $attributes = $m::AllocHGlobal(3 * [IntPtr]::Size)    # SECURITY_ATTRIBUTES
    try {
        $m::Copy($bytes, 0, $descriptor, $bytes.Length)
        foreach ($i in 0..2) { $m::WriteIntPtr($attributes, $i * [IntPtr]::Size, [IntPtr]::Zero) }
        $m::WriteInt32($attributes, 0, 3 * [IntPtr]::Size)
        $m::WriteIntPtr($attributes, [IntPtr]::Size, $descriptor)
        $script:CreateDirectory.Invoke($null, @($path, $attributes))
    } finally { $m::FreeHGlobal($attributes); $m::FreeHGlobal($descriptor) }
}

# Adds or takes away only the word RUNASADMIN; other compatibility settings of the exe stay.
function Set-AdminFlag([string]$exe, [bool]$on) {
    $key = (Get-Places).LayersKey
    $values = Read-Key $key
    $old = if ($values -and $values.ContainsKey($exe)) { $values[$exe] }
    $words = @()
    if ($old) { $words = @(([string]$old[0]) -split ' ' | Where-Object { $_ -and $_ -ne 'RUNASADMIN' }) }
    if ($on) {
        if ($words -notcontains '~') { $words = @('~') + $words }
        $words += 'RUNASADMIN'
    }
    if (@($words | Where-Object { $_ -ne '~' }).Count) {
        Set-KeyValue $key $exe ($words -join ' ') $(if ($old) { [string]$old[1] } else { 'String' })
    } else { Remove-KeyValue $key $exe }
}

# Makes or opens the empty .lnk file through the Windows shell, which keeps every Unicode letter.
function Get-Link([string]$path) {
    $shell = New-Object -ComObject Shell.Application
    $shell.NameSpace([IO.Path]::GetDirectoryName($path)).ParseName([IO.Path]::GetFileName($path)).GetLink
}

function Set-Shortcut([string]$path, [string]$target) {
    [IO.File]::WriteAllBytes($path, (New-Object byte[] 0))
    $link = Get-Link $path
    $link.Path = $target
    $link.WorkingDirectory = [IO.Path]::GetDirectoryName($target)
    $link.Save()
}

# A running program cannot be opened for writing.
function Assert-NotRunning([string]$exe) {
    if (-not [IO.File]::Exists($exe)) { return }
    try { [IO.File]::Open($exe, 'Open', 'ReadWrite', 'None').Close() }
    catch { Stop-Setup 'Close wincare first, then try again.' }
}

function Get-Sha256([string]$path) {
    $stream = [IO.File]::OpenRead($path)
    try { -join ([Security.Cryptography.SHA256]::Create().ComputeHash($stream) | ForEach-Object { $_.ToString('x2') }) }
    finally { $stream.Close() }
}

# A step to take back: a block and its values. (A closure could not see the functions of this script.)
function Add-Undo($undo, [scriptblock]$block, [object[]]$values) { $undo.Push(@($block, $values)) }

# Puts $temp in the place of $target and remembers how to undo that.
function Switch-File([string]$temp, [string]$target, $undo, $backups) {
    if ([IO.File]::Exists($target)) {
        $old = "$target.$([guid]::NewGuid().ToString('N')).old"
        [IO.File]::Move($target, $old)
        $backups.Add($old)
        Add-Undo $undo { param($t, $o) [IO.File]::Delete($t); [IO.File]::Move($o, $t) } @($target, $old)
    } else {
        Add-Undo $undo { param($t) [IO.File]::Delete($t) } @($target)
    }
    [IO.File]::Move($temp, $target)
}

# The hashes and $version are built into the setup by build.ps1. $bytes is wincare.exe and $unBytes
# is uninstall.exe; both come out of the memory of the setup, never from its file on disk.
# $warned: the window showed the warning that other programs can change this folder.
function Install-Wincare([string]$text, [bool]$admin, [byte[]]$bytes, [string]$hash, [string]$version,
    [byte[]]$unBytes, [string]$unHash, [bool]$warned) {
    $places = Get-Places
    $dir = Test-InstallDir $text
    $exe = [IO.Path]::Combine($dir, 'wincare.exe')
    $uninstaller = [IO.Path]::Combine($dir, 'uninstall.exe')
    $lnk = [IO.Path]::Combine($places.StartMenu, 'wincare.lnk')
    $installed = Get-InstalledDir
    $have = $null
    $new = $null
    $oldEntry = Read-Key $places.UninstallKey
    if ($installed -and $oldEntry['DisplayVersion'] -and [IO.File]::Exists([IO.Path]::Combine($installed, 'wincare.exe')) -and
        [version]::TryParse([string]$oldEntry['DisplayVersion'][0], [ref]$have) -and [version]::TryParse($version, [ref]$new) -and $have -gt $new) {
        Stop-Setup 'A newer wincare is already installed.'
    }
    Assert-NotRunning $exe

    $undo = New-Object Collections.Stack
    $backups = New-Object Collections.Generic.List[string]
    try {
        Write-Line 'step|1'
        $exists = [IO.Directory]::Exists($dir)
        if ($exists -and $installed -ieq $dir) {
            # An update writes only into a folder that is still as the setup left it.
            if (-not (Test-FolderAccess $dir)) {
                Stop-Setup 'The permissions of the wincare folder were changed, so nothing was installed. Remove wincare, then install it again.'
            }
        } else {
            # An empty folder that somebody else made is replaced: its owner, its access list and
            # any handle to it that a program still holds must not carry over.
            if ($exists) {
                $before = [IO.Directory]::GetAccessControl($dir, 'Access,Owner')
                [IO.Directory]::Delete($dir)    # only an empty folder
                Add-Undo $undo {
                    param($d, $a)
                    $made = $a.AreAccessRulesProtected -and (New-SecureDirectory $d $a)
                    if (-not $made) { [void][IO.Directory]::CreateDirectory($d) }
                } @($dir, $before)
            }
            $missing = @()
            for ($f = [IO.Path]::GetDirectoryName($dir); $f -and -not [IO.Directory]::Exists($f); $f = [IO.Path]::GetDirectoryName($f)) {
                $missing = @($f) + $missing
            }
            foreach ($f in $missing) {
                [void][IO.Directory]::CreateDirectory($f)
                Add-Undo $undo { param($d) [IO.Directory]::Delete($d) } @($f)
            }
            if (-not (New-SecureDirectory $dir (New-FolderAccess))) {
                Stop-Setup 'Windows could not create the folder, or another program created it first. Try again.'
            }
            Add-Undo $undo { param($d) [IO.Directory]::Delete($d) } @($dir)
            if (-not (Test-FolderAccess $dir)) { Stop-Setup 'The new folder did not get its permissions, so nothing was installed.' }
        }
        # Again, now that others cannot write here: no link or foreign file may have slipped in.
        $dir = Test-InstallDir $dir
        if ((Test-ChangeableByOthers $dir) -and -not $warned) {
            Stop-Setup 'Other programs can change a folder above this one, so nothing was installed. Try again to see the warning, or use Program Files.'
        }
        $temp = [IO.Path]::Combine($dir, "wincare-$([guid]::NewGuid().ToString('N')).tmp")
        $tempUn = "$temp.un"
        foreach ($f in @(@($temp, $bytes), @($tempUn, $unBytes))) {
            Add-Undo $undo { param($f) [IO.File]::Delete($f) } @($f[0])
            $stream = New-Object IO.FileStream($f[0], [IO.FileMode]::CreateNew)
            try { $stream.Write($f[1], 0, $f[1].Length) } finally { $stream.Close() }
        }

        Write-Line 'step|2'
        if ((Get-Sha256 $temp) -ne $hash -or (Get-Sha256 $tempUn) -ne $unHash) {
            Stop-Setup 'The copy of wincare is damaged, so it was not installed. Download the setup again.'
        }
        Switch-File $temp $exe $undo $backups

        Write-Line 'step|3'
        Switch-File $tempUn $uninstaller $undo $backups

        $layers = Read-Key $places.LayersKey
        $flag = if ($layers) { $layers[$exe] }
        Add-Undo $undo {
            param($k, $n, $v)
            if ($v) { Set-KeyValue $k $n $v[0] $v[1] } else { Remove-KeyValue $k $n }
        } @($places.LayersKey, $exe, $flag)
        Set-AdminFlag $exe $admin

        [void][IO.Directory]::CreateDirectory($places.StartMenu)
        $oldLink = if ([IO.File]::Exists($lnk)) { [IO.File]::ReadAllBytes($lnk) }
        Add-Undo $undo {
            param($f, $b)
            if ($null -ne $b) { [IO.File]::WriteAllBytes($f, $b) } else { [IO.File]::Delete($f) }
        } @($lnk, $oldLink)
        Set-Shortcut $lnk $exe

        Add-Undo $undo {
            param($k, $values)
            (Open-Hive).DeleteSubKeyTree($k, $false)
            if ($values) { foreach ($n in $values.Keys) { Set-KeyValue $k $n $values[$n][0] $values[$n][1] } }
        } @($places.UninstallKey, $oldEntry)
        $size = [int]((([IO.FileInfo]$exe).Length + ([IO.FileInfo]$uninstaller).Length) / 1024)
        $entry = @{
            DisplayName = 'wincare'; DisplayVersion = $version; DisplayIcon = "$exe,0"; InstallLocation = $dir
            UninstallString = "`"$uninstaller`""
        }
        foreach ($n in $entry.Keys) { Set-KeyValue $places.UninstallKey $n $entry[$n] }
        foreach ($n in 'NoModify', 'NoRepair') { Set-KeyValue $places.UninstallKey $n 1 'DWord' }
        Set-KeyValue $places.UninstallKey 'EstimatedSize' $size 'DWord'
    } catch {
        while ($undo.Count) {
            $step = $undo.Pop(); $block = $step[0]; $values = $step[1]
            try { & $block @values } catch { }
        }
        throw
    }
    foreach ($old in $backups) { try { [IO.File]::Delete($old) } catch { } }
    Write-Line "installed|$lnk"
}

# Deletes only what the setup made. $self is the running uninstall.exe; it takes itself and the
# empty folder away afterwards (native.blood), so no second PowerShell is started.
function Uninstall-Wincare([string]$self) {
    $places = Get-Places
    $dir = [IO.Path]::GetDirectoryName($self)
    if ((Get-InstalledDir) -ine $dir -or -not $dir) { Stop-Setup 'wincare is not installed in the folder of this file, so nothing was removed.' }
    $dir = Resolve-Dir $dir
    $exe = [IO.Path]::Combine($dir, 'wincare.exe')
    $lnk = [IO.Path]::Combine($places.StartMenu, 'wincare.lnk')
    Assert-NotRunning $exe
    [IO.File]::Delete($exe)
    if ([IO.File]::Exists($lnk) -and (Get-Link $lnk).Path -ieq $exe) { [IO.File]::Delete($lnk) }
    Set-AdminFlag $exe $false
    (Open-Hive).DeleteSubKeyTree($places.UninstallKey, $false)
    Write-Line 'removed'
}

# WCS_DIR: the folder in the window. WCS_PICKED: the folder from the picker.
function Invoke-Probe([string]$current, [string]$picked) {
    if ($picked) {
        $current = $picked
        if ([IO.Path]::GetFileName($picked.TrimEnd('\')) -ine 'wincare') { $current = $picked.TrimEnd('\') + '\wincare' }
    }
    if (-not $current) { $current = Get-InstalledDir }
    if (-not $current) { $current = [IO.Path]::Combine((Get-Places).ProgramFiles, 'wincare') }
    $dir = Test-InstallDir $current
    Write-Line "dir|$dir"
    Write-Line "free|$(([IO.DriveInfo]$dir.Substring(0, 3)).AvailableFreeSpace)"
    Write-Line "warn|$([int](Test-ChangeableByOthers $dir))"
    Write-Line 'ok'
}

function Invoke-Setup([string]$action, [string]$payload) {
    try {
        switch ($action) {
            'probe' { Invoke-Probe $env:WCS_DIR $env:WCS_PICKED }
            'install' {
                $files = $payload -split ' '
                Install-Wincare $env:WCS_DIR ($env:WCS_ADMIN -eq '1') ([Convert]::FromBase64String($files[0])) $script:AppHash $script:AppVersion `
                    ([Convert]::FromBase64String($files[1])) $script:UninstallHash ($env:WCS_WARNED -eq '1')
            }
            'uninstall' { Uninstall-Wincare $env:WCS_SELF }
        }
    } catch {
        $e = $_.Exception
        while ($e.InnerException) { $e = $e.InnerException }
        if ($e -is [ApplicationException]) { Write-Line "problem|$($e.Message)" }
        else { Write-Line "problem|It did not work. Windows says: $($e.Message)" }
    }
}
