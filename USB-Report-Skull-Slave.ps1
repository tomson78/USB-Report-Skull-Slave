#requires -Version 5.1
# USB-Report-Skull-Slave 1.2.0; Windows PowerShell 5.1 / PS2EXE
[CmdletBinding()]
param(
    [switch]$Install,
    [switch]$Uninstall,
    [string]$LogDirectory = (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'USB-Report-Skull-Slave\Logs'),
    [ValidateRange(2, 3650)][int]$RetentionDays = 2,
    [ValidateRange(1, 60)][int]$ReconnectSeconds = 5,
    [switch]$SmokeTest
)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') { throw 'Bitte Windows PowerShell 5.1 verwenden (powershell.exe, nicht pwsh.exe).' }
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { throw 'Bitte mit powershell.exe -STA starten.' }
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# Diese drei Anweisungen ersetzt build.ps1 durch eingebettete Quellen für die Einzel-EXE.
$nativeSource = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'src\Native.cs') -Raw -Encoding UTF8
$scanSource = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'src\Scan.ps1') -Raw -Encoding UTF8
. (Join-Path $PSScriptRoot 'src\Core.ps1')

$script:mutex = $null; $script:watch = $null; $script:journal = $null
$script:scanner = $null; $script:runspace = $null; $script:scanHandle = $null
$script:timer = $null; $script:tray = $null; $script:form = $null; $script:menu = $null; $appIcon = $null
$ownsMutex = $false; $script:fatalError = $null
try {
    if ($Install -and $Uninstall) { throw '-Install und -Uninstall schließen sich aus.' }
    $LogDirectory = [IO.Path]::GetFullPath($LogDirectory)
    $scriptPath = $PSCommandPath
    $processPath = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $isExe = -not $scriptPath -and ([IO.Path]::GetFileName($processPath) -notin @('powershell.exe', 'powershell_ise.exe', 'pwsh.exe'))
    $linkPath = Join-Path ([Environment]::GetFolderPath('Startup')) 'USB-Report-Skull-Slave.lnk'
    if ($Uninstall) { if (Test-Path -LiteralPath $linkPath) { Remove-Item -LiteralPath $linkPath -Force }; return }
    if ($Install) {
        if (-not $isExe -and -not $scriptPath) { throw 'Autostart benötigt eine gespeicherte PS1-Datei oder die gebaute EXE.' }
        $shell = New-Object -ComObject WScript.Shell
        $link = $null
        try {
            $link = $shell.CreateShortcut($linkPath)
            $options = "-LogDirectory `"$LogDirectory`" -RetentionDays $RetentionDays -ReconnectSeconds $ReconnectSeconds"
            if ($isExe) { $link.TargetPath = $processPath; $link.Arguments = $options }
            else {
                $link.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
                $link.Arguments = "-NoProfile -STA -WindowStyle Hidden -File `"$scriptPath`" $options"
            }
            $link.WorkingDirectory = Split-Path -Parent $link.TargetPath
            $link.Description = 'USB-Geräte überwachen und protokollieren'
            $link.Save()
        } finally {
            if ($link) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($link) }
            [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell)
        }
        return
    }
    $created = $false
    $mutexName = if ($SmokeTest) { 'Local\USB-Report-Skull-Slave-Smoke-' + $PID } else { 'Local\USB-Report-Skull-Slave' }
    $script:mutex = New-Object Threading.Mutex($true, $mutexName, [ref]$created)
    if (-not $created) {
        [void][Windows.Forms.MessageBox]::Show('USB-Report läuft bereits. Öffne das vorhandene Symbol im Infobereich.', 'USB-Report')
        return
    }
    $ownsMutex = $true
    if (-not ('UsbReport.Watcher' -as [type])) { Add-Type -TypeDefinition $nativeSource -ReferencedAssemblies System.Windows.Forms }
    $script:journal = New-Object UsbReport.Journal($LogDirectory, $RetentionDays)
    $script:watchError = $null
    try { $script:watch = New-Object UsbReport.Watcher } catch { $script:watchError = $_.Exception.Message }
    $script:devices = @{}; $script:known = @{}; $script:removed = @{}; $script:flaps = @{}
    $script:lastSeen = @{}; $script:eventRevision = @{}; $script:revision = 0L
    $script:first = $true; $script:dirty = $true; $script:scanError = $null; $script:hadIssue = $false
    $script:successfulScans = 0; $script:started = [datetime]::Now; $script:nextScan = [datetime]::MinValue
    $script:runspace = [RunspaceFactory]::CreateRunspace()
    $script:runspace.ApartmentState = 'MTA'; $script:runspace.ThreadOptions = 'ReuseThread'; $script:runspace.Open()
    $script:scanner = [PowerShell]::Create(); $script:scanner.Runspace = $script:runspace

    $script:lvNow = New-UsbList ([ordered]@{ 'Port' = 120; 'Gerät' = 240; 'Typ' = 220; 'VID:PID' = 90; 'Status' = 80; 'Reconnects' = 80; 'ID' = 340 })
    $script:lvLog = New-UsbList ([ordered]@{ 'Zeit' = 160; 'Aktion' = 180; 'Quelle' = 120; 'Port' = 120; 'Gerät' = 240; 'VID:PID' = 90; 'ID' = 340 })
    $script:form = New-Object Windows.Forms.Form
    $script:form.Text = 'USB-Report-Skull-Slave 1.2.0'; $script:form.Size = '1040,640'; $script:form.StartPosition = 'CenterScreen'
    $split = New-Object Windows.Forms.SplitContainer
    $split.Dock = 'Fill'; $split.Orientation = 'Horizontal'
    $split.Panel1.Controls.Add($script:lvNow); $split.Panel2.Controls.Add($script:lvLog)
    $statusStrip = New-Object Windows.Forms.StatusStrip
    $script:status = New-Object Windows.Forms.ToolStripStatusLabel
    $script:status.Spring = $true; $script:status.TextAlign = 'MiddleLeft'
    [void]$statusStrip.Items.Add($script:status)
    $script:form.Controls.Add($split); $script:form.Controls.Add($statusStrip); $split.SplitterDistance = 270
    $script:form.add_FormClosing({ if ($_.CloseReason -eq 'UserClosing') { $_.Cancel = $true; $script:form.Hide() } })
    $script:tray = New-Object Windows.Forms.NotifyIcon
    if ($isExe) { $appIcon = [Drawing.Icon]::ExtractAssociatedIcon($processPath) }
    elseif (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'usb.ico')) { $appIcon = New-Object Drawing.Icon((Join-Path $PSScriptRoot 'usb.ico')) }
    $script:tray.Icon = if ($appIcon) { $appIcon } else { [Drawing.SystemIcons]::Information }
    $script:form.Icon = $script:tray.Icon
    $script:tray.Visible = -not $SmokeTest
    $show = { $script:form.Show(); $script:form.WindowState = 'Normal'; [void]$script:form.Activate() }
    $script:menu = New-Object Windows.Forms.ContextMenuStrip
    [void]$script:menu.Items.Add('Anzeigen', $null, $show)
    [void]$script:menu.Items.Add('Logordner öffnen', $null, { Start-Process explorer.exe -ArgumentList ('"' + $LogDirectory + '"') })
    [void]$script:menu.Items.Add('Markierungen zurücksetzen', $null, { Reset-UsbMarks })
    [void]$script:menu.Items.Add('Beenden', $null, { [Windows.Forms.Application]::Exit() })
    $script:tray.ContextMenuStrip = $script:menu
    $script:tray.add_MouseClick({ if ($_.Button -eq 'Left') { & $show } })
    $script:timer = New-Object Windows.Forms.Timer
    $script:timer.Interval = 250
    $script:timer.add_Tick({
        try { Invoke-UsbTick } catch {
            $script:fatalError = $_.Exception.ToString()
            [Windows.Forms.Application]::Exit()
        }
    })
    $script:timer.Start()
    [Windows.Forms.Application]::Run()
    if ($SmokeTest -and $script:watchError) { $script:fatalError = 'Smoke-Test: ' + $script:watchError }
} catch { $script:fatalError = $_.Exception.ToString() }
finally {
    if ($script:timer) { $script:timer.Stop(); $script:timer.Dispose() }
    if ($script:tray) { $script:tray.Visible = $false; $script:tray.Dispose() }
    if ($script:watch) { $script:watch.Dispose() }
    if ($script:scanner) {
        try { $script:scanner.Stop() } catch { }
        $script:scanner.Dispose()
    }
    if ($script:runspace) { $script:runspace.Dispose() }
    if ($script:journal) {
        $finished = $script:journal.Stop(5000)
        if (-not $finished -or $script:journal.Pending -gt 0) {
            $script:fatalError = "Nicht alle Ereignisse konnten gespeichert werden. Ungespeichert: $($script:journal.Pending). $($script:journal.Error)"
        } elseif ($script:journal.Recovery -and -not $SmokeTest) {
            [void][Windows.Forms.MessageBox]::Show("Die Tagesdatei war gesperrt. Ereignisse wurden gesichert unter:`n$($script:journal.Recovery)", 'USB-Report: Rettungsdatei')
        }
        if ($finished) { $script:journal.Dispose() }
    }
    if ($script:form) { $script:form.Dispose() }
    if ($script:menu) { $script:menu.Dispose() }
    if ($appIcon) { $appIcon.Dispose() }
    if ($ownsMutex) { $script:mutex.ReleaseMutex() }
    if ($script:mutex) { $script:mutex.Dispose() }
}
if ($script:fatalError) {
    if ($SmokeTest) { throw $script:fatalError }
    [void][Windows.Forms.MessageBox]::Show($script:fatalError, 'USB-Report: Fehler', 'OK', 'Error')
}
