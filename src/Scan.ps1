$ErrorActionPreference = 'Stop'
try {
    $rows = @(Get-CimInstance Win32_PnPEntity -Filter "PNPDeviceID LIKE 'USB%' AND Present = TRUE" |
        Where-Object { $_.PNPDeviceID -like 'USB\*' -and $_.PNPDeviceID -notmatch 'ROOT_HUB|&MI_[0-9A-F]{2}' } |
        ForEach-Object {
            $id = $_.PNPDeviceID.ToUpperInvariant()
            $p = @{}
            Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_LocationInfo','DEVPKEY_Device_BusReportedDeviceDesc' -ErrorAction SilentlyContinue |
                ForEach-Object { $p[$_.KeyName] = $_.Data }
            $port = [string]$p['DEVPKEY_Device_LocationInfo']
            if ($port -match 'Port_#0*(\d+)\.Hub_#0*(\d+)') { $port = "Hub $($Matches[2]) / Port $($Matches[1])" }
            $name = [string]$p['DEVPKEY_Device_BusReportedDeviceDesc']
            if (-not $name) { $name = $_.Name }
            $vid = if ($id -match 'VID_([0-9A-F]{4})&PID_([0-9A-F]{4})') { "$($Matches[1]):$($Matches[2])" } else { '' }
            [pscustomobject]@{ ID = $id; Port = $port; Geraet = [string]$name; Typ = [string]$_.Name; VidPid = $vid; Status = [string]$_.Status }
        })
    [pscustomobject]@{ Success = $true; Devices = $rows; Time = [DateTime]::Now; Error = $null }
} catch { [pscustomobject]@{ Success = $false; Devices = @(); Time = [DateTime]::Now; Error = $_.Exception.Message } }
