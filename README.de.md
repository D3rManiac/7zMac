<p align="center">
  <img src="docs/icon.png" width="128" alt="7zMac-Symbol">
</p>

<h1 align="center">7zMac</h1>

<p align="center">
  <b>Ein kostenloses 7-Zip mit Oberfläche für den Mac – angelehnt an den 7-Zip-Dateimanager von Windows.</b><br>
  7z-, zip-, rar-, tar-, gz-, xz-, iso- und viele weitere Archive öffnen, erstellen, testen und entpacken.
</p>

<p align="center">
  <a href="README.md">🇬🇧 English version</a>
</p>

![7zMac Hauptfenster](docs/screenshot-main.png)

> **Inoffizielles Projekt.** 7zMac ist eine grafische Oberfläche für das offizielle
> 7-Zip-Kommandozeilenprogramm (`7zz`) von Igor Pavlov und gehört nicht zum 7-Zip-Projekt.

---

## Inhalt

- [Was kann 7zMac?](#was-kann-7zmac)
- [Installation – Schritt für Schritt](#installation--schritt-für-schritt)
- [Erster Start](#erster-start)
- [Bedienung](#bedienung)
- [Rechtsklick-Menü im Finder](#rechtsklick-menü-im-finder)
- [Selbst bauen (für Entwickler)](#selbst-bauen-für-entwickler)
- [Häufige Fragen](#häufige-fragen)
- [Lizenz](#lizenz)

## Was kann 7zMac?

- **Dateimanager für Archive:** Symbolleiste mit *Entpacken, Hinzufügen, Testen, Kopieren,
  Verschieben, Löschen, Info* und Suchfeld, Seitenleiste mit Favoriten und zuletzt geöffneten
  Archiven, Pfadleiste, Inspektor mit Details und Kompressionsrate, sortierbare Spalten, Statusleiste
- **Archive wie Ordner durchsuchen** – auch Archive in Archiven
- **Packen** als 7z, zip, tar, tar.gz, tar.xz, tar.bz2, gzip, bzip2, xz, wim – mit allen Optionen
  (Kompressionsstärke, Verfahren, Wörterbuchgröße, Solid-Blöcke, Threads, Aufteilen in Teildateien)
- **Verschlüsselung mit AES-256**, bei 7z auf Wunsch inkl. verschlüsselter Dateinamen
- **Entpacken** von allem, was 7-Zip lesen kann: 7z, zip, rar, tar, gz, bz2, xz, zst, cab, iso, dmg,
  wim, arj, lzh, rpm, deb, msi, vhd(x), vmdk, aufgeteilte Archive (`.001`) und mehr
- Nachfrage beim Überschreiben („Beide behalten“, „Überspringen“, „Ersetzen“)
- **Archive bearbeiten** (7z, zip, tar, wim): Dateien hinzufügen, löschen, umbenennen, Ordner anlegen
- Datei aus einem Archiv öffnen, bearbeiten, speichern → 7zMac bietet an, sie im Archiv zu aktualisieren
- Archive **testen**, **Prüfsummen** (CRC, MD5, SHA-1, SHA-256, SHA-512 …), Dateien aufteilen/zusammenfügen, Benchmark
- Fortschrittsfenster mit Geschwindigkeit, Restzeit, **Pause** und **Abbrechen**
- **Rechtsklick-Menü im Finder**
- Oberfläche auf **Deutsch** und Englisch (folgt der Systemsprache)
- macOS-Datenmüll (`.DS_Store`, `._*`, `__MACOSX`) wird beim Packen automatisch weggelassen

| Zu Archiv hinzufügen | Entpacken | Fortschritt |
|---|---|---|
| ![Hinzufügen](docs/screenshot-add.png) | ![Entpacken](docs/screenshot-extract.png) | ![Fortschritt](docs/screenshot-progress.png) |

## Installation – Schritt für Schritt

**Voraussetzung:** Ein Mac mit **macOS 14 (Sonoma) oder neuer**.
(Welche Version du hast: Apfel-Menü  → *Über diesen Mac*.)

1. Öffne die Seite [**Releases**](../../releases) dieses Projekts.
2. Lade die neueste Datei `7zMac-….dmg` herunter (unter *Assets*).
3. Doppelklicke die heruntergeladene Datei im Ordner *Downloads*. Es öffnet sich ein Fenster.
4. Ziehe **7zMac** auf den Ordner **Programme** (*Applications*).
5. Öffne den Ordner *Programme* und doppelklicke **7zMac**.
   Beim ersten Mal fragt macOS nach – siehe nächster Abschnitt.

Fertig! 7-Zip selbst ist bereits in der App enthalten, du musst nichts weiter installieren.

**Mit Homebrew** (Apple Silicon):

```bash
brew tap D3rManiac/7zmac https://github.com/D3rManiac/7zMac
brew install --cask 7zmac
```

7zMac hält sich selbst aktuell (*7zMac → Nach Updates suchen…*).

## Erster Start

Seit 1.0.0 sind die Downloads auf der [Releases-Seite](../../releases) mit einer Apple-Developer-ID
signiert und **von Apple beglaubigt (notarisiert)**. Beim ersten Start fragt macOS nur noch
*„7zMac wurde aus dem Internet geladen. Möchtest du es öffnen?“* – klicke auf **Öffnen**.

<details>
<summary>Warnung „Apple konnte nicht überprüfen, ob 7zMac frei von Schadsoftware ist“ (ältere oder selbst signierte Builds)</summary>

Nicht beglaubigte Builds (z. B. selbst gebaut und an andere weitergegeben) zeigen diese Warnung.
Du musst sie nur **einmal** erlauben:

1. Klicke in der Meldung auf **Fertig** (bzw. **OK**).
2. Öffne die **Systemeinstellungen** → **Datenschutz & Sicherheit**.
3. Scrolle nach unten. Neben *„7zMac“ wurde blockiert …* auf **Dennoch öffnen** klicken.
4. Mit Passwort oder Touch ID bestätigen und nochmals **Dennoch öffnen** klicken.

Alternative über das Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/7zMac.app
```
</details>

Wenn du 7zMac selbst baust (siehe unten), erscheint keine Warnung.

## Bedienung

| Ich möchte … | So geht's |
|---|---|
| **in ein Archiv hineinschauen** | Archiv in 7zMac doppelklicken – oder im Finder Rechtsklick → *Öffnen mit* → *7zMac* |
| **alles entpacken** | Archiv auswählen → **Entpacken** → Zielordner wählen → OK |
| **nur einzelne Dateien entpacken** | Archiv öffnen, Dateien markieren → **Entpacken** (oder **Kopieren**) |
| **ein Archiv erstellen** | Dateien/Ordner markieren → **Hinzufügen** → Format und Optionen wählen → OK |
| **ein Archiv mit Passwort erstellen** | Im Fenster *Zu Archiv hinzufügen* unter *Verschlüsselung* ein Passwort eingeben (bei 7z zusätzlich *Dateinamen verschlüsseln* anhaken) |
| **Dateien zu einem Archiv hinzufügen** | Archiv öffnen und Dateien ins Fenster ziehen – oder **Hinzufügen** klicken |
| **ein Archiv auf Fehler prüfen** | Archiv auswählen → **Testen** |
| **eine Prüfsumme berechnen** | Rechtsklick auf eine Datei → *CRC SHA* → Verfahren wählen |
| **eine Ebene nach oben** | ⌫ (Rückschritt-Taste) oder ⌘↑ |

Praktische Tastenkürzel: **⌘O** Archiv öffnen · **⌘I** Eigenschaften · **⌘⌫** Löschen · **F5** Kopieren nach ·
**F6** Verschieben nach · **⇧⌘N** Neuer Ordner · **⌘R** Aktualisieren · **⇧⌘.** unsichtbare Dateien · **⌘,** Einstellungen.

> **Tipp:** 7zMac als Standard-App für einen Archivtyp (z. B. alle `.7z`-Dateien) festlegen:
> Im Finder eine solche Datei auswählen → **⌘I** → *Öffnen mit:* **7zMac** → **Alle ändern …**

## Rechtsklick-Menü im Finder

Dateien im Finder mit der rechten Maustaste anklicken → **Schnellaktionen** (bzw. **Dienste**):

- 7zMac: Archiv öffnen · Dateien entpacken … · Hier entpacken · In Unterordner entpacken · Archiv testen
- 7zMac: Zu Archiv hinzufügen … · Als .7z komprimieren · Als .zip komprimieren

Falls die Einträge fehlen:
1. 7zMac muss im Ordner *Programme* liegen und einmal gestartet worden sein.
2. **Systemeinstellungen** → **Tastatur** → **Tastaturkurzbefehle …** → **Dienste** → *Dateien und Ordner* → die 7zMac-Einträge anhaken.
3. Oder in 7zMac: **Einstellungen (⌘,)** → *Finder* → **Dienste aktualisieren**, danach ab- und wieder anmelden.

## Selbst bauen (für Entwickler)

Du brauchst nur die kostenlosen **Xcode Command Line Tools** (das Skript fragt danach, falls sie fehlen).
Ein Apple-Entwicklerkonto ist nicht nötig. Im Terminal:

```bash
git clone https://github.com/YOUR-GITHUB-NAME/7zMac.git
cd 7zMac
./scripts/install.sh
```

Das Skript baut die App, kopiert sie nach `/Applications` (bzw. `~/Applications`) und startet sie.
Weitere Befehle (Tests, DMG für ein Release, 7-Zip aktualisieren) stehen in der
[englischen Anleitung](README.md#building-from-source).

## Häufige Fragen

**Welche 7-Zip-Version steckt drin?**
Die mitgelieferte (aktuell 7-Zip 26.06), siehe *7zMac → Über 7zMac* oder *Einstellungen → 7-Zip*.
Dort kannst du auch ein anderes `7zz` einstellen (z. B. von Homebrew: `brew install sevenzip`).

**Kann ich RAR-Archive erstellen?**
Nein. RAR ist ein geschütztes Format – 7-Zip (und damit 7zMac) kann RAR nur *entpacken*.

**Mein ZIP-Passwort mit Umlauten wird abgelehnt.**
7-Zip erlaubt bei ZIP nur Passwörter aus einfachen ASCII-Zeichen. Nimm ein anderes Passwort oder das 7z-Format.

**Warum kann ich ein .rar-, .iso- oder .tar.gz-Archiv nicht verändern?**
7-Zip kann nur 7z-, zip-, tar- und wim-Archive bearbeiten. Andere Formate sind schreibgeschützt („Schreibgeschützt“ in der Statusleiste).

**Sendet 7zMac Daten ins Internet?**
Nur die Update-Prüfung. Bei jedem Start (und einmal am Tag, solange es läuft) lädt 7zMac eine kleine Datei (`appcast.xml`) von GitHub, um zu sehen, ob es eine neue Version gibt (über Sparkle; GitHub sieht dabei deine IP-Adresse wie bei jedem Download). Über dich oder deine Dateien wird nichts gesendet, es gibt keine Statistik. Du kannst die Prüfung unter *Einstellungen → Allgemein → Automatisch nach Updates suchen* abschalten.

**Etwas funktioniert nicht.**
Bitte ein [Issue](../../issues) anlegen: Was hast du gemacht, was hast du erwartet, was ist passiert?
Im Fehlerfenster gibt es einen *Kopieren*-Knopf für die Meldungen von 7-Zip.

## Lizenz

- Quellcode von 7zMac: [MIT-Lizenz](LICENSE)
- 7-Zip (`vendor/7zip/7zz`, in der App enthalten): © Igor Pavlov, GNU LGPL + unRAR-Einschränkung –
  siehe [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) und [vendor/7zip/License.txt](vendor/7zip/License.txt)
