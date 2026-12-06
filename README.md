# Beta Radar 🧪

Eigenständige native iPhone-App für öffentliche TestFlight-Einladungen. Unabhängig von Apple und Playtest Vault. Kein Konto in Beta Radar nötig.

- **Beim ersten Start:** Interessen aus 16 Themen auswählen oder direkt alle Betas ansehen.
- **Für dich:** Empfehlungen nach deinen Interessen und bestätigten freien Plätzen. Jede Karte nennt die passenden Themen.
- **Entdecken:** Einladungen mit Themenfiltern und Suche. Ältere öffentliche Links ohne aktuelle Bestätigung lassen sich getrennt einblenden. Sie werden nicht empfohlen, solange der Tracker keine Bestätigung hat.
- **App-Details:** Offizielle App-Icons und öffentliche Beschreibungen, soweit verfügbar.
- **Was ist neu?:** [Offizielle Versionshinweise](CHANGELOG.md) erscheinen beim ersten Start pro Version.
- **Live:** bestätigte freie Plätze, zuletzt beobachtete Statuswechsel oder alle geprüften Einladungen.
- **Statusverlauf:** pro Beta die letzte bestätigte Prüfung und wann sie zuletzt offen, voll oder geschlossen gesehen wurde.
- **Merkliste:** lokal gespeicherte Favoriten.
- **Join:** öffnet die offizielle Apple-Einladung für TestFlight. Apple entscheidet über verfügbare Plätze und Berechtigung. Der Katalog ist offline verfügbar; die Platzanzeige verwendet den Tracker. In den Beta-Details kannst du direkt bei Apple neu prüfen.
- **Design:** echtes SwiftUI Liquid Glass, Dark Mode, eigenes Radar-Icon und drei originale Hintergrundbilder. iOS 26 oder neuer.

## Auf einem iPhone starten

1. RadarBeta.xcodeproj in **Xcode 26 oder neuer** öffnen.
2. Unter **Signing & Capabilities** dein Apple-Team auswählen. Falls nötig eine eigene, verfügbare Bundle-ID eintragen.
3. Das verbundene iPhone als Ziel auswählen und **Run** drücken.

Für eine verteilbare IPA in Xcode **Product → Archive** wählen und die passende signierte Distribution im Organizer nutzen (z. B. registrierte Geräte oder App Store Connect/TestFlight). Dafür werden Apple-Signierung und das passende Provisioning benötigt. Keine Zertifikate oder Schlüssel ins Repository legen.

## Unsigned IPA

`./scripts/build-ipa.sh` auf einem Mac mit Xcode ausführen. Ergebnis: `dist/BetaRadar-unsigned.ipa`. Oder dieses Projekt (einschließlich `.github`) in ein eigenes GitHub-Repository pushen. Der Workflow **Beta Radar IPA** baut auf macOS und legt die IPA als Actions-Artefakt ab. Eine **unsignierte** IPA ist nicht direkt auf einem normalen iPhone installierbar.

## Katalog

`python3 scripts/catalog.py` aktualisiert das mitgelieferte JSON. Der Import sammelt öffentliche iOS-Links aus der MIT-lizenzierten [Awesome Testflight App List](https://github.com/pluwen/awesome-testflight-link), und dem MIT-lizenzierten [testflighty](https://github.com/manhnh97/testflighty), prüft die Einladungsseiten direkt bei Apple und ordnet sie Themen zu. App-Icons werden vom Apple-CDN geladen; ohne Bild oder bei Netzwerkfehler zeigt die App ein Kategoriesymbol. Die Lizenz für die Datenquelle liegt als CATALOG-SOURCE-LICENSE.txt bei. Apple-Plätze und Geräteanforderungen können sich nach dem Check ändern. `python3 scripts/catalog.py --check` prüft das JSON ohne Internetzugriff.

## Smoke-Test auf iOS

Beim ersten Start zwei Themen auswählen, dann „Für dich“ prüfen. Unter „Entdecken“ eine App suchen, per Lesezeichen speichern und in der „Merkliste“ wiederfinden. „Join“ muss die passende Apple-Einladung öffnen; auf einem echten iPhone mit TestFlight prüfen. Anschließend App neu starten und prüfen, dass Themen und Merkliste erhalten bleiben.

### Spiele und KI-Agenten ergänzen

`python3 scripts/catalog.py --append-curated` prüft die kuratierte Liste erneut bei Apple und ergänzt passende öffentliche iPhone-Einladungen. Vorhandene Datensätze bleiben unverändert. „KI-Agenten“ ist ein eigener Filter; die neuen Agenten erscheinen zusätzlich unter „KI & Assistenten“. Diese Funktion verändert keine vorhandenen Einladungen.


## Live-Tracker

Der Workflow **TestFlight Live Tracker** prüft die öffentlichen TestFlight-Seiten ungefähr alle 30 Minuten, auch wenn die App geschlossen ist. GitHub kann die Ausführung verzögern. Er schreibt nur bestätigte Apple-Antworten in `tracker-data/status.json` und protokolliert je Einladung bis zu 24 beobachtete Übergänge. Bei Rate-Limits bricht der Abruf ab. Netzwerkfehler, abgelaufene Verbindungen und nicht erkennbare Seiten werden nie als „geschlossen“ gespeichert.

- Die App ruft den öffentlichen Statusstand im Vordergrund regelmäßig ab. Wenn eine Prüfung mehr als zwei Stunden zurückliegt, steht dort „Nicht aktuell bestätigt“. Der bisherige Verlauf bleibt sichtbar.
- Das Öffnen eines Beta-Details fragt den Status zusätzlich direkt bei Apple ab. Solange das Detail aktiv ist, wird etwa alle 90 Sekunden geprüft. Die letzten eigenen Beobachtungen bleiben lokal gespeichert.
- Uhrzeiten zeigen immer, **wann ein Status beobachtet wurde**, nicht wann er tatsächlich wechselte. Es gibt keine Daten aus der Zeit vor dem ersten Check. Kurze Öffnungen zwischen den Checks kann der Tracker verpassen.
- Die öffentliche Datei enthält nur Einladungscodes, beobachtete Status und Prüfuhrzeiten. Interessen und Merkliste bleiben auf dem Gerät.

Tests: `python3 -m unittest discover -s scripts -p 'test_track.py'`, `./scripts/test-history.sh` und `bash scripts/test-availability.sh`. Der Simulator-Smoke-Test erfasst zusätzlich Live-Tab und Verlauf.
