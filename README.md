<div align="center">

<img src="assets/wincare.png" alt="wincare logo" width="128">

# wincare

**Clean and tune Windows. See everything first. Nothing changes until you say so.**

<a href="https://github.com/naroors/WinCare/releases/download/v0.3.0/wincare-setup-0.3.0.exe"><img src="https://img.shields.io/badge/Download-wincare%200.3.0-E8152D?style=for-the-badge&logo=windows&logoColor=white" alt="Download wincare 0.3.0"></a>
<a href="https://github.com/naroors/WinCare/stargazers"><img src="https://img.shields.io/github/stars/naroors/WinCare?style=for-the-badge&logo=github&label=Star%20this%20repo&color=1C1C1C" alt="Star this repo"></a>

<img src="https://img.shields.io/badge/Windows-10%20%7C%2011-000000?style=flat-square" alt="Windows 10 and 11">
<img src="https://img.shields.io/badge/license-MIT-000000?style=flat-square" alt="MIT license">
<img src="https://img.shields.io/github/downloads/naroors/WinCare/total?style=flat-square&color=000000&label=downloads" alt="Downloads">

<br><br>

<img src="docs/design/built/03-clean.png" alt="The Clean tab after a scan" width="760">

<sub>Screenshot with example data</sub>

</div>

## Get started

1. **[Download the setup](https://github.com/naroors/WinCare/releases/download/v0.3.0/wincare-setup-0.3.0.exe)** and run it.
2. Choose a folder and press **Install**. Say yes when Windows asks for permission.
3. Open wincare and press **Scan**. A scan only looks.
4. Tick what you want, press the red button, check the list and confirm.

> [!NOTE]
> The files are not signed, so Windows may warn about an unknown publisher.
> If it says `VCRUNTIME140.dll` is missing, install the [Visual C++ Redistributable (x64)](https://aka.ms/vs/17/release/vc_redist.x64.exe).

Prefer no installer? Take the zip from the [releases page](https://github.com/naroors/WinCare/releases/tag/v0.3.0) and run `wincare.exe`.

## What it does

| Tab | What you get |
|---|---|
| **Clean** | Temporary files, caches, update downloads. Riskier things, such as the Recycle Bin, are under **Think first** |
| **Optimize** | Restore point, DNS cache, drive optimization, repair, power plans and more. Riskier ones are under **Advanced** |
| **Startup** | Turn off programs that start when you sign in |
| **Health** | 17 readings, such as disk health and protection. Read only |

**Tick all** selects a whole list. On the first start, wincare asks what the PC is for (games, work or a bit of everything). This only changes what is ticked at the start and the order of the Health list.

## Safe by design

- A scan never changes anything.
- You see the exact list before anything runs. Deleting Windows.old asks twice.
- Only safe caches, and drive optimization for Games or Work, are ticked for you.
- Changed settings and startup programs get an **Undo** button.
- It never turns off Defender, Windows Update, SmartScreen, User Account Control or processor protections.

> [!WARNING]
> Deleted files do not go to the Recycle Bin. Deleted files, old Windows components and the previous Windows version cannot be brought back.

## Good to know

- **Admin rights:** the setup's "Always run as administrator" box is on by default, and Windows still asks at every start. Without it, wincare cleans your own files only.
- **Remove it:** Windows Settings, then Installed apps.
- **Status:** a personal project, not production ready. The setup was tested by hand on one Windows 11 PC. Windows 10 is untested.

<details>
<summary><b>What wincare does not do, and why</b></summary>

- **Clear memory** or **turn off memory compression**: Windows already gives cached memory to apps that need it.
- **Turn off SysMain** or **delete Prefetch files**: apps start slower.
- **Processor priority, timer resolution, multimedia scheduler values**: no proven gain.
- **Boot timer options**: can make timing worse.
- **Network values**: no gain for most games, and turning off auto-tuning makes downloads slower.
- **Core parking and power throttling**: small gain or a loss, and more heat.
- **Telemetry services**: not a speed gain.
- **Short file names**: can break installed programs.
- **Registry cleaning**: no real gain, and it can break programs.

</details>

<details>
<summary><b>How undo works</b></summary>

The original setting is saved before the first change in `%ProgramData%\WinCare`, which only administrators can use. wincare also tries to make a Windows restore point before it changes a setting, and tells you if that fails.

</details>

<details>
<summary><b>Safety at start</b></summary>

Because wincare runs with administrator rights, it checks how it was started, so another program running as the same user cannot steer it:

- It refuses any command-line argument, clears the drawing-library variables (`BLOOD_UI_*`) and refuses to start if any other `BLOOD_*` variable is set.
- It refuses to start the cleaning work if your per-user .NET Framework settings include `AssemblyPath` or `AssemblyPath2`. It starts PowerShell with `COR_ENABLE_PROFILING=0`.

</details>

<details>
<summary><b>Limits</b></summary>

- Blood is pre-alpha and can break this on an update.
- Files in use, and temporary files from the last 24 hours, are kept.
- Each cleaned item stops after 10 minutes or 500,000 files and says so. Run it again to continue.
- If you close the window while it works, the running job still finishes.
- The first-start answer is stored in `HKCU\Software\wincare` of the account that runs wincare.
- If you sign in as a normal user and type another account's password at the administrator question, items that belong to your own account are not offered.
- Undo of hibernation uses the normal file size, not a size you set yourself.
- The Startup tab does not list scheduled tasks, services or Store apps.
- A temporary folder that you moved elsewhere is not cleaned.
- Game recording and background apps are not offered on Windows Home.

</details>

<details>
<summary><b>Build it yourself</b></summary>

The window is written in Blood. The work is done by `engine.ps1`, which is built into `wincare.exe`.

    powershell -ExecutionPolicy Bypass -File build.ps1               # wincare.exe
    powershell -ExecutionPolicy Bypass -File build.ps1 -Dev          # wincare-dev.exe, no admin request
    powershell -ExecutionPolicy Bypass -File engine.tests.ps1        # run without administrator rights
    blood test                                                       # after build.ps1 or build.ps1 -EmbedOnly
    powershell -ExecutionPolicy Bypass -File installer\build.ps1     # wincare-setup.exe, see installer/README.md
    powershell -ExecutionPolicy Bypass -File package.ps1 -Version 0.3.0

The engine tests use a temporary folder and `HKCU\Software\WinCareTest`, and only record Windows commands. `engine.ps1` also works alone: see `engine.ps1 -Help`.

</details>

## License

MIT, see [LICENSE](LICENSE).

<div align="center">

**If wincare helped you, [give it a star ⭐](https://github.com/naroors/WinCare/stargazers)**

</div>
