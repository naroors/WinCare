# WinCare

A Windows cleaner. The window is written in Blood; the cleaning is done by `engine.ps1`.

## Use

Double-click `WinCare.cmd`, press **Scan**, tick what you want, press **Clean selected**.
For the items marked "(admin)", right-click `WinCare.cmd` and choose **Run as administrator**.
Keep `engine.ps1` next to `wincare.exe`.

## Command line

    powershell -ExecutionPolicy Bypass -File engine.ps1 scan
    powershell -ExecutionPolicy Bypass -File engine.ps1 clean -Ids usertemp,crash
    powershell -ExecutionPolicy Bypass -File engine.ps1 -Help

## Build and test

    powershell -ExecutionPolicy Bypass -File build.ps1
    powershell -ExecutionPolicy Bypass -File engine.tests.ps1
    blood test

## Limits

- Personal tool, not production ready. Blood is pre-alpha and may break this on update.
- Deleted files do not go to the Recycle Bin.
- Temp files changed in the last 24 hours are kept. Files in use are skipped.
- It does not clean the registry, disable Defender, updates or services, or remove apps.
- Running as administrator runs `engine.ps1` with full rights, so keep this folder private.
- "High performance power plan" changes a setting. Switch back in Settings, Power.
