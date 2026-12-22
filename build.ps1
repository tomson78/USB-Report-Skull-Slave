#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidatePattern('^\d+\.\d+\.\d+(\.\d+)?$')][string]$Version = '1.2.0',
    [switch]$SkipTests
)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') { throw 'Build mit Windows PowerShell 5.1 ausführen.' }
$compilerVersion = '1.0.13'
if (-not $SkipTests) { & (Join-Path $PSScriptRoot 'tests\Test.ps1') }
$module = Get-Module -ListAvailable ps2exe | Where-Object { $_.Version -eq [version]$compilerVersion } | Select-Object -First 1
if (-not $module) {
    throw "PS2EXE $compilerVersion fehlt. Einmalig ausführen: Install-Module ps2exe -RequiredVersion $compilerVersion -Scope CurrentUser"
}
Import-Module $module.Path -Force
$dist = Join-Path $PSScriptRoot 'dist'
$buildDir = Join-Path $PSScriptRoot '.build'
[void](New-Item -ItemType Directory -Path $dist, $buildDir -Force)
$source = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'USB-Report-Skull-Slave.ps1') -Raw -Encoding UTF8
$native = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'src\Native.cs') -Raw -Encoding UTF8
$scan = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'src\Scan.ps1') -Raw -Encoding UTF8
$core = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'src\Core.ps1') -Raw -Encoding UTF8
$nativeLine = '$nativeSource = Get-Content -LiteralPath (Join-Path $PSScriptRoot ''src\Native.cs'') -Raw -Encoding UTF8'
$scanLine = '$scanSource = Get-Content -LiteralPath (Join-Path $PSScriptRoot ''src\Scan.ps1'') -Raw -Encoding UTF8'
$coreLine = '. (Join-Path $PSScriptRoot ''src\Core.ps1'')'
foreach ($line in @($nativeLine, $scanLine, $coreLine)) { if (-not $source.Contains($line)) { throw "Build-Marker fehlt: $line" } }
$source = $source.Replace($nativeLine, ('$nativeSource = @' + "'`r`n" + $native.TrimEnd() + "`r`n'@"))
$source = $source.Replace($scanLine, ('$scanSource = @' + "'`r`n" + $scan.TrimEnd() + "`r`n'@"))
$source = $source.Replace($coreLine, $core.TrimEnd())
$buildSource = Join-Path $buildDir 'Embedded.ps1'
Set-Content -LiteralPath $buildSource -Value $source -Encoding UTF8
$tokens = $null; $parseErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($buildSource, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
$exe = Join-Path $dist 'USB-Report-Skull-Slave.exe'
# Verhindert einen scheinbar erfolgreichen Build mit einem alten Artefakt.
if (Test-Path -LiteralPath $exe) { Remove-Item -LiteralPath $exe -Force }
Invoke-PS2EXE -inputFile $buildSource -outputFile $exe -iconFile (Join-Path $PSScriptRoot 'usb.ico') `
    -noConsole -STA -title 'USB-Report-Skull-Slave' -description 'USB-Geräteereignisse, Live-Ansicht und CSV-Protokoll' -version $Version
if (-not (Test-Path -LiteralPath $exe) -or (Get-Item -LiteralPath $exe).Length -eq 0) { throw 'Build fehlgeschlagen.' }
$hash = Get-FileHash -LiteralPath $exe -Algorithm SHA256
Set-Content -LiteralPath (Join-Path $dist 'SHA256SUMS.txt') -Value ($hash.Hash.ToLowerInvariant() + '  USB-Report-Skull-Slave.exe') -Encoding ASCII
Write-Host "Build erfolgreich: $exe"
