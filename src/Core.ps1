function New-DeviceInfo([string]$Id) {
    $vid = if ($Id -match 'VID_([0-9A-F]{4})&PID_([0-9A-F]{4})') { "$($Matches[1]):$($Matches[2])" } else { '' }
    [pscustomobject]@{ ID = $Id; Port = ''; Geraet = 'Unbekannt (siehe ID)'; Typ = ''; VidPid = $vid; Status = 'Unbekannt' }
}

function Write-UsbEvent([string]$Action, $Device, [datetime]$Time, [string]$Source) {
    $entry = New-Object UsbReport.LogEntry
    $entry.Time = $Time; $entry.Action = $Action; $entry.Source = $Source
    $entry.Port = $Device.Port; $entry.Name = $Device.Geraet; $entry.Type = $Device.Typ
    $entry.VidPid = $Device.VidPid; $entry.Id = $Device.ID
    $script:journal.Enqueue($entry)
    $item = New-Object Windows.Forms.ListViewItem($Time.ToString('yyyy-MM-dd HH:mm:ss.fff'))
    [void]$item.SubItems.AddRange([string[]]@($Action, $Source, $Device.Port, $Device.Geraet, $Device.VidPid, $Device.ID))
    $item.Tag = $Device.ID
    if ($Action -like 'Neu verbunden*') { $item.BackColor = Get-UsbColor $script:flaps[$Device.ID] }
    [void]$script:lvLog.Items.Insert(0, $item)
    while ($script:lvLog.Items.Count -gt 500) { $script:lvLog.Items.RemoveAt(500) }
}

function Get-UsbColor([int]$Count) {
    if ($Count -ge 3) { [Drawing.Color]::Salmon } else { [Drawing.Color]::Orange }
}

function Receive-UsbEvent($Event) {
    $id = $Event.Id
    $script:revision++
    $script:eventRevision[$id] = $script:revision
    $script:lastSeen[$id] = $Event.Time
    $dev = $script:known[$id]
    if (-not $dev) { $dev = New-DeviceInfo $id; $script:known[$id] = $dev }
    if ($Event.Arrived) {
        $script:devices[$id] = $dev
        Write-UsbEvent 'Angemeldet' $dev $Event.Time 'Windows'
        if ($script:removed.ContainsKey($id)) {
            $seconds = ($Event.Stamp - $script:removed[$id]) / [double][Diagnostics.Stopwatch]::Frequency
            $script:removed.Remove($id)
            if ($seconds -ge 0 -and $seconds -lt $ReconnectSeconds) {
                $script:flaps[$id] = 1 + [int]$script:flaps[$id]
                Write-UsbEvent ('Neu verbunden ({0:N3} s)' -f $seconds) $dev $Event.Time 'Windows'
                if (-not $SmokeTest) { $script:tray.ShowBalloonTip(3000, 'USB-Aussetzer', "$($dev.Geraet) ($($dev.Port))", 'Warning') }
            }
        }
    } else {
        $script:removed[$id] = $Event.Stamp
        $script:devices.Remove($id)
        Write-UsbEvent 'Abgemeldet' $dev $Event.Time 'Windows'
    }
    $script:dirty = $true
    $script:nextScan = [datetime]::MinValue
}

function Apply-UsbSnapshot($Result, [long]$ScanRevision) {
    if (-not $Result.Success) { $script:scanError = $Result.Error; return }
    $script:scanError = $null
    $now = @{}
    foreach ($dev in $Result.Devices) { $now[$dev.ID] = $dev }
    foreach ($id in @($now.Keys)) {
        # Spätere Windows-Meldungen haben Vorrang vor einem älteren Snapshot.
        if ([long]$script:eventRevision[$id] -gt $ScanRevision) { continue }
        $dev = $now[$id]
        if (-not $script:devices.ContainsKey($id)) {
            $action = if ($script:first) { 'Vorhanden' } else { 'Angemeldet' }
            Write-UsbEvent $action $dev $Result.Time 'Bestandsabgleich'
        }
        $script:devices[$id] = $dev; $script:known[$id] = $dev; $script:lastSeen[$id] = $Result.Time
        foreach ($item in $script:lvLog.Items) {
            if ($item.Tag -eq $id -and $item.SubItems[4].Text -eq 'Unbekannt (siehe ID)') {
                $item.SubItems[3].Text = $dev.Port; $item.SubItems[4].Text = $dev.Geraet
            }
        }
    }
    foreach ($id in @($script:devices.Keys)) {
        if (-not $now.ContainsKey($id) -and [long]$script:eventRevision[$id] -le $ScanRevision) {
            Write-UsbEvent 'Abgemeldet' $script:devices[$id] $Result.Time 'Bestandsabgleich'
            $script:devices.Remove($id)
        }
    }
    $script:first = $false; $script:dirty = $true; $script:successfulScans++
}

function Reset-UsbMarks {
    $script:flaps.Clear(); $script:removed.Clear(); $script:dirty = $true
    foreach ($item in $script:lvLog.Items) { $item.BackColor = [Drawing.Color]::White }
}

function Trim-UsbState {
    $stamp = [Diagnostics.Stopwatch]::GetTimestamp()
    foreach ($id in @($script:removed.Keys)) {
        if (($stamp - $script:removed[$id]) / [double][Diagnostics.Stopwatch]::Frequency -ge $ReconnectSeconds) {
            $script:removed.Remove($id)
        }
    }
    # Alle aktiven und bis zu 2048 inaktive Geräte samt Zählern behalten.
    $inactive = @($script:known.Keys | Where-Object { -not $script:devices.ContainsKey($_) } |
        Sort-Object { $script:lastSeen[$_] } -Descending)
    for ($i = 2048; $i -lt $inactive.Count; $i++) {
        $id = $inactive[$i]
        $script:known.Remove($id); $script:lastSeen.Remove($id); $script:flaps.Remove($id)
    }
    if (-not $script:scanHandle) { $script:eventRevision.Clear() }
}

function New-UsbList($Columns) {
    $list = New-Object Windows.Forms.ListView
    $list.View = 'Details'; $list.FullRowSelect = $true; $list.GridLines = $true; $list.Dock = 'Fill'
    foreach ($column in $Columns.GetEnumerator()) { [void]$list.Columns.Add($column.Key, $column.Value) }
    return ,$list
}

function Render-UsbDevices {
    $script:lvNow.BeginUpdate()
    try {
        $script:lvNow.Items.Clear()
        foreach ($dev in ($script:devices.Values | Sort-Object Port, Geraet)) {
            $item = New-Object Windows.Forms.ListViewItem([string]$dev.Port)
            [void]$item.SubItems.AddRange([string[]]@($dev.Geraet, $dev.Typ, $dev.VidPid, $dev.Status, [string][int]$script:flaps[$dev.ID], $dev.ID))
            if ($script:flaps[$dev.ID]) { $item.BackColor = Get-UsbColor $script:flaps[$dev.ID] }
            [void]$script:lvNow.Items.Add($item)
        }
    } finally { $script:lvNow.EndUpdate() }
    $script:dirty = $false
}

function Invoke-UsbTick {
    if ($script:watch) {
        while ($null -ne ($event = $script:watch.Next())) { Receive-UsbEvent $event }
        if ($script:watch.Error) { $script:watchError = $script:watch.Error }
    }
    if ($script:scanHandle -and $script:scanHandle.IsCompleted) {
        try {
            $results = @($script:scanner.EndInvoke($script:scanHandle))
            if ($results.Count -ne 1) { throw 'Ungültiges Ergebnis der Geräteabfrage.' }
            Apply-UsbSnapshot $results[0] $script:scanRevision
        } catch { $script:scanError = $_.Exception.Message }
        finally { $script:scanHandle = $null; $script:nextScan = [datetime]::Now.AddSeconds(2) }
    }
    Trim-UsbState
    if (-not $script:scanHandle -and [datetime]::Now -ge $script:nextScan) {
        $script:scanner.Commands.Clear()
        [void]$script:scanner.AddScript($scanSource)
        $script:scanRevision = $script:revision
        $script:scanHandle = $script:scanner.BeginInvoke()
    }
    if ($script:dirty) { Render-UsbDevices }
    $issues = @()
    if ($script:watchError) { $issues += "Windows-Ereignisse: $script:watchError" }
    if ($script:scanError) { $issues += "Geräteabfrage: $script:scanError" }
    if ($script:journal.Error) { $issues += "Protokoll: $($script:journal.Error)" }
    $pending = $script:journal.Pending
    $script:status.Text = if ($issues.Count) { ($issues -join ' | ') + " | Ungespeichert: $pending" } else {
        "Geräte: $($script:devices.Count) | Ungespeichert: $pending | Log: $LogDirectory"
    }
    $script:status.ToolTipText = $script:status.Text
    $script:status.ForeColor = if ($issues.Count) { [Drawing.Color]::DarkRed } else { [Drawing.Color]::Black }
    $tip = "USB-Report: $($script:devices.Count) Geräte; Puffer: $pending"
    $script:tray.Text = $tip.Substring(0, [Math]::Min(63, $tip.Length))
    if ($issues.Count -and -not $script:hadIssue -and -not $SmokeTest) {
        $script:tray.ShowBalloonTip(5000, 'USB-Report: Fehler', 'Details über Anzeigen in der Statuszeile. Die Überwachung läuft eingeschränkt weiter.', 'Error')
    }
    $script:hadIssue = $issues.Count -gt 0
    if ($SmokeTest) {
        if ($script:successfulScans -gt 0 -and $pending -eq 0) { [Windows.Forms.Application]::Exit() }
        elseif (([datetime]::Now - $script:started).TotalSeconds -gt 30) {
            $script:fatalError = "Smoke-Test: kein erfolgreicher Geräteabgleich/Logabschluss. Abfrage: $script:scanError | Ereignisse: $script:watchError | Puffer: $pending | Log: $($script:journal.Error)"
            [Windows.Forms.Application]::Exit()
        }
    }
}
