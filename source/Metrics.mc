import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Complications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;

// Reads the values of the data fields. The face calls begin() once per
// minute while the watch is awake and then read() only for the fields that
// are on screen, so nothing is polled that is not displayed.
//
// Metric ids follow METRICS in tools/gen_options.py.
class Metrics {
    var calGoal as Number = 500;
    var sunsetNext as Boolean = false;   // set by read() for the sun fields

    private var _info as ActivityMonitor.Info or Null;
    private var _ds as System.DeviceSettings or Null;
    private var _bmr as Float = 0.0;     // resting kcal per day
    private var _maxHr as Number = 190;

    function initialize() {}

    // Values derived from the user profile; refreshed on settings changes.
    function loadProfile(p as UserProfile.Profile) as Void {
        var w = p.weight;
        var h = p.height;
        var born = p.birthYear;
        if (w != null && h != null && born != null) {
            var age = Gregorian.info(Time.now(), Time.FORMAT_SHORT).year - born;
            // Mifflin-St Jeor resting metabolic rate
            _bmr = 10.0 * w / 1000.0 + 6.25 * h - 5.0 * age +
                   (p.gender == UserProfile.GENDER_FEMALE ? -161 : 5);
        }
        var zones = UserProfile.getHeartRateZones(UserProfile.HR_ZONE_SPORT_GENERIC);
        if (zones != null && zones.size() > 0) {
            _maxHr = zones[zones.size() - 1];
        }
    }

    function begin() as Void {
        _info = null;
        _ds = System.getDeviceSettings();
    }

    // Returns [text, fraction of goal 0..1 or null].
    function read(m as Number) as Array {
        var v = null;
        var f = null;
        var unit = "";
        if (m == 1) {
            var i = act();
            v = i.steps;
            f = part(v, i.stepGoal);
            if (v != null && v >= 100000) { return [(v / 1000) + "k", f]; }
        } else if (m == 2 || m == 3) {
            v = act().calories;
            if (m == 2 && v != null) {
                var t = System.getClockTime();
                v = v - (_bmr * (t.hour * 60 + t.min) / 1440.0).toNumber();
                if (v < 0) { v = 0; }
                f = part(v, calGoal);
            }
        } else if (m == 4) {
            v = comp(Complications.COMPLICATION_TYPE_HEART_RATE);
            if (v == null) {
                var a = Activity.getActivityInfo();
                if (a != null) { v = a.currentHeartRate; }
            }
            if (v != null) { f = part(v - 40, _maxHr - 40); }
        } else if (m == 5) {
            var p = UserProfile.getProfile();
            v = (p has :averageRestingHeartRate) ? p.averageRestingHeartRate : null;
            if (v == null) { v = p.restingHeartRate; }
        } else if (m == 6) {
            v = comp(Complications.COMPLICATION_TYPE_BODY_BATTERY);
            f = part(v, 100);
        } else if (m == 7) {
            v = comp(Complications.COMPLICATION_TYPE_STRESS);
            if (v == null) {
                var i = act();
                if (i has :stressScore) { v = i.stressScore; }
            }
            f = part(v, 100);
        } else if (m == 8) {
            v = comp(Complications.COMPLICATION_TYPE_ALTITUDE);
            unit = "m";
            if (v != null && _ds.elevationUnits == System.UNIT_STATUTE) {
                v = v * 3.28084;
                unit = "ft";
            }
        } else if (m == 9) {
            var i = act();
            v = i.floorsClimbed;
            f = part(v, i.floorsClimbedGoal);
        } else if (m == 10) {
            var i = act();
            var a = i.activeMinutesWeek;
            if (a != null) { v = a.total; }
            f = part(v, i.activeMinutesWeekGoal);
        } else if (m == 11) {
            v = act().distance;
            if (v != null) { return [dist(v / 100.0), null]; }
        } else if (m == 12) {
            v = System.getSystemStats().battery;
            f = part(v, 100);
            unit = "%";
        } else if (m == 13) {
            var s = System.getSystemStats();
            if (s has :batteryInDays) { v = s.batteryInDays; }
            unit = "d";
        } else if (m == 14) {
            v = _ds.notificationCount;
        } else if (m >= 15 && m <= 17) {
            return sun(m);
        } else if (m == 18) {
            v = comp(Complications.COMPLICATION_TYPE_CURRENT_TEMPERATURE);
            if (v != null && _ds.temperatureUnits == System.UNIT_STATUTE) { v = v * 1.8 + 32; }
            unit = "°";
        } else if (m == 19) {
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
        } else if (m == 20) {
            v = comp(Complications.COMPLICATION_TYPE_PULSE_OX);
            f = part(v, 100);
            unit = "%";
        } else if (m == 21) {
            v = comp(Complications.COMPLICATION_TYPE_RESPIRATION_RATE);
            if (v == null) {
                var i = act();
                if (i has :respirationRate) { v = i.respirationRate; }
            }
        } else if (m == 22) {
            v = comp(Complications.COMPLICATION_TYPE_RECOVERY_TIME);
            if (v != null) { v = (v + 59) / 60; }
            unit = "h";
        } else if (m == 23) {
            v = comp(Complications.COMPLICATION_TYPE_VO2MAX_RUN);
        } else if (m == 24 || m == 25) {
            v = comp(m == 24 ? Complications.COMPLICATION_TYPE_WEEKLY_RUN_DISTANCE
                             : Complications.COMPLICATION_TYPE_WEEKLY_BIKE_DISTANCE);
            if (v != null) { return [dist(v), null]; }
        } else if (m == 26) {
            v = isoWeek();
        } else if (m == 27) {
            v = comp(Complications.COMPLICATION_TYPE_CALENDAR_EVENTS);
            if (!(v instanceof String)) { v = null; }
        }

        if (v == null) { return ["--", null]; }
        if (v instanceof String) { return [v, f]; }
        return [v.toNumber().toString() + unit, f];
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

    private function part(v, goal) as Float or Null {
        if (v == null || goal == null || goal <= 0) { return null; }
        var f = v.toFloat() / goal;
        return f < 0 ? 0.0 : (f > 1 ? 1.0 : f);
    }

    // Kilometres or miles, one decimal below 100.
    private function dist(meters as Float) as String {
        var d = meters / (_ds.distanceUnits == System.UNIT_STATUTE ? 1609.344 : 1000.0);
        return d < 100 ? d.format("%.1f") : d.toNumber().toString();
    }

    private function sun(m as Number) as Array {
        var rise = comp(Complications.COMPLICATION_TYPE_SUNRISE);
        var set = comp(Complications.COMPLICATION_TYPE_SUNSET);
        var useSet = (m == 16);
        if (m == 17 && rise != null && set != null) {
            var t = System.getClockTime();
            var now = t.hour * 3600 + t.min * 60;
            useSet = now >= rise && now < set;
        }
        sunsetNext = useSet;
        var v = useSet ? set : rise;
        if (v == null) { return ["--", null]; }
        var h = v / 3600;
        if (!_ds.is24Hour) { h = (h + 11) % 12 + 1; }
        return [h + ":" + ((v % 3600) / 60).format("%02d"), null];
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
