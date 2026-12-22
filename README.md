<img src="icon.png" width="96">

# USB-Report-Skull-Slave
Tray-App für Windows: zeigt belegte USB-Ports live an und protokolliert An- und Abmeldungen.

## Nutzung
1. `USB-Report-Skull-Slave.exe` unter **Releases** herunterladen und starten.
2. Autostart einrichten: `USB-Report-Skull-Slave.exe -Install` (vorher eine laufende Instanz beenden).

Logs: `C:\temp\USB-Report-Skull-Slave` (heute und gestern).

## Selbst bauen
`powershell -ExecutionPolicy Bypass -File .\build.ps1`
