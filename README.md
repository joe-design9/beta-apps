# Beta Radar 🧪

Eigenständige native iPhone-App für öffentliche TestFlight-Einladungen. Unabhängig von Apple und Playtest Vault. Kein Konto in Beta Radar nötig.

- **Beim ersten Start:** Interessen aus 15 Themen auswählen oder direkt alle Betas ansehen.
- **Für dich:** nach Treffern mit deinen Interessen sortierte Empfehlungen.
- **Entdecken:** alle Einladungen mit Themenfiltern und Suche.
- **App-Details:** Offizielle App-Icons und öffentliche Beschreibungen, soweit verfügbar.
- **Was ist neu?:** [Offizielle Versionshinweise](CHANGELOG.md) erscheinen beim ersten Start pro Version.
- **Merkliste:** lokal gespeicherte Favoriten.
- **Join:** öffnet die offizielle Apple-Einladung für TestFlight. Apple entscheidet über verfügbare Plätze und Berechtigung. Der Katalog ist offline verfügbar; die Platzanzeige prüft sichtbare Einladungen bei Apple, speichert das Ergebnis kurz und lässt sich in den Details neu abfragen.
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

`python3 scripts/catalog.py --append-curated` prüft die kuratierte Liste erneut bei Apple und ergänzt passende öffentliche iPhone-Einladungen. Vorhandene Datensätze bleiben unverändert. „KI-Agenten“ ist ein eigener Filter; die neuen Agenten erscheinen zusätzlich unter „KI & Assistenten“. Der Platzstatus wird weiterhin live bei Apple geprüft.
