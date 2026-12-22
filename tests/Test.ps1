#requires -Version 5.1
[CmdletBinding()]
param([switch]$Integration)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') { throw 'Tests benötigen Windows PowerShell 5.1.' }
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { throw 'Tests mit -STA starten.' }
$root = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path $root ('TestResults\' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $testRoot -Force)
$script:passed = 0
function Assert($Condition, [string]$Message) {
    if (-not $Condition) { throw "FEHLER: $Message" }
    $script:passed++
}
function Wait-Until([scriptblock]$Condition) {
    $deadline = [datetime]::Now.AddSeconds(8)
    while (-not (& $Condition)) {
        if ([datetime]::Now -gt $deadline) { throw 'Zeitüberschreitung beim Warten auf CSV-Writer.' }
        Start-Sleep -Milliseconds 50
    }
}
function New-TestEntry([datetime]$Time = [datetime]::Now) {
    $entry = New-Object UsbReport.LogEntry
    $entry.Time = $Time; $entry.Action = 'Angemeldet'; $entry.Source = 'Windows'
    $entry.Name = 'Mäuse; "Test"'; $entry.Id = 'USB\VID_1234&PID_5678\TEST'
    return $entry
}
function Initialize-TestState {
    $script:devices = @{}; $script:known = @{}; $script:removed = @{}; $script:flaps = @{}
    $script:lastSeen = @{}; $script:eventRevision = @{}; $script:revision = 0L
    $script:first = $true; $script:successfulScans = 0; $script:scanHandle = $null
    $script:lvLog.Items.Clear()
}
function New-TestEvent([bool]$Arrived, [string]$Id, [double]$Seconds) {
    $event = New-Object UsbReport.DeviceEvent
    $event.Arrived = $Arrived; $event.Id = $Id
    $event.Time = [datetime]'2026-01-02T03:04:05.123'
    $event.Stamp = [long]($Seconds * [Diagnostics.Stopwatch]::Frequency)
    return $event
}

# Syntaxprüfung aller Quellen mit dem tatsächlichen Windows-PowerShell-Parser.
foreach ($file in (Get-ChildItem -LiteralPath $root -Filter '*.ps1' -Recurse | Where-Object { $_.FullName -notmatch '[\\/](\.build|TestResults|dist)[\\/]' })) {
    $tokens = $null; $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
    Assert ($errors.Count -eq 0) "Syntax: $($file.Name): $errors"
}
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
if (-not ('UsbReport.Watcher' -as [type])) {
    Add-Type -TypeDefinition (Get-Content -LiteralPath (Join-Path $root 'src\Native.cs') -Raw -Encoding UTF8) -ReferencedAssemblies System.Windows.Forms
}
. (Join-Path $root 'src\Core.ps1')
$SmokeTest = $true; $ReconnectSeconds = 5
$script:lvLog = New-UsbList ([ordered]@{ Zeit=160; Aktion=180; Quelle=120; Port=120; Geraet=240; VidPid=90; ID=340 })
$script:lvNow = New-UsbList ([ordered]@{ Port=120; Geraet=240; Typ=220; VidPid=90; Status=80; Reconnects=80; ID=340 })
$script:journal = $null
try {
    $path = '\\?\USB#VID_1234&PID_5678#SERIAL#{a5dcbf10-6530-11d2-901f-00c04fb951ed}'
    $id = 'USB\VID_1234&PID_5678\SERIAL'
    Assert ([UsbReport.Watcher]::ParseId($path) -eq $id) 'Gerätepfad in PnP-ID umwandeln'
    foreach ($bad in @('', 'kurz', '\\?\USB#X#Y#ungueltig', ($path -replace 'VID_1234&PID_5678', 'VID_1234&PID_5678&MI_00'), ($path -replace 'VID_1234&PID_5678', 'ROOT_HUB30'))) {
        Assert ($null -eq [UsbReport.Watcher]::ParseId($bad)) "Ungültiger/gefilterter Pfad: $bad"
    }
    foreach ($unicode in @($true, $false)) {
        $encoding = if ($unicode) { [Text.Encoding]::Unicode } else { [Text.Encoding]::Default }
        $bytes = $encoding.GetBytes($path + [char]0)
        $buffer = [Runtime.InteropServices.Marshal]::AllocHGlobal(28 + $bytes.Length)
        try {
            [Runtime.InteropServices.Marshal]::WriteInt32($buffer, 28 + $bytes.Length)
            [Runtime.InteropServices.Marshal]::WriteInt32($buffer, 4, 5)
            [Runtime.InteropServices.Marshal]::Copy($bytes, 0, [IntPtr]::Add($buffer, 28), $bytes.Length)
            Assert ([UsbReport.Watcher]::ReadPath($buffer, $unicode) -eq $path) "Begrenztes Lesen des Ereignispuffers (Unicode=$unicode)"
            [Runtime.InteropServices.Marshal]::WriteInt32($buffer, 8)
            Assert ($null -eq [UsbReport.Watcher]::ReadPath($buffer, $unicode)) 'Zu kurzer Puffer wird verworfen'
        } finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($buffer) }
    }
    $watch = New-Object UsbReport.Watcher
    try { Assert ($watch.Handle -ne [IntPtr]::Zero) 'Native Registrierung erfolgreich' } finally { $watch.Dispose() }

    # Gesperrte Datei: UI-unabhängiger Writer meldet Fehler, behält Zeile und holt nach.
    $dir = Join-Path $testRoot 'retry'
    $script:journal = New-Object UsbReport.Journal($dir, 2)
    $file = Join-Path $dir ('usb_' + (Get-Date -Format 'yyyy-MM-dd') + '.csv')
    $locked = [IO.File]::Open($file, [IO.FileMode]::Create, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    try {
        $script:journal.Enqueue((New-TestEntry))
        Wait-Until { $script:journal.Error }
        Assert ($script:journal.Pending -eq 1) 'Gesperrte CSV behält Ereignis im Puffer'
    } finally { $locked.Dispose() }
    Wait-Until { $script:journal.Pending -eq 0 }
    $rows = @(Import-Csv -LiteralPath $file -Delimiter ';' -Encoding UTF8)
    Assert ($rows.Count -eq 1 -and $rows[0].Geraet -eq 'Mäuse; "Test"') 'CSV-Roundtrip mit Umlauten, Semikolon und Anführungszeichen'
    Assert ($rows[0].Zeit -match '\.\d{3} [+-]\d{2}:\d{2}$') 'Millisekunden und Zeitzonenoffset'
    $entry = New-TestEntry; $entry.Name = '  =1+1'
    $script:journal.Enqueue($entry)
    Wait-Until { $script:journal.Pending -eq 0 }
    $rows = @(Import-Csv -LiteralPath $file -Delimiter ';' -Encoding UTF8)
    Assert ($rows[1].Geraet.StartsWith("'")) 'CSV-Formelpräfix entschärft'
    $script:journal.Dispose(); $script:journal = $null

    # Beim Beenden trotz weiterhin gesperrter Tagesdatei alle Zeilen sichern.
    $dir = Join-Path $testRoot 'recovery'
    $script:journal = New-Object UsbReport.Journal($dir, 2)
    $file = Join-Path $dir ('usb_' + (Get-Date -Format 'yyyy-MM-dd') + '.csv')
    $locked = [IO.File]::Open($file, [IO.FileMode]::Create, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    try {
        $script:journal.Enqueue((New-TestEntry))
        Assert ($script:journal.Stop(5000)) 'Writer beendet sich bei Dateisperre'
        Assert ($script:journal.Pending -eq 0 -and (Test-Path -LiteralPath $script:journal.Recovery)) 'Rettungsdatei enthält Puffer'
        Assert (@(Import-Csv -LiteralPath $script:journal.Recovery -Delimiter ';').Count -eq 1) 'Rettungsdatei vollständig lesbar'
    } finally { $locked.Dispose(); $script:journal.Dispose(); $script:journal = $null }

    # Exakte Aufbewahrungsregeln: nur gültige Tagesdateien, keine Recovery-/Fremddateien.
    $dir = Join-Path $testRoot 'retention'
    [void](New-Item -ItemType Directory -Path $dir)
    $old = Join-Path $dir ('usb_' + (Get-Date).AddDays(-2).ToString('yyyy-MM-dd') + '.csv')
    $yesterday = Join-Path $dir ('usb_' + (Get-Date).AddDays(-1).ToString('yyyy-MM-dd') + '.csv')
    foreach ($name in @($old, $yesterday, (Join-Path $dir 'usb_recovery_test.csv'), (Join-Path $dir 'usb_2025-99-99.csv'))) { Set-Content -LiteralPath $name -Value 'test' }
    $script:journal = New-Object UsbReport.Journal($dir, 2)
    Wait-Until { -not (Test-Path -LiteralPath $old) }
    Assert ((Test-Path -LiteralPath $yesterday) -and (Test-Path -LiteralPath (Join-Path $dir 'usb_recovery_test.csv')) -and (Test-Path -LiteralPath (Join-Path $dir 'usb_2025-99-99.csv'))) 'Gestern, Recovery und ungültige Datumsnamen bleiben erhalten'
    $script:journal.Dispose(); $script:journal = $null

    $script:journal = New-Object UsbReport.Journal((Join-Path $testRoot 'events'), 2)
    Initialize-TestState
    Receive-UsbEvent (New-TestEvent $true $id 10)
    Receive-UsbEvent (New-TestEvent $false $id 11)
    Assert ($script:lvLog.Items.Count -eq 2 -and $script:devices.Count -eq 0) 'Kurzer unbekannter Anschluss wird vollständig protokolliert'
    Receive-UsbEvent (New-TestEvent $true $id 12)
    Assert ($script:flaps[$id] -eq 1 -and $script:lvLog.Items.Count -eq 4) 'Kurzer Reconnect auch ohne bekannten Gerätenamen'
    Assert ($script:lvLog.Items[0].Text -eq '2026-01-02 03:04:05.123') 'Original-Ereigniszeit bleibt erhalten'
    $dev = New-DeviceInfo $id; $dev.Geraet = 'Testgerät'; $dev.Status = 'OK'; $dev.Port = 'Hub 1 / Port 2'
    $snapshot = [pscustomobject]@{ Success=$true; Devices=@($dev); Time=[datetime]::Now; Error=$null }
    Apply-UsbSnapshot $snapshot $script:revision
    Assert ($script:lvLog.Items.Count -eq 4) 'Bestandsabgleich dupliziert keine native Anmeldung'
    Assert ($script:lvLog.Items[0].SubItems[4].Text -eq 'Testgerät') 'Gerätename in Live-Historie nachgetragen'
    $dev2 = New-DeviceInfo $id; $dev2.Status = 'Error'; $dev2.Port = 'Hub 2 / Port 3'
    $snapshot.Devices = @($dev2)
    Apply-UsbSnapshot $snapshot $script:revision
    Render-UsbDevices
    Assert ($script:devices[$id].Status -eq 'Error' -and $script:lvNow.Items[0].SubItems[4].Text -eq 'Error') 'Status und Port werden ohne Bestandsänderung aktualisiert'
    $scanRevision = $script:revision
    Receive-UsbEvent (New-TestEvent $false $id 13)
    Apply-UsbSnapshot $snapshot $scanRevision
    Assert (-not $script:devices.ContainsKey($id)) 'Älterer Snapshot reaktiviert kein entferntes Gerät'
    $snapshot.Devices = @()
    $scanRevision = $script:revision
    Receive-UsbEvent (New-TestEvent $true $id 14)
    Apply-UsbSnapshot $snapshot $scanRevision
    Assert ($script:devices.ContainsKey($id)) 'Älterer Snapshot entfernt kein neu angemeldetes Gerät'
    $count = $script:lvLog.Items.Count
    Apply-UsbSnapshot ([pscustomobject]@{ Success=$false; Error='CIM nicht verfügbar' }) $script:revision
    Assert ($script:devices.ContainsKey($id) -and $script:lvLog.Items.Count -eq $count -and $script:scanError) 'Abfragefehler erzeugt keine falschen Abmeldungen'
    Receive-UsbEvent (New-TestEvent $false $id 15)
    Reset-UsbMarks
    Receive-UsbEvent (New-TestEvent $true $id 16)
    Assert ($script:flaps.Count -eq 0 -and $script:removed.Count -eq 0) 'Zurücksetzen entfernt auch offene Reconnect-Zeitpunkte'
    Receive-UsbEvent (New-TestEvent $false $id 20)
    Receive-UsbEvent (New-TestEvent $true $id 25)
    Assert ($script:flaps.Count -eq 0) 'Exakt fünf Sekunden zählen nicht als schneller Reconnect'
    for ($i = 0; $i -lt 2060; $i++) {
        $key = 'USB\TEST\' + $i
        $script:known[$key] = New-DeviceInfo $key; $script:lastSeen[$key] = [datetime]::Now.AddSeconds(-$i)
    }
    Trim-UsbState
    Assert ($script:known.Count -eq 2049 -and $script:known.ContainsKey($id)) 'Inaktiver Cache begrenzt, aktives Gerät bleibt erhalten'
    Assert ($script:journal.Stop(5000) -and $script:journal.Pending -eq 0) 'Alle synthetischen Ereignisse gespeichert'
} finally {
    if ($script:journal) { $script:journal.Dispose() }
    $script:lvLog.Dispose(); $script:lvNow.Dispose()
}
if ($Integration) {
    # Keine Autostartänderung; eigener Mutex und eigenes Test-Logverzeichnis.
    $application = Join-Path $root 'USB-Report-Skull-Slave.ps1'
    $logs = Join-Path $testRoot 'smoke'
    $stdout = Join-Path $testRoot 'smoke.stdout.txt'; $stderr = Join-Path $testRoot 'smoke.stderr.txt'
    $arguments = '-NoProfile -STA -ExecutionPolicy Bypass -File "' + $application + '" -SmokeTest -LogDirectory "' + $logs + '"'
    $process = Start-Process powershell.exe -ArgumentList $arguments -WindowStyle Hidden -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    $null = $process.Handle
    if (-not $process.WaitForExit(45000)) { $process.Kill(); throw 'Smoke-Test hängt.' }
    Assert ($process.ExitCode -eq 0) ('Anwendungsstart und Ende, ExitCode=' + $process.ExitCode + ': ' + (Get-Content -LiteralPath $stderr -Raw))
    Assert (Test-Path -LiteralPath $logs -PathType Container) 'Reale Geräteabfrage und Loginitialisierung abgeschlossen (auch ohne USB-Geräte)'
}
Write-Host "OK: $script:passed Prüfungen erfolgreich. Testdateien: $testRoot"
