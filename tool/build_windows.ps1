# Builds the Windows version of FifthSheetTools and zips it.
# Flutter can only build Windows apps on Windows. Requirements on that PC:
#   - Flutter (stable), and Visual Studio 2022 with "Desktop development with C++"
#   - this project folder copied over (for example via a USB stick or a zip)
#
# Run from the project folder in PowerShell:
#   powershell -ExecutionPolicy Bypass -File tool\build_windows.ps1
$ErrorActionPreference = "Stop"
flutter pub get
flutter build windows --release
$out = "build\windows\x64\runner\Release"
New-Item -ItemType Directory -Force -Path dist | Out-Null
$zip = "dist\FifthSheetTools-windows-x64.zip"
if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path "$out\*" -DestinationPath $zip
Write-Host "Done: $zip (unzip anywhere and run FifthSheetTools.exe)"
