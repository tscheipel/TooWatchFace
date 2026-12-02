# TooWatchFace

Analog-digitales Zifferblatt für die **Garmin Forerunner 970** (454 × 454 px, AMOLED), angelehnt an den Aufbau von „Summit Watch Face V2“: drei große Datenkreise, zwei kleine Felder, zweizeilige Digitaluhr unter den Zeigern. Alles ist einstellbar, der Stromverbrauch ist so niedrig wie möglich.

![Vorschau im Simulator](docs/preview.png)

## Funktionen

- **3 Hauptfelder** (oben, links, unten), je mit Wert, Farbe und Kreis: aus, Erfüllungskreis (Fortschritt zum Ziel bzw. Bereich) oder voller Kreis.
- **2 kleine Felder** über und unter dem linken Kreis.
- **27 Werte** für jedes Feld: Schritte, Aktivkalorien, Gesamtkalorien, Herzfrequenz, Ruhepuls, Body Battery, Stress, Höhe, Etagen, Intensitätsminuten, Distanz heute, Uhrenakku, Akku-Restlaufzeit, Benachrichtigungen, Sonnenaufgang, Sonnenuntergang, nächster Sonnenstand, Temperatur, Luftdruck, Pulsoxymetrie, Atemfrequenz, Erholungszeit, VO2max Laufen, Laufdistanz Woche, Raddistanz Woche, Kalenderwoche, nächster Termin. Jedes Feld kann auch leer bleiben.
- **Eigene Icons im Garmin-Stil**: Schuh, Flamme, Herz mit EKG, Stresskopf, Berg und weitere. Sie werden zur Laufzeit in der Feldfarbe eingefärbt.
- **Digitaluhr**: zweizeilig (Stunde über Minute), einzeilig oder aus. Stunden- und Minutenfarbe sind getrennt wählbar, 12/24 h folgt der Uhr.
- **Datum** in 6 Formaten („Nov 29“, „29 Nov“, „Sa 29“, „Sa 29.11.“, „29.11.“, „Sa 29 Nov“) oder aus. Wochentag und Monat kommen in der Systemsprache der Uhr.
- **Akkuanzeige unter dem Datum**, sobald der Akku unter eine einstellbare Schwelle fällt (10–50 %), oder immer. Ab 15 % wird sie rot.
- **Statussymbole über der Digitaluhr**: Wecker gestellt, Nicht stören, Bluetooth getrennt, Benachrichtigungen. Jedes ist einzeln abschaltbar.
- **Zifferblatt**: Stundenmarken (Striche, lange Striche, Punkte, Striche + Ziffern, aus), Minutenmarken (Striche, Punkte, aus), Lünettenring in Wunschfarbe oder aus.
- **Zeiger**: Stab, Schwert oder Skelett, mit eigenen Farben. Sekundenzeiger in Wunschfarbe oder aus.
- **Nachtmodus**: gedimmt oder rot, während der Schlafenszeit laut Uhr oder in einem eigenen Zeitfenster.
- **Always-on**: nur 12 Marken und dünne graue Zeiger, unter 2 % leuchtende Pixel. Das Bild wandert jede Minute um bis zu 3 px gegen Einbrennen.

## Sparsam gebaut

- Zifferblatt, Felder, Digitaluhr und Zeiger werden nur **einmal pro Minute** (und beim Aufwecken) in einen Bildpuffer gezeichnet. In den übrigen Sekunden kopiert die Uhr nur diesen Puffer und zeichnet bei Bedarf den Sekundenzeiger.
- Messwerte werden nur für die **angezeigten** Felder gelesen, einmal pro Minute und nur im aktiven Modus. Quelle ist vor allem Garmins Complications-Schnittstelle. Dort liegen die Werte bereits vor, Sensoren werden nicht abgefragt.
- Der Always-on-Modus liest keine Daten und zeichnet nur ein paar Linien.
- Kein Hintergrunddienst, keine Webabfragen, kein `onPartialUpdate`. Speicherbedarf rund 38 KB von 128 KB.

## Auf die Uhr bringen

1. Installiere in VS Code die Erweiterung **Monkey C** von Garmin sowie im **Connect IQ SDK Manager** das aktuelle SDK und das Gerät **Forerunner 970**. Die Erweiterung hilft beim Erzeugen deines Entwicklerschlüssels.
2. Öffne diesen Ordner in VS Code und wähle in der Befehlspalette **Monkey C: Build for Device** → **fr970**.
3. Schließe die Uhr per USB an und kopiere die erzeugte `.prg`-Datei in den Ordner **GARMIN/APPS**.
4. Auf der Uhr: Zifferblatt gedrückt halten → **Displaydesign** → **TooWatchFace** → **Anwenden**.

Im Simulator startest du das Zifferblatt mit **F5**.

## Einstellen

- **Auf der Uhr**: Zifferblatt gedrückt halten → Displaydesign → TooWatchFace → **Anpassen**. Die Einstellungen sind in sechs Gruppen geordnet: Datenfelder, Uhrzeit & Datum, Statussymbole, Zifferblatt, Zeiger, Nachtmodus.
- **Am Handy**: Garmin Connect → Gerät → Displaydesigns bzw. Connect IQ → TooWatchFace → Einstellungen. Das funktioniert, sobald das Zifferblatt über den Connect IQ Store installiert ist.

Hinweise zu den Werten:
- **Aktivkalorien** = Gesamtkalorien minus Grundumsatz seit Mitternacht. Der Grundumsatz wird mit der Mifflin-St-Jeor-Formel aus Gewicht, Größe, Alter und Geschlecht im Benutzerprofil berechnet. Garmins eigene Zahl kann daher leicht abweichen. Das Ziel für den Erfüllungskreis stellst du unter „Ziel Aktivkalorien“ ein.
- Den Erfüllungskreis gibt es für Schritte, Aktivkalorien, Etagen und Intensitätsminuten (jeweils Tagesziel), für Body Battery, Stress, Akku und SpO2 (in %) und für die Herzfrequenz (bezogen auf die Maximalherzfrequenz). Bei Werten ohne Ziel zeigt er einen vollen Kreis.
- Fehlt ein Messwert, steht **--** im Feld.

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
