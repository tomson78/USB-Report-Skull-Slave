# Validierung für Version 1.2.0

Lokal am 22.12.2026 unter Windows mit Windows PowerShell 5.1 und PS2EXE 1.0.13 geprüft.

- 37 Standardprüfungen erfolgreich: PowerShell-Syntax, C#-Kompilierung, native Registrierung,
  Gerätepfade, ANSI-/Unicode-Puffer, CSV-Sperre mit Nachschreiben, CSV-Roundtrip,
  Millisekunden/Zeitzone, CSV-Formelpräfixe, Rettungsdatei beim Beenden, Aufbewahrung,
  kurze unbekannte Geräteereignisse, Reconnects, Ereigniszeit, Namenergänzung, Statusaktualisierung,
  Snapshot-Rennen, Fehler ohne falsche Abmeldung, Reset und Cachegrenze.
- 39 Prüfungen inklusive Integrationstest erfolgreich: vollständiger PS1-Anwendungsstart,
  reale CIM-/PnP-Abfrage und automatisches Beenden mit getrenntem Logordner.
- EXE erfolgreich gebaut; eingebettete PowerShell-Quelle vor Kompilierung geparst.
- Einzel-EXE in separatem Verzeichnis ohne `src` gestartet, mit Leerzeichen in Programm- und Logpfad.
  Reale USB-Daten wurden geschrieben; automatisches Beenden und Versionsinformation 1.2.0 geprüft.

Die eingeschränkte Testumgebung verhindert zunächst CIM-Zugriff. Der erfolgreiche Integrationstest
wurde deshalb mit normalem lokalen Gerätezugriff ausgeführt. Die Anwendung selbst benötigt keine Administratorrechte.

Nicht durchgeführt: physisches Abziehen/Anstecken, mehrtägiger Dauerbetrieb, Autostart nach echter
Windows-Anmeldung und Ausführung der Workflows auf GitHub. Automatische Tests ersetzen diese Prüfungen nicht.

Autostart wurde nicht verändert. Test-CSV-Dateien mit lokalen Geräte-IDs werden nicht mitgeliefert.
