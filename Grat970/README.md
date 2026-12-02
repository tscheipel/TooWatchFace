# Grat 970

Ein analog-digitales Zifferblatt für die Garmin Forerunner 970. Die Startansicht kombiniert drei farbige Hilfszifferblätter mit Skelettzeigern, einer zweizeiligen Digitaluhr, Datum und Uhrenakku. Die Oberfläche ist deutschsprachig.

## Auf die Uhr kopieren

1. Schließe die Forerunner 970 mit einem USB-Datenkabel an den Computer an. Falls die Uhr nach dem USB-Modus fragt, wähle die Dateiübertragung (MTP).
2. Kopiere **bin/Grat970.prg** in den Ordner **GARMIN/APPS** im internen Speicher der Uhr. Unter Windows erscheint der Speicher im Explorer, unter macOS brauchst du ein MTP-fähiges Programm, etwa OpenMTP.
3. Trenne die Uhr. Halte auf dem Zifferblatt die mittlere linke Taste gedrückt, wähle **Displaydesign**, blättere zu **Grat 970** und wähle **Anwenden**. Unter **Neu hinzufügen** findest du weitere installierte Designs.
4. Zum Konfigurieren öffne bei **Grat 970** die Bearbeitungsoption. Im Menü wählst du Farbwelt, Datenfelder und Zeiger. Die Auswahl wird auf der Uhr gespeichert.

## Einstellungen

| Option | Auswahl |
| --- | --- |
| Farbwelt | Polar, Kupfer, Jade, Violett |
| Feld oben, links, unten | Jeweils Schritte, Kalorien, Herzfrequenz, Uhrenakku, Body Battery, Distanz in km oder gestiegene Stockwerke |
| Zeigerstil | Skelett oder massiv |
| Sekundenzeiger | Ein oder aus |
| Digitale Uhrzeit | Ein oder aus, im aktiven Modus. Das 12-/24-Stunden-Format folgt der Uhr. |

Die farbigen Bögen zeigen bei Schritten und Stockwerken den Anteil am Tagesziel, bei Akku und Body Battery den Prozentwert. Bei Puls, Kalorien und Distanz bildet der Verlauf einen dekorativen Rahmen. Fehlende Messwerte erscheinen als **--**. Der Puls stammt aus den letzten fünf Minuten, Body Battery aus den letzten 30 Minuten. Die Uhr liest die Daten beim Aktivieren und beim Minutenwechsel neu ein.

Im Always-on-Modus zeigt die Uhr ausschließlich die gedimmte Digitalzeit. Diese wechselt minütlich zwischen zwei Positionen. Die uhrweite Always-on-Einstellung steuert, ob das Display im Ruhezustand sichtbar bleibt.

## Vorschau auf Handy oder Computer

Öffne **Vorschau.html** in einem Browser. Du kannst dieselben Farbwelten, Datenfelder und Zeigerstile mit Beispieldaten ausprobieren. Einstellungen aus der Vorschau übernimmst du über das Menü auf deiner Uhr. Die HTML-Datei läuft offline.

## In VS Code bearbeiten

1. Installiere Garmins Connect IQ SDK Manager, das SDK und das Geräteprofil **Forerunner 970**. Installiere die Erweiterung **Monkey C** von Garmin in VS Code. Die Erweiterung führt dich durch die Einrichtung deines eigenen Entwicklerschlüssels.
2. Öffne den Ordner mit **monkey.jungle** in VS Code. Starte die Simulator-Konfiguration mit **F5**.
3. In **source/Dial.mc** stehen Farbpaletten, Positionen, Zeigerformen und Zeichencode. **source/DialInk.mc** enthält die Grafikfunktionen und Schriftgrößen. **source/GratView.mc** liest Uhrzeit und Messwerte. Standardwerte stehen in **resources/properties/properties.xml**, Menüs und Auswahlmöglichkeiten in **source/Settings.mc**.
4. Zum Erzeugen einer eigenen Uhrendatei wähle in der Befehlspalette **Monkey C: Build for Device** und das Ziel **fr970**. Kopiere die erzeugte PRG-Datei wie oben auf deine Uhr.

[Garmin SDK und VS-Code-Einrichtung](https://developer.garmin.com/connect-iq/sdk/) · [Garmins Anleitung für lokale Installation](https://developer.garmin.com/connect-iq/connect-iq-basics/your-first-app/) · [Handbuch der Forerunner 970](https://www8.garmin.com/manuals/webhelp/GUID-025D75CF-3445-49E1-8D81-1AA74AB4E00F/DE-DE/GUID-2EA4B09F-BC09-4EA6-BA87-5911680F66BE.html)
