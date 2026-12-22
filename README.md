# Sunshine Teams

Mehrere Personen arbeiten über [Moonlight](https://moonlight-stream.org) gleichzeitig auf einem Mac. Jedes Gerät bekommt einen eigenen farbigen Zeiger mit seinem Namen.

*English: Patch and helper app for the Sunshine streaming host on macOS. Every connected Moonlight device gets its own coloured, labelled pointer, and devices can use different resolutions.*

> Inoffizielles Projekt. Es gehört nicht zu LizardByte und wird von dort nicht unterstützt. Bitte meldet Fehler hier und nicht bei Sunshine.

## Was es kann
- Farbiger Zeiger mit Gerätename, sobald zwei oder mehr Geräte verbunden sind. Bei einem Gerät bleibt alles normal.
- Klicks aller Geräte werden nacheinander ausgeführt.
- Jedes Gerät darf eine andere Auflösung nutzen.

## Grenzen
- macOS hat nur einen echten Mauszeiger und ein aktives Fenster. Getippt wird immer im zuletzt angeklickten Fenster.
- Zieht jemand etwas, warten die anderen. Klicks, die über 2 Sekunden warten, verfallen.
- Höchstens 8 Geräte, nur auf dem Hauptbildschirm.
- Entwickelt auf einem Mac mit M4 und macOS 27. Andere Systeme sind nicht getestet. Verschiedene Auflösungen liefen bisher nur in einem kurzen Test mit zwei Geräten (2560x1600 und 1920x1080).
- Bekannter Fehler: Selten hängt Sunshine beim Beenden einer Verbindung. Es startet dann nach etwa 10 Sekunden von selbst neu, und alle verbinden sich neu.

## Installieren
Voraussetzung sind [Homebrew](https://brew.sh) und die Command Line Tools von Apple.

```bash
brew install lizardbyte/homebrew/sunshine-beta cmake ninja pkgconf
brew services stop sunshine-beta
./bauen.sh
./installieren.sh
```

Danach unter *Systemeinstellungen → Datenschutz & Sicherheit* einschalten und `./neustarten.sh` ausführen:

| Seite | Programme |
|---|---|
| Bildschirmaufnahme | Sunshine Teams |
| Gerätesteuerung und Datenzugriff (früher: Bedienungshilfen) | Sunshine Teams, TeamZeiger |

Die App ist nicht von Apple beglaubigt. Nach jedem neuen Bau müssen die Freigaben wahrscheinlich neu gesetzt werden.

## Sicherheit
Wer verbunden ist, steuert den ganzen Mac mit den Rechten des angemeldeten Benutzers. Koppelt nur Geräte von Personen, denen ihr vertraut, und öffnet Sunshine nicht ungeschützt ins Internet.

Der Web-Modus (`TeamZeiger --web`) läuft unverschlüsselt über `http://` und `ws://`. Nutzt ihn nur im eigenen, vertrauenswürdigen lokalen Netzwerk. Mit `--host <adresse>` lauscht er nur auf einer lokalen IP-Adresse, zum Beispiel `127.0.0.1`, statt auf allen Netzwerkschnittstellen.

## Entfernen
`./entfernen.sh` löscht die Programme. Einstellungen und Kopplungen bleiben erhalten.

## Aufbau
- `patches/sunshine-teams.patch`: Änderungen an Sunshine 2026.1202.2141
- `TeamZeiger.swift`: zeichnet die Zeiger und führt die Klicks aus
- `steuerseite.html`: optionale Steuerung im Browser (`TeamZeiger --web`), normalerweise aus. `--port N` setzt den Port (Standard 47800), `--host <adresse>` bindet nur an diese lokale IP.

## Lizenz
GPL-3.0, wie [Sunshine](https://github.com/LizardByte/Sunshine) selbst.
