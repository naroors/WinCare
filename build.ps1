# Builds wincare.exe and marks it as a window app so no console opens behind it.
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$env:Path = "$env:LOCALAPPDATA\Programs\Blood\bin;C:\Program Files\LLVM\bin;$env:Path"
blood build wincare.main -o wincare.exe
if ($LASTEXITCODE -ne 0) { exit 1 }
$editbin = Get-Item "${env:ProgramFiles(x86)}\Microsoft Visual Studio\2022\BuildTools\VC\Tools\MSVC\*\bin\Hostx64\x64\editbin.exe" | Select-Object -Last 1
& $editbin.FullName /NOLOGO /SUBSYSTEM:WINDOWS wincare.exe
exit $LASTEXITCODE
