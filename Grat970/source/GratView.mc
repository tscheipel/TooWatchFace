import Toybox.Lang;
import Toybox.ActivityMonitor;
import Toybox.Graphics;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

class GratView extends WatchUi.WatchFace {
    private var _sleeping = false;
    private var _ink;
    private var _settings as Array<Number> = [];
    private var _sampleAt = -1;
    private var _values as Array<String> = [];
    private var _progress as Array<Numeric> = [];
    private var _date;
    private var _battery;
    private var _use24h = true;
    private const DAYS = ["SO", "MO", "DI", "MI", "DO", "FR", "SA"];

    function initialize() {
        WatchFace.initialize();
        _ink = new DialInk();
        reload();
    }

    function reload() {
        _settings = [];
        for (var i = 0; i < Options.KEYS.size(); i++) { _settings.add(Options.read(i)); }
        _sampleAt = -1;
    }

    function onExitSleep() { _sleeping = false; _sampleAt = -1; WatchUi.requestUpdate(); }
    function onEnterSleep() { _sleeping = true; WatchUi.requestUpdate(); }

    function onUpdate(dc) {
        var clock = System.getClockTime();
        var now = Time.now();
        _ink.begin(dc);
        if (_sleeping) {
            Dial.standby(_ink, hourText(clock.hour, System.getDeviceSettings().is24Hour),
                         clock.min.format("%02d"), clock.min);
            _ink.finish();
            return;
        }

        // Re-read once per minute and immediately after a gesture or settings change.
        var minuteKey = (now.value() / 60).toNumber();
        if (_sampleAt != minuteKey) {
            sample(now);
            _sampleAt = minuteKey;
        }
        Dial.active(_ink, clock.hour, clock.min, clock.sec, hourText(clock.hour, _use24h),
                    clock.min.format("%02d"), _date, _battery, _settings, _values, _progress);
        _ink.finish();
    }

    private function hourText(hour, use24h) {
        if (use24h) { return hour.format("%02d"); }
        return (((hour + 11) % 12) + 1).format("%d");
    }

    private function selected(metric) {
        return _settings[1] == metric || _settings[2] == metric || _settings[3] == metric;
    }

    private function numeric(value) { return value == null ? "--" : value.toNumber().toString(); }

    private function goalPart(value, goal) {
        if (value == null || goal == null || goal <= 0) { return -1; }
        var fraction = value.toFloat() / goal;
        return fraction > 1 ? 1 : fraction;
    }

    private function sample(now) {
        var info = ActivityMonitor.getInfo();
        var day = Gregorian.info(now, Time.FORMAT_SHORT);
        _date = DAYS[day.day_of_week - 1] + " " + day.day.format("%02d") + "." + day.month.format("%02d");
        _use24h = System.getDeviceSettings().is24Hour;
        var charge = System.getSystemStats().battery;
        _battery = numeric(charge);
        _values = [numeric(info.steps), numeric(info.calories), "--", _battery, "--", "--", numeric(info.floorsClimbed)];
        _progress = [goalPart(info.steps, info.stepGoal), -1, -1, goalPart(charge, 100), -1, -1,
                     goalPart(info.floorsClimbed, info.floorsClimbedGoal)];

        if (info.distance != null) {
            _values[5] = (info.distance / 100000.0).format("%.1f");
        }
        if (selected(2)) {
            var hr = SensorHistory.getHeartRateHistory({:period => new Time.Duration(300),
                                                        :order => SensorHistory.ORDER_NEWEST_FIRST}).next();
            if (hr != null && hr.data != null && hr.data > 0 && hr.data < 255) {
                _values[2] = numeric(hr.data);
            }
        }
        if (selected(4) && (SensorHistory has :getBodyBatteryHistory)) {
            var bb = SensorHistory.getBodyBatteryHistory({:period => new Time.Duration(1800),
                                                         :order => SensorHistory.ORDER_NEWEST_FIRST}).next();
            if (bb != null && bb.data != null && bb.data >= 0 && bb.data <= 100) {
                _values[4] = numeric(bb.data);
                _progress[4] = goalPart(bb.data, 100);
            }
        }
    }
}
