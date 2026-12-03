# TooWatchFace

Analog-digitales Zifferblatt für die **Garmin Forerunner 970** (454 × 454 px, AMOLED), angelehnt an den Aufbau von „Summit Watch Face V2“, aber im modernen AMOLED-Stil: drei große Datenkreise auf den Achsen, zwei kleine Felder, rechtsbündige Digitaluhr unter den Zeigern. Alles ist einstellbar, der Stromverbrauch ist so niedrig wie möglich.

![Vorschau im Simulator](docs/preview.png)

## Funktionen

- **3 Hauptfelder** genau auf den Achsen (oben, links, unten), jeweils auf halbem Weg zwischen Mitte und Rand. Jedes hat Wert, Farbe und Kreis: aus, Erfüllungskreis oder voller Kreis. Der Erfüllungskreis läuft mit Farbverlauf und runden Enden nur so weit, wie das Ziel erreicht ist. Der Rest ist als dünne dunkle Spur angedeutet. Optional gibt es einen dezent getönten Feldhintergrund.
- **2 kleine Felder** senkrecht übereinander in der Spalte des linken Kreises, gleich weit über und unter der waagrechten Mittelachse.
- **35 Werte** für jedes Feld, alle direkt von Garmin außer den Aktivkalorien: Schritte, Gesamtkalorien, Aktivkalorien, Herzfrequenz, Ruhepuls, Body Battery, Schlafwert, Stress, Höhe, Höhenmeter heute, Etagen, Intensitätsminuten, Distanz heute, Uhrenakku, Akku-Restlaufzeit, Benachrichtigungen, Sonnenaufgang, Sonnenuntergang, nächster Sonnenstand, Temperatur, Luftdruck, Pulsoxymetrie, Atemfrequenz, Erholungszeit, VO2max Laufen, VO2max Rad, Trainingsstatus, Wettkampfprognosen 5 km / 10 km / Halbmarathon / Marathon, Laufdistanz Woche, Raddistanz Woche, Kalenderwoche, nächster Termin. Jedes Feld kann auch leer bleiben.
- **8 Farbschemata**: Standard, Summit, Polar, Glut, Wald, Lavendel, Neon, Mono. Ein Schema setzt beim Auswählen alle 16 Farben auf einmal; danach lässt sich jede Farbe einzeln ändern (auf der Uhr springt das Schema dann auf „Eigene“). Die Palette aus 19 Farben ist an die Systemfarben aktueller Smartwatch-Oberflächen für dunkle Hintergründe angelehnt: ähnliche Helligkeit über alle Farbtöne, satt genug für AMOLED, gut lesbar auf Schwarz.
- **Eigene Icons im Garmin-Stil**: Schuh, Flamme, Herz mit EKG, Stresskopf, Berg und weitere. Sie werden zur Laufzeit in der Feldfarbe eingefärbt.
- **Digitaluhr**: rechtsbündig, zweizeilig (Stunde über Minute), einzeilig oder aus. Schrift „Fett“ oder „Schlank“ (für Stunden und Minuten gleich). Stunden- und Minutenfarbe sind getrennt wählbar, 12/24 h folgt der Uhr.
- **Datum** in 6 Formaten („Nov 29“, „29 Nov“, „Sa 29“, „Sa 29.11.“, „29.11.“, „Sa 29 Nov“) oder aus. Der Tag hat eine eigene Farbe, getrennt von Monat und Wochentag. Wochentag und Monat kommen in der Systemsprache der Uhr.
- **Akkuanzeige unter dem Datum**, sobald der Akku unter eine einstellbare Schwelle fällt (10–50 %), oder immer. Ab 15 % wird sie rot.
- **Gedrückt halten auf ein Feld** öffnet die passende Garmin-Ansicht (Puls, Body Battery, Schritte, Wetter …). Gedrückt halten außerhalb der Felder öffnet wie gewohnt das Zifferblatt-Menü.
- **Puls live:** Im aktiven Modus wird der Puls alle 5 s gelesen; neu gezeichnet wird nur, wenn sich die Zahl ändert.
- **Übererfüllung der Zielkreise** (eigene Menügruppe, alles optional, Standard wie bisher): „Ring bei erreichtem Ziel“ (Verlauf oder voll), „Übererfüllung Ring“ (der Bogen läuft über 100 % hinaus weiter), „Verlauf bei Übererfüllung“ (Neustart oben, mitdrehend über 360° oder 540°), „Heller Kopf bei Mitdrehen“ (60°, 120° oder 180° voll hell hinter dem Kopf, der Verlauf folgt verschoben) und „Übererfüllung Zusatzicon“ (Haken + Faktor bei 12 Uhr, Prozent unter dem Wert, Haken am Icon, Faktor am Icon oder Faktor unter dem Wert).
- **Schriftgrößen** einzeln für jedes der 5 Felder, die Uhrzeit und das Datum, von 70 % bis 130 % in 5-%-Schritten (Menügruppe „Schriftgrößen“). Datum, Akkuanzeige und Statussymbole rücken mit der Uhrzeit mit; Texte, die sonst einen Ring oder die Zeigermitte berühren würden, verkleinern sich automatisch.
- **Führende Null** für die Stunde („08“) und für das Datum („02.12.“) getrennt einstellbar.
- **Statussymbole über der Digitaluhr**: Wecker gestellt, Nicht stören, Bluetooth getrennt, Benachrichtigungen. Jedes ist einzeln abschaltbar.
- **Zifferblatt**: Stundenmarken ganz außen am Rand (abgerundete Striche mit Doppelstrich bei 12, lange Striche, Punkte, Striche + Ziffern, aus) und Minutenmarken (Striche, Punkte, aus).
- **Zeiger**: Modern (abgerundet, mit Schatten und dunklem Leuchtkanal), Stab, Schwert oder Skelett, mit eigenen Farben. Sekundenzeiger mit Gegengewicht in Wunschfarbe oder aus.
- **Nachtmodus**: gedimmt oder rot, während der Schlafenszeit laut Uhr oder in einem eigenen Zeitfenster.
- **Always-on**: nur 12 Marken und dünne graue Zeiger, unter 2 % leuchtende Pixel. Das Bild wandert jede Minute um bis zu 3 px gegen Einbrennen.

## Sparsam gebaut

- Zifferblatt, Felder, Digitaluhr und Zeiger werden nur **einmal pro Minute** (und beim Aufwecken) in einen Bildpuffer gezeichnet. In den übrigen Sekunden kopiert die Uhr nur diesen Puffer und zeichnet bei Bedarf den Sekundenzeiger. Farbverläufe, Schatten und runde Formen kosten deshalb praktisch keine zusätzliche Rechenzeit.
- Messwerte werden nur für die **angezeigten** Felder gelesen, einmal pro Minute und nur im aktiven Modus. Quelle ist vor allem Garmins Complications-Schnittstelle. Dort liegen die Werte bereits vor, Sensoren werden nicht abgefragt.
- Der Always-on-Modus liest keine Daten und zeichnet nur ein paar Linien.
- Zifferblatt-Marken werden nur bei Einstellungsänderungen vorberechnet; die minütliche Neuzeichnung füllt fertige Formen.
- Gemessen im Simulator am Garmin-Befehlslimit (Watchdog) pro Aufruf: komplette Neuzeichnung (1× pro Minute) höchstens ~7 %, jede weitere Sekunde (Bild kopieren + Sekundenzeiger) unter 0,6 %, Always-on-Minute unter 0,5 %.
- Kein Hintergrunddienst, keine Webabfragen, kein `onPartialUpdate`. Arbeitsspeicher rund 54 KB von 124 KB.

## Auf die Uhr bringen

1. Installiere in VS Code die Erweiterung **Monkey C** von Garmin sowie im **Connect IQ SDK Manager** das aktuelle SDK und das Gerät **Forerunner 970**. Die Erweiterung hilft beim Erzeugen deines Entwicklerschlüssels.
2. Öffne diesen Ordner in VS Code und wähle in der Befehlspalette **Monkey C: Build for Device** → **fr970**.
3. Schließe die Uhr per USB an und kopiere die erzeugte `.prg`-Datei in den Ordner **GARMIN/APPS**.
4. Auf der Uhr: Zifferblatt gedrückt halten → **Displaydesign** → **TooWatchFace** → **Anwenden**.

Im Simulator startest du das Zifferblatt mit **F5**.

## Einstellen

- **Nativer Garmin-Editor** (Zifferblatt gedrückt halten → Displaydesign → TooWatchFace → Bearbeiten): Felder antippen und Garmin-Werte wählen, Stil (= Farbschema), Datenfarbe (= Farbe der Werte) und Akzentfarbe (= Stunde und Datum) mit Live-Vorschau. Er kennt nur Werte, die Garmin direkt liefert, und nur diese drei Farben. **Das Menü gewinnt:** Vom Editor wird nur übernommen, was dort geändert wurde; alles, was nur das Menü kann (z. B. Aktivkalorien, 16 Einzelfarben, Marken, Zeiger), bleibt erhalten. Menü-Änderungen werden in den Editor zurückgeschrieben, soweit er sie darstellen kann.
- **Auf der Uhr**: Zifferblatt gedrückt halten → Displaydesign → TooWatchFace → **Anpassen**. Die Einstellungen sind in sechs Gruppen geordnet: Datenfelder, Uhrzeit & Datum, Statussymbole, Zifferblatt, Zeiger, Nachtmodus.
- **Am Handy**: Garmin Connect → Gerät → Displaydesigns bzw. Connect IQ → TooWatchFace → Einstellungen. Das funktioniert, sobald das Zifferblatt über den Connect IQ Store installiert ist.

Hinweise zu den Werten:
- **Werte 1:1 von Garmin** (Complications, Aktivitätsdaten, Systemstatus). Umgerechnet werden nur Einheiten (m/ft, °C/°F, km/mi, Pa/hPa, Minuten/Stunden). Aus dem Datum berechnet ist die Kalenderwoche (exakt nach ISO 8601); „Nächster Sonnenstand“ wählt zwischen Garmins Sonnenauf- und -untergang.
- **Aktivkalorien sind eine Schätzung:** Gesamtkalorien minus Grundumsatz seit Mitternacht, der Grundumsatz nach Mifflin-St Jeor aus Gewicht, Größe, Alter und Geschlecht im Benutzerprofil. Garmin Connect kann leicht abweichen.
- **Ziele der Erfüllungskreise:** Schritte und Etagen nutzen deine Garmin-Tagesziele, Intensitätsminuten das Garmin-Wochenziel. Für Gesamt- und Aktivkalorien stellst du das Ziel selbst ein („Ziel Gesamtkalorien“, „Ziel Aktivkalorien“), weil Garmin per API kein Kalorienziel liefert. Body Battery, Schlafwert, Stress, Uhrenakku und SpO2 laufen von 0 bis 100. Werte ohne Ziel zeigen einen vollen Kreis, die Herzfrequenz zeigt nie einen Kreis.
- Fehlt ein Messwert, steht **--** im Feld.
- Die vier Wettkampfprognosen teilen sich ein Icon; daneben steht das Kürzel 5K, 10K, HM oder M.

## Weiterentwickeln

| Datei | Inhalt |
| --- | --- |
| `tools/gen_options.py` | **Alle Einstellungen, Listen, Farben und Standardwerte.** Erzeugt Strings, Properties, `settings.xml`, `drawables.xml` und `source/Options.mc`. Nach jeder Änderung: `python tools/gen_options.py` |
| `source/Face.mc` | Zeichnen: Layout (Referenzraster 454 px), Cache, Zeiger, Always-on, Nachtmodus |
| `source/Metrics.mc` | Messwerte lesen und formatieren (Metrik-IDs wie in `METRICS` im Generator) |
| `source/SettingsMenu.mc` | Einstellungsmenü auf der Uhr |
| `resources/drawables/icons/*.svg` | Icons, 24 × 24 viewBox. **Weiß** wird zur Laufzeit eingefärbt, **Schwarz** bleibt als Aussparung. Die Bitmaps brauchen `automaticPalette="false"`, sonst ist Einfärben nicht erlaubt (der Generator setzt das bereits). |

Garmin stellt seine eigenen Symbole für Herz, Schritte usw. Entwicklern weder als Schriftart noch per API zur Verfügung, und die Markenrichtlinien untersagen das Kopieren. Die Icons hier sind deshalb eigene Zeichnungen im gleichen Stil.

## Lizenz

MIT, siehe [LICENSE](LICENSE). © 2026 Tobias Scheipel
