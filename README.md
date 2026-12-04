<img src="Resources/AppIcon.png" alt="" width="128" align="right">

# TilingMac

**Automatisches Tiling für macOS mit einem Hauptfenster und einem Fensterstapel.**

TilingMac ist eine Swift-App für die Menüleiste. Sie ordnet Standardfenster pro Monitor automatisch an. Ein einzelnes Fenster nutzt fast die gesamte Fläche. Bei mehreren Fenstern belegt das Hauptfenster standardmäßig links 60 %, die übrigen Fenster teilen sich rechts den Platz. Das Layout ist von Rivers `rivertile` inspiriert.

```text
┌───────────────────┬────────────┐
│                   │ Fenster 2  │
│     Hauptfenster  ├────────────┤
│         60 %      │ Fenster 3  │
└───────────────────┴────────────┘
```

## Aktueller Stand

**0.3.0 · erstes Release.** Die App lässt sich über Homebrew installieren oder lokal aus dem Quellcode bauen. Der bisherige Praxistest lief auf einem Apple-Silicon-Mac mit macOS 27 und drei Bildschirmen. Das Projekt zielt auf macOS 13 oder neuer.

- **Zehn Arbeitsflächen** mit einer klickbaren Anzeige. **1**, **2** und **3** bleiben sichtbar, weitere Zahlen erscheinen, sobald die jeweilige Arbeitsfläche aktiv oder belegt ist.
- **Layouts pro Monitor und Arbeitsfläche.** Hauptfenster, Verhältnis, Rotation, Spiegelung und Reihenfolge lassen sich ändern.
- **Immer als Hauptfenster.** Regeln legen fest, welche Fenster beim Öffnen in die Hauptkachel kommen, etwa der Teams-Call. Eine Regel gilt für eine App und optional für Fenstertitel, die einen Text enthalten oder nicht enthalten. Die Regel geht dabei vor den gespeicherten Rang, auch nach einem Neustart von TilingMac. Solange das Fenster offen bleibt, lässt es sich wie gewohnt umsortieren.
- **Native Tabs** (etwa im Terminal) behalten beim Wechsel den Platz und die Arbeitsfläche ihres Fensters.
- **Schwebende Apps.** Die Ausnahmeliste beginnt mit den Systemeinstellungen und SonicWall Mobile Connect und lässt sich im Menü bearbeiten.
- **Lokale Wiederherstellung.** TilingMac speichert die aktive Arbeitsfläche, Fensterzuordnungen und Layouts. Beim erneuten Öffnen einer App dient ihre letzte Zuordnung als Ersatz, falls TilingMac das Fenster nicht wiedererkennt.
- **Schnelle Wechsel.** TilingMac parkt Fenster inaktiver Arbeitsflächen außerhalb der nutzbaren Bildschirmfläche und holt sie beim Wechsel zurück. In einem lokalen Test erkannte die App die Fenster der Zielarbeitsfläche nach rund 150–165 ms ab Beginn der Fensterbewegungen.

### Bekannte Einschränkungen

- Einzelne Tastenkürzel funktionieren noch nicht zuverlässig. Welche Kombinationen und Apps betroffen sind, wird in [GitHub-Issue #1](https://github.com/tissanr/tiling-mac/issues/1) erfasst. `⌘` plus Zahl ist absichtlich systemweit belegt und kann etwa die Tab-Auswahl im Browser übernehmen.
- Mission Control zeigt die Fenster klein, weil die geparkten Fenster der anderen Arbeitsflächen mit angeordnet werden. Abhilfe schafft **Systemeinstellungen → Schreibtisch & Dock → Mission Control → Fenster nach Programm gruppieren**.
- Die Arbeitsflächen sind virtuell und liegen innerhalb eines macOS-Schreibtischs. Am Bildschirmrand kann beim Parken je nach Fenster und Monitoranordnung ein schmaler Rand sichtbar bleiben.
- Dialoge und native Vollbildfenster bleiben frei. Apps können Mindestgrößen erzwingen. Ist ein Fenster größer als seine Kachel, meldet das Menü die App. TilingMac öffnet geschlossene Apps bei der Wiederherstellung nicht automatisch.

## Installation über Homebrew

```sh
brew install tissanr/tap/tilingmac
tilingmac
```

Homebrew baut die App lokal aus dem Quellcode. Vorausgesetzt sind die Xcode Command Line Tools (`xcode-select --install`). Der erste Aufruf von `tilingmac` verlinkt die App nach `~/Applications` und startet sie. Danach findet sie sich auch über Spotlight. Für den automatischen Start TilingMac unter **Systemeinstellungen → Allgemein → Anmeldeobjekte** hinzufügen.

Weil die App lokal und ohne Developer-ID signiert wird, verlangt macOS nach jedem Update (`brew upgrade tilingmac`) die Freigabe für die Bedienungshilfen erneut. Den alten Eintrag in der Liste dabei entfernen und TilingMac neu hinzufügen.

## Lokal starten

Vorausgesetzt sind macOS und eine Swift-Toolchain ab 5.9 mit macOS SDK. Im Projektordner ausführen.

```sh
make app
open .build/TilingMac.app
```

Alternativ kopiert `make install` die App nach `~/Applications` (anderer Ort über `make install INSTALL_DIR=…`). Danach nur noch diese Kopie starten. Weil sich der Pfad ändert, muss die Freigabe für die Bedienungshilfen einmal neu erteilt werden.

Beim ersten Start **TilingMac** unter **Systemeinstellungen → Datenschutz & Sicherheit** für die Bedienungshilfen freigeben. In macOS 27 liegt der Schalter unter **Gerätesteuerung und Datenzugriff**. Das Menü von TilingMac bietet den direkten Einstieg **Freigabeeinstellungen öffnen**. Falls die Zahlenleiste fehlt, unter **Systemeinstellungen → Menüleiste** prüfen, ob TilingMac eingeblendet ist.

Ein **Linksklick** auf eine Zahl wechselt die Arbeitsfläche. Ein **Rechtsklick** öffnet das Menü mit dem Status, der Monitorauswahl zum Spiegeln, den **Schwebenden Apps**, **Immer als Hauptfenster**, dem **Fensterabstand** und **Tiling pausieren**. Der Fensterabstand gilt zwischen den Fenstern und zum Bildschirmrand. Wählbar sind 0, 3, 7, 12, 16 und 24 pt oder ein eigener Wert bis 64 pt, Standard sind 7 pt. Unter **Immer als Hauptfenster → Regel für das aktive Fenster …** entsteht eine Regel für das Fenster im Vordergrund. Der Dialog zeigt dessen Titel und bietet „Titel enthält“, „Titel enthält nicht“ oder „Alle Fenster der App“. Für Teams-Calls passt etwa „Titel enthält nicht“ mit einem Text, der nur im Titel des Teams-Hauptfensters steht. Im pausierten Zustand gibt TilingMac seine globalen Kürzel frei und holt die Fenster aller Arbeitsflächen zurück auf den Bildschirm. Beim Fortsetzen werden sie wieder ihren Arbeitsflächen zugeordnet.

## Tastenkürzel

| Kürzel | Aktion |
| --- | --- |
| `⌘1` bis `⌘0` | Arbeitsfläche wechseln |
| `⌥⌘1` bis `⌥⌘0` | Aktives Fenster verschieben und zur Zielarbeitsfläche wechseln |
| `⌃⌘J` / `⌃⌘K` | Nächstes oder vorheriges Fenster fokussieren |
| `⌃⌘Return` | Fokussiertes Fenster zum Hauptfenster machen |
| `⌃⌘⇧K` / `⌃⌘⇧J` | Fokussiertes Fenster eine Position nach vorn (Richtung Hauptfenster) oder nach hinten verschieben |
| `⌃⌘H` / `⌃⌘L` | Hauptbereich um fünf Prozentpunkte verkleinern oder vergrößern |
| `⌃⌘R` | Fenster rotieren: Das zweite Fenster wird Hauptfenster, die übrigen rücken nach, das bisherige Hauptfenster kommt ans Ende |
| `⌃⌘⇧R` | Layout drehen: im Stapel den Hauptbereich nach links, oben, rechts, unten; in drei Spalten die Hauptspalte nach links, Mitte, rechts |
| `⌃⌘S` | Die ersten beiden gekachelten Fenster tauschen |
| `⌃⌘M` | Hauptbereich auf die gegenüberliegende Seite spiegeln (in drei Spalten: links und rechts tauschen) |
| `⌃⌘T` | Layout wechseln: Stapel, drei Spalten, drei Spalten mit Fenster 2 unter dem Hauptfenster |

**Layouts.** `⌃⌘T` schaltet pro Monitor durch drei Layouts, angelehnt an bekannte Tiling-Window-Manager:

- *Stapel* (Standard, wie `rivertile` oder xmonads `Tall`): Hauptfenster auf einer Seite, die übrigen daneben gestapelt. `⌃⌘⇧R` dreht den Hauptbereich nach links, oben, rechts oder unten, `⌃⌘M` spiegelt ihn.
- *Drei Spalten* (wie xmonads `ThreeColMid`/`ThreeCol`, Amethysts „3Column Middle/Left/Right“, dwms `centeredmaster`): Hauptfenster in einer Spalte, die übrigen verteilt auf die beiden anderen, die Spalte neben dem Hauptfenster zuerst. `⌃⌘⇧R` schiebt die Hauptspalte von links über die Mitte nach rechts, `⌃⌘M` tauscht links und rechts.
- *Drei Spalten mit 2 unten*: wie *Drei Spalten*, aber Fenster 2 liegt als flaches, breites Fenster unter dem Hauptfenster (30 % der Spaltenhöhe). Das greift ab vier Fenstern, damit keine Seitenspalte leer bleibt.

`⌃⌘H` / `⌃⌘L` ändern die Breite des Hauptbereichs. Bei nur zwei Fenstern gilt immer der Stapel. Das Layout wird pro Monitor und Arbeitsfläche gespeichert.

Layout-Kürzel wirken auf dem Monitor des fokussierten Fensters. Wenn kein verwaltetes Fenster fokussiert ist, gilt der Monitor unter dem Mauszeiger. Das Menü meldet Kombinationen, die macOS bei der Registrierung abgelehnt hat.

## Entwicklung

```sh
swift test
```

`Sources/TilingLayout` enthält die Layoutberechnung und die Geometrie für das Parken von Fenstern. `Sources/TilingMac` enthält die Fenstersteuerung über die macOS-Bedienungshilfen, die Menüleiste, globale Tastenkürzel und den lokal gespeicherten Arbeitsflächenzustand.

`make app` signiert lokale Builds standardmäßig ad hoc. Für eine wiederverwendbare Signatur kann eine vorhandene Codesignatur-Identität in `.signing.local.mk` mit `SIGN_IDENTITY := Name des Zertifikats` hinterlegt oder über `make app SIGN_IDENTITY="Name des Zertifikats"` gewählt werden. Ein Wechsel von Ad-hoc-Signatur zu einem Zertifikat kann eine neue Freigabe der Bedienungshilfen erfordern.

## Release erstellen

1. Version in `AppInfo.plist` erhöhen (`CFBundleShortVersionString` und `CFBundleVersion`).
2. Das Icon entsteht aus `scripts/make-icon.swift`. Nach Änderungen daran `make icon` ausführen und `Resources/` mit committen.
3. Auf `main` taggen und das Release anlegen: `git tag v0.3.0 && git push origin v0.3.0`, dann `gh release create v0.3.0`.
4. Im Tap [`tissanr/homebrew-tap`](https://github.com/tissanr/homebrew-tap) in `Formula/tilingmac.rb` die URL des Tag-Archivs und dessen SHA-256 eintragen (`curl -sL <url> | shasum -a 256`).

## Lizenz

MIT, siehe [LICENSE](LICENSE).
