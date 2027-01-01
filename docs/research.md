# WinCare research: Windows 10 and Windows 11 optimization

Date: 2027-01-01. Language: based on ASD-STE100 Simplified Technical English. No STE checker tool was used.

## 1. How to read this report

### 1.1 Recommendations

- **ADD**: Put the item in the app.
- **ADD AS ADVANCED**: Put the item in the app. Set it to off by default. Show the warning.
- **REPORT ONLY**: Show the state. Do not change the state.
- **REJECT**: Do not put the change in the app.

### 1.2 Evidence

- **PROVEN**: Microsoft documents the effect, or a measurement shows it.
- **SMALL**: The effect is small, mixed, or only for some computers.
- **MYTH**: The evidence does not support the popular claim.
- **HARMFUL**: The change can cause damage, data loss, or slower operation.
- **UNVERIFIED**: No opened source confirmed the statement.

### 1.3 Limits of this research

- No command that changes the computer was run. All "Apply" and "Undo" commands are not tested.
- Read commands marked "read OK" were run on one computer, without admin rights. That computer has Windows 11 Home 26H2, build 26300.
- No performance test was done. All performance numbers come from the sources.
- Blogs and forums are claims, not proof. This report identifies them.

## 2. Rules for the programmer

**WARNING: DO NOT DECREASE THE SECURITY OF THE COMPUTER TO INCREASE SPEED.**

1. Make a restore point before the first settings change (item `restorepoint`).
2. Save the old value before each change.
3. Record if the old value was absent.
4. To undo, write the old value again. If the old value was absent, delete the value.
5. Read the state again after each change. Report a failure if the state is not correct.
6. Do not read translated command text. The test computer shows Polish power plan names and Polish errors.
7. Use GUIDs, registry values, CIM properties, and exit codes.
8. Run user items (`HKCU`) as the user who is signed in. A different admin account has a different `HKCU`.
9. Do not use `DISM /ResetBase`, `pnputil /force`, or `fsutil 8dot3name strip`.

**Save and restore pattern for a registry value:**

```powershell
function Save-Reg($Path,$Name){
  $k = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
  $had = $k -and ($k.Property -contains $Name)
  [pscustomobject]@{ Path=$Path; Name=$Name; Existed=[bool]$had
    Value = $(if($had){$k.GetValue($Name,$null,'DoNotExpandEnvironmentNames')})
    Kind  = $(if($had){[string]$k.GetValueKind($Name)}) }
}
function Restore-Reg($s){
  if($s.Existed){ New-ItemProperty -LiteralPath $s.Path -Name $s.Name -Value $s.Value -PropertyType $s.Kind -Force | Out-Null }
  else { Remove-ItemProperty -LiteralPath $s.Path -Name $s.Name -ErrorAction SilentlyContinue }
}
```

If the key is absent, make the key before you write the value. "Save-Reg" and "Restore-Reg" below refer to this pattern.

## 3. Corrections for items that are already in the app

| App item | Finding | Necessary change |
|---|---|---|
| `power` | The app does not save the old power plan. Thus there is no undo. | Save the old GUID first. Add item `powerundo`. |
| `power` | High performance can stop core parking on AMD processors with two core groups and 3D V-Cache. User reports say this can decrease game speed. | Show a caution. Do not select the item on a laptop. |
| `component` | `/StartComponentCleanup` deletes old components immediately. The automatic Windows task waits 30 days. | Show a caution: you possibly cannot remove recent updates. |
| `trim` | The command is correct. `Optimize-Volume` selects TRIM for an SSD and defragmentation for an HDD. | None. |

Sources: [clean up WinSxS](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/clean-up-the-winsxs-folder), [Optimize-Volume](https://learn.microsoft.com/en-us/powershell/module/storage/optimize-volume?view=windowsserver2025-ps), [X3D power plan report (forum site)](https://windowsforum.com/news/amd-ryzen-dual-ccd-x3d-gaming-why-windows-balanced-power-plan-matters.449796/).

## 4. Summary

| ID | Recommendation | Evidence | Admin | Restart | Reversible |
|---|---|---|---|---|---|
| `restorepoint` | ADD | PROVEN (safety) | Yes | No | Not applicable |
| `startup` | ADD | PROVEN | HKCU no, HKLM yes | Sign in again | Yes |
| `repair` | ADD | PROVEN (repair, not speed) | Yes | Possibly | No |
| `powerundo` | ADD | PROVEN | UNVERIFIED | No | Yes |
| `visualfx` | ADD | SMALL | No | Sign in again | Yes |
| `windowsold` | ADD AS ADVANCED | PROVEN (space) | Yes | No | **No** |
| `hibernate` | ADD AS ADVANCED | PROVEN (space) | Yes | No | Yes |
| `reserved` | ADD AS ADVANCED | PROVEN (space) | Yes | No | Yes |
| `compactos` | ADD AS ADVANCED | PROVEN (space) | Yes | No | Yes |
| `gamedvr` | ADD AS ADVANCED | SMALL | Yes | UNVERIFIED | Yes |
| `bgapps` | ADD AS ADVANCED | SMALL | Yes | Start apps again | Yes |
| `ultimate` | ADD AS ADVANCED | SMALL | UNVERIFIED | No | Yes |
| `lastaccess` | ADD AS ADVANCED | SMALL | Yes | Yes | Yes |
| `diskhealth` | REPORT ONLY | PROVEN | Partly | No | Not applicable |
| `uptime` | REPORT ONLY | PROVEN | No | Not applicable | Not applicable |
| `memory` | REPORT ONLY | PROVEN | No | Not applicable | Not applicable |
| `boottime` | REPORT ONLY | SMALL | UNVERIFIED | Not applicable | Not applicable |
| `vbs` | REPORT ONLY | SMALL to PROVEN | No | Not applicable | Not applicable |
| `mitigations` | REPORT ONLY | SMALL | No | Not applicable | Not applicable |
| `defender` | REPORT ONLY | SMALL | No | Not applicable | Not applicable |
| `hags` | REPORT ONLY | SMALL | No to read | Yes | Yes |
| `gamemode` | REPORT ONLY | SMALL (mixed) | No | No | Yes |
| `windowedgames` | REPORT ONLY | SMALL | No | No | Yes |
| `storagesense` | REPORT ONLY | PROVEN | No | No | Yes |
| `restorespace` | REPORT ONLY | PROVEN (space) | Yes | No | No |
| `drivers` | REPORT ONLY | SMALL | No to read | No | Partly |
| `indexing` | REPORT ONLY | SMALL | No | No | Yes |
| `services` | REPORT ONLY | SMALL | No to read | No | Yes |
| `faststartup` | REPORT ONLY | PROVEN | No to read | No | Yes |
| `pagefile` | REPORT ONLY | HARMFUL to disable | No to read | Yes | Yes |
| `standby` | REJECT | MYTH | - | - | - |
| `memcompress` | REJECT | MYTH | - | - | - |
| `sysmain` | REJECT | HARMFUL | - | - | - |
| `prefetch` | REJECT | MYTH | - | - | - |
| `prioritysep` | REJECT | MYTH | - | - | - |
| `timerres` | REJECT | MYTH | - | - | - |
| `bcdtimers` | REJECT | HARMFUL | - | - | - |
| `mmcss` | REJECT | MYTH | - | - | - |
| `netthrottle` | REJECT | MYTH for games | - | - | - |
| `nagle` | REJECT | MYTH for most games | - | - | - |
| `autotuning` | REJECT | HARMFUL to disable | - | - | - |
| `coreparking` | REJECT | SMALL or HARMFUL | - | - | - |
| `powerthrottle` | REJECT | SMALL | - | - | - |
| `telemetry` | REJECT | MYTH for speed | - | - | - |
| `names83` | REJECT | HARMFUL | - | - | - |

## 5. Items to add

### 5.1 `restorepoint`: make a restore point

- **Function:** Saves system files and settings before WinCare changes them.
- **Benefit:** PROVEN for safety. It does not increase speed.
- **Who benefits:** All users.
- **Risk:** Low. It uses disk space. Windows makes a maximum of one point each 24 hours with this command.
- **Admin:** Yes. **Restart:** No.
- **Read:** `Get-ComputerRestorePoint` (admin).
- **Apply:** `Checkpoint-Computer -Description 'WinCare' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop`
- **Undo:** Not necessary.
- **Note:** The command fails if System Protection is off (UNVERIFIED). Tell the user. Do not continue as if a point exists.
- **Recommendation:** ADD.
- **Source:** [Checkpoint-Computer](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/checkpoint-computer?view=powershell-5.1)

### 5.2 `startup`: disable startup apps

- **Function:** Stops selected apps that start when the user signs in.
- **Benefit:** PROVEN. Microsoft recommends it. It decreases work at sign-in and memory use. No opened source gave a measured time.
- **Who benefits:** Computers with many startup apps, small memory, or an HDD.
- **Risk:** Low. A disabled app does not do its background work.

**CAUTION: DO NOT DISABLE SECURITY SOFTWARE, DRIVER SOFTWARE, OR ACCESSIBILITY SOFTWARE.** Let the user select each app. Do not select apps automatically.

- **Admin:** No for `HKCU`. Yes for `HKLM`. **Restart:** No. The change occurs at the next sign-in.
- **Read (read OK):** `Get-CimInstance Win32_StartupCommand | Select-Object Name,Command,Location`
- **Read state:** Read the value with the same name below `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run`. For machine items, use `HKLM:`. Other subkeys are `Run32` and `StartupFolder`.
- **Format:** REG_BINARY, 12 bytes. First byte `02` or `06` is enabled. First byte `03` is disabled. The last 8 bytes are the disable time.
- **Apply:** Use Save-Reg, then:

```powershell
[byte[]]$b = @(3,0,0,0) + [BitConverter]::GetBytes([DateTime]::UtcNow.ToFileTimeUtc())
New-ItemProperty -LiteralPath $path -Name $name -Value $b -PropertyType Binary -Force | Out-Null
```

- **Undo:** Use Restore-Reg.
- **Note:** Microsoft does not publish this format. The source is a forensics blog. The test computer also had one value that starts with `01`. Do not change an unknown value.
- **Safe alternative:** `Start-Process 'ms-settings:startupapps'` (link UNVERIFIED).
- **Recommendation:** ADD.
- **Sources:** [Microsoft performance tips](https://support.microsoft.com/en-us/windows/tips-to-improve-pc-performance-in-windows-b3b3ef5b-5953-fb6a-2528-4bbed82fba96), [StartupApproved format (blog)](https://windowsir.blogspot.com/2022/07/does-autostart-really-mean-autostart.html)

### 5.3 `repair`: repair Windows files (DISM and SFC)

- **Function:** DISM repairs the component store. SFC then replaces damaged system files.
- **Benefit:** PROVEN for repair. It does not increase the speed of a healthy computer.
- **Who benefits:** Computers with crashes, errors, or failed updates.
- **Risk:** Low. The work can take a long time. DISM can download files from Windows Update.
- **Admin:** Yes. **Restart:** Possibly.
- **Read:** `(Repair-WindowsImage -Online -CheckHealth).ImageHealthState` (admin, not tested).
- **Apply:** Do these steps in this sequence:
  1. Run `DISM.exe /Online /Cleanup-Image /RestoreHealth`.
  2. Examine the exit code.
  3. Run `sfc.exe /scannow`.
- **Undo:** None.
- **Recommendation:** ADD. Name it "Repair", not "Speed".
- **Source:** [Microsoft: System File Checker](https://support.microsoft.com/en-us/topic/use-the-system-file-checker-tool-to-repair-missing-or-corrupted-system-files-79aa86cb-ca52-166a-92a3-966e85d4094e)

### 5.4 `powerundo`: save and restore the power plan

- **Function:** Returns the computer to its initial power plan.
- **Benefit:** PROVEN. It corrects the missing undo of the `power` item.
- **Who benefits:** All users of the `power` item.
- **Risk:** Low. **Admin:** UNVERIFIED. **Restart:** No.
- **Read (read OK):**

```powershell
if((powercfg /getactivescheme | Out-String) -match '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}'){ $old = $matches[0] }
```

- **Apply:** `powercfg /setactive $old`
- **If no GUID was saved:** Use Balanced: `powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e`
- **Undo:** Set the other plan again.
- **Note:** Save the GUID only when the app changes the plan. Do not replace a saved GUID with the High performance GUID.
- **Recommendation:** ADD.
- **Source:** [powercfg options](https://learn.microsoft.com/en-us/windows-hardware/design/device-experiences/powercfg-command-line-options)

### 5.5 `visualfx`: decrease visual effects

- **Function:** Stops transparency and window animation.
- **Benefit:** SMALL. Microsoft recommends fewer effects for slow computers. No opened source gave a measurement.
- **Who benefits:** Computers with a slow graphics processor or small memory.
- **Risk:** Low. Only the appearance changes.
- **Admin:** No. **Restart:** No. Sign out, then sign in.
- **Read and apply:** Use Save-Reg, then set these values:

| Path | Name | Type | Value |
|---|---|---|---|
| `HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize` | `EnableTransparency` | DWord | 0 |
| `HKCU:\Control Panel\Desktop\WindowMetrics` | `MinAnimate` | String | "0" |

- **Undo:** Use Restore-Reg for each value.
- **Note:** Microsoft does not document these values in the opened pages. `EnableTransparency` exists on the test computer. Its effect is UNVERIFIED.
- **Note:** The value `VisualFXSetting` = 2 is popular. UNVERIFIED: this value alone changes all effects. Do not use it alone.
- **Recommendation:** ADD.
- **Sources:** [Microsoft performance tips](https://support.microsoft.com/en-us/windows/tips-to-improve-pc-performance-in-windows-b3b3ef5b-5953-fb6a-2528-4bbed82fba96), [animation values (vendor blog)](https://www.ninjaone.com/blog/turn-off-animation-effects-in-windows-11/)

## 6. Items to add as advanced

### 6.1 `windowsold`: delete the previous Windows version

- **Function:** Deletes the `Windows.old` folder after an upgrade.
- **Benefit:** PROVEN for disk space. The folder is frequently many gigabytes (size UNVERIFIED). It does not increase speed.
- **Who benefits:** Users with small free space after an upgrade.
- **Risk:** High, because the deletion is permanent.

**WARNING: THIS STEP IS PERMANENT. YOU CANNOT GO BACK TO THE PREVIOUS WINDOWS VERSION. FILES IN THE FOLDER ARE LOST.**

- **Admin:** Yes. **Restart:** No.
- **Read (read OK):** `Test-Path "$env:SystemDrive\Windows.old"`
- **Apply:** Use the Windows cleaner. Do not delete the folder directly.

```powershell
$k='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Previous Installations'
if(-not (Test-Path $k)){ throw 'Cleanup handler not found' }
New-ItemProperty $k -Name StateFlags7311 -Value 2 -PropertyType DWord -Force | Out-Null
Start-Process cleanmgr.exe -ArgumentList '/sagerun:7311' -Wait
Remove-ItemProperty $k -Name StateFlags7311
```

- **Undo:** None.
- **Notes:** Windows deletes the folder automatically 10 days after an upgrade. Make sure that no other handler has `StateFlags7311`. The handler name exists on the test computer.
- **Recommendation:** ADD AS ADVANCED. Ask for a second confirmation.
- **Sources:** [Delete the previous version](https://support.microsoft.com/en-us/windows/delete-your-previous-version-of-windows-f8b26680-e083-c710-b757-7567d69dbb74), [StateFlags values](https://learn.microsoft.com/en-us/troubleshoot/windows-server/backup-and-storage/automating-disk-cleanup-tool), [cleanmgr](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/cleanmgr)

### 6.2 `hibernate`: disable hibernation

- **Function:** Deletes `hiberfil.sys` and disables hibernation.
- **Benefit:** PROVEN for disk space. On the test computer, the file is 6,841,004,032 bytes (6.4 GiB). This is 40% of its memory.
- **Who benefits:** Desktop computers with small disks.
- **Risk:** Medium. It also disables fast startup. Thus a cold start can be slower.

**CAUTION: DO NOT OFFER THIS ITEM ON A LAPTOP. WITHOUT HIBERNATION, AN EMPTY BATTERY CAN CAUSE LOSS OF OPEN WORK.**

- **Admin:** Yes. **Restart:** No.
- **Read (read OK):** `(Get-ChildItem "$env:SystemDrive\" -Force -Filter hiberfil.sys).Length`
- **Read note:** `Get-Item` on this file gave no usable result without admin rights. Use `Get-ChildItem`.
- **Laptop check (read OK):** `@(Get-CimInstance Win32_Battery).Count -gt 0`
- **Apply:** `powercfg.exe /hibernate off`
- **Undo:** `powercfg.exe /hibernate on`
- **Alternative:** Keep fast startup, but use a smaller file. Run `powercfg /hibernate /size 0`, then `powercfg /hibernate /type reduced`. To undo, run `powercfg /hibernate /type full`.
- **Recommendation:** ADD AS ADVANCED.
- **Sources:** [Disable hibernation](https://learn.microsoft.com/en-us/troubleshoot/windows-client/setup-upgrade-and-drivers/disable-and-re-enable-hibernation), [powercfg options](https://learn.microsoft.com/en-us/windows-hardware/design/device-experiences/powercfg-command-line-options)

### 6.3 `reserved`: disable reserved storage

- **Function:** Releases the disk space that Windows keeps for updates.
- **Benefit:** PROVEN for disk space. Microsoft gives approximately 7 GB. It does not increase speed.
- **Who benefits:** Computers with very small disks.
- **Risk:** Medium.

**CAUTION: WINDOWS UPDATES USE THIS SPACE. AN UPDATE CAN FAIL IF THE DISK IS FULL.**

- **Admin:** Yes. **Restart:** No. **Version:** Windows 10 2004 or later.
- **Read:** `Get-WindowsReservedStorageState` (admin).
- **Apply:** `Set-WindowsReservedStorageState -State Disabled`
- **Undo:** `Set-WindowsReservedStorageState -State Enabled`
- **Note:** The command fails while an update uses the space. Try again later.
- **Recommendation:** ADD AS ADVANCED.
- **Sources:** [DISM reserved storage](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/dism-storage-reserve?view=windows-11), [Microsoft IT Pro blog](https://techcommunity.microsoft.com/blog/windows-itpro-blog/managing-reserved-storage-in-windows-10-environments/1297070)

### 6.4 `compactos`: compress Windows files

- **Function:** Keeps the Windows files compressed on the disk.
- **Benefit:** PROVEN for disk space. The quantity is UNVERIFIED (claims: 1 GB to 3 GB or more).
- **Who benefits:** Computers with small disks and fast processors.
- **Risk:** Low to medium. File reads use more processor time. The result depends on the processor and the disk.

**CAUTION: DO NOT STOP THE COMPUTER DURING THIS WORK.**

- **Admin:** Yes. **Restart:** No.
- **Read:** `compact.exe /compactos:query` (read OK). The output is text and can be translated.
- **Apply:** `compact.exe /compactos:always`
- **Undo:** `compact.exe /compactos:never`
- **Note:** On the test computer, Windows decided that compression is not beneficial. Show this result to the user.
- **Recommendation:** ADD AS ADVANCED. Offer it only when free space is small.
- **Source:** [Compact OS](https://learn.microsoft.com/en-us/windows/iot/iot-enterprise/optimize/compactos)

### 6.5 `gamedvr`: disable game recording

- **Function:** Stops Windows game recording by policy.
- **Benefit:** SMALL. It helps only if background recording is on. No opened source gave a measurement.
- **Who benefits:** Players who do not record games.
- **Risk:** Low. All Windows game recording stops. Settings can show a message about your organization.
- **Admin:** Yes. **Restart:** UNVERIFIED.
- **Policy:** `HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR`, name `AllowGameDVR`, type DWord.
- **Read:** An absent value or 1 permits recording. The value 0 prevents it.
- **Apply:** Use Save-Reg. Make the key if necessary. Set the value to 0.
- **Undo:** Use Restore-Reg. The default is an absent value.
- **Edition:** Microsoft lists Pro, Enterprise, and Education. The effect on Home is UNVERIFIED.
- **Recommendation:** ADD AS ADVANCED.
- **Source:** [ApplicationManagement policy](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-applicationmanagement)

### 6.6 `bgapps`: stop background Store apps

- **Function:** Prevents background work by Store apps. It does not change desktop apps.
- **Benefit:** SMALL. It can decrease memory and battery use. No opened source gave a measurement.
- **Who benefits:** Computers with small memory and many Store apps.
- **Risk:** Medium.

**CAUTION: MAIL, CALENDAR, ALARM, AND MESSAGE APPS CAN STOP THEIR UPDATES AND NOTIFICATIONS.**

- **Admin:** Yes. **Restart:** No. Start the apps again.
- **Policy:** `HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy`, name `LetAppsRunInBackground`, type DWord.
- **Read:** 0 or absent is user control. 1 is always permit. 2 is always prevent.
- **Apply:** Use Save-Reg. Make the key if necessary. Set the value to 2.
- **Undo:** Use Restore-Reg.
- **Version:** Windows 10 1703 or later. Microsoft lists Pro, Enterprise, and Education. The effect on Home is UNVERIFIED.
- **Alternative:** Windows 10 has one switch in Settings. Windows 11 has a setting for each app.
- **Recommendation:** ADD AS ADVANCED.
- **Sources:** [Privacy policy](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-privacy), [Background apps](https://support.microsoft.com/en-us/windows/windows-background-apps-and-your-privacy-83f2de44-d2d9-2b29-4649-2afe0913360a)

### 6.7 `ultimate`: Ultimate Performance power plan

- **Function:** Removes small delays that power management causes. It uses High performance as its base.
- **Benefit:** SMALL. No controlled test against High performance was found.
- **Who benefits:** Desktop workstations. Microsoft made it for Windows 10 Pro for Workstations.
- **Risk:** Medium. The computer uses more power and becomes hotter.

**CAUTION: DO NOT OFFER THIS ITEM ON A LAPTOP.** Do not recommend it for AMD X3D processors with two core groups.

- **Admin:** UNVERIFIED. **Restart:** No.
- **Read:** Use the read command of `powerundo`.
- **Apply:** Save the old GUID. Then use a fixed new GUID:

```powershell
$dst='7c0c7a11-5d0e-4c2b-9a53-57494e434152'
powercfg /duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 $dst
if($LASTEXITCODE -eq 0){ powercfg /setactive $dst }
```

- **Undo:** `powercfg /setactive $old`, then `powercfg /delete $dst`
- **Note:** Without a fixed GUID, each run makes one more plan.
- **Recommendation:** ADD AS ADVANCED. If you want a smaller app, remove this item first.
- **Sources:** [Microsoft announcement](https://blogs.windows.com/windows-insider/2018/02/14/announcing-windows-10-insider-preview-build-17101-fast-build-17604-skip-ahead/), [How-To Geek](https://www.howtogeek.com/368781/how-to-enable-ultimate-performance-power-plan-in-windows-10/), [powercfg options](https://learn.microsoft.com/en-us/windows-hardware/design/device-experiences/powercfg-command-line-options)

### 6.8 `lastaccess`: disable NTFS last access updates

- **Function:** Stops the write of a new "last access" time when a file is read.
- **Benefit:** SMALL. Microsoft says it increases file access speed, but gives no number.
- **Who benefits:** Computers with an HDD and many small files.
- **Risk:** Low. Some backup programs use this time.
- **Admin:** Yes to change. **Restart:** Yes.
- **Read (read OK):** `fsutil behavior query disablelastaccess`. Read only the number.
- **Values:** 0 is user managed, updates on. 1 is user managed, updates off. 2 is system managed, updates on. 3 is system managed, updates off.
- **Value note:** The test computer confirmed value 2. The other values agree with the Microsoft bit definition.
- **Apply:** `fsutil behavior set disablelastaccess 1`
- **Undo:** `fsutil behavior set disablelastaccess <old number>`
- **Conflict in the evidence:** A Microsoft specification says that Windows 10 2004 and later clients disable these updates by default. But the test computer shows 2 (updates on). Thus always read the state.
- **Recommendation:** ADD AS ADVANCED. Hide the item if the number is 1 or 3.
- **Sources:** [fsutil behavior](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/fsutil-behavior), [MS-FSA specification](https://learn.microsoft.com/en-us/openspecs/windows_protocols/MS-FSA/4e3695bd-7574-4f24-a223-b4679c065b63)

## 7. Items to report only

For these items, WinCare must not apply a change. "Manual change" tells the user how to make the change.

### 7.1 `diskhealth`: disk health

- **Function:** Shows if a disk has a fault. A faulty disk can be slow and can lose data.
- **Benefit:** PROVEN as information. **Who benefits:** All users. **Risk:** None.
- **Admin:** No for basic health. Yes for counters. **Restart:** No.
- **Read (read OK):** `Get-PhysicalDisk | Select-Object FriendlyName,MediaType,HealthStatus`
- **Read counters:** `Get-PhysicalDisk | Get-StorageReliabilityCounter | Select-Object Wear,Temperature,PowerOnHours,ReadErrorsUncorrected`
- **Note:** The counters failed without admin rights. Some disks do not give all counters. Show "not available", not zero.
- **Apply:** None. If the status is not healthy, tell the user to make a backup immediately. **Undo:** Not applicable.
- **Recommendation:** REPORT ONLY.
- **Source:** [Storage reliability counter](https://learn.microsoft.com/en-us/powershell/module/storage/get-storagereliabilitycounter?view=windowsserver2025-ps)

### 7.2 `uptime`: time since the last start

- **Function:** Shows when Windows last started.
- **Benefit:** PROVEN. Microsoft recommends a restart for a slow computer. Some updates are completed only after a restart.
- **Who benefits:** Users who only use "Shut down" with fast startup. **Risk:** None for the report.
- **Admin:** No. **Restart:** Not applicable.
- **Read (read OK):** `(Get-CimInstance Win32_OperatingSystem).LastBootUpTime`
- **Apply:** None. Tell the user to restart if the time is more than 7 days. The 7-day limit is a selection of this report. **Undo:** Not applicable.
- **Recommendation:** REPORT ONLY.
- **Sources:** [Updates and fast startup](https://learn.microsoft.com/en-us/troubleshoot/windows-client/setup-upgrade-and-drivers/updates-not-install-with-fast-startup), [Microsoft performance tips](https://support.microsoft.com/en-us/windows/tips-to-improve-pc-performance-in-windows-b3b3ef5b-5953-fb6a-2528-4bbed82fba96)

### 7.3 `memory`: available memory

- **Function:** Shows the available memory. Available memory includes free, zero, and standby pages.
- **Benefit:** PROVEN as information. Microsoft says that 10% or more available memory is generally good.
- **Who benefits:** Users with slow computers. **Risk:** None. **Admin:** No. **Restart:** Not applicable.
- **Read (read OK):**

```powershell
$o=Get-CimInstance Win32_OperatingSystem
[math]::Round(100*$o.FreePhysicalMemory/$o.TotalVisibleMemorySize)
```

- **Note:** UNVERIFIED: `FreePhysicalMemory` includes standby pages.
- **Apply:** None. If the value is less than 10%, show the largest processes. The user can close apps or add memory. **Undo:** Not applicable.
- **Recommendation:** REPORT ONLY.
- **Source:** [Microsoft memory guide](https://learn.microsoft.com/en-us/archive/technet-wiki/1514.perfguide-low-available-physical-memory-ram)

### 7.4 `boottime`: start time

- **Function:** Shows the start time that Windows recorded in event 100.
- **Benefit:** SMALL. Events 101 to 110 identify slow apps, drivers, and services.
- **Who benefits:** Users with a slow start. **Risk:** None. **Admin:** UNVERIFIED. **Restart:** Not applicable.
- **Read:** `Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Diagnostics-Performance/Operational';Id=100} -MaxEvents 1`
- **Note:** The test computer had no such event. The Microsoft page applies to Windows 7. The field name `BootTime` (milliseconds) is UNVERIFIED.
- **Apply:** None. If there is no event, show "no data". **Undo:** Not applicable.
- **Recommendation:** REPORT ONLY.
- **Source:** [Event 100](https://learn.microsoft.com/en-us/archive/technet-wiki/11559.event-id-100-windows-diagnostics-performance)

### 7.5 `vbs`: virtualization-based security and memory integrity

**WARNING: DO NOT DISABLE THIS PROTECTION. IT HELPS TO PREVENT ATTACKS ON THE WINDOWS KERNEL.**

- **Function:** Isolates security functions and examines kernel code before it runs.
- **Performance cost:** SMALL on most new processors. In one 10-game test, most games showed no difference. The maximum was approximately 6% in one game.
- **Higher claims:** That article cites up to 28% on a different computer. A Tom's Hardware headline gives up to 10% with an RTX 4090.
- **Processor effect:** Intel Kaby Lake and later, and AMD Zen 2 and later, have hardware that decreases the cost. Older processors lose more speed.
- **Who pays the cost:** Players with older processors. **Risk of a disable:** Malware can attack the kernel more easily.
- **Admin:** Microsoft says to use admin rights. The read was OK without them. **Restart:** Yes, for a change.
- **Read (read OK):** `Get-CimInstance Win32_DeviceGuard -Namespace root\Microsoft\Windows\DeviceGuard`
- **Values:** `VirtualizationBasedSecurityStatus` = 2 is "in operation". `SecurityServicesRunning` contains 2 when memory integrity is in operation.
- **Apply:** None. WinCare must not change this. **Undo:** Not applicable.
- **Version:** On by default for clean installations of Windows 11 on hardware that is compatible.
- **Recommendation:** REPORT ONLY.
- **Sources:** [Enable memory integrity](https://learn.microsoft.com/en-us/windows/security/hardware-security/enable-virtualization-based-protection-of-code-integrity), [default enablement](https://learn.microsoft.com/en-us/windows-hardware/design/device-experiences/oem-hvci-enablement), [PCWorld test](https://www.pcworld.com/article/541137/tested-does-windows-11-nuke-gaming-performance.html), [Tom's Hardware](https://www.tomshardware.com/news/windows-vbs-harms-performance-rtx-4090)

### 7.6 `mitigations`: processor vulnerability protection

**WARNING: DO NOT DISABLE THIS PROTECTION. MALWARE CAN READ PRIVATE DATA IN MEMORY.**

- **Function:** Protects against attacks such as Spectre and Meltdown.
- **Performance cost:** Microsoft says the cost depends on the processor and the work. It gives no number in the opened page.
- **Who pays the cost:** UNVERIFIED by number. **Risk of a disable:** High. **Admin:** No to read. **Restart:** Yes, for a change.
- **Read:** Look for `FeatureSettingsOverride` in `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management`.
- **Values:** Absent or 0 is the default. The values 1 and 3 show that some protection is disabled. Show a warning.
- **Apply:** None. **Undo:** Not applicable.
- **Recommendation:** REPORT ONLY.
- **Source:** [Microsoft KB4073119](https://support.microsoft.com/en-us/topic/kb4073119-windows-client-guidance-for-it-pros-to-protect-against-silicon-based-microarchitectural-and-speculative-execution-side-channel-vulnerabilities-35820a8a-ae13-1299-88cc-357f104f5b11)

### 7.7 `defender`: antivirus, updates, SmartScreen, and UAC

**WARNING: DO NOT DISABLE THESE FUNCTIONS. DO NOT ADD ANTIVIRUS EXCLUSIONS TO INCREASE SPEED.**

- **Function:** Protects against malware and unauthorized changes.
- **Performance cost:** Defender can use much processor time during scans. The default processor limit for a scheduled scan is 50%.
- **Other functions:** No performance cost was found for SmartScreen and UAC. This is UNVERIFIED.
- **Windows Update:** It uses the disk and the network during an update. The quantity is UNVERIFIED.
- **Who pays the cost:** Users with many unsigned files or a slow processor. **Risk of a disable:** High.
- **Admin:** No to read. **Restart:** No.
- **Read (read OK):** `Get-MpComputerStatus | Select-Object AntivirusEnabled,RealTimeProtectionEnabled`
- **Apply:** None. Show a warning if protection is off. **Undo:** Not applicable.
- **Recommendation:** REPORT ONLY.
- **Source:** [Defender performance](https://learn.microsoft.com/en-us/defender-endpoint/troubleshoot-performance-issues)

### 7.8 `hags`: hardware-accelerated GPU scheduling

- **Function:** Moves the schedule of graphics work from the processor to the graphics card.
- **Benefit:** SMALL. Microsoft said that users must not expect a large change. One test showed a maximum of approximately 4%.
- **Who benefits:** Users of DLSS Frame Generation, which needs it. Cards with 8 GB or less can lose approximately 950 MB of video memory.
- **Risk:** Low. Some games become slower. **Admin:** No to read. **Restart:** Yes.
- **Read:** `HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers`, name `HwSchMode`. 2 is on. 1 is off. This value is UNVERIFIED. It was absent on the test computer.
- **Manual change:** Settings > System > Display > Graphics. **Undo:** Set the switch to its initial position.
- **Version:** Windows 10 2004 or later, with a compatible driver.
- **Recommendation:** REPORT ONLY.
- **Sources:** [Microsoft DirectX blog](https://devblogs.microsoft.com/directx/hardware-accelerated-gpu-scheduling/), [PCGH test](https://www.pcgameshardware.de/Windows-10-Software-259581/Specials/HAGS-Benchmark-Test-1352947/), [Engadget](https://www.engadget.com/2300281/hardware-accelerated-gpu-scheduling-not-best-fit-cheap-gpu-reason/)

### 7.9 `gamemode`: Game Mode

- **Function:** Gives a game more priority than background work.
- **Benefit:** SMALL and mixed. One test showed better low frame rates with other apps open. A different test showed 2 of 3 games faster with Game Mode off.
- **Who benefits:** Players who keep other apps open. **Risk:** Low. **Admin:** No. **Restart:** No.
- **Read:** `HKCU:\Software\Microsoft\GameBar`, name `AutoGameModeEnabled`. This value is UNVERIFIED. It was absent on the test computer.
- **Manual change:** `Start-Process 'ms-settings:gaming-gamemode'` (link UNVERIFIED). Let the user test both positions. **Undo:** Set the switch to its initial position.
- **Recommendation:** REPORT ONLY.
- **Sources:** [first test (forum site)](https://windowsforum.com/news/windows-11-game-mode-raises-1-lows-not-average-fps.437707/), [second test (forum site)](https://windowsforum.com/news/windows-11-game-mode-can-hurt-cpu-bound-fps-in-some-games.441277/)

### 7.10 `windowedgames`: optimizations for windowed games

- **Function:** Uses a newer display method for DirectX 10 and DirectX 11 games in a window.
- **Benefit:** SMALL. Microsoft says it decreases frame latency. It gives no number in the opened page.
- **Who benefits:** Windows 11 users who play older games in a window. **Risk:** Low. **Admin:** No. **Restart:** No. Start the game again.
- **Read:** `HKCU:\Software\Microsoft\DirectX\UserGpuPreferences`, name `DirectXUserGlobalSettings`. This value is UNVERIFIED.
- **Manual change:** Settings > System > Display > Graphics. **Undo:** Set the switch to its initial position.
- **Recommendation:** REPORT ONLY. Tell the user about the setting.
- **Source:** [Microsoft support](https://support.microsoft.com/en-us/topic/3f006843-2c7e-4ed0-9a5e-f9389e535952)

### 7.11 `storagesense`: automatic cleaning by Windows

- **Function:** Windows deletes temporary files and old Recycle Bin files automatically.
- **Benefit:** PROVEN for disk space. **Who benefits:** Users with small disks. **Admin:** No. **Restart:** No.
- **Risk:** Low by default. Windows does not delete files from Downloads by default.

**CAUTION: DO NOT ENABLE THE DOWNLOADS OPTION FOR THE USER. IT CAN DELETE PERSONAL FILES.**

- **Read (read OK):** `HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy`. Name `01` is on (1) or off (0). Name `2048` is the interval. Microsoft does not document these names.
- **Interval:** 0 is low disk space. 1 is daily. 7 is weekly. 30 is monthly. These numbers come from the related policy.
- **Manual change:** `Start-Process 'ms-settings:storagesense'` (link UNVERIFIED). **Undo:** Set the switch to its initial position.
- **Recommendation:** REPORT ONLY, with a link to Settings.
- **Sources:** [Storage Sense](https://learn.microsoft.com/en-us/windows/configuration/storage/storage-sense), [Storage policy](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-storage), [registry names (blog)](https://cyberdrain.com/monitoring-with-powershell-monitoring-storage-sense-settings/)

### 7.12 `restorespace`: space for restore points

- **Function:** Shows how much disk space restore points use.
- **Benefit:** PROVEN for disk space only. **Who benefits:** Users with small disks. **Admin:** Yes. **Restart:** No.
- **Risk of a change:** High. Deleted restore points are lost permanently.
- **Read:** `vssadmin list shadowstorage` and `Get-ComputerRestorePoint` (admin).
- **Manual change:** System Protection > Configure. **Command:** `vssadmin resize shadowstorage /for=C: /on=C: /maxsize=5%`. This command can delete restore points.
- **Undo:** Set the old maximum size again. Deleted points do not come back.
- **Recommendation:** REPORT ONLY. Never delete all restore points. They are the safety function for this app.
- **Sources:** [resize shadowstorage](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/vssadmin-resize-shadowstorage), [delete shadows](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/vssadmin-delete-shadows)

### 7.13 `drivers`: old driver packages

- **Function:** Shows driver packages in the driver store.
- **Benefit:** SMALL. It can release disk space. It does not increase speed.
- **Who benefits:** Users with many old graphics drivers. **Risk of a change:** High. A device can stop.
- **Admin:** No to read. Yes to delete. **Restart:** Possibly.
- **Read (read OK):** `pnputil.exe /enum-drivers`. The output is text and can be translated.
- **Manual change:** First run `pnputil /export-driver oemNN.inf D:\DriverBackup`. Then run `pnputil /delete-driver oemNN.inf`. Never use `/force`.
- **Undo:** `pnputil /add-driver D:\DriverBackup\*.inf /subdirs`
- **Recommendation:** REPORT ONLY.
- **Source:** [PnPUtil syntax](https://learn.microsoft.com/en-us/windows-hardware/drivers/devtest/pnputil-command-syntax)

### 7.14 `indexing`: search index

- **Function:** Windows Search makes an index of files to find them quickly.
- **Benefit of a disable:** SMALL, and search becomes slow. Microsoft says the indexer decreases its work when the user is active.
- **Who benefits:** Users with more than 400,000 indexed items can have problems. They can exclude folders.
- **Risk of a disable:** Medium. **Admin:** No to read. **Restart:** No.
- **Read (read OK):** `Get-Service WSearch | Select-Object Status,StartType`
- **Manual change:** Exclude large folders in the Windows search settings. Do not disable the service. **Undo:** Include the folders again.
- **Recommendation:** REPORT ONLY. Do not add a disable function.
- **Source:** [Windows Search performance](https://learn.microsoft.com/en-us/troubleshoot/windows-client/shell-experience/windows-search-performance-issues)

### 7.15 `services`: Windows services

- **Function:** Shows services that start automatically.
- **Benefit of a bulk disable:** SMALL. In one Windows 11 test, three tools decreased memory use by 213 MB to 271 MB.
- **Start time:** The initial time was 33 s. The results were 28 s, 35 s, and 31 s. Thus one tool made the start slower.
- **Who benefits:** Computers with 4 GB of memory can benefit most. This is a conclusion, not a measurement.
- **Risk of a change:** High. Updates, print, sign-in, or network functions can stop.
- **Admin:** No to read. Yes to change. **Restart:** Possibly.
- **Read:** `Get-CimInstance Win32_Service -Filter "StartMode='Auto'" | Select-Object Name,DisplayName,State`
- **Manual change:** The user can remove the app that installed the service. **Undo:** Install the app again.
- **Recommendation:** REPORT ONLY. Do not add a "disable services" list.
- **Source:** [itechtics test](https://www.itechtics.com/windows-11-debloat-tools/)

### 7.16 `faststartup`: fast startup

- **Function:** Saves the kernel session at shutdown. The next start is faster.
- **Benefit:** PROVEN for start time. Microsoft does not recommend a disable.
- **Who benefits:** Computers with an HDD benefit most (UNVERIFIED). **Risk of a disable:** Slower cold start.
- **Admin:** No to read. Yes to change. **Restart:** No.
- **Read (read OK):** `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power`, name `HiberbootEnabled`. 1 is on. 0 is off.
- **Manual change:** Control Panel > Power Options > power buttons. **Undo:** Set the option to its initial position.
- **Note:** Fast startup does not apply to "Restart". It is off on the test computer.
- **Recommendation:** REPORT ONLY.
- **Source:** [Fast startup](https://learn.microsoft.com/en-us/troubleshoot/windows-client/setup-upgrade-and-drivers/fast-startup-causes-system-hibernation-shutdown-fail)

### 7.17 `pagefile`: page file

**CAUTION: DO NOT DISABLE THE PAGE FILE. APPS CAN FAIL AND WINDOWS CAN STOP.**

- **Function:** Increases the quantity of memory that Windows can promise to apps. It also supports crash dumps.
- **Risk of a disable:** High. Apps can stop when memory is full.
- **Benefit:** PROVEN to be necessary. A disable is HARMFUL. **Who benefits:** All users.
- **Admin:** No to read. Yes to change. **Restart:** Yes.
- **Read (read OK):** `(Get-CimInstance Win32_ComputerSystem).AutomaticManagedPagefile`
- **Apply:** None. If the result is False, recommend automatic management.
- **Manual change:** Advanced system settings > Performance > Advanced > Virtual memory. **Undo:** Set the old size again.
- **Recommendation:** REPORT ONLY.
- **Source:** [Page file introduction](https://learn.microsoft.com/en-us/troubleshoot/windows-client/performance/introduction-to-the-page-file)

## 8. Items to reject

The commands below are only for the report and for repair of a changed computer. Do not add the "popular change" to the app. All items need admin rights to change, unless the item says differently.

### 8.1 `standby`: clear the standby list ("RAM cleaner")

- **Popular change:** Empty the standby list with RAMMap or a similar tool.
- **Result:** MYTH. Standby memory is a disk cache. Windows gives it to apps when necessary. Microsoft says a large cache is good.
- **Who benefits:** No usual user. Some users report a benefit for one fault, but without a controlled test. **Risk:** More disk reads.
- **Restart:** No. **Read:** Use item `memory`. **Undo:** None necessary. Windows fills the cache again.
- **Recommendation:** REJECT.
- **Sources:** [Microsoft memory guide](https://learn.microsoft.com/en-us/archive/technet-wiki/1514.perfguide-low-available-physical-memory-ram), [RAMMap introduction](https://techcommunity.microsoft.com/blog/askperf/introduction-to-the-new-sysinternals-tool-rammap/374717), [user reports](https://learn.microsoft.com/en-us/answers/a/3602759)

### 8.2 `memcompress`: disable memory compression

- **Popular change:** `Disable-MMAgent -MemoryCompression`
- **Result:** MYTH. No measurement of a benefit was found. **Who benefits:** None proven.
- **Risk:** More page file use when memory is full. This is a conclusion, not a measurement.
- **Restart:** UNVERIFIED. **Read:** `Get-MMAgent` (admin). **Undo:** `Enable-MMAgent -MemoryCompression`
- **Recommendation:** REJECT.
- **Sources:** [Disable-MMAgent](https://learn.microsoft.com/en-us/powershell/module/mmagent/disable-mmagent), [Enable-MMAgent](https://learn.microsoft.com/en-us/powershell/module/mmagent/enable-mmagent)

### 8.3 `sysmain`: disable SysMain (Superfetch)

- **Popular change:** `Set-Service SysMain -StartupType Disabled`
- **Result:** Mixed, and HARMFUL for app start. On a 4 GB virtual machine, restart time changed from 42.83 s to 35.18 s.
- **App start:** On the same machine, Clipchamp start time changed from 3.14 s to 8.48 s. A 16 GB computer showed no important change.
- **Who benefits:** Almost none. **Risk:** Slower app start. **Restart:** No.
- **Read (read OK):** `Get-Service SysMain`. **Undo:** `Set-Service SysMain -StartupType Automatic; Start-Service SysMain`
- **Recommendation:** REJECT.
- **Source:** [Windows Latest test](https://www.windowslatest.com/2026/10/26/everyone-says-disabling-sysmain-speeds-up-windows-11-so-i-benchmarked-it-on-two-pcs-k4l9/)

### 8.4 `prefetch`: delete Prefetch files

- **Popular change:** Delete all files in `C:\Windows\Prefetch`.
- **Result:** MYTH. One test folder used only 27 MB. The author saw slower app start on a 4 GB computer after the deletion.
- **Who benefits:** None. **Risk:** Slower first app start. **Restart:** No.
- **Read:** The folder needs admin rights (UNVERIFIED). **Undo:** None. Windows makes the files again.
- **Recommendation:** REJECT.
- **Source:** [Windows Latest](https://www.windowslatest.com/2026/10/26/microsoft-explains-why-deleting-prefetch-can-slow-down-windows-11-as-its-designed-to-speed-up-app-launches/)

### 8.5 `prioritysep`: Win32PrioritySeparation

- **Popular change:** Set `Win32PrioritySeparation` to 0x26 or 0x28. Path: `HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl`. Type: DWord.
- **Result:** MYTH. A reader comment on the source page says the client default (2) operates the same as 0x26.
- **Who benefits:** None proven. No controlled frame time test was found. **Risk:** Less time for background work, such as audio or streaming.
- **Restart:** No. **Read (read OK):** The default is 2. **Undo:** Set the value to 2.
- **Recommendation:** REJECT.
- **Source:** [Microsoft embedded blog, Windows XP period](https://learn.microsoft.com/en-us/archive/blogs/embedded/master-your-quantum)

### 8.6 `timerres`: global timer resolution

- **Popular change:** Keep a tool in operation that requests a 0.5 ms or 1 ms timer.
- **Result:** MYTH. From Windows 10 2004, one process does not change the timer guarantee for other processes. Games request their own timer.
- **Who benefits:** None proven on these versions. **Risk:** Higher power use and possibly slower operation.
- **Admin:** No. **Restart:** No. **Read:** `powercfg /energy` can show timer requests (UNVERIFIED). **Undo:** Stop the tool.
- **Note:** The registry value `GlobalTimerResolutionRequests` is UNVERIFIED.
- **Recommendation:** REJECT.
- **Sources:** [timeBeginPeriod](https://learn.microsoft.com/en-us/windows/win32/api/timeapi/nf-timeapi-timebeginperiod), [Bruce Dawson](https://randomascii.wordpress.com/2020/10/04/windows-timer-resolution-the-great-rule-change/)

### 8.7 `bcdtimers`: HPET and dynamic tick boot options

- **Popular change:** Use `bcdedit /set` with `useplatformclock`, `useplatformtick`, or `disabledynamictick`.
- **Result:** HARMFUL. Microsoft says to use these options only for debugging. A wrong BCDEdit change can prevent a start.
- **Who benefits:** Driver developers only. **Risk:** High. **Restart:** Yes.
- **Read:** `bcdedit /enum '{current}'` (admin). **Undo:** `bcdedit /deletevalue useplatformclock`. Use the same command for the other names.
- **Recommendation:** REJECT.
- **Source:** [BCDEdit /set](https://learn.microsoft.com/en-us/windows-hardware/drivers/devtest/bcdedit--set)

### 8.8 `mmcss`: SystemResponsiveness and game task values

- **Popular change:** Set `SystemResponsiveness` to 0. Path: `HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile`. Type: DWord.
- **Result:** MYTH. Windows changes values less than 10 to 20. The test computer already has 20. Thus the value 0 does nothing.
- **Game task values:** Microsoft says that Windows does not use `GPU Priority` and `SFIO Priority`.
- **Who benefits:** None. Only threads that register with MMCSS are affected. **Risk:** Low. **Restart:** UNVERIFIED.
- **Read (read OK):** Read the value. **Undo:** Set the value to 20.
- **Recommendation:** REJECT.
- **Source:** [MMCSS](https://learn.microsoft.com/en-us/windows/win32/procthread/multimedia-class-scheduler-service)

### 8.9 `netthrottle`: NetworkThrottlingIndex

- **Popular change:** Set `NetworkThrottlingIndex` to 0xFFFFFFFF. The path is the same as for `mmcss`. Type: DWord.
- **Result:** MYTH for games and internet. The limit operates only during multimedia playback. It is approximately 15 MB/s with one network adapter.
- **Who benefits:** Possibly a user who copies large files on a fast local network during playback. This is a 2007 result for Windows Vista.
- **Current Windows:** The effect is UNVERIFIED. **Risk:** Audio interruptions. **Restart:** Yes.
- **Read (read OK):** The default is 10. **Undo:** Set the value to 10.
- **Recommendation:** REJECT.
- **Sources:** [Mark Russinovich](https://learn.microsoft.com/nl-nl/archive/blogs/markrussinovich/vista-multimedia-playback-and-network-throughput), [TIBCO support](https://support.tibco.com/external/article/90880/rvd-udp-inbound-packet-lossdelay-due-to.html)

### 8.10 `nagle`: Nagle algorithm and TcpAckFrequency

- **Popular change:** Set `TcpAckFrequency` and `TCPNoDelay` to 1. Path: `HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\<GUID>`. Type: DWord.
- **Result:** MYTH for most games. The values affect only TCP. Games that use UDP do not change.
- **TCP games:** An app can disable the Nagle algorithm itself. The `TCPNoDelay` registry value is UNVERIFIED.
- **Who benefits:** Possibly old TCP games. **Risk:** More network packets. Microsoft does not recommend a change without careful study.
- **Restart:** Yes (UNVERIFIED). **Read:** The values are usually absent. **Undo:** Delete the two values.
- **Recommendation:** REJECT.
- **Sources:** [TcpAckFrequency](https://learn.microsoft.com/en-us/troubleshoot/windows-server/networking/registry-entry-control-tcp-acknowledgment-behavior), [TCP socket options](https://learn.microsoft.com/en-us/windows/win32/winsock/ipproto-tcp-socket-options)

### 8.11 `autotuning`: disable TCP receive window auto-tuning

- **Popular change:** `netsh interface tcp set global autotuninglevel=disabled`
- **Result:** HARMFUL for most connections. Auto-tuning adjusts the window to use the available bandwidth.
- **Who benefits:** Only users with old routers or firewalls that are not compatible. **Risk:** Slower downloads.
- **Restart:** Yes. **Read:** `Get-NetTCPSetting | Select-Object SettingName,AutoTuningLevelLocal` (read OK).
- **Undo:** `netsh interface tcp set global autotuninglevel=normal` (value UNVERIFIED).
- **Recommendation:** REJECT.
- **Source:** [Receive window auto-tuning](https://learn.microsoft.com/en-us/troubleshoot/windows-server/networking/receive-window-auto-tuning-for-http)

### 8.12 `coreparking`: disable core parking

- **Popular change:** `powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR CPMINCORES 100`
- **Result:** SMALL or HARMFUL. No controlled benefit was found. Some AMD X3D processors need core parking for games.
- **Who benefits:** None proven. **Risk:** More power use, and slower games on some processors. **Restart:** No.
- **Read:** `powercfg /qh SCHEME_CURRENT SUB_PROCESSOR CPMINCORES`. Save the old number.
- **Undo:** Use the same command with the old number. Then run `powercfg /setactive SCHEME_CURRENT`.
- **Recommendation:** REJECT.
- **Sources:** [Core parking options](https://learn.microsoft.com/en-us/windows-hardware/customize/power-settings/options-for-core-parking-cpmincores), [X3D report (forum site)](https://windowsforum.com/news/amd-ryzen-dual-ccd-x3d-gaming-why-windows-balanced-power-plan-matters.449796/)

### 8.13 `powerthrottle`: disable power throttling

- **Popular change:** Set `PowerThrottlingOff` to 1. Path: `HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling`. This value is UNVERIFIED.
- **Result:** SMALL. The app that the user sees already gets high performance. Windows slows mainly background work, and mainly on battery.
- **Who benefits:** Possibly laptop users with important background work. **Risk:** Shorter battery time. **Restart:** UNVERIFIED.
- **Safe alternative:** Set the Windows power mode to "Best performance". Microsoft says this mode disables power throttling.
- **Read:** The value is absent by default (UNVERIFIED). **Undo:** Delete the value.
- **Recommendation:** REJECT.
- **Sources:** [Quality of service](https://learn.microsoft.com/en-us/windows/win32/procthread/quality-of-service), [power slider](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/customize-power-slider)

### 8.14 `telemetry`: disable diagnostic data

- **Popular change:** Set `AllowTelemetry` to 0. Path: `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection`. This path is UNVERIFIED.
- **Result:** MYTH for speed. No measured benefit was found. The value 0 operates only on Enterprise, Education, and Server.
- **Who benefits:** Users with a privacy goal, not a speed goal. **Risk:** Windows Update needs the "Required" level.
- **Restart:** UNVERIFIED. **Read:** Read the value. An absent value is the default. **Undo:** Delete the value.
- **Recommendation:** REJECT as an optimization.
- **Source:** [Windows diagnostic data](https://learn.microsoft.com/en-us/windows/privacy/configure-windows-diagnostic-data-in-your-organization)

### 8.15 `names83`: disable or remove 8.3 names

- **Popular change:** `fsutil 8dot3name set 1` or `fsutil 8dot3name strip`
- **Result:** HARMFUL if names are removed. Apps can fail. You possibly cannot uninstall them.
- **Who benefits:** Servers with very large folders (UNVERIFIED). **Risk:** High. **Restart:** UNVERIFIED.
- **Read:** `fsutil 8dot3name query C:` (admin). **Undo:** You can set the old number again. Removed names do not come back automatically.
- **Recommendation:** REJECT.
- **Source:** [fsutil 8dot3name](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/fsutil-8dot3name)

## 9. Statements that are not confirmed

1. No opened source gave a measured time for startup apps, visual effects, game recording, or background apps.
2. Microsoft does not document these values in the opened pages: `StartupApproved`, `HwSchMode`, `AutoGameModeEnabled`, and `DirectXUserGlobalSettings`.
3. The effect of the `gamedvr` and `bgapps` policies on Windows Home is not confirmed. The test computer has Windows Home.
4. The effect of `NetworkThrottlingIndex` on current Windows versions is not confirmed.
5. No controlled test of Ultimate Performance against High performance was found.
6. No controlled test of `Win32PrioritySeparation` was found.
7. The quantity of space from `compactos` is not confirmed.
8. The command `powercfg /overlaysetactive` is popular. `powercfg /overlaygetactive` failed on the test computer. Do not use these commands.
9. Registry cleaners were not examined. The Microsoft policy page did not open correctly. Do not add a registry cleaner without evidence.
10. The full Tom's Hardware article did not open. This report uses only its headline.
11. Some pages were read through a tool that gives a summary. The test numbers from these pages were not examined in the original text.

## 10. Glossary

| Term | Meaning |
|---|---|
| 8.3 name | A short second file name for old apps. |
| Admin | An account or process with full control of the computer. |
| Component store | The WinSxS folder. Windows keeps its system components there. |
| Core parking | Windows puts processor cores to sleep when there is little work. |
| DISM | A Windows tool that repairs and cleans the Windows installation. |
| DWord | A registry value type. It contains a 32-bit number. |
| Fast startup | A function that saves the Windows kernel at shutdown for a faster start. |
| Frame rate | The number of images that a game shows each second (fps). |
| GUID | A long identification number. |
| HAGS | Hardware-accelerated GPU scheduling. The graphics card controls its own work sequence. |
| HDD | A disk with parts that move. |
| Hibernation | A power state. Windows writes the memory to the disk and stops the computer. |
| HKCU | The registry part for the current user. |
| HKLM | The registry part for the full computer. |
| HPET | A hardware timer in the computer. |
| Kernel | The central part of Windows. It controls the hardware and the memory. |
| Latency | The delay between an action and its result. |
| Memory compression | Windows makes data in memory smaller to keep more data there. |
| Memory integrity | A security function that examines kernel code before it runs. |
| MMCSS | A Windows service that gives processor time to audio and video work. |
| Nagle algorithm | A TCP function that collects small packets into larger packets. |
| NTFS | The usual Windows file system. |
| Page file | A file on the disk that supplements the memory. |
| Policy | A registry setting that an administrator uses to control Windows. |
| Prefetch | Saved data that helps Windows to start apps faster. |
| Registry | The Windows database for settings. |
| Reserved storage | Disk space that Windows keeps for updates. |
| Restore point | A saved copy of system files and settings. |
| SFC | System File Checker. It repairs damaged system files. |
| SSD | A disk without parts that move. |
| Standby list | Memory that contains saved file data. Windows can use it immediately for apps. |
| SysMain | A Windows service that puts data for frequently used apps into memory. |
| TCP and UDP | Two methods to send data on a network. |
| Telemetry | Diagnostic data that Windows sends to Microsoft. |
| Timer resolution | The smallest time interval that Windows uses to start work again. |
| TRIM | A command that tells an SSD which data is not in use. |
| VBS | Virtualization-based security. It isolates security functions from the other parts of Windows. |
