# Baut dist\USB-Report-Skull-Slave.exe
param([string]$Version = '1.0.0')
if (-not (Get-Module -ListAvailable ps2exe)) { Install-Module ps2exe -RequiredVersion 1.0.15 -Scope CurrentUser -Force }
New-Item -ItemType Directory "$PSScriptRoot\dist" -Force | Out-Null
Invoke-PS2EXE -inputFile "$PSScriptRoot\USB-Report-Skull-Slave.ps1" -outputFile "$PSScriptRoot\dist\USB-Report-Skull-Slave.exe" `
    -iconFile "$PSScriptRoot\usb.ico" -noConsole -STA -title 'USB-Report-Skull-Slave' -version $Version
if (-not (Test-Path "$PSScriptRoot\dist\USB-Report-Skull-Slave.exe")) { throw 'Build fehlgeschlagen' }
