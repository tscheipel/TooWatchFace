#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Tobias Scheipel
# SPDX-License-Identifier: MIT
"""Single source of truth for all TooWatchFace settings.

Labels in the tables are German; English texts come from EN below.

Generates from the tables below:
  resources/strings/strings.xml        menu and Connect-app texts (English, default)
  resources-deu/strings/strings.xml    the same texts in German
  resources/properties/properties.xml  stored values with defaults
  resources/settings/settings.xml      Garmin Connect app settings page
  resources/drawables/drawables.xml    icon bitmaps (scaled per device)
  resources/configs/watchface.xml      native watch face editor (styles, slots, colours)
  source/Options.mc                    option indexes, defaults, value names, menu tables

Run after every change:  python tools/gen_options.py
Stored values are list positions, so lists may only grow at the end. The run
checks this against tools/lists.lock.json; after a deliberate change (which
remaps saved settings) run it once with --relock.
"""
import json
import re
import sys
from pathlib import Path
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parent.parent

APP_NAME = "TooWatchFace"

# Colour palette shared by every colour option: (label, RGB).
# Hues follow the dark-mode system colours of current phone/watch UIs: similar
# perceived brightness across hues, saturated enough for AMOLED, readable as
# text on black. Neutrals cover text, ticks and quiet elements.
COLORS = [
    ("Weiß", 0xFFFFFF), ("Warmweiß", 0xFFF0DC), ("Hellgrau", 0xE3E6E8),
    ("Silber", 0xC5CED6),
    ("Grau", 0x6E7A86), ("Dunkelgrau", 0x2E353C),
    ("Rot", 0xFF3B30), ("Orange", 0xFF8A00), ("Bernstein", 0xFFB300),
    ("Gelb", 0xFFD60A), ("Limette", 0xA8E000), ("Grün", 0x30D158),
    ("Türkis", 0x3CC8B4), ("Cyan", 0x40C8F5), ("Eisblau", 0x8DB9F5),
    ("Blau", 0x2F8CFF), ("Violett", 0x9F6BFF), ("Lavendel", 0xB49CDF),
    ("Pink", 0xFF4F9A), ("Magenta", 0xE040FB),
]
C = {name: i for i, (name, _) in enumerate(COLORS)}

# Data fields: (label, icon, enum name). The enum names become Met.<NAME>
# in source/Options.mc and are used by Metrics.mc; the list order is the
# order in the menus and the stored property value.
METRICS = [
    ("Leer", None, "NONE"),
    ("Schritte", "steps", "STEPS"),
    ("Gesamtkalorien", "totalcal", "TOTAL_CAL"),
    ("Aktivkalorien", "activecal", "ACTIVE_CAL"),
    ("Herzfrequenz", "hr", "HEART_RATE"),
    ("Ruhepuls", "resthr", "RESTING_HR"),
    ("Body Battery", "bodybattery", "BODY_BATTERY"),
    ("Schlafwert", "sleep", "SLEEP_SCORE"),
    ("Stress", "stress", "STRESS"),
    ("Höhe", "altitude", "ALTITUDE"),
    ("Höhenmeter heute", "ascent", "ASCENT"),
    ("Etagen", "floors", "FLOORS"),
    ("Intensitätsminuten", "intensity", "INTENSITY"),
    ("Distanz heute", "distance", "DISTANCE"),
    ("Uhrenakku", "battery", "BATTERY"),
    ("Akku-Restlaufzeit", "battdays", "BATTERY_DAYS"),
    ("Benachrichtigungen", "notify", "NOTIFICATIONS"),
    ("Sonnenaufgang", "sunrise", "SUNRISE"),
    ("Sonnenuntergang", "sunset", "SUNSET"),
    ("Nächster Sonnenstand", "sunrise", "NEXT_SUN"),
    ("Temperatur", "temp", "TEMPERATURE"),
    ("Luftdruck", "pressure", "PRESSURE"),
    ("Pulsoxymetrie", "spo2", "SPO2"),
    ("Atemfrequenz", "resp", "RESPIRATION"),
    ("Erholungszeit", "recovery", "RECOVERY"),
    ("VO2max Laufen", "vo2", "VO2MAX"),
    ("VO2max Rad", "vo2bike", "VO2MAX_BIKE"),
    ("Trainingsstatus", "training", "TRAINING_STATUS"),
    ("Prognose 5 km", "race", "RACE_5K"),
    ("Prognose 10 km", "race", "RACE_10K"),
    ("Prognose Halbmarathon", "race", "RACE_HALF"),
    ("Prognose Marathon", "race", "RACE_FULL"),
    ("Laufdistanz Woche", "run", "RUN_WEEK"),
    ("Raddistanz Woche", "bike", "BIKE_WEEK"),
    ("Kalenderwoche", "week", "WEEK_NUMBER"),
    ("Nächster Termin", "event", "NEXT_EVENT"),
]
M = {m[0]: i for i, m in enumerate(METRICS)}

# Metrics the native watch face editor can pick (exact 1:1 complications).
# Values without a complication (active calories, distance, ascent, ...) stay
# menu-only.
EDITOR_TYPE = {
    "STEPS": "STEPS", "TOTAL_CAL": "CALORIES", "HEART_RATE": "HEART_RATE",
    "BODY_BATTERY": "BODY_BATTERY", "SLEEP_SCORE": "SLEEP_SCORE", "STRESS": "STRESS",
    "ALTITUDE": "ALTITUDE", "FLOORS": "FLOORS_CLIMBED", "INTENSITY": "INTENSITY_MINUTES",
    "BATTERY": "BATTERY", "NOTIFICATIONS": "NOTIFICATION_COUNT", "SUNRISE": "SUNRISE",
    "SUNSET": "SUNSET", "TEMPERATURE": "CURRENT_TEMPERATURE", "PRESSURE": "SEA_LEVEL_PRESSURE",
    "SPO2": "PULSE_OX", "RESPIRATION": "RESPIRATION_RATE", "RECOVERY": "RECOVERY_TIME",
    "VO2MAX": "VO2MAX_RUN", "VO2MAX_BIKE": "VO2MAX_BIKE", "TRAINING_STATUS": "TRAINING_STATUS",
    "RACE_5K": "RACE_PREDICTOR_5K", "RACE_10K": "RACE_PREDICTOR_10K",
    "RACE_HALF": "RACE_PREDICTOR_HALF_MARATHON", "RACE_FULL": "RACE_PREDICTOR_MARATHON",
    "RUN_WEEK": "WEEKLY_RUN_DISTANCE", "BIKE_WEEK": "WEEKLY_BIKE_DISTANCE",
    "NEXT_EVENT": "CALENDAR_EVENTS",
}

# Long press on a field opens the Garmin view of this complication
# (closest match where a value has no own view; None = nothing happens).
PRESS_TARGET = {
    "STEPS": "STEPS", "TOTAL_CAL": "CALORIES", "ACTIVE_CAL": "CALORIES",
    "HEART_RATE": "HEART_RATE", "RESTING_HR": "HEART_RATE", "BODY_BATTERY": "BODY_BATTERY",
    "SLEEP_SCORE": "SLEEP_SCORE", "STRESS": "STRESS", "ALTITUDE": "ALTITUDE",
    "ASCENT": "FLOORS_CLIMBED", "FLOORS": "FLOORS_CLIMBED", "INTENSITY": "INTENSITY_MINUTES",
    "DISTANCE": "STEPS", "BATTERY": "BATTERY", "BATTERY_DAYS": "BATTERY",
    "NOTIFICATIONS": "NOTIFICATION_COUNT", "SUNRISE": "SUNRISE", "SUNSET": "SUNSET",
    "NEXT_SUN": "SUNRISE", "TEMPERATURE": "CURRENT_WEATHER", "PRESSURE": "SEA_LEVEL_PRESSURE",
    "SPO2": "PULSE_OX", "RESPIRATION": "RESPIRATION_RATE", "RECOVERY": "RECOVERY_TIME",
    "VO2MAX": "VO2MAX_RUN", "VO2MAX_BIKE": "VO2MAX_BIKE", "TRAINING_STATUS": "TRAINING_STATUS",
    "RACE_5K": "RACE_PREDICTOR_5K", "RACE_10K": "RACE_PREDICTOR_10K",
    "RACE_HALF": "RACE_PREDICTOR_HALF_MARATHON", "RACE_FULL": "RACE_PREDICTOR_MARATHON",
    "RUN_WEEK": "WEEKLY_RUN_DISTANCE", "BIKE_WEEK": "WEEKLY_BIKE_DISTANCE",
    "WEEK_NUMBER": "CALENDAR_EVENTS", "NEXT_EVENT": "CALENDAR_EVENTS",
}

# Colour themes. Selecting one writes all role colours at once; afterwards
# single colours can still be changed (the theme then counts as "Eigene").
# Design rules: one leading hue family, values and digits in a light neutral or
# light tint, quiet ticks, one contrasting accent for the second hand.
THEME_ROLES = ["f1c", "f2c", "f3c", "s1c", "s2c", "vc", "hc", "mc", "dc", "dy",
               "sc", "hk", "mk", "hh", "mh", "sh"]
THEMES = [
    # name       f1        f2          f3        s1          s2          values      hour       minute     date        day        status    hTicks      mTicks        hHand     mHand     second
    ("Standard", ["Grün", "Orange", "Rot", "Eisblau", "Eisblau", "Hellgrau", "Grün", "Weiß", "Grün", "Weiß", "Silber", "Hellgrau", "Grau", "Silber", "Weiß", "Rot"]),
    ("Summit", ["Türkis", "Lavendel", "Lavendel", "Eisblau", "Eisblau", "Eisblau", "Türkis", "Weiß", "Türkis", "Weiß", "Silber", "Eisblau", "Grau", "Silber", "Weiß", "Rot"]),
    ("Polar", ["Eisblau", "Cyan", "Blau", "Eisblau", "Eisblau", "Weiß", "Eisblau", "Weiß", "Eisblau", "Weiß", "Silber", "Silber", "Grau", "Silber", "Weiß", "Orange"]),
    ("Glut", ["Orange", "Bernstein", "Rot", "Bernstein", "Bernstein", "Warmweiß", "Orange", "Warmweiß", "Orange", "Warmweiß", "Bernstein", "Bernstein", "Grau", "Warmweiß", "Warmweiß", "Gelb"]),
    ("Wald", ["Grün", "Limette", "Türkis", "Limette", "Limette", "Weiß", "Grün", "Weiß", "Limette", "Weiß", "Silber", "Grün", "Grau", "Silber", "Weiß", "Orange"]),
    ("Lavendel", ["Lavendel", "Pink", "Violett", "Lavendel", "Lavendel", "Weiß", "Lavendel", "Weiß", "Pink", "Weiß", "Silber", "Lavendel", "Grau", "Silber", "Weiß", "Türkis"]),
    ("Neon", ["Magenta", "Cyan", "Limette", "Cyan", "Magenta", "Weiß", "Cyan", "Weiß", "Magenta", "Weiß", "Silber", "Cyan", "Dunkelgrau", "Weiß", "Weiß", "Gelb"]),
    ("Mono", ["Silber", "Silber", "Silber", "Silber", "Silber", "Weiß", "Weiß", "Silber", "Silber", "Weiß", "Silber", "Weiß", "Dunkelgrau", "Weiß", "Weiß", "Rot"]),
]
STD = dict(zip(THEME_ROLES, THEMES[0][1]))


# Small status icons (separate, smaller bitmaps): S_<name>
STATUS_ICONS = ["alarm", "dnd", "btoff", "notify", "battery"]

HOURS = ["%d:00" % h for h in range(24)]

# Font size steps in percent of the normal size (100 % = default look).
SCALES = list(range(70, 135, 5))

# Calorie goals (Garmin offers no calorie goal via the API).
TOTAL_GOALS = [1500, 1800, 2000, 2200, 2400, 2500, 2600, 2800, 3000, 3200, 3500, 4000]
ACTIVE_GOALS = [200, 300, 400, 500, 600, 700, 800, 1000, 1200, 1500]

# Battery shown below the date when it is under this many percent (0 = off, 101 = always).
BATT_LIMITS = [0, 10, 15, 20, 25, 30, 50, 101]

# Length of the bright head of a turning over-fulfilment lap, in degrees (0 = off).
OVER_CORE_DEG = [0, 60, 120, 180]

# Choice lists: name -> labels
LISTS = {
    "METRIC": [m[0] for m in METRICS],
    "COLOR": [c[0] for c in COLORS],
    "COLOR_OFF": ["Aus"] + [c[0] for c in COLORS],
    "THEME": ["Eigene"] + [t[0] for t in THEMES],
    "RING": ["Aus", "Erfüllungskreis", "Voller Kreis"],
    "ONOFF": ["Aus", "Ein"],
    "GOALRING": ["Verlauf", "Voll"],
    "OVERRING": ["Aus", "Weiterlaufen"],
    "OVERICON": ["Aus", "Haken + Faktor", "Prozent", "Icon-Haken", "Icon-Faktor", "Faktor unter Wert"],
    "OVERGRAD": ["Neustart oben", "Mitdrehen 360°", "Mitdrehen 540°"],
    "OVERCORE": ["Aus"] + ["%d°" % d for d in OVER_CORE_DEG[1:]],
    "SCALE": ["%d %%" % v for v in SCALES],
    "KCAL_TOTAL": ["%d kcal" % g for g in TOTAL_GOALS],
    "KCAL_ACTIVE": ["%d kcal" % g for g in ACTIVE_GOALS],
    "DIGITAL": ["Aus", "Zweizeilig", "Einzeilig"],
    "DATE": ["Aus", "Nov 29", "29 Nov", "Sa 29", "Sa 29.11.", "29.11.", "Sa 29 Nov"],
    "BATT": ["Aus"] + ["unter %d %%" % v for v in BATT_LIMITS[1:-1]] + ["Immer"],
    "HTICKS": ["Aus", "Striche", "Lange Striche", "Punkte", "Striche + Ziffern"],
    "MTICKS": ["Aus", "Striche", "Punkte"],
    "HANDS": ["Modern", "Stab", "Schwert", "Skelett"],
    "TSTYLE": ["Fett", "Schlank"],
    "NIGHT": ["Aus", "Gedimmt", "Rot"],
    "NFROM": ["Schlafenszeit (Uhr)"] + HOURS,
    "NTO": ["Weckzeit (Uhr)"] + HOURS,
}

# Settings: (key, enum name, title, list, default, group)
GROUPS = ["Farbschema", "Datenfelder", "Uhrzeit & Datum", "Statussymbole", "Zifferblatt",
          "Zeiger", "Nachtmodus", "Schriftgrößen", "Übererfüllung"]
OPTIONS = [
    ("f1d", "F1_DATA", "Feld oben: Wert", "METRIC", M["Schritte"], 0),
    ("f1r", "F1_RING", "Feld oben: Kreis", "RING", 1, 0),
    ("f1c", "F1_COLOR", "Feld oben: Farbe", "COLOR", C[STD["f1c"]], 0),
    ("f2d", "F2_DATA", "Feld links: Wert", "METRIC", M["Gesamtkalorien"], 0),
    ("f2r", "F2_RING", "Feld links: Kreis", "RING", 1, 0),
    ("f2c", "F2_COLOR", "Feld links: Farbe", "COLOR", C[STD["f2c"]], 0),
    ("f3d", "F3_DATA", "Feld unten: Wert", "METRIC", M["Herzfrequenz"], 0),
    ("f3r", "F3_RING", "Feld unten: Kreis", "RING", 0, 0),
    ("f3c", "F3_COLOR", "Feld unten: Farbe", "COLOR", C[STD["f3c"]], 0),
    ("s1d", "S1_DATA", "Klein oben: Wert", "METRIC", M["Höhe"], 0),
    ("s1c", "S1_COLOR", "Klein oben: Farbe", "COLOR", C[STD["s1c"]], 0),
    ("s2d", "S2_DATA", "Klein unten: Wert", "METRIC", M["Body Battery"], 0),
    ("s2c", "S2_COLOR", "Klein unten: Farbe", "COLOR", C[STD["s2c"]], 0),
    ("vc", "VALUE_COLOR", "Farbe der Werte", "COLOR", C[STD["vc"]], 0),
    ("fb", "FIELD_BG", "Feldhintergrund", "ONOFF", 1, 0),
    ("og", "GOAL_RING", "Ring bei erreichtem Ziel", "GOALRING", 0, 7),
    ("ov", "OVER_RING", "Übererfüllung Ring", "OVERRING", 0, 7),
    ("ogr", "OVER_GRAD", "Verlauf bei Übererfüllung", "OVERGRAD", 0, 7),
    ("ogk", "OVER_CORE", "Heller Kopf bei Mitdrehen", "OVERCORE", 0, 7),
    ("oi", "OVER_ICON", "Übererfüllung Zusatzicon", "OVERICON", 0, 7),
    ("tg", "TOTAL_CAL_GOAL", "Ziel Gesamtkalorien", "KCAL_TOTAL", TOTAL_GOALS.index(2500), 0),
    ("ag", "ACTIVE_CAL_GOAL", "Ziel Aktivkalorien", "KCAL_ACTIVE", ACTIVE_GOALS.index(500), 0),
    ("dg", "DIGITAL", "Digitaluhr", "DIGITAL", 1, 1),
    ("hc", "HOUR_COLOR", "Farbe Stunden", "COLOR", C[STD["hc"]], 1),
    ("mc", "MIN_COLOR", "Farbe Minuten", "COLOR", C[STD["mc"]], 1),
    ("ts", "TIME_STYLE", "Schrift Uhrzeit", "TSTYLE", 0, 1),
    ("hz", "HOUR_ZERO", "Stunde zweistellig", "ONOFF", 1, 1),
    ("df", "DATE_FORMAT", "Datum", "DATE", 1, 1),
    ("dz", "DATE_ZERO", "Datum zweistellig", "ONOFF", 1, 1),
    ("dc", "DATE_COLOR", "Farbe Monat/Wochentag", "COLOR", C[STD["dc"]], 1),
    ("dy", "DAY_COLOR", "Farbe Tag", "COLOR", C[STD["dy"]], 1),
    ("bt", "BATT_LIMIT", "Akku unter Datum", "BATT", 3, 1),
    ("al", "SHOW_ALARM", "Wecker", "ONOFF", 1, 2),
    ("dn", "SHOW_DND", "Nicht stören", "ONOFF", 1, 2),
    ("bl", "SHOW_BT", "Bluetooth getrennt", "ONOFF", 1, 2),
    ("nt", "SHOW_NOTIFY", "Benachrichtigungen", "ONOFF", 0, 2),
    ("sc", "STATUS_COLOR", "Farbe Symbole", "COLOR", C[STD["sc"]], 2),
    ("ht", "HOUR_TICKS", "Stundenmarken", "HTICKS", 1, 3),
    ("hk", "HOUR_TICK_COLOR", "Farbe Stundenmarken", "COLOR", C[STD["hk"]], 3),
    ("mt", "MIN_TICKS", "Minutenmarken", "MTICKS", 1, 3),
    ("mk", "MIN_TICK_COLOR", "Farbe Minutenmarken", "COLOR", C[STD["mk"]], 3),
    ("hs", "HAND_STYLE", "Zeigerstil", "HANDS", 0, 4),
    ("hh", "HOUR_HAND", "Farbe Stundenzeiger", "COLOR", C[STD["hh"]], 4),
    ("mh", "MIN_HAND", "Farbe Minutenzeiger", "COLOR", C[STD["mh"]], 4),
    ("sh", "SEC_HAND", "Sekundenzeiger", "COLOR_OFF", C[STD["sh"]] + 1, 4),
    ("nm", "NIGHT_MODE", "Nachtmodus", "NIGHT", 0, 5),
    ("nf", "NIGHT_FROM", "Nacht ab", "NFROM", 0, 5),
    ("nu", "NIGHT_TO", "Nacht bis", "NTO", 0, 5),
    ("z1", "F1_SIZE", "Schriftgröße Feld oben", "SCALE", SCALES.index(100), 6),
    ("z2", "F2_SIZE", "Schriftgröße Feld links", "SCALE", SCALES.index(100), 6),
    ("z3", "F3_SIZE", "Schriftgröße Feld unten", "SCALE", SCALES.index(100), 6),
    ("z4", "S1_SIZE", "Schriftgröße Klein oben", "SCALE", SCALES.index(100), 6),
    ("z5", "S2_SIZE", "Schriftgröße Klein unten", "SCALE", SCALES.index(100), 6),
    ("zt", "TIME_SIZE", "Schriftgröße Uhrzeit", "SCALE", SCALES.index(100), 6),
    ("zd", "DATE_SIZE", "Schriftgröße Datum", "SCALE", SCALES.index(100), 6),
]

OPTIONS = [("th", "THEME", "Farbschema", "THEME", 1, 0)] + \
    [o[:5] + (o[5] + 1,) for o in OPTIONS]

LIST_NAMES = list(LISTS)

# Names for the list values the code tests for; they become Opt.<NAME> = position.
# A list may name only its first values.
VALUE_NAMES = {
    "THEME": ["THEME_CUSTOM"],
    "COLOR_OFF": ["COLOR_NONE"],
    "ONOFF": ["OFF", "ON"],
    "RING": ["RING_OFF", "RING_GOAL", "RING_FULL"],
    "GOALRING": ["GOAL_GRADIENT", "GOAL_SOLID"],
    "OVERRING": ["OVER_OFF", "OVER_RUN"],
    "OVERICON": ["ICON_OFF", "ICON_CHECK_FACTOR", "ICON_PERCENT", "ICON_BADGE_CHECK",
                 "ICON_BADGE_FACTOR", "ICON_FACTOR_BELOW"],
    "OVERGRAD": ["GRAD_RESTART", "GRAD_TURN_360", "GRAD_TURN_540"],
    "DIGITAL": ["DIGITAL_OFF", "DIGITAL_TWO_LINES", "DIGITAL_ONE_LINE"],
    "DATE": ["DATE_OFF", "DATE_MON_DAY", "DATE_DAY_MON", "DATE_WD_DAY", "DATE_WD_DAY_NUM",
             "DATE_DAY_NUM", "DATE_WD_DAY_MON"],
    "HTICKS": ["HT_OFF", "HT_BARS", "HT_LONG_BARS", "HT_DOTS", "HT_NUMERALS"],
    "MTICKS": ["MT_OFF", "MT_LINES", "MT_DOTS"],
    "HANDS": ["HAND_MODERN", "HAND_STICK", "HAND_SWORD", "HAND_SKELETON"],
    "TSTYLE": ["TIME_BOLD", "TIME_SLIM"],
    "NIGHT": ["NIGHT_OFF", "NIGHT_DIM", "NIGHT_RED"],
    "NFROM": ["NIGHT_PROFILE"],
}
# Palette entries the code uses directly.
COLOR_NAMES = {"COLOR_RED": "Rot"}

# English texts for the menus and the Connect-app settings, keyed by the German
# label above. English is the default language (resources/strings, also used for
# every language without its own folder); German lives in resources-deu.
# Labels that read the same in both languages (names, numbers, units) need no
# entry: see SAME and NEUTRAL below. A missing translation stops the generator.
EN = {
    # groups
    "Farbschema": "Colour theme", "Datenfelder": "Data fields", "Uhrzeit & Datum": "Time & date",
    "Statussymbole": "Status icons", "Zifferblatt": "Dial", "Zeiger": "Hands",
    "Nachtmodus": "Night mode", "Schriftgrößen": "Font sizes", "Übererfüllung": "Beyond the goal",
    # option titles
    "Feld oben: Wert": "Top field: value", "Feld oben: Kreis": "Top field: ring",
    "Feld oben: Farbe": "Top field: colour",
    "Feld links: Wert": "Left field: value", "Feld links: Kreis": "Left field: ring",
    "Feld links: Farbe": "Left field: colour",
    "Feld unten: Wert": "Bottom field: value", "Feld unten: Kreis": "Bottom field: ring",
    "Feld unten: Farbe": "Bottom field: colour",
    "Klein oben: Wert": "Small top: value", "Klein oben: Farbe": "Small top: colour",
    "Klein unten: Wert": "Small bottom: value", "Klein unten: Farbe": "Small bottom: colour",
    "Farbe der Werte": "Value colour", "Feldhintergrund": "Field background",
    "Ring bei erreichtem Ziel": "Ring at goal", "Übererfüllung Ring": "Ring beyond goal",
    "Verlauf bei Übererfüllung": "Gradient beyond goal", "Heller Kopf bei Mitdrehen": "Bright head when rotating",
    "Übererfüllung Zusatzicon": "Beyond-goal marker",
    "Ziel Gesamtkalorien": "Total calories goal", "Ziel Aktivkalorien": "Active calories goal",
    "Digitaluhr": "Digital time", "Farbe Stunden": "Hour colour", "Farbe Minuten": "Minute colour",
    "Schrift Uhrzeit": "Time font", "Stunde zweistellig": "Two-digit hour", "Datum": "Date",
    "Datum zweistellig": "Two-digit date", "Farbe Monat/Wochentag": "Month/weekday colour",
    "Farbe Tag": "Day colour", "Akku unter Datum": "Battery below date",
    "Wecker": "Alarm", "Nicht stören": "Do not disturb", "Bluetooth getrennt": "Bluetooth off",
    "Farbe Symbole": "Icon colour",
    "Stundenmarken": "Hour marks", "Farbe Stundenmarken": "Hour mark colour",
    "Minutenmarken": "Minute marks", "Farbe Minutenmarken": "Minute mark colour",
    "Zeigerstil": "Hand style", "Farbe Stundenzeiger": "Hour hand colour",
    "Farbe Minutenzeiger": "Minute hand colour", "Sekundenzeiger": "Second hand",
    "Nacht ab": "Night from", "Nacht bis": "Night until",
    "Schriftgröße Feld oben": "Font size top field", "Schriftgröße Feld links": "Font size left field",
    "Schriftgröße Feld unten": "Font size bottom field", "Schriftgröße Klein oben": "Font size small top",
    "Schriftgröße Klein unten": "Font size small bottom", "Schriftgröße Uhrzeit": "Font size time",
    "Schriftgröße Datum": "Font size date",
    # data fields
    "Leer": "Empty", "Schritte": "Steps", "Gesamtkalorien": "Total calories",
    "Aktivkalorien": "Active calories", "Herzfrequenz": "Heart rate", "Ruhepuls": "Resting heart rate",
    "Schlafwert": "Sleep score", "Höhe": "Altitude", "Höhenmeter heute": "Ascent today",
    "Etagen": "Floors climbed", "Intensitätsminuten": "Intensity minutes",
    "Distanz heute": "Distance today", "Uhrenakku": "Watch battery",
    "Akku-Restlaufzeit": "Battery days left", "Benachrichtigungen": "Notifications",
    "Sonnenaufgang": "Sunrise", "Sonnenuntergang": "Sunset", "Nächster Sonnenstand": "Next sunrise/sunset",
    "Temperatur": "Temperature", "Luftdruck": "Pressure", "Pulsoxymetrie": "Pulse Ox",
    "Atemfrequenz": "Respiration", "Erholungszeit": "Recovery time",
    "VO2max Laufen": "VO2 max running", "VO2max Rad": "VO2 max cycling",
    "Trainingsstatus": "Training status", "Prognose 5 km": "Race time 5 km",
    "Prognose 10 km": "Race time 10 km", "Prognose Halbmarathon": "Race time half marathon",
    "Prognose Marathon": "Race time marathon", "Laufdistanz Woche": "Running distance week",
    "Raddistanz Woche": "Cycling distance week", "Kalenderwoche": "Week number",
    "Nächster Termin": "Next event",
    # colours (also theme names where they match)
    "Weiß": "White", "Warmweiß": "Warm white", "Hellgrau": "Light grey", "Silber": "Silver",
    "Grau": "Grey", "Dunkelgrau": "Dark grey", "Rot": "Red", "Bernstein": "Amber",
    "Gelb": "Yellow", "Limette": "Lime", "Grün": "Green", "Türkis": "Turquoise",
    "Eisblau": "Ice blue", "Blau": "Blue", "Violett": "Violet", "Lavendel": "Lavender",
    # themes
    "Glut": "Ember", "Wald": "Forest",
    # choices
    "Aus": "Off", "Ein": "On", "Eigene": "Custom", "Erfüllungskreis": "Goal ring",
    "Voller Kreis": "Full ring", "Verlauf": "Gradient", "Voll": "Solid", "Weiterlaufen": "Keep going",
    "Haken + Faktor": "Check + factor", "Prozent": "Percent", "Icon-Haken": "Icon check",
    "Icon-Faktor": "Icon factor", "Faktor unter Wert": "Factor below value",
    "Neustart oben": "Restart at top", "Mitdrehen 360°": "Rotate 360°", "Mitdrehen 540°": "Rotate 540°",
    "Zweizeilig": "Two lines", "Einzeilig": "One line",
    "Sa 29": "Sat 29", "Sa 29.11.": "Sat 29.11.", "Sa 29 Nov": "Sat 29 Nov",
    "Immer": "Always",
    "Striche": "Lines", "Lange Striche": "Long lines", "Punkte": "Dots",
    "Striche + Ziffern": "Lines + numerals",
    "Stab": "Baton", "Schwert": "Sword", "Skelett": "Skeleton",
    "Fett": "Bold", "Schlank": "Slim", "Gedimmt": "Dimmed",
    "Schlafenszeit (Uhr)": "Sleep time (watch)", "Weckzeit (Uhr)": "Wake time (watch)",
}
# Spelled the same in English.
SAME = {"Body Battery", "Stress", "Standard", "Summit", "Polar", "Neon", "Mono", "Modern",
        "Orange", "Cyan", "Pink", "Magenta", "Nov 29", "29 Nov", "29.11."}
NEUTRAL = re.compile(r"^[\d .:%°]+( kcal)?$")
EN.update({"unter %d %%" % v: "below %d %%" % v for v in BATT_LIMITS[1:-1]})


def en(text):
    """English text for a German label (raises if a translation is missing)."""
    if text in EN:
        return EN[text]
    if text in SAME or NEUTRAL.match(text):
        return text
    raise KeyError("no English text for %r - add it to EN in tools/gen_options.py" % text)


def sid(text):
    """String-resource id for a label ("%" and "°" spelled out, so "120 %" and "120°" differ)."""
    text = text.replace("%", " pct").replace("°", " deg")
    out = "".join(ch if ch.isascii() and ch.isalnum() else "_" for ch in text)
    return "S_" + re.sub("_+", "_", out).strip("_")


def all_labels():
    """Every list label once, by string id (ids must not clash)."""
    seen = {}
    for name in LIST_NAMES:
        for label in LISTS[name]:
            other = seen.setdefault(sid(label), label)
            assert other == label, "string id clash: %r and %r both give %s" % (other, label, sid(label))
    return seen


def check():
    """Consistency checks the hand-written code relies on."""
    idx = {o[1]: i for i, o in enumerate(OPTIONS)}
    # Face.mc addresses the field options as F1_* + 3 * i, S1_* + 2 * i and F1_SIZE + i.
    for i in range(3):
        for part in ("DATA", "RING", "COLOR"):
            assert idx["F%d_%s" % (i + 1, part)] == idx["F1_" + part] + 3 * i, "field layout F%d_%s" % (i + 1, part)
        assert idx["F%d_SIZE" % (i + 1)] == idx["F1_SIZE"] + i
    for i in range(2):
        for part in ("DATA", "COLOR"):
            assert idx["S%d_%s" % (i + 1, part)] == idx["S1_" + part] + 2 * i, "field layout S%d_%s" % (i + 1, part)
        assert idx["S%d_SIZE" % (i + 1)] == idx["S1_SIZE"] + i
    assert len(set(EDITOR_TYPE.values())) == len(EDITOR_TYPE), "two metrics share an editor complication"
    assert set(EDITOR_TYPE) <= {m[2] for m in METRICS} and set(PRESS_TARGET) <= {m[2] for m in METRICS}
    assert len(BATT_LIMITS) == len(LISTS["BATT"]) and len(OVER_CORE_DEG) == len(LISTS["OVERCORE"])
    names = [n for lst in VALUE_NAMES.values() for n in lst] + list(COLOR_NAMES)
    assert len(names) == len(set(names)) and not set(names) & set(idx), "value name clash"
    for lst, vals in VALUE_NAMES.items():
        assert len(vals) <= len(LISTS[lst]), lst
    for t in THEMES:
        assert len(t[1]) == len(THEME_ROLES), t[0]


LOCK = ROOT / "tools" / "lists.lock.json"


def check_lock(relock):
    """Stored values are list positions: existing entries must keep their place."""
    lists = {name: LISTS[name] for name in LIST_NAMES}
    if LOCK.exists() and not relock:
        old = json.loads(LOCK.read_text(encoding="utf-8"))
        for name, labels in old.items():
            assert name in lists, "list %s was removed (run with --relock if intended)" % name
            assert lists[name][:len(labels)] == labels, (
                "list %s changed order or labels; saved settings would change meaning. "
                "Append new entries at the end, or run with --relock if intended." % name)
    LOCK.write_text(json.dumps(lists, ensure_ascii=False, indent=1) + "\n", encoding="utf-8", newline="\n")


SPDX = ("SPDX-FileCopyrightText: 2026 Tobias Scheipel", "SPDX-License-Identifier: MIT")


def write(rel, text):
    """Write a generated file, with the licence header in its comment syntax."""
    fmt = "// %s\n" if rel.endswith(".mc") else "<!-- %s -->\n"
    text = "".join(fmt % line for line in SPDX) + text
    path = ROOT / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")
    print("wrote", rel)


def gen_strings():
    """English (default, fallback for all other languages) and German."""
    for folder, tr in (("resources", en), ("resources-deu", lambda s: s)):
        lines = ['<strings>', '    <string id="AppName">%s</string>' % APP_NAME]
        for i, g in enumerate(GROUPS):
            lines.append('    <string id="G%d">%s</string>' % (i, escape(tr(g))))
        for key, _, title, *_ in OPTIONS:
            lines.append('    <string id="T_%s">%s</string>' % (key, escape(tr(title))))
        for ident, label in all_labels().items():
            lines.append('    <string id="%s">%s</string>' % (ident, escape(tr(label))))
        lines.append('</strings>\n')
        write(folder + "/strings/strings.xml", "\n".join(lines))


def gen_properties():
    lines = ['<properties>']
    for key, _, _, lst, default, _ in OPTIONS:
        assert 0 <= default < len(LISTS[lst]), key
        lines.append('    <property id="%s" type="number">%d</property>' % (key, default))
    lines.append('</properties>\n')
    write("resources/properties/properties.xml", "\n".join(lines))


def gen_settings():
    lines = ['<settings>']
    for key, _, _, lst, _, _ in OPTIONS:
        lines.append('    <setting propertyKey="@Properties.%s" title="@Strings.T_%s">' % (key, key))
        lines.append('        <settingConfig type="list">')
        for value, label in enumerate(LISTS[lst]):
            lines.append('            <listEntry value="%d">@Strings.%s</listEntry>' % (value, sid(label)))
        lines.append('        </settingConfig>')
        lines.append('    </setting>')
    lines.append('</settings>\n')
    write("resources/settings/settings.xml", "\n".join(lines))


def gen_drawables():
    icons = sorted({m[1] for m in METRICS if m[1]})
    lines = ['<drawables>',
             '    <bitmap id="LauncherIcon" filename="launcher.svg"/>',
             '    <!-- Data icons: 7.5 % of the screen width (34 px on 454 px). -->']
    for name in icons:
        lines.append('    <bitmap id="I_%s" filename="icons/%s.svg" scaleX="7.5%%" scaleY="7.5%%" automaticPalette="false"/>' % (name, name))
    lines.append('    <!-- Status icons: 5 % of the screen width (23 px on 454 px). -->')
    for name in STATUS_ICONS:
        lines.append('    <bitmap id="S_%s" filename="icons/%s.svg" scaleX="5%%" scaleY="5%%" automaticPalette="false"/>' % (name, name))
    lines.append('</drawables>\n')
    write("resources/drawables/drawables.xml", "\n".join(lines))


def gen_editor():
    """Native watch face editor: styles = colour themes, 5 data slots, data and accent colours."""
    opt = {o[0]: o for o in OPTIONS}
    std = dict(zip(THEME_ROLES, THEMES[0][1]))
    L = ['<resources>', '    <watchface-config>', '        <styles>']
    for i, (name, _) in enumerate(THEMES, 1):
        L.append('            <style id="%d" label="@Strings.%s"%s/>' % (i, sid(name), ' default="true"' if i == 1 else ''))
    L.append('        </styles>')
    L.append('        <data>')
    for slot, key in enumerate(["f1d", "f2d", "f3d", "s1d", "s2d"], 1):
        default = METRICS[opt[key][4]][2]
        L.append('            <complication id="%d">' % slot)
        for m in METRICS:
            if m[2] in EDITOR_TYPE:
                L.append('                <type%s>Complications.COMPLICATION_TYPE_%s</type>' % (
                    ' default="true"' if m[2] == default else '', EDITOR_TYPE[m[2]]))
        L.append('            </complication>')
    L.append('        </data>')
    for tag, role in (("dataColors", "vc"), ("accentColors", "hc")):
        L.append('        <%s>' % tag)
        for name, rgb in COLORS:
            L.append('            <color label="@Strings.%s"%s>0x%06X</color>' % (
                sid(name), ' default="true"' if name == std[role] else '', rgb))
        L.append('        </%s>' % tag)
    L.append('    </watchface-config>')
    L.append('</resources>\n')
    write("resources/configs/watchface.xml", "\n".join(L))


def gen_monkeyc():
    o = []
    o.append("// GENERATED by tools/gen_options.py - edit the tables there, not this file.")
    o.append("import Toybox.Complications;")
    o.append("import Toybox.Lang;")
    o.append("import Toybox.Application.Properties;")
    o.append("")
    o.append("// Metric ids, see METRICS.")
    o.append("module Met {")
    o.append("    enum {")
    o.append(",\n".join("        %s = %d" % (m[2], i) for i, m in enumerate(METRICS)))
    o.append("    }")
    o.append("")
    o.append("    // Complication offered per metric in the native editor (null = menu only).")
    o.append("    function editorTypes() as Array {")
    o.append("        return [%s];" % ", ".join(
        "Complications.COMPLICATION_TYPE_%s" % EDITOR_TYPE[m[2]] if m[2] in EDITOR_TYPE else "null"
        for m in METRICS))
    o.append("    }")
    o.append("")
    o.append("    function editorType(m as Number) as Complications.Type or Null {")
    o.append("        return editorTypes()[m];")
    o.append("    }")
    o.append("")
    o.append("    // Metric for a complication picked in the editor, -1 if none.")
    o.append("    function fromEditorType(t as Number) as Number {")
    o.append("        var types = editorTypes();")
    o.append("        for (var m = 1; m < types.size(); m++) {")
    o.append("            if (types[m] == t) { return m; }")
    o.append("        }")
    o.append("        return -1;")
    o.append("    }")
    o.append("")
    o.append("    // Complication whose Garmin view a long press on the field opens.")
    o.append("    function pressTarget(m as Number) as Complications.Type or Null {")
    o.append("        return [%s][m];" % ", ".join(
        "Complications.COMPLICATION_TYPE_%s" % PRESS_TARGET[m[2]] if m[2] in PRESS_TARGET else "null"
        for m in METRICS))
    o.append("    }")
    o.append("}")
    o.append("")
    o.append("module Opt {")
    o.append("    enum {")
    for i, opt in enumerate(OPTIONS):
        o.append("        %s = %d," % (opt[1], i))
    o.append("        COUNT = %d" % len(OPTIONS))
    o.append("    }")
    o.append("")
    o.append("    // Named list values (position in the list = stored value), see VALUE_NAMES.")
    o.append("    enum {")
    vals = ["        %s = %d" % (n, v) for lst in VALUE_NAMES for v, n in enumerate(VALUE_NAMES[lst])]
    vals += ["        %s = %d" % (n, C[c]) for n, c in COLOR_NAMES.items()]
    o.append(",\n".join(vals))
    o.append("    }")
    o.append("")
    o.append("    const KEYS = [%s];" % ", ".join('"%s"' % opt[0] for opt in OPTIONS))
    o.append("    const DEFAULTS = [%s];" % ", ".join(str(opt[4]) for opt in OPTIONS))
    o.append("    // Index into list() per option, and the number of choices per list.")
    o.append("    const LIST = [%s];" % ", ".join(str(LIST_NAMES.index(opt[3])) for opt in OPTIONS))
    o.append("    const SIZES = [%s];" % ", ".join(str(len(LISTS[n])) for n in LIST_NAMES))
    o.append("    const COLORS = [%s];" % ", ".join("0x%06X" % c[1] for c in COLORS))
    o.append("    const BATT_LIMITS = [%s];" % ", ".join(map(str, BATT_LIMITS)))
    o.append("    const OVER_CORE_DEG = [%s];" % ", ".join(map(str, OVER_CORE_DEG)))
    o.append("    const TOTAL_GOALS = [%s];" % ", ".join(map(str, TOTAL_GOALS)))
    o.append("    const SCALES = [%s];" % ", ".join(map(str, SCALES)))
    o.append("    // Data option of each editor complication slot (ids 1..5).")
    o.append("    const SLOT_KEYS = [F1_DATA, F2_DATA, F3_DATA, S1_DATA, S2_DATA];")
    o.append("    const ACTIVE_GOALS = [%s];" % ", ".join(map(str, ACTIVE_GOALS)))
    enum = {opt[0]: opt[1] for opt in OPTIONS}
    o.append("    // Colour options set by a theme, and per theme the colour index per role.")
    o.append("    const THEME_ROLES = [%s];" % ", ".join(enum[r] for r in THEME_ROLES))
    o.append("    const THEMES = [")
    for name, cols in THEMES:
        o.append("        [%s], // %s" % (", ".join(str(C[c]) for c in cols), name))
    o.append("    ];")
    o.append("")
    o.append("    function read(i as Number) as Number {")
    o.append("        var v = Properties.getValue(KEYS[i]);")
    o.append("        if (v instanceof Number && v >= 0 && v < SIZES[LIST[i]]) { return v; }")
    o.append("        return DEFAULTS[i];")
    o.append("    }")
    o.append("")
    opt = {x[0]: x for x in OPTIONS}
    slot_types = []
    for key in ["f1d", "f2d", "f3d", "s1d", "s2d"]:
        name = METRICS[opt[key][4]][2]
        slot_types.append("Complications.COMPLICATION_TYPE_%s" % EDITOR_TYPE[name] if name in EDITOR_TYPE else "-1")
    o.append("    // Editor state of the defaults in watchface.xml, in the order the face")
    o.append("    // compares it: [style, data colour, accent colour, slot 1..5 types].")
    o.append("    function editorDefaults() as Array {")
    o.append("        return [1, 0x%06X, 0x%06X, %s];" % (COLORS[C[STD["vc"]]][1], COLORS[C[STD["hc"]]][1],
                                                         ", ".join(slot_types)))
    o.append("    }")
    o.append("")
    o.append("    // Icon bitmap per metric id (null = no icon).")
    o.append("    function icon(metric as Number) as ResourceId or Null {")
    o.append("        return [%s][metric];" % ", ".join(
        "Rez.Drawables.I_%s" % m[1] if m[1] else "null" for m in METRICS))
    o.append("    }")
    o.append("")
    o.append("    // ---- on-device menu tables (only loaded while the menu is open) ----")
    o.append("    function groupTitles() as Array<ResourceId> {")
    o.append("        return [%s];" % ", ".join("Rez.Strings.G%d" % i for i in range(len(GROUPS))))
    o.append("    }")
    o.append("")
    o.append("    function groupItems(g as Number) as Array<Number> {")
    o.append("        return [")
    for gi in range(len(GROUPS)):
        o.append("            [%s]," % ", ".join(opt[1] for opt in OPTIONS if opt[5] == gi))
    o.append("        ][g];")
    o.append("    }")
    o.append("")
    o.append("    function title(i as Number) as ResourceId {")
    o.append("        return [%s][i];" % ", ".join("Rez.Strings.T_%s" % opt[0] for opt in OPTIONS))
    o.append("    }")
    o.append("")
    o.append("    function choices(i as Number) as Array<ResourceId> {")
    o.append("        var l = LIST[i];")
    for li, name in enumerate(LIST_NAMES):
        ids = ", ".join("Rez.Strings.%s" % sid(lbl) for lbl in LISTS[name])
        o.append("        if (l == %d) { return [%s]; }" % (li, ids))
    o.append("        return [];")
    o.append("    }")
    o.append("}")
    o.append("")
    write("source/Options.mc", "\n".join(o))


if __name__ == "__main__":
    check()
    check_lock("--relock" in sys.argv)
    gen_strings()
    gen_properties()
    gen_settings()
    gen_drawables()
    gen_editor()
    gen_monkeyc()
