<p align="center">
  <img src="../Assets/AppIcon.png" width="128" alt="Leaf-App-Symbol">
</p>

<h1 align="center">Leaf</h1>

<p align="center">
  Ein natives Mac-Wartungsprogramm im Blätter-Design.
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.zh-Hant.md">繁體中文</a> ·
  <a href="README.fr.md">Français</a> ·
  <a href="README.ja.md">日本語</a> ·
  <a href="README.ko.md">한국어</a>
</p>

<p align="center">
  macOS 14+ · SwiftUI
</p>

<p align="center">
  <a href="https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg">
    <img src="https://img.shields.io/badge/Download-Leaf%20v0.1.5%20(.dmg)-2e6f40?style=for-the-badge&logo=apple&logoColor=white" alt="Leaf DMG herunterladen">
  </a>
  <a href="https://github.com/Hisn00w/Leaf/releases/latest">
    <img src="https://img.shields.io/github/v/release/Hisn00w/Leaf?style=for-the-badge&color=5a7d5c" alt="Aktuelle Version">
  </a>
</p>

---

Leaf ist ein natives macOS-Dienstprogramm zum Bereinigen von Caches, Prüfen installierter Software, Ausführen von Wartungsaufgaben, Darstellen der Speicherbelegung und Beobachten des Systemstatus in Echtzeit. Die Oberfläche folgt standardmäßig der Systemsprache und lässt sich in den Einstellungen wechseln.

## Download

- **Direktdownload**: [Leaf.dmg](https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg) (macOS 14+)
- **Alle Releases**: [GitHub Releases](https://github.com/Hisn00w/Leaf/releases/latest)
- **Aktuelle Version**: v0.1.5 (Build 1005.1).

Öffne das DMG und ziehe Leaf.app in den Ordner Programme.

Installierte Versionen können unter **Einstellungen → Über Leaf → Nach Updates suchen** aktualisiert werden.

### Installation über das Terminal

Für eine Erstinstallation diesen Befehl ausführen:

```sh
curl -fsSL https://github.com/Hisn00w/Leaf/releases/latest/download/install-leaf.sh | bash
```

Das Installationsskript stoppt, wenn Leaf bereits installiert ist oder läuft. Vorhandene Installationen lassen sich in der App aktualisieren.

## Funktionen

| Bereich | Funktion |
| --- | --- |
| **Bereinigen** | Scannt App-, Browser-, Entwickler- und Protokoll-Caches. Einträge prüfen, belegte Dateien überspringen, Pfade ausschließen und freigegebene Objekte in den Papierkorb legen. Die KI-Pflege liegt hier als eigener Scan für Claude-Dateisitzungen und zugehörige Reste. |
| **Software** | Listet installierte Apps mit Paket- und Datengröße, sucht und sortiert und führt geprüfte Sammelaktionen in den Papierkorb aus. Prüft Homebrew-Formula- und Cask-Updates (mit Versionsignorierung) sowie Sparkle-Feeds. Ein Link zu App-Store-Updates installiert nichts. |
| **Optimieren** | Vier Wartungsadapter: Quick-Look-Dienste und Miniaturen, ungültige Einstellungen und defekte Benutzerbefehlsverknüpfungen. Aufgaben sind standardmäßig aus, laufen nacheinander und melden jedes Ergebnis einzeln. |
| **Festplatte** | Scannt einen gewählten Ordner oder eine bekannte Wurzel. Zeigt fortlaufende Ergebnisse, die größten Dateien, Blätter nach Kapazität, Abstieg, benachbarte Dateilisten, Pfadaktionen und einen geprüften Papierkorb. |
| **Status** | Live-Werte für CPU, Speicher, Festplatte, Netzwerk, Batterie und Prozesse. Die Menüleiste kann Ladestand, Zustand und Ladezyklen zeigen. Die Batterieseite zeichnet eine Live-Leistungsaufteilung (Netzteil → Batterie/System → CPU/Sonstiges). |
| **Verlauf** | Lokale Zeitachse für Bereinigung und Wartung. |
| **Einstellungen** | Sprache, beim Anmelden öffnen, Menüsymbol und Kennzahlen, Werkzeugeinstellungen, Berechtigungen, Ausschlüsse, lokaler Diagnoseexport und Info. |

Die Menüleiste bietet zeitlich begrenztes oder dauerhaftes Wachhalten, eine Bildschirmreinigung, die Eingaben sperrt, und das Auswerfen entfernbarer Volumes.

## Voraussetzungen

- macOS 14 oder neuer
- Xcode Command Line Tools
- Apple-Silicon- oder Intel-Mac, auf dem die gepackte App läuft

## Bauen und packen

```sh
./scripts/package-app.sh
```

Das Skript erzeugt `Assets/AppIcon.icns`, baut Leaf, schreibt `dist/Leaf.app` mit einer lokalen Ad-hoc-Signatur und erstellt `dist/Leaf.app.zip`.

Debug-Build:

```sh
swift build
swift test
```

### Signieren und verteilen

```sh
./scripts/package-dmg.sh              # bauen + dist/Leaf-<Version>.dmg
./scripts/package-dmg.sh --no-build   # vorhandenes dist/Leaf.app neu packen
./scripts/install-local.sh --launch   # bauen und nach /Applications installieren
```

Ohne Apple-Developer-Zertifikat ist der Build ad-hoc signiert. Das reicht auf dem Mac, der ihn erzeugt hat. Sobald das DMG über einen Browser, einen Chat oder AirDrop weitergegeben wird, trägt es `com.apple.quarantine`. Andere Macs zeigen dann „Apple konnte nicht überprüfen, ob Leaf frei von Schadsoftware ist“ und verweigern einen normalen Doppelklick.

Das Image enthält die Notiz `如何打开 HOW-TO-OPEN.txt`. Jede Kopie lässt sich in einem Schritt reparieren:

```sh
xattr -dr com.apple.quarantine /Applications/Leaf.app
```

Um den Hinweis ganz zu entfernen, brauchst du eine kostenpflichtige Mitgliedschaft im Apple Developer Program, ein Zertifikat **Developer ID Application** und die Notarisierung:

```sh
# einmalig; speichert die Zugangsdaten im Anmeldeschlüsselbund
xcrun notarytool store-credentials leaf-notary \
  --apple-id you@example.com --team-id TEAMID --password <app-spezifisches-passwort>

LEAF_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
LEAF_NOTARY_PROFILE=leaf-notary \
./scripts/package-dmg.sh
```

Mit gesetzter Identität signieren beide Skripte mit Hardened Runtime und sicherem Zeitstempel. Mit einem Notary-Profil wird das Image bei Apple eingereicht, gestapelt und geprüft. Ein reiner lokaler Build bleibt unverändert.

## Sprache

Leaf enthält Vereinfachtes Chinesisch, Traditionelles Chinesisch, Englisch, Deutsch, Französisch, Japanisch und Koreanisch. Standardmäßig folgt es der macOS-Sprache (`zh-Hans`, `zh-Hant`, `en`, `de`, `fr`, `ja`, `ko`) und lässt sich in den Einstellungen wechseln.

Navigation, Aktivitätsbezeichnungen und gemeinsame Statusmeldungen stehen in `Sources/Leaf/Localization.swift` und `Sources/Leaf/Localization+LanguageTables.swift`. Oberflächenphrasen, die noch nicht in diesem Katalog stehen, fallen auf Englisch zurück.

## Lizenz

Leaf steht unter der [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0). Nutzen, Ändern und Weitergeben sind für nichtkommerzielle Zwecke erlaubt. Kommerzielle Nutzung durch Personen oder Unternehmen ist nicht erlaubt. Der volle Text steht in [LICENSE](../LICENSE).

## Derzeitige Grenzen

Ein erfolgreicher Paket-Build bedeutet nicht, dass jedes Wartungsrezept fertig ist.

- Das Pausieren des Ladens wird nur angezeigt, bis ein signierter privilegierter Helfer vorhanden ist.
- Adaptive Lüfter- und Batterierichtlinien, die vollständige Steuerung von Hintergrundobjekten und Administratorrechten sowie die Installation von Updates aus mehreren Quellen sind unvollständig.
- Die Wartung von KI-Datenbanken und Worktrees bleibt lesend. Die Altersfilterung von Dateisitzungen erfordert eine Prüfung.
- Konfigurierbare Kurzbefehle und Hinweise sind nicht umgesetzt. Gatekeeper-Hinweise bleiben, bis den Paketskripten ein Developer-ID-Zertifikat und ein Notarisierungsprofil übergeben werden.
