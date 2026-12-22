# Änderungen

## 1.2.0

- Direkte Protokollierung aller berücksichtigten nativen An-/Abmeldungen, auch für kurzzeitig unbekannte Geräte.
- Ereigniszeit mit Millisekunden und Zeitzonenoffset; monotone Zeitmessung für Reconnects.
- Geräteabfrage in eigenem Runspace; CSV-Writer in eigenem Thread mit Wiederholversuch und Rettungsdatei beim Beenden.
- Sichtbare Fehlerzustände und eindeutige Unterscheidung zwischen Windows-Ereignissen und Bestandsabgleich.
- Aktualisierung von Status, Name und Port; Filter auf tatsächlich vorhandene Geräte.
- Schutz vor veralteten Abfrageergebnissen nach neueren Windows-Meldungen.
- Geprüfte native Registrierung, begrenztes Auslesen von Gerätepfaden und explizite Unicode-API mit fenstergerechter Decodierung.
- Standardlogs unter LocalAppData; konfigurierbare Aufbewahrung und Reconnect-Schwelle.
- Autostart einrichten/entfernen als eigenständige Aktion, ohne ExecutionPolicy-Bypass im Autostart.
- Vollständiges Zurücksetzen der Markierungen und offenen Reconnect-Zeitpunkte; begrenzter inaktiver Gerätecache.
- CSV-Formelpräfixe entschärft; Fehler bei abweichendem CSV-Schema statt unpassender Spalten.
- Ressourcenfreigabe in finally; Regressionstests, Integrationstest, Build-Prüfungen, Release-Prüfsumme und CI-Testworkflow.

### Migration

Die bisherige Logablage unter `C:\temp` bleibt erhalten. Neue Logs verwenden standardmäßig
`%LOCALAPPDATA%\USB-Report-Skull-Slave\Logs`. Wegen der zusätzlichen Spalte `Quelle` alte und neue CSVs
in getrennten Ordnern aufbewahren. Einen bestehenden Autostart nach Ablage der neuen EXE erneut mit `-Install` einrichten.
