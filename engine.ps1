<#
.SYNOPSIS
wincare engine: scan (read-only), clean or change selected Windows items, and undo changes.
.DESCRIPTION
  engine.ps1 scan                              read-only, reports every item
  engine.ps1 clean -Ids a,b,startup:<hash>     runs ONLY the named items
  engine.ps1 clean -Ids windowsold -Permanent  deletes Windows.old (cannot be undone)
  engine.ps1 undo  -Ids a,startup:<hash>       puts back the value that was saved before the change
  engine.ps1 -Help

Output on stdout, one record per line, fields separated by |
  begin|id                                     the item starts now
  item|id|bytes|count|state|undo|detail        undo is 1 when a saved original exists
  startup|hash|state|undo|where|name|command   state is on, off or other
  info|id|level|detail                         level is ok, warn or na (not available)
  note|text                                    something the user must know
  fatal|text                                   the engine stopped before it did any work
  end|code                                     always last
item states: ready, active (already set), done, partial, admin (needs administrator),
na (not offered, the detail says why), failed.
Exit code: 0 ok, 1 an item did not complete, 2 bad arguments, 3 refused for safety.

Settings are saved in %ProgramData%\WinCare, which only administrators can use. All settings
therefore need administrator rights. Cleaning your own files does not.

TEST FIXTURE: set WINCARE_ROOT to a folder. Files are then read and deleted only below it, the
registry is redirected to HKCU\Software\WinCareTest, and native commands are only recorded in
native.log. Optional: WINCARE_ADMIN=1, WINCARE_BATTERY=1, WINCARE_EDITION=Core,
WINCARE_OTHERUSER=1, WINCARE_CHECKSTATE=1 and a fake.ps1 that defines Invoke-Fake.
An elevated process refuses to run with a fixture. WINCARE_ELEVATED=1 pretends to be elevated.
#>
param(
    [Parameter(Position = 0)][string]$Command,
    [string]$Ids = '',
    [switch]$Permanent,
    [switch]$Help
)
# --- Nothing a normal user can change may choose what runs. This block comes before any cmdlet. ---
$sys = [Environment]::SystemDirectory
$win = [IO.Path]::GetDirectoryName($sys)
$drive = $sys.Substring(0, 2)
$env:SystemRoot = $win; $env:windir = $win; $env:SystemDrive = $drive
$env:PSModulePath = "$sys\WindowsPowerShell\v1.0\Modules"
$env:Path = "$sys;$win;$sys\Wbem"
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if ($Help -or -not $Command) { if ($PSCommandPath) { Get-Help $PSCommandPath -Full }; exit 0 }

$MaxFiles = 500000      # files per item
$MaxMinutes = 10        # minutes per cleaned item
$MaxIds = 250
$MaxStartup = 200
$fixture = $env:WINCARE_ROOT
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$sid = $identity.User.Value
$elevated = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if ($fixture -and $env:WINCARE_ELEVATED -eq '1') { $elevated = $true }   # lets a test reach the refusal below

# ---------------------------------------------------------------- output
$stdout = New-Object IO.StreamWriter ([Console]::OpenStandardOutput()), (New-Object Text.UTF8Encoding $false)
$stdout.AutoFlush = $true
$script:bad = $false

# Names and messages can come from other software. Removes line breaks, the separator and all
# control and text-direction characters, and limits the length.
function Format-Text([string]$text, [int]$max = 300) {
    $t = ($text -replace '[\p{C}\p{Zl}\p{Zp}|]', ' ' -replace '\s+', ' ').Trim()
    if ($t.Length -gt $max) { $t = $t.Substring(0, $max) + '...' }
    $t
}
# If the window was closed, the pipe is gone. The selected work still has to finish cleanly.
function Write-Record { try { $stdout.Write((@($args) -join '|') + "`n") } catch { } }
function Write-Item([string]$id, [long]$bytes, [long]$count, [string]$state, [bool]$undo, [string]$detail) {
    Write-Record 'item' $id $bytes $count $state ([int]$undo) (Format-Text $detail)
}
function Stop-Engine([int]$code, [string]$text) {
    Write-Record 'fatal' (Format-Text $text); Write-Record 'end' $code; exit $code
}

# ---------------------------------------------------------------- arguments
$settings = 'power', 'ultimate', 'visualfx', 'hibernate', 'reserved', 'compactos', 'gamedvr', 'bgapps', 'lastaccess'
$order = @('restorepoint', 'usertemp', 'thumbs', 'shader', 'crash', 'browser', 'recycle', 'wintemp', 'winupdate',
    'delivery', 'dns', 'component', 'windowsold', 'repair', 'trim', 'powerundo') + $settings
$userItems = 'usertemp', 'thumbs', 'shader', 'crash', 'browser', 'recycle', 'visualfx'
$noAdmin = 'usertemp', 'thumbs', 'shader', 'crash', 'browser', 'recycle', 'dns'

if ($Command -cnotin 'scan', 'clean', 'undo') { Stop-Engine 2 'Unknown command.' }
if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) { Stop-Engine 2 'Use the 64-bit PowerShell.' }
if ($fixture -and $elevated) { Stop-Engine 3 'WINCARE_ROOT is for tests and is refused in an administrator process.' }

$selected = @()
if ($Command -ne 'scan') {
    $asked = @($Ids -split '[,\s]+' | Where-Object { $_ } | Select-Object -Unique)
    if ($asked.Count -eq 0 -or $asked.Count -gt $MaxIds) { Stop-Engine 2 'Give between 1 and 250 item IDs.' }
    foreach ($id in $asked) {
        $known = if ($Command -eq 'undo') { $id -cin $settings } else { $id -cin $order }
        if (-not $known -and $id -cnotmatch '\Astartup:[0-9a-f]{16}\z') { Stop-Engine 2 'Unknown item ID.' }
    }
    if (@($asked | Where-Object { $_ -in 'power', 'ultimate', 'powerundo' }).Count -gt 1) { Stop-Engine 2 'Choose only one power plan item.' }
    if ($Command -eq 'clean' -and 'windowsold' -in $asked -and -not $Permanent) { Stop-Engine 2 'windowsold is permanent. Add -Permanent to confirm it.' }
    # Fixed order, whatever order was asked for.
    $selected = @($order | Where-Object { $_ -in $asked }) + @($asked | Where-Object { $_ -like 'startup:*' })
}

# ---------------------------------------------------------------- native helpers
$source = @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32.SafeHandles;
[assembly: DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
namespace WinCare {
public class SweepResult { public long Bytes; public long Files; public bool Partial; public string Error = ""; }
public static class Native {
    [StructLayout(LayoutKind.Sequential)] struct FileInfo {
        public uint Attributes; public uint CreateLow, CreateHigh, AccessLow, AccessHigh, WriteLow, WriteHigh;
        public uint Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct FindData {
        public uint Attributes; public uint CreateLow, CreateHigh, AccessLow, AccessHigh, WriteLow, WriteHigh;
        public uint SizeHigh, SizeLow, R0, R1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string Alt; }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFileW(string p, uint access, uint share, IntPtr sa, uint disp, uint flags, IntPtr t);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern uint GetFinalPathNameByHandleW(SafeFileHandle h, StringBuilder b, uint n, uint flags);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetFileInformationByHandle(SafeFileHandle h, out FileInfo i);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetFileInformationByHandle(SafeFileHandle h, int cls, ref uint v, uint n);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr FindFirstFileExW(string p, int level, out FindData d, int op, IntPtr f, uint flags);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool FindNextFileW(IntPtr h, out FindData d);
    [DllImport("kernel32.dll")] static extern bool FindClose(IntPtr h);
    [DllImport("advapi32.dll", SetLastError = true)]
    static extern bool GetKernelObjectSecurity(SafeFileHandle h, uint info, byte[] sd, uint n, out uint need);
    [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool WTSQuerySessionInformationW(IntPtr server, int session, int cls, out IntPtr buf, out uint n);
    [DllImport("wtsapi32.dll")] static extern void WTSFreeMemory(IntPtr p);
    [DllImport("ntdll.dll")]
    static extern int NtQueryKey(SafeRegistryHandle h, int cls, byte[] buf, int n, out int need);
    [DllImport("wofutil.dll", CharSet = CharSet.Unicode)]
    static extern int WofIsExternalFile(string p, out int external, out uint provider, IntPtr info, ref uint n);

    const uint Reparse = 0x400, Directory = 0x10, NoFollow = 0x02200000; // BACKUP_SEMANTICS | OPEN_REPARSE_POINT
    static long Join(uint hi, uint lo) { return ((long)hi << 32) | lo; }

    static SafeFileHandle Open(string path, uint access, uint share) {
        return CreateFileW(@"\\?\" + path, access, share, IntPtr.Zero, 3, NoFollow, IntPtr.Zero);
    }
    // The real location of an open handle, after every junction, symlink and mount point.
    static string FinalPath(SafeFileHandle h) {
        StringBuilder b = new StringBuilder(32768);
        uint n = GetFinalPathNameByHandleW(h, b, 32768, 0);
        if (n == 0 || n >= 32768) return "";
        string s = b.ToString();
        return s.StartsWith(@"\\?\") ? s.Substring(4) : s;
    }

    // Deletes one file, link or empty folder through a handle. The handle is opened without
    // following a link, then checked, and that same object is deleted. So a swap of any parent
    // folder between the listing and the delete cannot redirect it out of root.
    public static bool DeleteEntry(string path, string root, bool isDir, bool links, long cutoff) {
        using (SafeFileHandle h = Open(path, 0x00010080, 7)) { // DELETE | READ_ATTRIBUTES
            FileInfo i;
            if (h.IsInvalid || !GetFileInformationByHandle(h, out i)) return false;
            if ((i.Attributes & Reparse) != 0 && !links) return false;
            if (((i.Attributes & Directory) != 0) != isDir) return false;
            if (cutoff != 0 && (isDir ? Join(i.CreateHigh, i.CreateLow) : Join(i.WriteHigh, i.WriteLow)) > cutoff) return false;
            if (!FinalPath(h).StartsWith(root + @"\", StringComparison.OrdinalIgnoreCase)) return false;
            uint ex = 0x13; // DELETE | POSIX_SEMANTICS | IGNORE_READONLY_ATTRIBUTE
            if (SetFileInformationByHandle(h, 21, ref ex, 4)) return true;
            uint on = 1;
            return SetFileInformationByHandle(h, 4, ref on, 1);
        }
    }

    // Lists, and with delete also removes, the files below root. Never goes into links.
    public static SweepResult Sweep(string root, string pattern, bool recurse, bool links, long cutoff, bool delete, long maxFiles, DateTime deadline) {
        SweepResult r = new SweepResult();
        using (SafeFileHandle h = Open(root, 0x80, 7)) {
            FileInfo i;
            if (h.IsInvalid) { int e = Marshal.GetLastWin32Error(); if (e != 2 && e != 3) { r.Partial = true; r.Error = new Win32Exception(e).Message; } return r; }
            if (!GetFileInformationByHandle(h, out i) || (i.Attributes & Directory) == 0) return r;
            if ((i.Attributes & Reparse) != 0 || !String.Equals(FinalPath(h), root, StringComparison.OrdinalIgnoreCase)) {
                r.Partial = true; r.Error = "A folder is redirected to another place, so it was skipped."; return r; }
        }
        Regex name = pattern.Length == 0 ? null : new Regex(pattern, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
        List<string> dirs = new List<string>();
        Stack<string> todo = new Stack<string>();
        todo.Push(root);
        long seen = 0;
        while (todo.Count > 0) {
            string dir = todo.Pop();
            FindData d;
            IntPtr f = FindFirstFileExW(@"\\?\" + dir + @"\*", 1, out d, 0, IntPtr.Zero, 2);
            if (f == new IntPtr(-1)) { r.Partial = true; continue; }
            try {
                do {
                    if (d.Name == "." || d.Name == "..") continue;
                    if (++seen > maxFiles || DateTime.UtcNow > deadline) { r.Partial = true; r.Error = "The limit for one run was reached, so this is not everything."; todo.Clear(); break; }
                    string full = dir + @"\" + d.Name;
                    bool isDir = (d.Attributes & Directory) != 0;
                    if ((d.Attributes & Reparse) != 0) {
                        if (links && delete && !DeleteEntry(full, root, isDir, true, 0)) r.Partial = true;
                        continue;
                    }
                    if (isDir) { if (recurse) { todo.Push(full); dirs.Add(full); } continue; }
                    if (name != null && !name.IsMatch(d.Name)) continue;
                    if (cutoff != 0 && Join(d.WriteHigh, d.WriteLow) > cutoff) continue;
                    if (delete && !DeleteEntry(full, root, false, false, cutoff)) { r.Partial = true; continue; }
                    r.Bytes += Join(d.SizeHigh, d.SizeLow); r.Files++;
                } while (FindNextFileW(f, out d));
            } finally { FindClose(f); }
        }
        // A folder is always found after its parent, so this order is deepest first.
        if (delete) for (int k = dirs.Count - 1; k >= 0; k--) DeleteEntry(dirs[k], root, true, false, cutoff);
        return r;
    }

    // Checks a folder through one handle and keeps that handle open. Without delete sharing nobody
    // can rename, remove or replace the folder while the engine runs. Returns "" when it is safe.
    static List<SafeFileHandle> pinned = new List<SafeFileHandle>();
    public static string CheckFolder(string path, string[] trusted) {
        SafeFileHandle h = Open(path, 0x00020081, 3); // READ_CONTROL | READ_ATTRIBUTES | LIST
        FileInfo i;
        if (h.IsInvalid) return "it cannot be opened";
        if (!GetFileInformationByHandle(h, out i) || (i.Attributes & Directory) == 0) return "it is not a folder";
        if ((i.Attributes & Reparse) != 0) return "it is a link to another folder";
        if (!String.Equals(FinalPath(h), path, StringComparison.OrdinalIgnoreCase)) return "it is redirected to another place";
        uint need;
        GetKernelObjectSecurity(h, 5, null, 0, out need); // OWNER | DACL
        byte[] raw = new byte[need];
        if (need == 0 || !GetKernelObjectSecurity(h, 5, raw, need, out need)) return "its permissions cannot be read";
        RawSecurityDescriptor sd = new RawSecurityDescriptor(raw, 0);
        if (sd.Owner == null || Array.IndexOf(trusted, sd.Owner.Value) < 0) return "it belongs to an account that is not trusted";
        if (sd.DiscretionaryAcl == null) return "it has no access list";
        foreach (GenericAce a in sd.DiscretionaryAcl) {
            QualifiedAce q = a as QualifiedAce;
            if (q != null && q.AceQualifier == AceQualifier.AccessDenied) continue;
            if (q == null || Array.IndexOf(trusted, q.SecurityIdentifier.Value) < 0) return "other accounts can use it";
        }
        pinned.Add(h);
        return "";
    }

    // The real path of an open registry key. Shows when a registry link redirected it.
    public static string KeyPath(SafeRegistryHandle h) {
        byte[] b = new byte[4096]; int need;
        if (NtQueryKey(h, 3, b, b.Length, out need) != 0) return "";
        return Encoding.Unicode.GetString(b, 4, BitConverter.ToInt32(b, 0));
    }

    static string SessionText(int cls) {
        IntPtr p; uint n;
        if (!WTSQuerySessionInformationW(IntPtr.Zero, -1, cls, out p, out n)) return "";
        try { return Marshal.PtrToStringUni(p); } finally { WTSFreeMemory(p); }
    }
    // DOMAIN\name of the person whose desktop this is.
    public static string SessionUser() { string u = SessionText(5); return u == "" ? "" : SessionText(7) + @"\" + u; }

    public static bool IsCompressedBySystem(string path) {
        int ext; uint provider, n = 0;
        return WofIsExternalFile(path, out ext, out provider, IntPtr.Zero, ref n) >= 0 && ext != 0;
    }
}
}
'@

$adminSids = 'S-1-5-18', 'S-1-5-32-544'
function New-AdminFolder([string]$path) {
    $acl = New-Object Security.AccessControl.DirectorySecurity
    $acl.SetSecurityDescriptorSddlForm('O:BAG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)')
    [void][IO.Directory]::CreateDirectory($path, $acl)
}

$state = $null
$lock = $null
try {
    if ($fixture) {
        $fixture = [IO.Path]::GetFullPath($fixture).TrimEnd('\')
        Add-Type -TypeDefinition $source
        $state = "$fixture\State"
        [void][IO.Directory]::CreateDirectory($state)
        if ($env:WINCARE_CHECKSTATE -eq '1') {
            $why = [WinCare.Native]::CheckFolder($state, $adminSids)
            if ($why) { Stop-Engine 3 "The folder $state is not safe to use: $why." }
        }
    } elseif ($elevated) {
        $programData = [Environment]::GetFolderPath('CommonApplicationData')
        # The compiler gets a new folder with a random name that only administrators can use,
        # because the fixed folder cannot be checked before the code is compiled.
        $build = "$programData\WinCare-$([guid]::NewGuid().ToString('N'))"
        New-AdminFolder $build
        try { $env:TEMP = $build; $env:TMP = $build; Add-Type -TypeDefinition $source } finally { [IO.Directory]::Delete($build, $true) }
        $state = "$programData\WinCare"
        if (-not [IO.Directory]::Exists($state)) { New-AdminFolder $state }
        $why = [WinCare.Native]::CheckFolder($state, $adminSids)
        if ($why) { Stop-Engine 3 "The folder $state is not safe to use: $why. Delete it and start again." }
        [void][IO.Directory]::CreateDirectory("$state\tmp")
        $env:TEMP = "$state\tmp"; $env:TMP = "$state\tmp"
    } else {
        $env:TEMP = [Environment]::GetFolderPath('LocalApplicationData') + '\Temp'; $env:TMP = $env:TEMP
        Add-Type -TypeDefinition $source
    }
    if ($state) {
        [void][IO.Directory]::CreateDirectory("$state\undo")
        if ($Command -ne 'scan') {
            try { $lock = [IO.File]::Open("$state\lock", 'OpenOrCreate', 'ReadWrite', 'None') }
            catch { Stop-Engine 3 'wincare is already working in another window. Wait until it has finished.' }
        }
    }
} catch { Stop-Engine 3 "wincare could not start safely: $($_.Exception.Message)" }

function Write-Log([string]$text) {
    if (-not $state) { return }
    try {
        $log = "$state\wincare.log"
        if ([IO.File]::Exists($log) -and (New-Object IO.FileInfo $log).Length -gt 1MB) { [IO.File]::Delete("$log.old"); [IO.File]::Move($log, "$log.old") }
        [IO.File]::AppendAllText($log, "$([DateTime]::Now.ToString('s')) $Command $(Format-Text $text)`r`n")
    } catch { }
}

# ---------------------------------------------------------------- facts about this PC
# Runs one Windows call. In a fixture it is only recorded, and fake.ps1 gives the answer.
if ($fixture -and (Test-Path -LiteralPath "$fixture\fake.ps1")) { . "$fixture\fake.ps1" }
function Invoke-System([string]$name, [scriptblock]$real) {
    if (-not $fixture) { return (& $real) }
    [IO.File]::AppendAllText("$fixture\native.log", "$name`r`n")
    if (Test-Path Function:\Invoke-Fake) { return (Invoke-Fake $name) }
}
# Runs a program from System32 by full path. All arguments are constants or checked numbers and GUIDs.
# On a timeout the program is left alone, because stopping it half way can do harm.
function Invoke-Native([string]$exe, [string]$arguments, [int]$minutes = 2, [int[]]$ok = @(0)) {
    $r = Invoke-System "$exe $arguments" {
        $si = New-Object Diagnostics.ProcessStartInfo "$sys\$exe", $arguments
        $si.UseShellExecute = $false; $si.CreateNoWindow = $true; $si.WorkingDirectory = $sys
        $si.RedirectStandardOutput = $true; $si.RedirectStandardError = $true
        $p = [Diagnostics.Process]::Start($si)
        $text = $p.StandardOutput.ReadToEndAsync(); $err = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($minutes * 60000)) { throw "$exe did not finish in $minutes minutes. It can still be working, so look again later." }
        $done = $text.Wait(5000)
        @{ code = $p.ExitCode; out = $(if ($done) { $text.Result } else { '' }) }
    }
    if (-not $r) { $r = @{ code = 0; out = '' } }
    if ($r.code -notin $ok) { throw "$exe stopped with exit code $($r.code)." }
    $r
}
function Get-Cim([string]$class, [string]$namespace = 'root\cimv2', [string]$filter = '') {
    Invoke-System "cim $class" {
        $p = @{ ClassName = $class; Namespace = $namespace; OperationTimeoutSec = 20 }
        if ($filter) { $p.Filter = $filter }
        Get-CimInstance @p
    }
}

$isAdmin = if ($fixture) { $env:WINCARE_ADMIN -eq '1' } else { $elevated }

# User items must change the person at the desktop, not the administrator who typed a password.
$otherUser = ''
if ($fixture) { if ($env:WINCARE_OTHERUSER -eq '1') { $otherUser = 'test' } }
else {
    try {
        $desk = [WinCare.Native]::SessionUser()
        if (-not $desk -or (New-Object Security.Principal.NTAccount $desk).Translate([Security.Principal.SecurityIdentifier]).Value -ne $sid) { $otherUser = 'yes' }
    } catch { $otherUser = 'yes' }
}
$otherText = 'Not offered: wincare runs as a different account than the person who is signed in, so it would change the wrong account.'

# ---------------------------------------------------------------- registry
# .NET calls, not *-ItemProperty: value names from other software can contain wildcards.
function Get-RegPlace([string]$hive, [string]$sub) {
    if ($fixture) { $sub = "Software\WinCareTest\$hive\$sub"; $hive = 'HKCU' }
    $base = if ($hive -eq 'HKLM') { [Microsoft.Win32.RegistryHive]::LocalMachine } else { [Microsoft.Win32.RegistryHive]::CurrentUser }
    @{ base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($base, 'Registry64'); sub = $sub
       full = $(if ($hive -eq 'HKLM') { '\REGISTRY\MACHINE\' } else { "\REGISTRY\USER\$sid\" }) }
}
function Read-Reg([string]$hive, [string]$sub, [string]$name) {
    $p = Get-RegPlace $hive $sub
    $k = $p.base.OpenSubKey($p.sub, $false)
    if (-not $k -or $k.GetValueNames() -notcontains $name) { return @{ existed = $false; kind = ''; value = $null } }
    @{ existed = $true; kind = [string]$k.GetValueKind($name); value = $k.GetValue($name, $null, 'DoNotExpandEnvironmentNames') }
}
# Opens a key for writing and makes the missing parts. Each part must really be where it seems to
# be, because a user can put a registry link in HKCU that points to another key.
function Open-RegWrite([string]$hive, [string]$sub) {
    $p = Get-RegPlace $hive $sub
    $check = { param($key, $path) if ([WinCare.Native]::KeyPath($key.Handle) -ne ($p.full + $path)) { throw 'The registry key is redirected to another place.' } }
    $path = ''
    foreach ($part in $p.sub.Split('\')) {
        $parent = $path
        $path = if ($path) { "$path\$part" } else { $part }
        $k = $p.base.OpenSubKey($path, $false)
        if (-not $k) {
            $up = $p.base.OpenSubKey($parent, $true); & $check $up $parent
            $k = $up.CreateSubKey($part)
        }
        & $check $k $path
    }
    $k = $p.base.OpenSubKey($p.sub, $true); & $check $k $p.sub
    $k
}
function Write-Reg([string]$hive, [string]$sub, [string]$name, $old) {
    $k = Open-RegWrite $hive $sub
    if ($old.existed) { $k.SetValue($name, $old.value, [Microsoft.Win32.RegistryValueKind]$old.kind) }
    else { $k.DeleteValue($name, $false) }
    $k.Close()
}
function Test-SameReg($a, $b) {
    if ($a.existed -ne $b.existed) { return $false }
    if (-not $a.existed) { return $true }
    $a.kind -eq $b.kind -and (@($a.value) -join ',') -ceq (@($b.value) -join ',')
}

# ---------------------------------------------------------------- saved originals
function Get-SavePath([string]$key) {
    if ($key -cnotmatch '\A[a-z0-9-]{1,40}(_S-[0-9-]{1,180})?\z') { throw 'Bad undo key.' }
    "$state\undo\$key.json"
}
function Test-Saved([string]$key) { [bool]$state -and $isAdmin -and [IO.File]::Exists((Get-SavePath $key)) }
# Writes the original once. An earlier saved original is never replaced.
function Save-Original([string]$key, $data) {
    $path = Get-SavePath $key
    if ([IO.File]::Exists($path)) { return }
    $tmp = "$path.tmp"
    [IO.File]::WriteAllText($tmp, (ConvertTo-Json $data -Depth 4 -Compress))
    [IO.File]::Move($tmp, $path)
}
function Read-Original([string]$key) {
    $path = Get-SavePath $key
    if (-not [IO.File]::Exists($path)) { throw 'There is no saved original to restore.' }
    if ((New-Object IO.FileInfo $path).Length -gt 64KB) { throw 'The saved original is damaged.' }
    try { ConvertFrom-Json ([IO.File]::ReadAllText($path)) } catch { throw 'The saved original is damaged.' }
}
function Remove-Original([string]$key) { [IO.File]::Delete((Get-SavePath $key)) }

# A registry value as it is stored in a file, and back. Only three simple types are accepted.
function ConvertTo-Saved($v) {
    if (-not $v.existed) { return @{ existed = $false } }
    switch ($v.kind) {
        'DWord' { return @{ existed = $true; kind = 'DWord'; value = [string]$v.value } }
        'String' { if ($v.value.Length -le 1024) { return @{ existed = $true; kind = 'String'; value = $v.value } } }
        'Binary' { if ($v.value.Length -le 64) { return @{ existed = $true; kind = 'Binary'; value = [Convert]::ToBase64String($v.value) } } }
    }
    throw 'The present value has an unexpected type, so it was not changed.'
}
function ConvertFrom-Saved($v) {
    if ($v.existed -eq $false) { return @{ existed = $false; kind = ''; value = $null } }
    if ($v.existed -eq $true -and $v.value -is [string]) {
        if ($v.kind -ceq 'DWord' -and $v.value -match '\A-?\d{1,10}\z') { return @{ existed = $true; kind = 'DWord'; value = [int]$v.value } }
        if ($v.kind -ceq 'String' -and $v.value.Length -le 1024) { return @{ existed = $true; kind = 'String'; value = $v.value } }
        if ($v.kind -ceq 'Binary' -and $v.value.Length -le 90) { return @{ existed = $true; kind = 'Binary'; value = [Convert]::FromBase64String($v.value) } }
    }
    throw 'The saved original is damaged.'
}

# ---------------------------------------------------------------- settings
$regSettings = @{
    visualfx = @(
        @{ hive = 'HKCU'; sub = 'Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; name = 'EnableTransparency'; kind = 'DWord'; value = 0 },
        @{ hive = 'HKCU'; sub = 'Control Panel\Desktop\WindowMetrics'; name = 'MinAnimate'; kind = 'String'; value = '0' })
    gamedvr = @(, @{ hive = 'HKLM'; sub = 'SOFTWARE\Policies\Microsoft\Windows\GameDVR'; name = 'AllowGameDVR'; kind = 'DWord'; value = 0 })
    bgapps = @(, @{ hive = 'HKLM'; sub = 'SOFTWARE\Policies\Microsoft\Windows\AppPrivacy'; name = 'LetAppsRunInBackground'; kind = 'DWord'; value = 2 })
}
$guid = '[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}'
$balanced = '381b4222-f694-41f0-9685-ff5bb260df2e'
$highPerf = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$ultimateBase = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
$ultimateCopy = '7c0c7a11-5d0e-4c2b-9a53-57494e434152'

function Get-PowerPlan {
    if ((Invoke-Native 'powercfg.exe' '/getactivescheme').out -match $guid) { return $Matches[0].ToLowerInvariant() }
    throw 'Windows did not report the active power plan.'
}
function Test-PowerPlan([string]$plan) { (Invoke-Native 'powercfg.exe' '/list').out -match $plan }
function Set-PowerPlan([string]$plan) {
    if ($plan -eq $ultimateCopy -and -not (Test-PowerPlan $plan)) { [void](Invoke-Native 'powercfg.exe' "/duplicatescheme $ultimateBase $ultimateCopy") }
    if (-not (Test-PowerPlan $plan)) { throw 'This PC does not have that power plan.' }
    [void](Invoke-Native 'powercfg.exe' "/setactive $plan")
    if ($plan -ne $ultimateCopy -and (Test-PowerPlan $ultimateCopy)) { [void](Invoke-Native 'powercfg.exe' "/delete $ultimateCopy") }
}
$systemRoot = if ($fixture) { "$fixture\SysDrive" } else { "$drive\" }
function Get-HiberFile { Get-ChildItem -LiteralPath $systemRoot -Force -Filter 'hiberfil.sys' -ErrorAction Stop | Select-Object -First 1 }

# get returns a short word. set takes such a word. valid lists the only words that are accepted,
# also when they come from a saved file.
$valueSettings = @{
    power = @{ key = 'powerplan'; target = $highPerf; valid = $guid; get = { Get-PowerPlan }; set = { param($v) Set-PowerPlan $v } }
    ultimate = @{ key = 'powerplan'; target = $ultimateCopy; valid = $guid; get = { Get-PowerPlan }; set = { param($v) Set-PowerPlan $v } }
    powerundo = @{ key = 'powerplan'; target = $balanced; valid = $guid; get = { Get-PowerPlan }; set = { param($v) Set-PowerPlan $v } }
    hibernate = @{ key = 'hibernate'; target = 'off'; valid = 'on|off'
        get = {
            $sub = 'SYSTEM\CurrentControlSet\Control\Power'
            $v = Read-Reg 'HKLM' $sub 'HibernateEnabled'
            if (-not $v.existed) { $v = Read-Reg 'HKLM' $sub 'HibernateEnabledDefault' }
            if (-not $v.existed) { throw 'Windows did not report if hibernation is on.' }
            if ($v.value -ne 0 -and (Get-HiberFile)) { 'on' } else { 'off' }
        }
        set = { param($v) [void](Invoke-Native 'powercfg.exe' "/hibernate $v") } }
    reserved = @{ key = 'reserved'; target = 'Disabled'; valid = 'Enabled|Disabled'
        get = { [string](Invoke-System 'Get-WindowsReservedStorageState' { (Get-WindowsReservedStorageState).ReservedStorageState }) }
        set = { param($v) [void](Invoke-System "Set-WindowsReservedStorageState $v" { Set-WindowsReservedStorageState -State $v }) } }
    compactos = @{ key = 'compactos'; target = 'always'; valid = 'always|never'
        # The text of compact.exe is translated, so look at the Windows files themselves.
        get = {
            [string](Invoke-System 'compactos-state' {
                $files = @([IO.Directory]::GetFiles($sys, '*.dll') | Select-Object -First 400)
                $n = @($files | Where-Object { [WinCare.Native]::IsCompressedBySystem($_) }).Count
                if ($n * 2 -gt $files.Count) { 'always' } else { 'never' }
            })
        }
        set = { param($v) [void](Invoke-Native 'compact.exe' "/compactos:$v" 90) } }
    lastaccess = @{ key = 'lastaccess'; target = '1'; valid = '[0-3]'
        get = {
            if ((Invoke-Native 'fsutil.exe' 'behavior query disablelastaccess').out -match '=\s*([0-3])\b') { return $Matches[1] }
            throw 'Windows did not report this setting.'
        }
        set = { param($v) [void](Invoke-Native 'fsutil.exe' "behavior set disablelastaccess $v") } }
}
$after = @{
    visualfx = 'Sign out and sign in again to see the change.'
    lastaccess = 'Restart the PC to finish.'
    gamedvr = 'Restart the PC to finish.'
    bgapps = 'Apps that are open now change after you start them again.'
}

function Get-SettingKey([string]$id) {
    if ($id -in 'power', 'ultimate', 'powerundo') { 'powerplan' } elseif ($id -eq 'visualfx') { "visualfx_$sid" } else { $id }
}
function Get-Value([string]$id) {
    $s = $valueSettings[$id]
    $v = [string](& $s.get)
    if ($v -cnotmatch "\A(?:$($s.valid))\z") { throw 'Windows gave an answer that wincare does not know.' }
    $v
}
function Test-Target([string]$id) {
    if ($regSettings.ContainsKey($id)) {
        foreach ($r in $regSettings[$id]) { if (-not (Test-SameReg (Read-Reg $r.hive $r.sub $r.name) @{ existed = $true; kind = $r.kind; value = $r.value })) { return $false } }
        return $true
    }
    $now = Get-Value $id
    # 1 and 3 both mean that the updates are off.
    if ($id -eq 'lastaccess') { return $now -in '1', '3' }
    $now -eq $valueSettings[$id].target
}
# Saves the original, makes the change, reads it back. Returns $false when nothing had to change.
function Set-Setting([string]$id) {
    if (Test-Target $id) { return $false }
    $key = Get-SettingKey $id
    if ($regSettings.ContainsKey($id)) {
        $rows = $regSettings[$id]
        Save-Original $key @{ values = @($rows | ForEach-Object { ConvertTo-Saved (Read-Reg $_.hive $_.sub $_.name) }) }
        foreach ($r in $rows) { Write-Reg $r.hive $r.sub $r.name @{ existed = $true; kind = $r.kind; value = $r.value } }
    } else {
        Save-Original $key @{ old = (Get-Value $id) }
        & $valueSettings[$id].set $valueSettings[$id].target
    }
    if (-not (Test-Target $id)) { throw 'Windows did not keep the change.' }
    $true
}
function Undo-Setting([string]$id) {
    $key = Get-SettingKey $id
    $saved = Read-Original $key
    if ($regSettings.ContainsKey($id)) {
        $rows = $regSettings[$id]
        $old = @(@($saved.values) | ForEach-Object { ConvertFrom-Saved $_ })
        if ($old.Count -ne $rows.Count) { throw 'The saved original is damaged.' }
        for ($i = 0; $i -lt $rows.Count; $i++) { Write-Reg $rows[$i].hive $rows[$i].sub $rows[$i].name $old[$i] }
        for ($i = 0; $i -lt $rows.Count; $i++) {
            if (-not (Test-SameReg (Read-Reg $rows[$i].hive $rows[$i].sub $rows[$i].name) $old[$i])) { throw 'Windows did not keep the original value.' }
        }
    } else {
        $s = $valueSettings[$id]
        if ([string]$saved.old -cnotmatch "\A(?:$($s.valid))\z") { throw 'The saved original is damaged.' }
        & $s.set $saved.old
        if ((Get-Value $id) -ne $saved.old) { throw 'Windows did not keep the original value.' }
    }
    Remove-Original $key
}

# ---------------------------------------------------------------- startup apps
$runKey = 'Microsoft\Windows\CurrentVersion\Run'
$approved = 'Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
$profilePath = ''
if ($fixture) { $profilePath = $fixture; $local = "$fixture\Local"; $temp = "$fixture\Temp"; $roaming = "$fixture\Roaming"; $common = "$fixture\Common"; $windows = "$fixture\Windows" }
else {
    # From HKLM, not from TEMP, LOCALAPPDATA or the shell folders in HKCU: a user can point those
    # anywhere, for example at a Windows folder.
    $profilePath = [string](Read-Reg 'HKLM' "SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid" 'ProfileImagePath').value -replace '^%SystemDrive%', $drive
    if ($profilePath -notmatch '\A[A-Za-z]:\\[^%]+\z') { Stop-Engine 3 'Windows did not report the folder of this account.' }
    $local = "$profilePath\AppData\Local"; $temp = "$local\Temp"; $roaming = "$profilePath\AppData\Roaming"
    $common = [Environment]::GetFolderPath('CommonApplicationData'); $windows = $win
}
$menu = 'Microsoft\Windows\Start Menu\Programs\Startup'
$startupSources = @(
    @{ where = 'your account'; hive = 'HKCU'; run = "Software\$runKey"; list = 'Run' },
    @{ where = 'all accounts'; hive = 'HKLM'; run = "SOFTWARE\$runKey"; list = 'Run' },
    @{ where = 'all accounts, 32-bit'; hive = 'HKLM'; run = "SOFTWARE\WOW6432Node\$runKey"; list = 'Run32' },
    @{ where = 'your Startup folder'; hive = 'HKCU'; folder = "$roaming\$menu"; list = 'StartupFolder' },
    @{ where = 'shared Startup folder'; hive = 'HKLM'; folder = "$common\$menu"; list = 'StartupFolder' })

# A fresh list every time. An entry is known by a hash of its place and name, never by its text.
function Get-StartupApps {
    $sha = [Security.Cryptography.SHA256]::Create()
    $n = 0
    foreach ($s in $startupSources) {
        if ($s.hive -eq 'HKCU' -and $otherUser) { continue }
        $found = @()
        if ($s.folder) {
            if ([IO.Directory]::Exists($s.folder)) { $found = @([IO.Directory]::GetFiles($s.folder) | ForEach-Object { @{ name = [IO.Path]::GetFileName($_); cmd = $_ } } | Where-Object { $_.name -ne 'desktop.ini' }) }
        } else {
            $p = Get-RegPlace $s.hive $s.run
            $k = $p.base.OpenSubKey($p.sub, $false)
            if ($k) { $found = @($k.GetValueNames() | Where-Object { $_ } | ForEach-Object { @{ name = $_; cmd = [string]$k.GetValue($_, '', 'DoNotExpandEnvironmentNames') } }) }
        }
        foreach ($f in $found) {
            if (++$n -gt $MaxStartup) { return }
            $sub = "Software\$approved\$($s.list)"
            $v = Read-Reg $s.hive $sub $f.name
            # Microsoft does not document this value: 2 and 6 are on, 3 is off. Others are left alone.
            $is = 'other'
            if (-not $v.existed) { $is = 'on' }
            elseif ($v.kind -eq 'Binary' -and $v.value.Length -eq 12) { if ($v.value[0] -in 2, 6) { $is = 'on' } elseif ($v.value[0] -eq 3) { $is = 'off' } }
            $hash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes("$($s.hive)|$($s.list)|$($s.where)|$($f.name)"))) -replace '-', '').Substring(0, 16).ToLowerInvariant()
            [pscustomobject]@{ hash = $hash; state = $is; where = $s.where; hive = $s.hive; sub = $sub; name = $f.name; cmd = $f.cmd
                key = $(if ($s.hive -eq 'HKCU') { "startup-${hash}_$sid" } else { "startup-$hash" }) }
        }
    }
}
function Write-Startup($a) {
    Write-Record 'startup' $a.hash $a.state ([int](Test-Saved $a.key)) $a.where (Format-Text $a.name 80) (Format-Text $a.cmd 200)
}
function Get-StartupApp([string]$id) {
    $a = @(Get-StartupApps | Where-Object { $_.hash -ceq $id.Substring(8) })
    if ($a.Count -ne 1) { throw 'This startup app is no longer in the list. Scan again.' }
    $a[0]
}
function Disable-Startup([string]$id) {
    $a = Get-StartupApp $id
    if ($a.state -ne 'on') { throw 'This startup app is not on, or its state is not known.' }
    Save-Original $a.key @{ values = @(, (ConvertTo-Saved (Read-Reg $a.hive $a.sub $a.name))) }
    [byte[]]$off = @(3, 0, 0, 0) + [BitConverter]::GetBytes([DateTime]::UtcNow.ToFileTimeUtc())
    $new = @{ existed = $true; kind = 'Binary'; value = $off }
    Write-Reg $a.hive $a.sub $a.name $new
    if (-not (Test-SameReg (Read-Reg $a.hive $a.sub $a.name) $new)) { throw 'Windows did not keep the change.' }
}
function Undo-Startup([string]$id) {
    $a = Get-StartupApp $id
    $saved = @((Read-Original $a.key).values)
    if ($saved.Count -ne 1) { throw 'The saved original is damaged.' }
    $old = ConvertFrom-Saved $saved[0]
    Write-Reg $a.hive $a.sub $a.name $old
    if (-not (Test-SameReg (Read-Reg $a.hive $a.sub $a.name) $old)) { throw 'Windows did not keep the original value.' }
    Remove-Original $a.key
}

# ---------------------------------------------------------------- cleaning
function Get-Roots([string]$id) {
    switch ($id) {
        'usertemp' { $temp }
        'thumbs' { "$local\Microsoft\Windows\Explorer" }
        'shader' { "$local\D3DSCache"; "$local\NVIDIA\DXCache"; "$local\AMD\DxCache" }
        'crash' { "$local\CrashDumps"; "$local\Microsoft\Windows\WER\ReportArchive"; "$local\Microsoft\Windows\WER\ReportQueue" }
        'browser' {
            foreach ($b in 'Google\Chrome', 'Microsoft\Edge', 'BraveSoftware\Brave-Browser') {
                foreach ($p in @(Get-ChildItem -LiteralPath "$local\$b\User Data" -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(Default|Profile \d+)$' } | Select-Object -First 50)) {
                    foreach ($c in 'Cache', 'Code Cache', 'GPUCache') { "$($p.FullName)\$c" }
                }
            }
            foreach ($p in @(Get-ChildItem -LiteralPath "$local\Mozilla\Firefox\Profiles" -Directory -ErrorAction SilentlyContinue | Select-Object -First 50)) { "$($p.FullName)\cache2" }
        }
        # Not the shell's own "empty" command: that deletes by path, and this folder can be changed by the user.
        'recycle' {
            if ($fixture) { "$fixture\Recycle" }
            else { foreach ($d in [IO.DriveInfo]::GetDrives()) { if ($d.DriveType -eq 'Fixed' -and $d.IsReady) { "$($d.Name)`$Recycle.Bin\$sid" } } }
        }
        'wintemp' { "$windows\Temp" }
        'winupdate' { "$windows\SoftwareDistribution\Download" }
        'windowsold' { if ($fixture) { "$fixture\SysDrive\Windows.old" } else { "$drive\Windows.old" } }
    }
}
function Invoke-Sweep([string]$id, [bool]$delete) {
    $cutoff = if ($id -in 'usertemp', 'wintemp') { [DateTime]::UtcNow.AddHours(-24).ToFileTimeUtc() } else { 0 }
    $pattern = switch ($id) { 'thumbs' { '^(thumbcache|iconcache)_.*\.db$' } 'recycle' { '^(?!desktop\.ini$)' } default { '' } }
    $minutes = if ($delete) { $MaxMinutes } else { 1 }
    $deadline = [DateTime]::UtcNow.AddMinutes($minutes)
    $sum = @{ bytes = [long]0; files = [long]0; partial = $false; error = '' }
    foreach ($root in @(Get-Roots $id)) {
        $r = [WinCare.Native]::Sweep($root, $pattern, ($id -ne 'thumbs'), ($id -eq 'recycle'), $cutoff, $delete, $MaxFiles, $deadline)
        $sum.bytes += $r.Bytes; $sum.files += $r.Files
        if ($r.Partial) { $sum.partial = $true }
        if ($r.Error) { $sum.error = $r.Error }
    }
    $sum
}
function Remove-WindowsOld {
    $root = Get-Roots 'windowsold'
    $sub = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
    $flag = 'StateFlags7311'
    $p = Get-RegPlace 'HKLM' $sub
    $caches = $p.base.OpenSubKey($p.sub, $false)
    if (-not $caches -or $caches.GetSubKeyNames() -notcontains 'Previous Installations') { throw 'Windows Disk Cleanup cannot remove old versions on this PC.' }
    # Disk Cleanup runs every handler with this flag, so it must be on this one only.
    foreach ($other in $caches.GetSubKeyNames()) {
        if ($other -ne 'Previous Installations' -and (Read-Reg 'HKLM' "$sub\$other" $flag).existed) { throw 'Disk Cleanup has other items with the same number. Nothing was deleted.' }
    }
    $mine = "$sub\Previous Installations"
    Write-Reg 'HKLM' $mine $flag @{ existed = $true; kind = 'DWord'; value = 2 }
    try { [void](Invoke-Native 'cleanmgr.exe' '/sagerun:7311' 60) } finally { Write-Reg 'HKLM' $mine $flag @{ existed = $false } }
    if ([IO.Directory]::Exists($root)) { throw 'Windows.old is still there. Disk Cleanup can need more time, so scan again later.' }
}

# Asks Windows for a restore point, then checks that there really is a new one.
function New-RestorePoint {
    $newest = { @(Invoke-System 'Get-ComputerRestorePoint' { Get-ComputerRestorePoint -ErrorAction Stop }) | Sort-Object SequenceNumber | Select-Object -Last 1 }
    $before = & $newest
    [void](Invoke-System 'Checkpoint-Computer' { Checkpoint-Computer -Description 'wincare' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningAction SilentlyContinue })
    $now = & $newest
    if ($now -and (-not $before -or $now.SequenceNumber -gt $before.SequenceNumber)) { return 'made' }
    if ($now) { return 'old' }
    throw 'Windows did not make a restore point.'
}

# ---------------------------------------------------------------- is the item offered on this PC?
$script:facts = @{}
function Get-Fact([string]$name, [scriptblock]$read) {
    if (-not $script:facts.ContainsKey($name)) { $script:facts[$name] = & $read }
    $script:facts[$name]
}
function Test-Battery {
    Get-Fact 'battery' {
        if ($fixture) { return $env:WINCARE_BATTERY -eq '1' }
        try { @(Get-CimInstance Win32_Battery -OperationTimeoutSec 20).Count -gt 0 } catch { 'unknown' }
    }
}
function Test-Home {
    Get-Fact 'home' {
        $e = if ($fixture) { $env:WINCARE_EDITION } else { [string](Read-Reg 'HKLM' 'SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'EditionID').value }
        # Windows calls its Home editions Core, CoreN, CoreSingleLanguage and CoreCountrySpecific.
        $e -eq '' -or $e -like 'Core*'
    }
}
function Get-Refusal([string]$id) {
    if ($id -in $userItems -and $otherUser) { return $otherText }
    if ($id -in 'hibernate', 'ultimate') {
        $b = Test-Battery
        if ($b -eq 'unknown') { return 'Not offered: wincare could not check if this PC has a battery.' }
        if ($b) { return 'Not offered: this PC has a battery.' }
    }
    if ($id -in 'gamedvr', 'bgapps' -and (Test-Home)) { return 'Not supported on Windows Home.' }
    if ($id -eq 'windowsold' -and -not [IO.Directory]::Exists((Get-Roots 'windowsold'))) { return 'There is no Windows.old folder.' }
    if ($id -eq 'compactos') {
        $c = if ($fixture) { @{ AvailableFreeSpace = 5GB; TotalSize = 100GB } } else { New-Object IO.DriveInfo $drive }
        if ($c.AvailableFreeSpace -gt 20GB -and $c.AvailableFreeSpace -gt $c.TotalSize / 10) { return 'Not offered: this drive has enough free space.' }
    }
    ''
}

# ---------------------------------------------------------------- scan
function Get-Detail([string]$id) {
    switch ($id) {
        'hibernate' { $f = Get-HiberFile; if ($f) { return "The hibernation file uses $([math]::Round($f.Length / 1GB, 1)) GB." } }
        'powerundo' { if (Test-Saved 'powerplan') { return 'Goes back to the plan that was saved before wincare changed it.' } else { return 'No plan was saved, so this selects Balanced, the Windows default.' } }
        'power' { if ((Test-Battery) -eq $true) { return 'This PC has a battery. This plan makes it empty faster.' } }
    }
    ''
}
function Show-Item([string]$id) {
    $setting = $id -in $settings
    $undo = $setting -and (Test-Saved (Get-SettingKey $id))
    try {
        $no = Get-Refusal $id
        if ($no) { Write-Item $id 0 0 'na' $undo $no; return }
        if ($id -notin $noAdmin -and -not $isAdmin) { Write-Item $id 0 0 'admin' $false 'Needs administrator rights.'; return }
        if ($setting -or $id -eq 'powerundo') {
            $st = if ($id -eq 'powerundo' -and (Test-Saved 'powerplan')) { 'ready' } elseif (Test-Target $id) { 'active' } else { 'ready' }
            Write-Item $id 0 0 $st $undo (Get-Detail $id)
        } elseif (@(Get-Roots $id).Count) {
            $r = Invoke-Sweep $id $false
            Write-Item $id $r.bytes $r.files $(if ($r.partial) { 'partial' } else { 'ready' }) $false $r.error
        } else { Write-Item $id 0 0 'ready' $false '' }
    } catch { Write-Item $id 0 0 'failed' $undo "Not available: $($_.Exception.Message)" }
}

# Report only. Each reader returns a level and a text, and never changes anything.
$needsAdmin = 'Not available without administrator rights.'
$health = [ordered]@{
    diskhealth = {
        $disks = @(Get-Cim 'MSFT_PhysicalDisk' 'root\Microsoft\Windows\Storage')
        if (-not $disks) { throw 'no data' }
        $level = 'ok'
        $text = foreach ($d in $disks) {
            $h = switch ([string]$d.HealthStatus) { '0' { 'healthy' } '1' { 'WARNING' } '2' { 'UNHEALTHY' } default { 'health not available' } }
            if ($h -cin 'WARNING', 'UNHEALTHY') { $level = 'warn' } elseif ($h -ne 'healthy' -and $level -eq 'ok') { $level = 'na' }
            $c = $null
            if ($isAdmin) { try { $c = Invoke-System 'Get-StorageReliabilityCounter' { Get-PhysicalDisk | Where-Object { $_.DeviceId -eq $d.DeviceId } | Get-StorageReliabilityCounter } } catch { } }
            $none = if ($isAdmin) { 'not available' } else { 'needs administrator rights' }
            $wear = if ($c -and $null -ne $c.Wear) { "$($c.Wear)%" } else { $none }
            $heat = if ($c -and $c.Temperature) { "$($c.Temperature) C" } else { $none }
            "$($d.FriendlyName): $h, wear $wear, temperature $heat."
        }
        $level; ($text -join ' ') + $(if ($level -eq 'warn') { ' Make a backup of your files now.' })
    }
    uptime = {
        $t = [DateTime]::Now - (Get-Cim 'Win32_OperatingSystem').LastBootUpTime
        $s = "Windows started $([int][math]::Floor($t.TotalDays)) days and $($t.Hours) hours ago."
        if ($t.TotalDays -gt 7) { 'warn'; "$s Restart the PC. That finishes updates and clears problems." } else { 'ok'; $s }
    }
    memory = {
        $o = Get-Cim 'Win32_OperatingSystem'
        if (-not $o.TotalVisibleMemorySize) { throw 'no data' }
        $p = [int][math]::Round(100 * $o.FreePhysicalMemory / $o.TotalVisibleMemorySize)
        $s = "$p% of $([math]::Round($o.TotalVisibleMemorySize / 1MB)) GB is available."
        if ($p -ge 10) { 'ok'; $s } else {
            $top = (Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 3 | ForEach-Object { $_.ProcessName }) -join ', '
            'warn'; "$s The largest programs are $top. Close some, or add memory."
        }
    }
    boottime = {
        if (-not $isAdmin) { throw $needsAdmin }
        $e = Invoke-System 'event100' { Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 1 -ErrorAction Stop }
        $ms = (([xml]$e.ToXml()).Event.EventData.Data | Where-Object { $_.Name -eq 'BootTime' }).'#text'
        if ($ms -notmatch '^\d+$') { throw 'no data' }
        'ok'; "The last measured start took $([math]::Round([long]$ms / 1000)) seconds ($($e.TimeCreated.ToString('yyyy-MM-dd')))."
    }
    vbs = {
        $g = Get-Cim 'Win32_DeviceGuard' 'root\Microsoft\Windows\DeviceGuard'
        if ($null -eq $g.VirtualizationBasedSecurityStatus) { throw 'no data' }
        $on = $g.VirtualizationBasedSecurityStatus -eq 2; $mi = $g.SecurityServicesRunning -contains 2
        $(if ($on -and $mi) { 'ok' } else { 'warn' }); "Virtualization-based security is $(if ($on) { 'on' } else { 'off' }). Memory integrity is $(if ($mi) { 'on' } else { 'off' }). It protects the Windows kernel. wincare never turns it off, although some games run a little slower with it."
    }
    mitigations = {
        $v = Invoke-System 'mitigations' { Read-Reg 'HKLM' 'SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' 'FeatureSettingsOverride' }
        if ($null -eq $v) { throw 'no data' }
        if (-not $v.existed -or $v.value -eq 0) { 'ok'; 'Processor protection uses the Windows default.' }
        elseif ($v.value -band 3) { 'warn'; "Some processor protection was turned off (value $($v.value)). Malware could read private data in memory. Remove that change." }
        else { 'ok'; "Processor protection has a custom value ($($v.value))." }
    }
    defender = {
        $level = 'ok'; $text = @(); $seen = 0
        $m = $null; try { $m = Invoke-System 'Get-MpComputerStatus' { Get-MpComputerStatus -ErrorAction Stop } } catch { }
        if ($m -and $null -ne $m.RealTimeProtectionEnabled) { $seen++; if ($m.RealTimeProtectionEnabled) { $text += 'Defender real-time protection is on.' } else { $level = 'warn'; $text += 'Defender real-time protection is OFF. That is normal only if you use another antivirus.' } } else { $text += 'Defender: not available.' }
        $u = $null; try { $u = Invoke-System 'wuauserv' { [string](Get-Service wuauserv).StartType } } catch { }
        if ($u) { $seen++; if ($u -eq 'Disabled') { $level = 'warn'; $text += 'Windows Update is OFF.' } else { $text += 'Windows Update is allowed.' } } else { $text += 'Windows Update: not available.' }
        $s = Invoke-System 'smartscreen' {
            $v = Read-Reg 'HKLM' 'SOFTWARE\Policies\Microsoft\Windows\System' 'EnableSmartScreen'
            if ($v.existed) { return $(if ($v.value -eq 0) { 'Off' } else { 'On' }) }
            [string](Read-Reg 'HKLM' 'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' 'SmartScreenEnabled').value
        }
        if ($s) { $seen++; if ($s -eq 'Off') { $level = 'warn'; $text += 'SmartScreen is OFF.' } else { $text += 'SmartScreen is on.' } } else { $text += 'SmartScreen: not available.' }
        $a = Invoke-System 'uac' { (Read-Reg 'HKLM' 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' 'EnableLUA').value }
        if ($null -ne $a) { $seen++; if ($a -eq 0) { $level = 'warn'; $text += 'User Account Control is OFF.' } else { $text += 'User Account Control is on.' } } else { $text += 'User Account Control: not available.' }
        if ($seen -lt 4 -and $level -eq 'ok') { $level = 'na' }
        $level; $text -join ' '
    }
    hags = {
        $v = Invoke-System 'hags' { (Read-Reg 'HKLM' 'SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode').value }
        if ($v -notin 1, 2) { throw 'no data' }
        'ok'; "GPU scheduling is $(if ($v -eq 2) { 'on' } else { 'off' }). The effect is small. Change it in Settings, System, Display, Graphics."
    }
    gamemode = {
        if ($otherUser) { throw 'other account' }
        $v = Invoke-System 'gamemode' { (Read-Reg 'HKCU' 'Software\Microsoft\GameBar' 'AutoGameModeEnabled').value }
        if ($v -notin 0, 1) { throw 'no data' }
        'ok'; "Game Mode is $(if ($v) { 'on' } else { 'off' }). Tests show mixed results, so try both in Settings, Gaming, Game Mode."
    }
    windowedgames = {
        if ($otherUser) { throw 'other account' }
        $v = [string](Invoke-System 'windowedgames' { (Read-Reg 'HKCU' 'Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings').value })
        if ($v -notmatch 'SwapEffectUpgradeEnable=([01])') { throw 'no data' }
        'ok'; "Optimizations for windowed games are $(if ($Matches[1] -eq '1') { 'on' } else { 'off' }). Change it in Settings, System, Display, Graphics."
    }
    storagesense = {
        if ($otherUser) { throw 'other account' }
        $v = Invoke-System 'storagesense' { (Read-Reg 'HKCU' 'Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy' '01').value }
        if ($v -notin 0, 1) { throw 'no data' }
        'ok'; "Storage Sense is $(if ($v) { 'on. Windows removes temporary files by itself.' } else { 'off. It can remove temporary files for you: Settings, System, Storage.' })"
    }
    restorespace = {
        if (-not $isAdmin) { throw $needsAdmin }
        $s = @(Get-Cim 'Win32_ShadowStorage' | Where-Object { $null -ne $_.UsedSpace })
        if (-not $s) { throw 'no data' }
        $used = ($s | Measure-Object UsedSpace -Sum).Sum
        'ok'; "Restore points use $([math]::Round($used / 1GB, 1)) GB. Keep them, because they are your safety net."
    }
    drivers = {
        $t = [string](Invoke-Native 'pnputil.exe' '/enum-drivers').out
        $n = [regex]::Matches($t, '(?im)\boem\d+\.inf\b').Count
        if (-not $n) { throw 'no data' }
        'ok'; "$n driver packages from other companies are stored. Old ones only use disk space. Removing the wrong one can stop a device."
    }
    indexing = {
        $s = Invoke-System 'WSearch' { Get-Service WSearch -ErrorAction Stop }
        if (-not $s) { throw 'no data' }
        'ok'; "Windows Search is $(if ([string]$s.Status -eq 'Running') { 'running' } else { 'not running' }). It slows down while you work. Exclude large folders instead of turning it off."
    }
    services = {
        $s = @(Get-Cim 'Win32_Service' 'root\cimv2' "StartMode='Auto'")
        if (-not $s) { throw 'no data' }
        $other = @($s | Where-Object { $_.PathName -and $_.PathName.IndexOf("$win\", [StringComparison]::OrdinalIgnoreCase) -lt 0 } | ForEach-Object { $_.DisplayName })
        'ok'; "$($s.Count) services start by themselves, $($other.Count) of them from programs outside the Windows folder: $((@($other) | Select-Object -First 6) -join ', '). If you do not need one, uninstall its program."
    }
    faststartup = {
        $v = Invoke-System 'faststartup' { (Read-Reg 'HKLM' 'SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled').value }
        if ($v -notin 0, 1) { throw 'no data' }
        'ok'; "Fast startup is $(if ($v) { 'on. Use Restart, not Shut down, when Windows has a problem.' } else { 'off. A cold start can be a little slower.' })"
    }
    pagefile = {
        $v = (Get-Cim 'Win32_ComputerSystem').AutomaticManagedPagefile
        if ($null -eq $v) { throw 'no data' }
        if ($v) { 'ok'; 'Windows manages the page file by itself. That is the best setting.' } else { 'warn'; 'The page file has a manual setting. Let Windows manage it: advanced system settings, Performance, Advanced, Virtual memory.' }
    }
}

# ---------------------------------------------------------------- do the work
if ($Command -eq 'scan') {
    foreach ($id in $order) { Write-Record 'begin' $id; Show-Item $id }
    Write-Record 'begin' 'startup'
    if ($otherUser) { Write-Record 'note' $otherText }
    try { foreach ($a in @(Get-StartupApps)) { Write-Startup $a } } catch { Write-Record 'note' (Format-Text "The startup list is not available: $($_.Exception.Message)") }
    foreach ($id in $health.Keys) {
        Write-Record 'begin' $id
        # Anything that cannot be read is "not available". It must never look like 0 or OK.
        try { $r = @(& $health[$id]); if ($r.Count -ne 2) { throw 'no data' }; Write-Record 'info' $id $r[0] (Format-Text $r[1] 500) }
        catch { Write-Record 'info' $id 'na' $(if ($_.Exception.Message -ceq $needsAdmin) { $needsAdmin } else { 'Not available on this PC.' }) }
    }
    Write-Record 'end' 0
    exit 0
}

# One attempt at a restore point, before the first settings change of this run.
function Protect-Settings {
    $text = try {
        if ((New-RestorePoint) -eq 'made') { 'A restore point was made before the change.' }
        else { 'No new restore point was made, because Windows makes only one each 24 hours. An older one exists.' }
    } catch { "NO restore point was made: $($_.Exception.Message) You can still use Undo in wincare." }
    Write-Record 'note' (Format-Text $text); Write-Log $text
}
function Invoke-Item([string]$id) {
    if ($id -like 'startup:*') {
        if (-not $isAdmin) { throw 'Needs administrator rights.' }
        if ($Command -eq 'undo') { Undo-Startup $id } else { Disable-Startup $id }
        Write-Startup (Get-StartupApp $id)
        return 'done'
    }
    $key = Get-SettingKey $id
    if ($Command -eq 'undo') {
        # An undo stays possible when the item is no longer offered, but never for the wrong account.
        if (-not $isAdmin) { Write-Item $id 0 0 'admin' $false 'Needs administrator rights.'; return 'admin' }
        if ($id -in $userItems -and $otherUser) { Write-Item $id 0 0 'na' $false $otherText; return 'na' }
        Undo-Setting $id
        Write-Item $id 0 0 'ready' $false "The original setting is back. $($after[$id])"
        return 'done'
    }
    $no = Get-Refusal $id
    if ($no) { Write-Item $id 0 0 'na' ($id -in $settings -and (Test-Saved $key)) $no; return 'na' }
    if ($id -notin $noAdmin -and -not $isAdmin) { Write-Item $id 0 0 'admin' $false 'Needs administrator rights.'; return 'admin' }
    $text = ''
    if ($id -in $settings) {
        $changed = Set-Setting $id
        Write-Item $id 0 0 $(if ($changed) { 'done' } else { 'active' }) (Test-Saved $key) $(if ($changed) { $after[$id] } else { 'It was already set.' })
        return 'done'
    }
    switch ($id) {
        'restorepoint' {
            if ((New-RestorePoint) -eq 'old') { Write-Item $id 0 0 'partial' $false 'No new point was made, because Windows makes only one each 24 hours. An older one exists.'; return 'partial' }
            $text = 'A restore point was made.'
        }
        'powerundo' { if (Test-Saved 'powerplan') { Undo-Setting 'powerundo' } else { [void](Set-Setting 'powerundo') } }
        'delivery' { [void](Invoke-System 'Delete-DeliveryOptimizationCache' { Delete-DeliveryOptimizationCache -Force }) }
        'dns' { [void](Invoke-Native 'ipconfig.exe' '/flushdns') }
        'trim' { [void](Invoke-System 'Optimize-Volume' { Optimize-Volume -DriveLetter $drive[0] }) }
        'component' {
            # 3010 means: done, restart needed.
            $r = Invoke-Native 'dism.exe' '/Online /Cleanup-Image /StartComponentCleanup' 90 @(0, 3010)
            if ($r.code -eq 3010) { $text = 'Restart the PC to finish.' }
        }
        'repair' {
            $r = Invoke-Native 'dism.exe' '/Online /Cleanup-Image /RestoreHealth' 90 @(0, 3010)
            [void](Invoke-Native 'sfc.exe' '/scannow' 90)
            $text = 'Windows files were checked and repaired where necessary. Restart the PC to finish.'
        }
        'windowsold' {
            $size = (Invoke-Sweep $id $false).bytes
            Remove-WindowsOld
            Write-Item $id $size 0 'done' $false 'Windows.old is gone.'
            return 'done'
        }
        default {
            $r = Invoke-Sweep $id $true
            $text = if ($r.error) { $r.error } elseif ($r.partial) { 'Files that are in use were skipped.' } else { '' }
            $st = if ($r.partial) { 'partial' } else { 'done' }
            Write-Item $id $r.bytes $r.files $st $false $text
            return $st
        }
    }
    Write-Item $id 0 0 'done' $false $text
    'done'
}

$asksPoint = 'restorepoint' -in $selected
$changes = @($selected | Where-Object { $_ -in $settings -or $_ -eq 'powerundo' -or $_ -like 'startup:*' })
$protected = $asksPoint -or -not $isAdmin
foreach ($id in $selected) {
    if (-not $protected -and $id -in $changes -and ($id -like 'startup:*' -or -not (Get-Refusal $id))) { Write-Record 'begin' 'restorepoint'; Protect-Settings; $protected = $true }
    Write-Record 'begin' $id
    try { $result = [string](@(Invoke-Item $id) | Select-Object -Last 1) }
    catch {
        $result = 'failed'
        $why = $_.Exception.Message
        if ($id -like 'startup:*') { Write-Record 'note' (Format-Text "A startup app was not changed: $why") }
        else { Write-Item $id 0 0 'failed' ($id -in $settings -and (Test-Saved (Get-SettingKey $id))) $why }
        Write-Log "$id failed: $why"
    }
    if ($result -ne 'failed') { Write-Log "$id $result" }
    if ($result -notin 'done', 'partial') { $script:bad = $true }
}
# These three share one saved plan, so a change of one changes what the others show.
$plans = 'powerundo', 'power', 'ultimate'
if (@($selected | Where-Object { $_ -in $plans })) { foreach ($id in $plans) { if ($id -notin $selected) { Show-Item $id } } }
if ($lock) { $lock.Close() }
Write-Record 'end' ([int]$script:bad)
exit ([int]$script:bad)
