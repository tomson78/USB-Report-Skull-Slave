# Git-Paket 1.2.0

Dieses Paket enthält den überarbeiteten Quellcode, Tests, GitHub-Workflows sowie eine lokal gebaute EXE unter `dist`.
Icon-Dateien wurden unverändert übernommen. Die Dateien in deinem ursprünglichen Downloadordner bleiben unverändert.

Der enthaltene Git-Verlauf wurde aus den bereitgestellten Dateien neu aufgebaut:

1. `baseline-provided`: unveränderter bereitgestellter Projektstand.
2. `v1.1.0`: erster lokal erstellter Überarbeitungsstand.
3. `v1.2.0`: korrigierte Versionsnummer einschließlich neu gebauter EXE.

Das ist kein Klon deines GitHub-Repositorys. Frühere GitHub-Commits und Remote-Einstellungen waren nicht Teil der gelieferten Dateien.
Der Branch heißt `main`, ein Remote ist nicht eingetragen. Der Commit-Autor `Codex <codex@local.invalid>` bezeichnet die lokale Paketbearbeitung.

## In dein bestehendes GitHub-Repository übernehmen

Empfohlen: die Projektdateien dieses Pakets in einen aktuellen Klon deines bestehenden Repositorys kopieren.
Den enthaltenen `.git`-Ordner dabei **nicht** kopieren. Dadurch bleibt deine bestehende Historie erhalten.
`dist` wird von Git ignoriert; Releases werden vom Workflow gebaut.

Alternativ die separat bereitgestellte Update-Patchdatei ausgehend vom bereitgestellten Originalstand anwenden:

```powershell
git apply --check "PFAD\USB-Report-Skull-Slave-v1.2.0-Update.patch"
git apply "PFAD\USB-Report-Skull-Slave-v1.2.0-Update.patch"
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tests\Test.ps1
git diff --stat
```

Wenn sich dein Repository inzwischen verändert hat, den Patch erst prüfen und Konflikte gezielt auflösen.
Danach die Commit-/Tag-/Push-Schritte aus der README ausführen. Kein Force-Push ist erforderlich.

## Paket prüfen

```powershell
git status
git log --oneline --decorate
git diff baseline-provided..v1.2.0 --stat
Get-FileHash .\dist\USB-Report-Skull-Slave.exe -Algorithm SHA256
```

Die zugehörige EXE-Prüfsumme steht in `dist\SHA256SUMS.txt`.
Die EXE ist nicht digital signiert. Es wurde nichts auf GitHub hochgeladen und kein Autostart eingerichtet.
