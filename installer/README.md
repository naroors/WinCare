# wincare setup

`wincare-setup.exe` installs wincare from one window. `uninstall.exe` in the install folder removes it.

    powershell -ExecutionPolicy Bypass -File ..\build.ps1        # wincare.exe first
    powershell -ExecutionPolicy Bypass -File build.ps1           # then wincare-setup.exe
    powershell -ExecutionPolicy Bypass -File setup.tests.ps1     # tests of the install work, no admin rights
    blood test                                                   # tests of the window
    powershell -ExecutionPolicy Bypass -File build.ps1 -Shots    # every screen as shots\*.png

`blood check` and `blood test` need `script_embed.blood`; `build.ps1 -EmbedOnly` writes it.

The setup carries three things as RCDATA resources: the installed wincare.exe (a copy of `..\wincare.exe` with an
asInvoker manifest), `uninstall.exe` (the same program without these two exes) and the logo. `build.ps1` builds
`uninstall.exe` first and puts the SHA-256 of both exes into the script, which checks them before they take their
names. Nothing is copied from the setup file on disk.

On removal, `uninstall.exe` moves itself to `%SystemRoot%\Temp` (or to the root of its drive) and Windows deletes
that file at the next start. The empty folder goes at once.

## Limits

- Not production ready: tested by hand with administrator rights on one Windows 11 PC only.
- The setup and the exe are not signed, so Windows shows "unknown publisher".
- No silent install, no command line, English only, one install per PC.
- Folders with a link or cloud placeholder (OneDrive) in the path are refused.
- An empty folder that you choose is deleted and made again, so it gets the setup's access list.
- The .NET AssemblyPath setting is checked right before each PowerShell start. A program that writes it in the
  moment between the check and the start is not stopped.
- The window cannot be closed while it installs or removes.
- A program can replace the Windows folder picker for the current user. Windows should ignore that in an elevated
  program such as the release setup, but this is not proven here.
- A folder outside Program Files only gets a warning when other programs can change a folder above it.
- The uninstaller leaves `%ProgramData%\WinCare` and each user's `HKCU\Software\wincare`.
