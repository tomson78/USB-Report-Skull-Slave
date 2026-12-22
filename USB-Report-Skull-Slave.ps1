# USB-Report-Skull-Slave: Tray-App, Live-Ansicht und Log (Windows PowerShell 5.1)
param([switch]$Install)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

$LogDir = 'C:\temp\USB-Report-Skull-Slave'
New-Item -ItemType Directory -Path $LogDir -Force | Out-Null

# Als EXE ist $PSCommandPath leer
$exe = if (-not $PSCommandPath) { [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName }

if ($Install) {   # Autostart fuer den angemeldeten Benutzer
    $lnk = (New-Object -ComObject WScript.Shell).CreateShortcut("$([Environment]::GetFolderPath('Startup'))\USB-Report-Skull-Slave.lnk")
    $lnk.TargetPath = "$env:SystemRoot\System32\conhost.exe"
    $lnk.Arguments = "--headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    if ($exe) { $lnk.TargetPath = $exe; $lnk.Arguments = '' }
    $lnk.Save()
}

$created = $false
$mutex = New-Object Threading.Mutex($true, 'Local\USB-Report-Skull-Slave', [ref]$created)
if (-not $created) { return }

# Empfaengt Windows-Meldungen zu USB-Geraeten, auch sehr kurze Aussetzer
Add-Type -ReferencedAssemblies System.Windows.Forms -TypeDefinition @"
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Windows.Forms;
public class UsbWatch : NativeWindow {
    [StructLayout(LayoutKind.Sequential)] struct Filter { public int size, type, reserved; public Guid guid; public short name; }
    [DllImport("user32.dll")] static extern IntPtr RegisterDeviceNotification(IntPtr h, ref Filter f, int flags);
    public readonly Queue<object[]> Events = new Queue<object[]>();
    public UsbWatch() {
        CreateHandle(new CreateParams());
        Filter f = new Filter(); f.size = Marshal.SizeOf(f); f.type = 5;
        f.guid = new Guid("A5DCBF10-6530-11D2-901F-00C04FB951ED");
        RegisterDeviceNotification(Handle, ref f, 0);
    }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x219 && m.LParam != IntPtr.Zero) {
            int code = m.WParam.ToInt32();
            if ((code == 0x8000 || code == 0x8004) && Marshal.ReadInt32(m.LParam, 4) == 5) {
                string path = Marshal.PtrToStringUni(new IntPtr(m.LParam.ToInt64() + 28));
                string id = path.Substring(4, path.LastIndexOf('#') - 4).Replace('#', '\\');
                Events.Enqueue(new object[] { code == 0x8000, id, DateTime.Now });
            }
        }
        base.WndProc(ref m);
    }
}
"@
$watch = New-Object UsbWatch
$script:known = @{}      # alle je gesehenen Geraete
$script:removed = @{}    # Zeitpunkt der letzten Abmeldung
$script:flaps = @{}      # Anzahl schneller Neuverbindungen
$script:dirty = $false
$script:ticks = 0

function Get-Color($count) { if ($count -ge 3) { [Drawing.Color]::Salmon } else { [Drawing.Color]::Orange } }

$script:devices = @{}
$script:first = $true
$script:day = $null

function Get-UsbDevices {
    $now = @{}
    $list = Get-CimInstance Win32_PnPEntity -Filter "PNPDeviceID LIKE 'USB%'" -ErrorAction Stop |
        Where-Object { $_.PNPDeviceID -like 'USB\*' -and $_.PNPDeviceID -notmatch 'ROOT_HUB|&MI_[0-9A-F]{2}' }
    foreach ($d in $list) {
        $id = $d.PNPDeviceID
        if ($script:devices.ContainsKey($id)) { $now[$id] = $script:devices[$id]; continue }
        $p = @{}
        Get-PnpDeviceProperty -InstanceId $id -KeyName DEVPKEY_Device_LocationInfo, DEVPKEY_Device_BusReportedDeviceDesc -ErrorAction SilentlyContinue |
            ForEach-Object { $p[$_.KeyName] = $_.Data }
        $port = $p['DEVPKEY_Device_LocationInfo']
        if ($port -match 'Port_#0*(\d+)\.Hub_#0*(\d+)') { $port = "Hub $($Matches[2]) / Port $($Matches[1])" }
        $name = $p['DEVPKEY_Device_BusReportedDeviceDesc']
        if (-not $name) { $name = $d.Name }
        $vid = if ($id -match 'VID_([0-9A-F]{4})&PID_([0-9A-F]{4})') { "$($Matches[1]):$($Matches[2])" } else { '' }
        $now[$id] = [pscustomobject]@{ Port = "$port"; Geraet = "$name"; Typ = "$($d.Name)"; VidPid = $vid; Status = "$($d.Status)"; ID = $id }
    }
    $now
}

function Write-Event($action, $dev) {
    $time = Get-Date
    $row = [pscustomobject]@{ Zeit = $time.ToString('yyyy-MM-dd HH:mm:ss'); Aktion = $action; Port = $dev.Port
        Geraet = $dev.Geraet; Typ = $dev.Typ; VidPid = $dev.VidPid; ID = $dev.ID }
    try { $row | Export-Csv "$LogDir\usb_$($time.ToString('yyyy-MM-dd')).csv" -Append -NoTypeInformation -Delimiter ';' -Encoding UTF8 }
    catch { }   # Datei z. B. in Excel gesperrt
    $item = New-Object Windows.Forms.ListViewItem($row.Zeit)
    $item.SubItems.AddRange([string[]]@($action, $dev.Port, $dev.Geraet, $dev.VidPid))
    if ($action -like 'Neu verbunden*') { $item.BackColor = Get-Color $script:flaps[$dev.ID] }
    [void]$lvLog.Items.Insert(0, $item)
    while ($lvLog.Items.Count -gt 500) { $lvLog.Items.RemoveAt(500) }
}

function Remove-OldLogs {   # behaelt heute und gestern
    $limit = (Get-Date).Date.AddDays(-1).ToString('yyyy-MM-dd')
    Get-ChildItem $LogDir -Filter 'usb_*.csv' |
        Where-Object { $_.BaseName.Substring(4) -lt $limit } | Remove-Item -Force -ErrorAction SilentlyContinue
}

function New-List($cols) {
    $lv = New-Object Windows.Forms.ListView
    $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.GridLines = $true; $lv.Dock = 'Fill'
    foreach ($c in $cols.GetEnumerator()) { [void]$lv.Columns.Add($c.Key, $c.Value) }
    $lv
}

$lvNow = New-List ([ordered]@{ 'Port' = 120; 'Gerät' = 260; 'Typ' = 260; 'VID:PID' = 80; 'Status' = 60; 'Reconnects' = 80 })
$lvLog = New-List ([ordered]@{ 'Zeit' = 130; 'Aktion' = 100; 'Port' = 120; 'Gerät' = 300; 'VID:PID' = 80 })

$form = New-Object Windows.Forms.Form
$form.Text = 'USB-Report-Skull-Slave'; $form.Size = '820,520'; $form.StartPosition = 'CenterScreen'
$split = New-Object Windows.Forms.SplitContainer
$split.Dock = 'Fill'; $split.Orientation = 'Horizontal'
$split.Panel1.Controls.Add($lvNow); $split.Panel2.Controls.Add($lvLog)
$form.Controls.Add($split)
$split.SplitterDistance = 240
$form.add_FormClosing({ if ($_.CloseReason -eq 'UserClosing') { $_.Cancel = $true; $form.Hide() } })

$tray = New-Object Windows.Forms.NotifyIcon
$tray.Icon = if ($exe) { [Drawing.Icon]::ExtractAssociatedIcon($exe) } else { [Drawing.SystemIcons]::Information }
$form.Icon = $tray.Icon
$tray.Visible = $true
$show = { $form.Show(); $form.WindowState = 'Normal'; $form.Activate() }
$menu = New-Object Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add('Anzeigen', $null, $show)
[void]$menu.Items.Add('Logordner öffnen', $null, { Start-Process explorer.exe $LogDir })
[void]$menu.Items.Add('Markierungen zurücksetzen', $null, { $script:flaps = @{}; $script:dirty = $true })
[void]$menu.Items.Add('Beenden', $null, { $timer.Stop(); $tray.Visible = $false; [Windows.Forms.Application]::Exit() })
$tray.ContextMenuStrip = $menu
$tray.add_MouseClick({ if ($_.Button -eq 'Left') { & $show } })

function Update-Usb {
    $today = (Get-Date).Date
    if ($script:day -ne $today) { Remove-OldLogs; $script:day = $today }
    try { $now = Get-UsbDevices } catch { return }
    $added = @($now.Keys | Where-Object { -not $script:devices.ContainsKey($_) })
    $gone = @($script:devices.Keys | Where-Object { -not $now.ContainsKey($_) })
    if (-not $script:first -and -not $added -and -not $gone -and -not $script:dirty) { return }
    $script:dirty = $false

    $msg = @()
    foreach ($id in $added) {
        $action = if ($script:first) { 'Vorhanden' } else { 'Angemeldet' }
        Write-Event $action $now[$id]
        $msg += "+ $($now[$id].Geraet) ($($now[$id].Port))"
    }
    foreach ($id in $gone) {
        Write-Event 'Abgemeldet' $script:devices[$id]
        $msg += "- $($script:devices[$id].Geraet) ($($script:devices[$id].Port))"
    }
    $script:devices = $now
    foreach ($id in $now.Keys) { $script:known[$id] = $now[$id] }

    $lvNow.Items.Clear()
    foreach ($d in ($now.Values | Sort-Object Port)) {
        $item = New-Object Windows.Forms.ListViewItem($d.Port)
        $item.SubItems.AddRange([string[]]@($d.Geraet, $d.Typ, $d.VidPid, $d.Status, "$($script:flaps[$d.ID])"))
        if ($script:flaps[$d.ID]) { $item.BackColor = Get-Color $script:flaps[$d.ID] }
        [void]$lvNow.Items.Add($item)
    }
    $tray.Text = "USB-Report-Skull-Slave: $($now.Count) Geräte"
    if (-not $script:first -and $msg) { $tray.ShowBalloonTip(3000, 'USB-Änderung', ($msg -join "`n"), 'Info') }
    $script:first = $false
}

function Invoke-Tick {
    $quick = @()
    $changed = $false
    while ($watch.Events.Count) {
        $arrived, $id, $time = $watch.Events.Dequeue()
        $changed = $true
        if (-not $arrived) { $script:removed[$id] = $time; continue }
        if ($script:removed[$id]) {
            $sec = ($time - $script:removed[$id]).TotalSeconds
            $script:removed.Remove($id)
            if ($sec -lt 5) {
                $script:flaps[$id] = 1 + $script:flaps[$id]
                $script:dirty = $true
                $quick += , @($id, $sec)
            }
        }
    }
    $script:ticks++
    if ($changed -or $script:dirty -or $script:ticks % 4 -eq 0) { Update-Usb }
    foreach ($q in $quick) {
        $dev = $script:known[$q[0]]
        if (-not $dev) { continue }
        Write-Event ('Neu verbunden ({0:N1} s)' -f $q[1]) $dev
        $tray.ShowBalloonTip(3000, 'USB-Aussetzer', "$($dev.Geraet) ($($dev.Port))", 'Warning')
    }
}

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 500
$timer.add_Tick({ Invoke-Tick })
Update-Usb
$timer.Start()
[Windows.Forms.Application]::Run()
$tray.Dispose(); $mutex.ReleaseMutex()
