// SPDX-FileCopyrightText: 2026 Tobias Scheipel
// SPDX-License-Identifier: MIT

import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Complications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.Weather;

// Reads the values of the data fields. The face calls begin() once per
// minute while the watch is awake and then read() only for the fields that
// are on screen, so nothing is polled that is not displayed.
//
// Metric ids are the Met.* constants generated from METRICS in
// tools/gen_options.py.
class Metrics {
    var sunsetNext as Boolean = false;   // set by read() for the sun fields
    var totalGoal as Number = 2500;      // kcal, from the settings
    var activeGoal as Number = 500;      // kcal, from the settings
    var lastHeartRate as Number or Null = null;   // heart rate of the last read()

    private var _info as ActivityMonitor.Info or Null;
    private var _ds as System.DeviceSettings or Null;
    private var _bmr as Float = 0.0;     // resting kcal per day (estimate)
    private var _hrId as Complications.Id or Null;
    private var _riseDay as Number = -1; // day of month _riseNext was computed for
    private var _riseNext = null;        // tomorrow's sunrise, s after midnight

    function initialize() {}

    // Resting metabolic rate for the active-calorie estimate, from weight,
    // height, age and gender in the user profile (Mifflin-St Jeor). Missing
    // profile values are replaced by typical ones, so the estimate never
    // falls back to the total.
    function loadProfile(p as UserProfile.Profile) as Void {
        var w = p.weight != null ? p.weight : 70000;     // g
        var h = p.height != null ? p.height : 172;       // cm
        var age = p.birthYear != null ? Gregorian.info(Time.now(), Time.FORMAT_SHORT).year - p.birthYear : 40;
        _bmr = 10.0 * w / 1000.0 + 6.25 * h - 5.0 * age +
               (p.gender == UserProfile.GENDER_FEMALE ? -161 : 5);
    }

    function begin() as Void {
        _info = null;
        _ds = null;
    }

    // Device settings, fetched once per begin() and only when needed.
    function ds() as System.DeviceSettings {
        if (_ds == null) { _ds = System.getDeviceSettings(); }
        return _ds as System.DeviceSettings;
    }

    // Current heart rate as a number (cheap enough for the 5 s check).
    function heartRate() as Number or Null {
        if (_hrId == null) { _hrId = new Complications.Id(Complications.COMPLICATION_TYPE_HEART_RATE); }
        var v = null;
        try {
            v = Complications.getComplication(_hrId as Complications.Id).value;
        } catch (e) {
            v = null;
        }
        if (v == null) {
            var a = Activity.getActivityInfo();
            if (a != null) { v = a.currentHeartRate; }
        }
        return v != null ? v.toNumber() : null;
    }

    // Returns [text, fraction of goal 0..1 or null] and, for the race
    // predictions, a third element with the distance tag ("5K", "10K", ...).
    function read(m as Number) as Array {
        var v = null;
        var f = null;
        var unit = "";
        if (m == Met.STEPS) {
            var i = act();
            v = i.steps;
            f = part(v, i.stepGoal);
            if (v != null && v >= 100000) { return [(v / 1000) + "k", f]; }
        } else if (m == Met.TOTAL_CAL) {
            v = act().calories;
            f = part(v, totalGoal);
        } else if (m == Met.ACTIVE_CAL) {
            // Estimate: total calories minus the resting share since midnight.
            v = act().calories;
            if (v != null) {
                var t = System.getClockTime();
                v = v - (_bmr * (t.hour * 60 + t.min) / 1440.0).toNumber();
                if (v < 0) { v = 0; }
            }
            f = part(v, activeGoal);
        } else if (m == Met.HEART_RATE) {
            v = heartRate();
            lastHeartRate = v;
        } else if (m == Met.RESTING_HR) {
            var p = UserProfile.getProfile();
            v = (p has :averageRestingHeartRate) ? p.averageRestingHeartRate : null;
            if (v == null) { v = p.restingHeartRate; }
        } else if (m == Met.SLEEP_SCORE) {
            if (Complications has :COMPLICATION_TYPE_SLEEP_SCORE) {
                v = comp(Complications.COMPLICATION_TYPE_SLEEP_SCORE);
            }
            f = part(v, 100);
        } else if (m == Met.BODY_BATTERY) {
            v = comp(Complications.COMPLICATION_TYPE_BODY_BATTERY);
            f = part(v, 100);
        } else if (m == Met.STRESS) {
            v = comp(Complications.COMPLICATION_TYPE_STRESS);
            if (v == null) {
                var i = act();
                if (i has :stressScore) { v = i.stressScore; }
            }
            f = part(v, 100);
        } else if (m == Met.ALTITUDE) {
            v = comp(Complications.COMPLICATION_TYPE_ALTITUDE);
            unit = "m";
            if (v != null && ds().elevationUnits == System.UNIT_STATUTE) {
                v = v * 3.28084;
                unit = "ft";
            }
        } else if (m == Met.ASCENT) {
            v = act().metersClimbed;
            unit = "m";
            if (v != null && ds().elevationUnits == System.UNIT_STATUTE) {
                v = v * 3.28084;
                unit = "ft";
            }
        } else if (m == Met.FLOORS) {
            var i = act();
            v = i.floorsClimbed;
            f = part(v, i.floorsClimbedGoal);
        } else if (m == Met.INTENSITY) {
            var i = act();
            var a = i.activeMinutesWeek;
            if (a != null) { v = a.total; }
            f = part(v, i.activeMinutesWeekGoal);
        } else if (m == Met.DISTANCE) {
            v = act().distance;
            if (v != null) { return [dist(v / 100.0), null]; }
        } else if (m == Met.BATTERY) {
            v = System.getSystemStats().battery;
            f = part(v, 100);
            unit = "%";
        } else if (m == Met.BATTERY_DAYS) {
            var s = System.getSystemStats();
            if (s has :batteryInDays) { v = s.batteryInDays; }
            unit = "d";
            // Below one day the hours are more useful than "0d".
            if (v != null && v < 1) { v = v * 24; unit = "h"; }
        } else if (m == Met.NOTIFICATIONS) {
            v = ds().notificationCount;
        } else if (m == Met.SUNRISE || m == Met.SUNSET || m == Met.NEXT_SUN) {
            return sun(m);
        } else if (m == Met.TEMPERATURE) {
            v = comp(Complications.COMPLICATION_TYPE_CURRENT_TEMPERATURE);
            if (v != null && ds().temperatureUnits == System.UNIT_STATUTE) { v = v * 1.8 + 32; }
            unit = "°";
        } else if (m == Met.PRESSURE) {
            v = comp(Complications.COMPLICATION_TYPE_SEA_LEVEL_PRESSURE);
            if (v == null) {
                var a = Activity.getActivityInfo();
                if (a != null) { v = a.meanSeaLevelPressure; }
            }
            // Normalise to hPa whatever unit arrives (Pa, daPa, hPa or kPa).
            if (v != null) {
                v = v.toFloat();
                if (v > 20000) { v = v / 100; } else if (v > 2000) { v = v / 10; } else if (v < 200) { v = v * 10; }
            }
        } else if (m == Met.SPO2) {
            v = comp(Complications.COMPLICATION_TYPE_PULSE_OX);
            f = part(v, 100);
            unit = "%";
        } else if (m == Met.RESPIRATION) {
            v = comp(Complications.COMPLICATION_TYPE_RESPIRATION_RATE);
            if (v == null) {
                var i = act();
                if (i has :respirationRate) { v = i.respirationRate; }
            }
        } else if (m == Met.RECOVERY) {
            v = comp(Complications.COMPLICATION_TYPE_RECOVERY_TIME);
            if (v != null) { v = (v + 59) / 60; }
            unit = "h";
        } else if (m == Met.VO2MAX) {
            v = comp(Complications.COMPLICATION_TYPE_VO2MAX_RUN);
        } else if (m == Met.VO2MAX_BIKE) {
            v = comp(Complications.COMPLICATION_TYPE_VO2MAX_BIKE);
        } else if (m == Met.TRAINING_STATUS) {
            v = comp(Complications.COMPLICATION_TYPE_TRAINING_STATUS);
            if (!(v instanceof String)) { v = null; }
        } else if (m >= Met.RACE_5K && m <= Met.RACE_FULL) {
            v = comp([Complications.COMPLICATION_TYPE_RACE_PREDICTOR_5K,
                      Complications.COMPLICATION_TYPE_RACE_PREDICTOR_10K,
                      Complications.COMPLICATION_TYPE_RACE_PREDICTOR_HALF_MARATHON,
                      Complications.COMPLICATION_TYPE_RACE_PREDICTOR_MARATHON][m - Met.RACE_5K]);
            var tag = ["5K", "10K", "HM", "M"][m - Met.RACE_5K];
            if (v == null) { return ["--", null, tag]; }
            return [duration(v.toNumber()), null, tag];
        } else if (m == Met.RUN_WEEK || m == Met.BIKE_WEEK) {
            v = comp(m == Met.RUN_WEEK ? Complications.COMPLICATION_TYPE_WEEKLY_RUN_DISTANCE
                                       : Complications.COMPLICATION_TYPE_WEEKLY_BIKE_DISTANCE);
            if (v != null) { return [dist(v), null]; }
        } else if (m == Met.WEEK_NUMBER) {
            v = isoWeek();
        } else if (m == Met.NEXT_EVENT) {
            v = comp(Complications.COMPLICATION_TYPE_CALENDAR_EVENTS);
            if (!(v instanceof String)) { v = null; }
        }

        if (v == null) { return ["--", null]; }
        if (v instanceof String) { return [v, f]; }
        return [round(v).toString() + unit, f];
    }

    // Nearest whole number (-2.8 -> -3, 9.6 -> 10), not truncated.
    function round(v) as Number {
        return (v < 0 ? v - 0.5 : v + 0.5).toNumber();
    }

    private function act() as ActivityMonitor.Info {
        if (_info == null) { _info = ActivityMonitor.getInfo(); }
        return _info as ActivityMonitor.Info;
    }

    // Native complications are cheap: the system already holds the value.
    private function comp(type as Complications.Type) {
        try {
            return Complications.getComplication(new Complications.Id(type)).value;
        } catch (e) {
            return null;
        }
    }

    // Fraction of the goal. A metric with a goal but no value (or no goal set)
    // gives 0, so its ring shows only the empty track, never a full ring.
    private function part(v, goal) as Float {
        if (v == null || goal == null || goal <= 0) { return 0.0; }
        var f = v.toFloat() / goal;
        // Not capped at 1: over-fulfilment is shown by the rings (capped at 10x).
        return f < 0 ? 0.0 : (f > 9.99 ? 9.99 : f);
    }

    // Race time: h:mm:ss from one hour on, otherwise m:ss.
    private function duration(sec as Number) as String {
        var h = sec / 3600;
        var mm = (sec % 3600) / 60;
        var ss = (sec % 60).format("%02d");
        return h > 0 ? h + ":" + mm.format("%02d") + ":" + ss : mm + ":" + ss;
    }

    // Kilometres or miles, one decimal below 100.
    private function dist(meters as Float) as String {
        var d = meters / (ds().distanceUnits == System.UNIT_STATUTE ? 1609.344 : 1000.0);
        return d < 100 ? d.format("%.1f") : d.toNumber().toString();
    }

    private function sun(m as Number) as Array {
        var rise = comp(Complications.COMPLICATION_TYPE_SUNRISE);
        var set = comp(Complications.COMPLICATION_TYPE_SUNSET);
        var useSet = (m == Met.SUNSET);
        if (m == Met.NEXT_SUN && rise != null && set != null) {
            var t = System.getClockTime();
            var now = t.hour * 3600 + t.min * 60;
            useSet = now >= rise && now < set;
            if (now >= set) {
                // After sunset the next sunrise is tomorrow's.
                var r = tomorrowRise();
                if (r != null) { rise = r; }
            }
        }
        sunsetNext = useSet;
        var v = useSet ? set : rise;
        if (v == null) { return ["--", null]; }
        var h = v / 3600;
        if (!ds().is24Hour) { h = (h + 11) % 12 + 1; }
        return [h + ":" + ((v % 3600) / 60).format("%02d"), null];
    }

    // Tomorrow's sunrise in s after midnight, computed once per day from the
    // last weather location; null if the watch has no location yet.
    private function tomorrowRise() as Number or Null {
        var day = Gregorian.info(Time.now(), Time.FORMAT_SHORT).day as Number;
        if (day != _riseDay) {
            _riseDay = day;
            _riseNext = null;
            if (Weather has :getSunrise) {
                var c = Weather.getCurrentConditions();
                var loc = c != null ? c.observationLocationPosition : null;
                if (loc != null) {
                    var mo = Weather.getSunrise(loc, Time.now().add(new Time.Duration(86400)));
                    if (mo != null) {
                        var i = Gregorian.info(mo, Time.FORMAT_SHORT);
                        _riseNext = (i.hour as Number) * 3600 + (i.min as Number) * 60;
                    }
                }
            }
        }
        return _riseNext;
    }

    // ISO 8601 week number from the local date, without Moment arithmetic.
    private function isoWeek() as Number {
        var d = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var y = d.year as Number;
        var wd = ((d.day_of_week as Number) + 5) % 7 + 1;   // Mon = 1 .. Sun = 7
        var ord = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334][(d.month as Number) - 1]
                  + (d.day as Number) + ((leap(y) && (d.month as Number) > 2) ? 1 : 0);
        var jan1 = ((wd - 1 - (ord - 1)) % 7 + 7) % 7 + 1;
        var w = (ord - wd + 10) / 7;
        if (w < 1) {
            var prevJan1 = ((jan1 - 1 - (leap(y - 1) ? 366 : 365)) % 7 + 7) % 7 + 1;
            return weeks(prevJan1, leap(y - 1));
        }
        if (w > weeks(jan1, leap(y))) { return 1; }
        return w;
    }

    private function leap(y as Number) as Boolean {
        return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
    }

    private function weeks(jan1 as Number, isLeap as Boolean) as Number {
        return (jan1 == 4 || (isLeap && jan1 == 3)) ? 53 : 52;
    }
}
