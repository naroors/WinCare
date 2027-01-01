# wincare

A cleaner and optimizer for Windows 10 and 11. The window is written in Blood. The work is done by
`engine.ps1`, which is built into `wincare.exe`.

## Use

1. Run `wincare-setup.exe`, choose a folder and press **Install**. Or unpack the zip and start `wincare.exe` without installing.
2. Start wincare and accept the administrator question. On the first start, say what the PC is for: this only changes what is ticked at the start and the order of the Health list.
3. Press **Scan**. A scan only looks. It never deletes or changes anything.
4. Tick what you want, or press **Tick all**, then press the red button at the top right, read the list and confirm.

**Always run as administrator** in the setup sets the same option as the tick box in the file properties, so Windows still asks at every start. Without it, wincare cleans your own files but does not change Windows settings. To remove wincare, open Installed apps in Windows Settings.

If Windows says that `VCRUNTIME140.dll` is missing, install the
[Microsoft Visual C++ Redistributable (x64)](https://aka.ms/vs/17/release/vc_redist.x64.exe).

| Tab | What is there |
|---|---|
| Clean | Temporary files, caches, update downloads, Recycle Bin, old Windows components. Under "Think first": everything that is permanent or has a drawback |
| Optimize | Restore point, DNS cache, drive optimization, repair, visual effects, power plans. Advanced: hibernation, reserved storage, Windows compression, game recording, background apps, last access times |
| Startup | Programs that start when you sign in. Nothing is ticked for you |
| Health | 17 values that wincare only reads and explains, such as disk health and protection |

Only safe caches, and drive optimization if you choose Games or Work, are ticked at the start. Everything with a real drawback shows a warning.

## Undo

Settings and startup apps get an **Undo** button after a change. The original is saved before the first
change in `%ProgramData%\WinCare`, which only administrators can use. wincare also tries to make a
Windows restore point before it changes a setting, and tells you if that fails.
Deleted files, old components and the previous Windows version cannot be brought back.

## What wincare does not do, and why

- **Clear memory** (`standby`) or **turn off memory compression** (`memcompress`): Windows already gives cached memory to apps that need it.
- **Turn off SysMain** (`sysmain`) or **delete Prefetch files** (`prefetch`): apps start slower.
- **Processor priority values** (`prioritysep`), **timer resolution** (`timerres`), **multimedia scheduler values** (`mmcss`): no proven gain.
- **Boot timer options** (`bcdtimers`): can make timing worse.
- **Network values** (`netthrottle`, `nagle`, `autotuning`): no gain for most games, and turning off auto-tuning makes downloads slower.
- **Core parking** (`coreparking`) and **power throttling** (`powerthrottle`): small gain or a loss, and more heat.
- **Telemetry services** (`telemetry`): not a speed gain.
- **Short file names** (`names83`): can break installed programs.
- **Registry cleaning**: no real gain, and it can break programs.
- It never turns off or weakens Defender, Windows Update, SmartScreen, User Account Control, kernel protection or processor protection.

## Safety at start

Because wincare runs with administrator rights, it checks how it was started before it opens its window, so another program running as the same user cannot steer it:

- It refuses to start if it was given any command-line argument, and it clears the drawing-library variables (`BLOOD_UI_*`) from its own environment. It refuses to start if any other `BLOOD_*` variable is set.
- It refuses to start the cleaning work if the account's per-user .NET Framework settings (`HKEY_CURRENT_USER\Software\Microsoft\.NETFramework`) include `AssemblyPath` or `AssemblyPath2`, which could make the elevated Windows PowerShell load code from a folder a normal user can write. It also starts PowerShell with `COR_ENABLE_PROFILING=0` so a per-user CLR profiler cannot load code into it.

## Build and test

    powershell -ExecutionPolicy Bypass -File build.ps1          # wincare.exe, asks for administrator rights
    powershell -ExecutionPolicy Bypass -File build.ps1 -Dev     # wincare-dev.exe, does not ask, for a look at the window
    powershell -ExecutionPolicy Bypass -File engine.tests.ps1   # run without administrator rights
    blood test                                                  # after build.ps1, or build.ps1 -EmbedOnly
    powershell -ExecutionPolicy Bypass -File installer\build.ps1   # wincare-setup.exe, see installer/README.md
    powershell -ExecutionPolicy Bypass -File package.ps1 -Version 0.3.0

The engine tests use a temporary folder and the key `HKCU\Software\WinCareTest`, and only record Windows
commands. `engine.ps1` also works alone: see `engine.ps1 -Help`. The app itself never runs that file.

## Limits

- Personal tool, not production ready. Blood is pre-alpha and can break this on an update.
- The exe and the setup are not signed, so Windows shows an unknown publisher.
- Cleaned files do not go to the Recycle Bin. Files in use, and temporary files from the last 24 hours, are kept.
- Each cleaned item stops after 10 minutes or 500,000 files and says so. Run it again to continue.
- If you close the window while it works, the running job still finishes in the background.
- The answer to "What is this PC for?" is stored for the account that runs wincare, in `HKCU\Software\wincare`.
- If you sign in as a normal user and type another account's password at the administrator question, items that belong to your own account are not offered.
- Undo of hibernation turns it on again with the normal file size, not a size you set yourself.
- The Startup tab does not list scheduled tasks, services or Store apps.
- A temporary folder that you moved to another place is not cleaned.
- Game recording and background apps use policies that Windows Home does not support, so they are not offered there.

## Licence

MIT, see [LICENSE](LICENSE).
