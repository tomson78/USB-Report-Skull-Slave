<img src="icon.png" width="96" alt="USB-Report Logo">

# USB-Report-Skull-Slave 1.2.0

Tray-Anwendung für Windows 10/11 mit Windows PowerShell 5.1 und .NET Framework 4.8.
Zeigt angemeldete USB-Geräte mit Port, Name, VID:PID, Status und Geräte-ID an.
Protokolliert USB-An- und Abmeldungen und markiert schnelle Wiederverbindungen.
Administratorrechte werden nicht benötigt.

## Starten

Die EXE unter **Releases** herunterladen, dauerhaft ablegen und starten.
Ein Linksklick auf das Tray-Symbol öffnet die Live-Ansicht.
Das Schließen des Fensters blendet es aus; **Beenden** im Tray-Menü beendet die Überwachung.
Das Programm startet zunächst im Infobereich, gegebenenfalls unter den ausgeblendeten Symbolen.

Alternativ den vollständigen Quellordner entpacken und starten:

```powershell
powershell.exe -NoProfile -STA -File .\USB-Report-Skull-Slave.ps1
```

Die PS1 benötigt den Unterordner `src`. Die gebaute EXE enthält diese Quellen und läuft einzeln.
Für heruntergeladene Quellen die Windows-Dateisperre nach eigener Prüfung aufheben, falls die lokale
Ausführungsrichtlinie den Start verhindert. Die EXE ist nicht digital signiert.

## Autostart

In PowerShell aus dem Programmordner:

```powershell
.\USB-Report-Skull-Slave.exe -Install
.\USB-Report-Skull-Slave.exe -Uninstall
```

Diese Befehle legen ausschließlich die Benutzer-Autostartverknüpfung an bzw. entfernen sie und beenden sich.
Eine bereits laufende Instanz kann dabei weiterlaufen. Die Anwendung wird bei der nächsten Anmeldung gestartet.
Nach Verschieben der EXE den Autostart erneut einrichten. Für PS1 dieselben Schalter mit `powershell.exe -STA -File` verwenden.

## Protokolle und Einstellungen

Standardordner: `%LOCALAPPDATA%\USB-Report-Skull-Slave\Logs`.
**Logordner öffnen** im Tray-Menü öffnet diesen Ordner.
Der bisherige Ordner `C:\temp\USB-Report-Skull-Slave` wird nicht verändert oder automatisch übernommen.

```powershell
.\USB-Report-Skull-Slave.exe -LogDirectory "D:\USB Logs" -RetentionDays 7 -ReconnectSeconds 5
```

`-RetentionDays`: 2 bis 3650 Kalendertage, Standard 2 (heute und gestern).
`-ReconnectSeconds`: 1 bis 60 Sekunden, Standard 5; die Wiederverbindung muss kürzer als dieser Wert sein.
Mit `-Install` werden diese Einstellungen in die Verknüpfung übernommen.

CSV-Dateien heißen `usb_JJJJ-MM-TT.csv`, verwenden UTF-8 mit BOM und Semikolon als Trennzeichen.
Spalten: `Zeit;Aktion;Quelle;Port;Geraet;Typ;VidPid;ID`.
Zeitstempel enthalten Millisekunden und den lokalen UTC-Offset.
Potenzielle Tabellenformeln in Textfeldern werden mit einem Apostroph entschärft.
Alte CSV-Dateien mit anderem Schema bitte in einem eigenen Ordner behalten.

- **Windows**: direkt empfangene Geräteereignisse, mit Empfangszeitpunkt.
- **Bestandsabgleich**: beim Start vorhandene Geräte oder später durch die Abfrage festgestellte Änderungen.
  Deren Zeitstempel bezeichnet den Abgleich, nicht den genauen Anschlusszeitpunkt.
- **Neu verbunden**: zusätzliche Diagnosezeile nach einer nativen Ab-/Anmeldung derselben ID unterhalb des Grenzwerts.

Die Ansicht zeigt höchstens 500 Ereignisse. CSV-Dateien enthalten auch die älteren Ereignisse des Aufbewahrungszeitraums.
Kurze Ereignisse unbekannter Geräte werden mit ihrer ID und einem Platzhalternamen gespeichert.
Ein später bekannter Name wird in der sichtbaren Historie ergänzt; bereits geschriebene CSV-Zeilen bleiben unverändert.
Geräte-IDs können Seriennummern enthalten. Es werden keine USB-Dateiinhalte gelesen und keine Daten ins Netzwerk gesendet.

## Fehler und Zähler

Geräteabfragen und Dateizugriffe laufen im Hintergrund. Fehler erscheinen in der Statuszeile und beim ersten
Übergang in einen Fehlerzustand als Tray-Hinweis. Bei fehlgeschlagener nativer Registrierung arbeitet der
Bestandsabgleich weiter; eine genaue Kurzzeiterkennung steht dann nicht zur Verfügung.

Bei einer gesperrten CSV bleiben Ereignisse im Arbeitsspeicher und werden erneut geschrieben.
Beim regulären Beenden versucht der Writer, noch offene Ereignisse zu speichern; eine weiterhin gesperrte
Tagesdatei führt zu einer separaten `usb_recovery_*.csv`. Diese Dateien werden nicht automatisch gelöscht.
Ist auch der Ordner nicht beschreibbar, erscheint eine Fehlermeldung. Bei Prozessabbruch, Stromausfall oder
einem länger blockierten Dateisystem können noch nicht gespeicherte Ereignisse verloren gehen.
Der Puffer wächst bei längerer Schreibstörung mit der Anzahl der Ereignisse; den Fehler zeitnah beheben.

Reconnect-Zähler gelten seit Programmstart oder **Markierungen zurücksetzen**.
Ein bis zwei schnelle Wiederverbindungen markieren orange, ab drei lachsfarben.
Das ist kein gleitendes Zeitfenster. Bis zu 2048 inaktive Geräte werden gemerkt; die ältesten werden danach verworfen.
Zurücksetzen entfernt auch offene Abmeldezeitpunkte.

## Grenzen

Überwacht die USB-Geräteschnittstelle `GUID_DEVINTERFACE_USB_DEVICE`.
Root-Hubs und zusammengesetzte Teilfunktionen (`&MI_XX`) werden ausgefiltert.
Die Anzeige ist keine vollständige Porttopologie und zeigt keine leeren physischen Anschlüsse.
Portbezeichnungen hängen von den durch Windows und Treiber gelieferten Eigenschaften ab.
Geräte mit geänderter ID werden nicht als dasselbe Gerät erkannt.
Reine Übertragungs-, Strom- oder Treiberfehler ohne USB-Abmeldung bleiben möglicherweise unsichtbar.
Der Empfangszeitpunkt hängt von der Zustellung durch Windows ab; eine garantierte elektrische Aussetzererkennung gibt es nicht.

## Selbst bauen und testen

Alle Befehle in **Windows PowerShell 5.1**, nicht in PowerShell 7 ausführen.
Build-Abhängigkeit einmalig installieren (der Build installiert keine Module automatisch):

```powershell
Install-Module ps2exe -RequiredVersion 1.0.13 -Scope CurrentUser
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tests\Test.ps1
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tests\Test.ps1 -Integration
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\build.ps1 -Version 1.2.0
```

Die festgelegte Compiler-Version dient nachvollziehbaren Builds, nicht byteidentischen Artefakten.
Standardtests verwenden synthetische Ereignisse und temporäre CSV-Dateien unter `TestResults`.
Sie prüfen zusätzlich die native Registrierung. Der Integrationstest liest den realen USB-Bestand und startet
die Anwendung ohne sichtbares Fenster, mit eigenem Mutex und eigenem Logordner. Er ändert keinen Autostart.
Ein physischer Abzieh-/Anstecktest ist zusätzlich sinnvoll.

Ergebnis: `dist\USB-Report-Skull-Slave.exe` und `dist\SHA256SUMS.txt`.
`build.ps1` führt vor dem Kompilieren die Standardtests aus; `-SkipTests` überspringt sie ausdrücklich.
Die Quellen aus `src` werden in `.build\Embedded.ps1` zusammengeführt und von PS2EXE eingebettet.

## GitHub-Release

Die Änderungen zuerst in dein bestehendes Repository übernehmen und prüfen, dann committen und einen neuen Tag pushen:

```powershell
git add .
git commit -m "Improve USB event reliability and logging"
git tag v1.2.0
git push origin HEAD
git push origin v1.2.0
```

Der Release-Workflow testet und baut die EXE und lädt EXE sowie SHA-256-Prüfsumme zum Release hoch.
Der Tests-Workflow prüft Branch-Pushes und Pull Requests. Versions-Tags müssen numerisch sein, etwa `v1.2.0`.
Ist der Tag bereits vergeben, eine neue Version wählen. Ein lokal erstelltes Paket veröffentlicht sich nicht selbst.

API-Hintergrund: [Gerätebenachrichtigungen](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-registerdevicenotificationw),
[Gerätepfad und Codierung](https://learn.microsoft.com/en-us/windows/win32/api/dbt/ns-dbt-dev_broadcast_deviceinterface_w),
[Win32_PnPEntity](https://learn.microsoft.com/en-us/windows/win32/cimwin32prov/win32-pnpentity),
[PS2EXE](https://github.com/MScholtes/PS2EXE).
