# TooWatchFace

Analog-digitales Zifferblatt für die **Garmin Forerunner 970** (454 × 454 px, AMOLED). Drei große Datenkreise sitzen auf den Achsen, zwei kleine Felder links und eine Digitaluhr unter den Zeigern. Fast alles ist einstellbar, und der Stromverbrauch bleibt so niedrig wie möglich.

Entworfen und abgestimmt ist es auf der Forerunner 970. Es läuft unverändert auch auf den anderen runden Uhren mit 454 × 454 px: Forerunner 965 und 570 (47 mm), fēnix 8 und fēnix 8 Pro (47/51 mm, auch tactix 8 und quatix 8), fēnix 9 (47/51 mm) und fēnix 9 Pro (47 mm), Approach S72 (47 mm), Descent Mk3i (51 mm), Venu 3 und Venu 4 (45 mm, auch D2 Air X15). Jede wurde im Simulator geprüft. Die Venu 3 hat keine schmale Schrift, daher wirkt der Text dort etwas dünner und breiter.

[English version](README.md)

![Fünf Farbschemata](docs/hero.jpg)

| ![](docs/screen-1.png) | ![](docs/screen-2.png) | ![](docs/screen-3.png) |
| --- | --- | --- |
| ![](docs/screen-4.png) | ![](docs/screen-5.png) | ![](docs/screen-6.png) |

## Funktionen

- **Drei Hauptfelder** auf den Achsen (oben, links, unten), jedes mit eigenem Wert, eigener Farbe und eigenem Kreis: aus, Erfüllungskreis oder voller Kreis. Der Erfüllungskreis läuft mit Farbverlauf und runden Enden nur so weit, wie das Ziel erreicht ist; der Rest ist als dünne dunkle Spur angedeutet. Optional gibt es einen dezent getönten Feldhintergrund.
- **Zwei kleine Felder** über und unter dem linken Kreis.
- **35 Werte** für jedes Feld, oder das Feld bleibt leer: Schritte, Gesamtkalorien, Aktivkalorien, Herzfrequenz, Ruhepuls, Body Battery, Schlafwert, Stress, Höhe, Höhenmeter heute, Etagen, Intensitätsminuten, Distanz heute, Uhrenakku, Akku-Restlaufzeit, Benachrichtigungen, Sonnenaufgang, Sonnenuntergang, nächster Sonnenstand, Temperatur, Luftdruck, Pulsoxymetrie, Atemfrequenz, Erholungszeit, VO2max Laufen und Rad, Trainingsstatus, Wettkampfprognosen (5 km, 10 km, Halbmarathon, Marathon), Lauf- und Raddistanz der Woche, Kalenderwoche und nächster Termin.
- **Übererfüllung** (optional): Der Kreis läuft über 100 % hinaus weiter, beginnt oben neu oder dreht mit seinem Kopf mit und zeigt auf Wunsch einen Haken, den Prozentwert oder den Faktor (2×, 3×, …).
- **Acht Farbschemata**: Standard, Summit, Polar, Glut, Wald, Lavendel, Neon und Mono. Ein Schema setzt alle 16 Farben auf einmal; danach lässt sich jede Farbe einzeln ändern. Die Palette aus 20 Farben ist auf schwarze AMOLED-Hintergründe abgestimmt.
- **Digitaluhr** rechtsbündig unter den Zeigern: zweizeilig, einzeilig oder aus, fett oder schlank, Stunden und Minuten in eigenen Farben. 12/24 h folgt der Uhr.
- **Datum** in sechs Formaten (z. B. „Nov 29“ oder „Sa 29.11.“), der Tag in eigener Farbe.
- **Akkuanzeige** unter dem Datum, sobald der Akku unter eine einstellbare Schwelle fällt (10–50 %), oder immer. Ab 15 % wird sie rot.
- **Statussymbole** über der Uhrzeit: Wecker gestellt, Nicht stören, Bluetooth getrennt, Benachrichtigungen.
- **Schriftgrößen** von 70 % bis 130 % für jedes Feld, die Uhrzeit und das Datum. Texte, die sonst einen Kreis oder die Zeigermitte berühren würden, werden automatisch kleiner.
- **Zifferblatt und Zeiger**: Stundenmarken ganz außen am Rand (Striche, lange Striche, Punkte, Striche mit Ziffern oder aus), Minutenmarken (Striche, Punkte oder aus), vier Zeigerstile, Sekundenzeiger in Wunschfarbe oder aus.
- **Nachtmodus**: gedimmt oder rot während der auf der Uhr eingestellten Schlafenszeit (je Wochentag, wo die Uhr das kann) oder in einem eigenen Zeitfenster.
- **Always-on**: 12 Marken und dünne graue Zeiger, unter 2 % leuchtende Pixel. Das Bild wandert jede Minute um ein paar Pixel gegen Einbrennen.
- **Feld gedrückt halten** öffnet die passende Garmin-Ansicht (Puls, Body Battery, Schritte, Wetter, …).
- **Einstellungen auf Deutsch und Englisch**; andere Sprachen der Uhr bekommen Englisch.

## Sparsam gebaut

- Zifferblatt, Felder, Digitaluhr und Zeiger werden **einmal pro Minute** (und beim Aufwecken) in einen Bildpuffer gezeichnet. In den übrigen Sekunden kopiert die Uhr nur diesen Puffer und zeichnet den Sekundenzeiger dazu. Farbverläufe, Schatten und runde Formen kosten deshalb fast nichts.
- Messwerte werden nur für die angezeigten Felder gelesen, einmal pro Minute und nur im aktiven Modus. Die meisten kommen aus Garmins Complications, wo sie bereits vorliegen; Sensoren werden nicht abgefragt.
- Der Puls wird im aktiven Modus alle 5 s geprüft. Ändert sich die Zahl, werden nur der Pulswert und die Zeiger darüber neu gezeichnet.
- Der Always-on-Modus liest keine Daten und zeichnet nur ein paar Linien.
- Kein Hintergrunddienst, keine Webabfragen, keine Teil-Updates pro Sekunde.

## Einstellen

Es gibt drei Wege:

- **Garmin Connect App**: Gerät → Displaydesigns → TooWatchFace → Einstellungen (sobald das Zifferblatt aus dem Connect IQ Store installiert ist).
- **Auf der Uhr**: Zifferblatt gedrückt halten → Displaydesign → TooWatchFace → Anpassen. Die Einstellungen sind gruppiert in Farbschema, Datenfelder, Uhrzeit & Datum, Statussymbole, Zifferblatt, Zeiger, Nachtmodus, Schriftgrößen und Übererfüllung.
- **Garmins Zifferblatt-Editor** (gedrückt halten → Displaydesign → TooWatchFace → Bearbeiten): Feld antippen und einen Garmin-Wert wählen, dazu Stil (= Farbschema), Datenfarbe (= Farbe der Werte) und Akzentfarbe (= Stunde und Datum), mit Live-Vorschau.

Das Menü enthält alle Einstellungen und gewinnt. Vom Editor wird nur übernommen, was dort geändert wurde; alles, was nur das Menü kann (Aktivkalorien, die 16 Einzelfarben, Marken, Zeiger, …), bleibt erhalten. Menü-Änderungen werden in den Editor zurückgeschrieben, soweit er sie darstellen kann.

Grenzen von Garmins Editor:
- Er kennt nur Werte, die Garmin direkt liefert. Zeigt ein Feld einen Wert, den der Editor nicht anbietet (Aktivkalorien, Distanz, Höhenmeter, nächster Sonnenstand, Akku-Restlaufzeit, Kalenderwoche), zeigt der Editor für dieses Feld weiter den zuletzt bekannten Wert. Denselben Wert im Editor noch einmal zu wählen, ändert nichts; dann im Menü wählen.
- Nach dem Ändern einer Einzelfarbe heißt das Schema „Eigene“. Das kann der Editor nicht darstellen und behält seinen letzten Stil.

Hinweise zu den Werten:
- Die Werte kommen 1:1 von Garmin (Complications, Aktivitätsdaten, Systemstatus). Umgerechnet werden nur Einheiten (m/ft, °C/°F, km/mi, Pa/hPa, Minuten/Stunden), Zahlen werden gerundet. Die Kalenderwoche wird aus dem Datum berechnet (ISO 8601). „Nächster Sonnenstand“ wechselt zwischen Sonnenauf- und -untergang; nach Sonnenuntergang zeigt er den Aufgang von morgen, sofern die Uhr ihren Standort kennt.
- **Aktivkalorien sind eine Schätzung**: Gesamtkalorien minus Grundumsatz seit Mitternacht. Der Grundumsatz folgt der Mifflin-St-Jeor-Formel mit Gewicht, Größe, Alter und Geschlecht aus dem Benutzerprofil; fehlende Profilwerte werden durch typische ersetzt. Garmin Connect kann leicht abweichen.
- **Ziele**: Schritte und Etagen nutzen deine Garmin-Tagesziele, Intensitätsminuten das Wochenziel. Für Gesamt- und Aktivkalorien stellst du das Ziel selbst ein, weil Garmin Zifferblättern kein Kalorienziel liefert. Body Battery, Schlafwert, Stress, Uhrenakku und Pulsoxymetrie laufen von 0 bis 100. Werte ohne Ziel zeigen einen vollen Kreis, die Herzfrequenz nie einen Kreis.
- Fehlt ein Messwert, steht **--** im Feld; ein Erfüllungskreis zeigt dann nur seine leere Spur.
- Die vier Wettkampfprognosen teilen sich ein Icon mit Kürzel daneben: 5K, 10K, HM oder M.

## Selbst bauen

Du brauchst:
- das [Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/) (getestet mit 9.3.0) und das Geräteprofil **Forerunner 970**, beides über den SDK Manager;
- Visual Studio Code mit Garmins Erweiterung **Monkey C** (optional, macht Bauen und Simulator aber einfach);
- Python 3 (nur Standardbibliothek), wenn du Einstellungen änderst;
- einen Entwicklerschlüssel. Die Monkey-C-Erweiterung kann einen erzeugen, oder mit OpenSSL:

  ```sh
  openssl genrsa -out developer_key.pem 4096
  openssl pkcs8 -topk8 -inform PEM -outform DER -in developer_key.pem -out developer_key.der -nocrypt
  ```

Bauen und starten auf der Kommandozeile:

```sh
monkeyc -d fr970 -f monkey.jungle -o bin/TooWatchFace.prg -y developer_key.der
connectiq                                  # startet den Simulator
monkeydo bin/TooWatchFace.prg fr970
```

In VS Code baut **Monkey C: Build for Device** die `.prg`-Datei, **F5** startet das Zifferblatt im Simulator. Für die eigene Uhr: per USB anschließen und die `.prg` nach **GARMIN/APPS** kopieren.

Wer einen Fork veröffentlicht, braucht eine eigene App-ID (`id` in `manifest.xml`), damit er im Store nicht mit diesem Zifferblatt kollidiert.

### Aufbau des Projekts

| Datei | Inhalt |
| --- | --- |
| `tools/gen_options.py` | **Alle Einstellungen, Listen, Farben, Schemata, Standardwerte und Menütexte** (deutsche Bezeichnungen mit englischer Übersetzung). Erzeugt die Texte, Properties, Connect-App-Einstellungen, Drawables, die Editor-Konfiguration und `source/Options.mc`. Nach jeder Änderung: `python tools/gen_options.py` |
| `tools/lists.lock.json` | Gespeicherte Einstellungen sind Listenpositionen, Listen dürfen also nur hinten wachsen. Der Generator prüft das gegen diese Datei und bricht ab, wenn sich eine Reihenfolge ändert; nach einer gewollten Änderung einmal mit `--relock` aufrufen. |
| `source/Face.mc` | Zeichnen: Layout auf einem Referenzraster von 454 px, Bildpuffer, Felder, Kreise, Uhrzeit-Spalte, Zeiger, Always-on, Nachtmodus, Editor-Abgleich |
| `source/Metrics.mc` | Messwerte lesen und formatieren (Metrik-IDs wie in `METRICS` im Generator) |
| `source/Theme.mc` | Farbschemata anwenden; gemeinsam für Zifferblatt und Uhr-Menü |
| `source/SettingsMenu.mc` | Einstellungsmenü auf der Uhr |
| `source/App.mc` | Einstieg, Touch und die Editor-Rückrufe |
| `resources/strings`, `resources-deu/strings` | Erzeugte Texte: Englisch (Standard für alle Sprachen) und Deutsch |
| `resources/configs/watchface.xml` | Erzeugte Konfiguration für Garmins Zifferblatt-Editor |
| `resources/drawables/icons/*.svg` | Icons mit 24 × 24 viewBox. **Weiß** wird zur Laufzeit eingefärbt, **Schwarz** bleibt als Aussparung. Zum Einfärben brauchen die Bitmaps `automaticPalette="false"`; das setzt der Generator. |

Die erzeugten Dateien sind eingecheckt, damit das Projekt ohne Python baut. Geändert werden die Tabellen im Generator, nicht die erzeugten Dateien.

Eine weitere Sprache: ein Wörterbuch wie `EN` im Generator anlegen, die Texte wie in `gen_strings()` für Deutsch nach `resources-<sprache>/strings/strings.xml` schreiben und die Sprache in `manifest.xml` eintragen.

Alle Icons sind eigene Zeichnungen im Garmin-Stil. Garmin stellt seine eigenen Symbole Entwicklern nicht zur Verfügung, und die Markenrichtlinien erlauben kein Kopieren.

## Lizenz

[MIT](LICENSE) © 2026 Tobias Scheipel. Die Quelldateien tragen SPDX-Lizenzheader.

Entwicklung unterstützt von Claude Code.
