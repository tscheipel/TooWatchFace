import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.WatchUi;

// Rendering strategy (battery first):
//  * Awake: everything except the second hand is drawn into one buffered
//    bitmap once per minute (or after a wake-up / settings change). The
//    remaining seconds only copy that bitmap and add the second hand.
//  * Always-on: a separate minimal path (12 marks, thin hands, pixel shift),
//    no sensor or complication reads at all.
//
// Coordinates use the Forerunner 970 grid (454 x 454 px) and are scaled with
// _s, so the simulator can also preview the face on other round watches.
class Face extends WatchUi.WatchFace {
    // Main fields: centre. Small fields: icon centre (value sits below).
    private const MAIN = [[214, 122], [118, 240], [232, 330]];
    private const SMALL = [[112, 116], [138, 324]];
    private const RING_R = 58;
    private const DIGITAL_X = 330;
    private const AOD_SHIFT = [[0, 0], [3, 0], [0, 3], [-3, 0], [0, -3]];

    private var _s as Float = 1.0;
    private var _size as Number = 454;
    private var _c as Number = 227;
    private var _sin as Array = [];
    private var _cos as Array = [];
    private var _fonts as Array = [];
    private var _cfg as Array<Number> = [];
    private var _metrics as Metrics;
    private var _icons as Array = [null, null, null, null, null];
    private var _small as Array = [null, null, null, null, null, null];
    private var _buf = null;
    private var _stamp as Number = -1;
    private var _sleep as Boolean = false;
    private var _night as Number = 0;
    private var _nightFrom as Number = -1;
    private var _nightTo as Number = -1;
    private var _hub as Number = 0xFFFFFF;

    function initialize() {
        WatchFace.initialize();
        _metrics = new Metrics();
        for (var k = 0; k < 60; k++) {
            var a = k * Math.PI / 30;
            _sin.add(Math.sin(a));
            _cos.add(Math.cos(a));
        }
        reload();
    }

    function onLayout(dc as Graphics.Dc) as Void {
        _size = dc.getWidth();
        _c = _size / 2;
        _s = _size / 454.0;
        _fonts = [
            font(40, Graphics.FONT_MEDIUM),        // 0 main value
            font(30, Graphics.FONT_SMALL),         // 1 small value
            font(70, Graphics.FONT_NUMBER_MEDIUM), // 2 digital, two lines
            font(29, Graphics.FONT_SMALL),         // 3 date, numerals
            font(24, Graphics.FONT_TINY),          // 4 battery percent
            font(56, Graphics.FONT_NUMBER_MILD),   // 5 digital, one line
            font(33, Graphics.FONT_SMALL),         // 6 main value, long text
            font(26, Graphics.FONT_TINY)           // 7 main value, very long text
        ];
        _buf = null;
        _stamp = -1;
    }

    // Called on start and whenever a setting changed (app or watch menu).
    function reload() as Void {
        _cfg = [];
        for (var i = 0; i < Opt.COUNT; i++) { _cfg.add(Opt.read(i)); }

        var data = [_cfg[Opt.F1_DATA], _cfg[Opt.F2_DATA], _cfg[Opt.F3_DATA],
                    _cfg[Opt.S1_DATA], _cfg[Opt.S2_DATA]];
        for (var i = 0; i < 5; i++) {
            var id = Opt.icon(data[i]);
            _icons[i] = id != null ? WatchUi.loadResource(id) : null;
        }

        var p = UserProfile.getProfile();
        _metrics.calGoal = Opt.CAL_GOALS[_cfg[Opt.CAL_GOAL]];
        _metrics.loadProfile(p);
        var nf = _cfg[Opt.NIGHT_FROM];
        var nt = _cfg[Opt.NIGHT_TO];
        _nightFrom = nf > 0 ? (nf - 1) * 60 : minutes(p.sleepTime);
        _nightTo = nt > 0 ? (nt - 1) * 60 : minutes(p.wakeTime);
        _stamp = -1;
    }

    function onShow() as Void { _stamp = -1; }
    function onExitSleep() as Void { _sleep = false; _stamp = -1; WatchUi.requestUpdate(); }
    function onEnterSleep() as Void { _sleep = true; WatchUi.requestUpdate(); }

    function onUpdate(dc as Graphics.Dc) as Void {
        var t = System.getClockTime();
        if (_sleep) {
            alwaysOn(dc, t);
            return;
        }
        var bmp = cache();
        if (bmp == null) {
            compose(dc, t);
        } else {
            var key = t.hour * 60 + t.min;
            if (_stamp != key) {
                compose(bmp.getDc(), t);
                _stamp = key;
            }
            dc.drawBitmap(0, 0, bmp);
        }
        var sec = _cfg[Opt.SEC_HAND];
        if (sec > 0) { secondHand(dc, t.sec, col(sec - 1)); }
    }

    // ------------------------------------------------------------ cache

    private function cache() {
        if (!(Graphics has :createBufferedBitmap)) { return null; }
        var b = _buf != null ? _buf.get() : null;
        if (b == null) {
            _buf = Graphics.createBufferedBitmap({:width => _size, :height => _size});
            b = _buf.get();
            _stamp = -1;
        }
        return b;
    }

    private function compose(dc as Graphics.Dc, t as System.ClockTime) as Void {
        _night = night(t.hour * 60 + t.min) ? _cfg[Opt.NIGHT_MODE] : 0;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        if (dc has :setAntiAlias) { dc.setAntiAlias(true); }
        _metrics.begin();
        dial(dc);
        for (var i = 0; i < 3; i++) { mainField(dc, i); }
        for (var i = 0; i < 2; i++) { smallField(dc, i); }
        timeBlock(dc, t);
        hands(dc, t);
    }

    // ------------------------------------------------------------ dial

    private function dial(dc as Graphics.Dc) as Void {
        var bezel = _cfg[Opt.BEZEL];
        if (bezel > 0) {
            pen(dc, col(bezel - 1), 3);
            dc.drawCircle(_c, _c, sc(213));
        }
        var ht = _cfg[Opt.HOUR_TICKS];
        var mt = _cfg[Opt.MIN_TICKS];
        var hc = col(_cfg[Opt.HOUR_TICK_COLOR]);
        var mc = col(_cfg[Opt.MIN_TICK_COLOR]);
        for (var k = 0; k < 60; k++) {
            if (k % 5 == 0) {
                if (ht == 0) { continue; }
                if (ht == 4 && k % 15 == 0) {
                    text(dc, px(k, 184, true), px(k, 184, false), _fonts[3],
                         ["12", "3", "6", "9"][k / 15], hc);
                } else if (ht == 3) {
                    dc.setColor(hc, Graphics.COLOR_TRANSPARENT);
                    dc.fillCircle(px(k, 200, true), px(k, 200, false), sc(5));
                } else {
                    pen(dc, hc, 5);
                    radial(dc, k, ht == 2 ? 172 : 190, 208);
                }
            } else if (mt == 1) {
                pen(dc, mc, 2);
                radial(dc, k, 218, 226);
            } else if (mt == 2) {
                dc.setColor(mc, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(px(k, 222, true), px(k, 222, false), sc(2));
            }
        }
    }

    // ------------------------------------------------------------ fields

    private function mainField(dc as Graphics.Dc, i as Number) as Void {
        var m = _cfg[Opt.F1_DATA + 3 * i];
        if (m == 0) { return; }
        var ring = _cfg[Opt.F1_RING + 3 * i];
        var fc = col(_cfg[Opt.F1_COLOR + 3 * i]);
        var x = sc(MAIN[i][0]);
        var y = sc(MAIN[i][1]);
        var r = sc(RING_R);
        var d = _metrics.read(m);

        if (ring > 0) {
            var f = d[1];
            if (ring == 1 && f != null && f < 0.995) {
                pen(dc, shade(fc, 30), 5);
                dc.drawCircle(x, y, r);
                if (f > 0.005) {
                    pen(dc, fc, 5);
                    var end = 90 - (f * 360).toNumber();
                    dc.drawArc(x, y, r, Graphics.ARC_CLOCKWISE, 90, end < 0 ? end + 360 : end);
                }
            } else {
                pen(dc, fc, 5);
                dc.drawCircle(x, y, r);
            }
        }

        icon(dc, iconFor(i, m), x, y - sc(24), fc);
        var value = d[0] as String;
        var fnt = _fonts[0];
        var room = sc(104);
        if (dc.getTextWidthInPixels(value, fnt) > room) {
            fnt = _fonts[6];
            if (dc.getTextWidthInPixels(value, fnt) > room) { fnt = _fonts[7]; }
        }
        text(dc, x, y + sc(15), fnt, value, col(_cfg[Opt.VALUE_COLOR]));
    }

    private function smallField(dc as Graphics.Dc, i as Number) as Void {
        var m = _cfg[Opt.S1_DATA + 2 * i];
        if (m == 0) { return; }
        var x = sc(SMALL[i][0]);
        var y = sc(SMALL[i][1]);
        var d = _metrics.read(m);
        icon(dc, iconFor(3 + i, m), x, y, col(_cfg[Opt.S1_COLOR + 2 * i]));
        var value = d[0] as String;
        var fnt = _fonts[1];
        if (dc.getTextWidthInPixels(value, fnt) > sc(86)) { fnt = _fonts[4]; }
        text(dc, x, y + sc(34), fnt, value, col(_cfg[Opt.VALUE_COLOR]));
    }

    private function iconFor(slot as Number, m as Number) {
        if (m == 17 && _metrics.sunsetNext) { return smallIcon(5, true); }
        return _icons[slot];
    }

    // ------------------------------------------------------------ time, date, status

    private function timeBlock(dc as Graphics.Dc, t as System.ClockTime) as Void {
        var ds = System.getDeviceSettings();
        var mode = _cfg[Opt.DIGITAL];
        var x = sc(DIGITAL_X);
        var h = t.hour;
        var hText = ds.is24Hour ? h.format("%02d") : ((h + 11) % 12 + 1).toString();
        var mText = t.min.format("%02d");
        var hc = col(_cfg[Opt.HOUR_COLOR]);
        var mc = col(_cfg[Opt.MIN_COLOR]);
        var dateY = 227;
        var statusY = 190;

        if (mode == 1) {
            text(dc, x, sc(182), _fonts[2], hText, hc);
            text(dc, x, sc(245), _fonts[2], mText, mc);
            dateY = 292;
            statusY = 139;
        } else if (mode == 2) {
            var f = _fonts[5];
            var left = hText + ":";
            var wl = dc.getTextWidthInPixels(left, f);
            var x0 = x - (wl + dc.getTextWidthInPixels(mText, f)) / 2;
            var just = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
            dc.setColor(hc, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x0, sc(214), f, left, just);
            dc.setColor(mc, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x0 + wl, sc(214), f, mText, just);
            dateY = 260;
            statusY = 168;
        }

        var dc2 = col(_cfg[Opt.DATE_COLOR]);
        if (_cfg[Opt.DATE_FORMAT] > 0) {
            text(dc, x, sc(dateY), _fonts[3], dateText(), dc2);
            dateY += 32;
        }

        var limit = Opt.BATT_LIMITS[_cfg[Opt.BATT_LIMIT]];
        if (limit > 0) {
            var b = System.getSystemStats().battery.toNumber();
            if (b < limit) {
                var bc = b <= 15 ? col(9) : dc2;
                var label = b + "%";
                var bmp = smallIcon(4, false);
                var iw = bmp.getWidth();
                var gap = sc(4);
                var tw = dc.getTextWidthInPixels(label, _fonts[4]);
                var x0 = x - (iw + gap + tw) / 2;
                icon(dc, bmp, x0 + iw / 2, sc(dateY), bc);
                dc.setColor(bc, Graphics.COLOR_TRANSPARENT);
                dc.drawText(x0 + iw + gap, sc(dateY), _fonts[4], label,
                            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            }
        }

        // Status row above the digital time
        var show = [];
        if (_cfg[Opt.SHOW_ALARM] == 1 && ds.alarmCount > 0) { show.add(0); }
        if (_cfg[Opt.SHOW_DND] == 1 && (ds has :doNotDisturb) && ds.doNotDisturb) { show.add(1); }
        if (_cfg[Opt.SHOW_BT] == 1 && !ds.phoneConnected) { show.add(2); }
        if (_cfg[Opt.SHOW_NOTIFY] == 1 && ds.notificationCount > 0) { show.add(3); }
        var n = show.size();
        if (n > 0) {
            // Slightly left of the time column to stay clear of the 2 o'clock marker.
            var step = sc(26);
            var sx = x - sc(6) - step * (n - 1) / 2;
            var color = col(_cfg[Opt.STATUS_COLOR]);
            for (var i = 0; i < n; i++) {
                icon(dc, smallIcon(show[i], false), sx + i * step, sc(statusY), color);
            }
        }
    }

    private function dateText() as String {
        var f = _cfg[Opt.DATE_FORMAT];
        var now = Time.now();
        var info = Gregorian.info(now, Time.FORMAT_MEDIUM);
        var wd = trimDot(info.day_of_week as String);
        var mon = trimDot(info.month as String);
        var day = info.day as Number;
        if (f == 1) { return mon + " " + day; }
        if (f == 2) { return day + " " + mon; }
        if (f == 3) { return wd + " " + day; }
        if (f == 6) { return wd + " " + day + " " + mon; }
        var num = (Gregorian.info(now, Time.FORMAT_SHORT).month as Number).format("%02d");
        var short = day.format("%02d") + "." + num + ".";
        return f == 4 ? wd + " " + short : short;
    }

    private function trimDot(s as String) as String {
        var n = s.length();
        return (n > 1 && s.substring(n - 1, n).equals(".")) ? s.substring(0, n - 1) as String : s;
    }

    // ------------------------------------------------------------ hands

    private function hands(dc as Graphics.Dc, t as System.ClockTime) as Void {
        var style = _cfg[Opt.HAND_STYLE];
        _hub = col(_cfg[Opt.MIN_HAND]);
        hand(dc, ((t.hour % 12) * 60 + t.min) * 0.5, 112, 10, style, col(_cfg[Opt.HOUR_HAND]));
        hand(dc, t.min * 6.0, 180, 7, style, _hub);
        hub(dc);
    }

    private function hand(dc as Graphics.Dc, deg as Float, len as Number, width as Number,
                          style as Number, color as Number) as Void {
        var a = Math.toRadians(deg);
        var vx = Math.sin(a);
        var vy = -Math.cos(a);
        var w = width / 2.0;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        if (style == 0) {
            dc.fillPolygon([pt(vx, vy, -16, -w), pt(vx, vy, len, -w),
                            pt(vx, vy, len, w), pt(vx, vy, -16, w)]);
            var tip = pt(vx, vy, len, 0);
            dc.fillCircle(tip[0], tip[1], sc(w));
            return;
        }
        var b = len * 0.28;
        dc.fillPolygon([pt(vx, vy, -16, -w * 0.5), pt(vx, vy, b, -w * 1.15), pt(vx, vy, len, 0),
                        pt(vx, vy, b, w * 1.15), pt(vx, vy, -16, w * 0.5)]);
        if (style == 2) {
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([pt(vx, vy, 16, -w * 0.35), pt(vx, vy, b, -w * 0.62),
                            pt(vx, vy, len - 15, 0), pt(vx, vy, b, w * 0.62), pt(vx, vy, 16, w * 0.35)]);
        }
    }

    private function hub(dc as Graphics.Dc) as Void {
        dc.setColor(_hub, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(_c, _c, sc(10));
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(_c, _c, sc(5));
    }

    private function secondHand(dc as Graphics.Dc, sec as Number, color as Number) as Void {
        if (dc has :setAntiAlias) { dc.setAntiAlias(true); }
        pen(dc, color, 2);
        var vx = _sin[sec];
        var vy = -(_cos[sec] as Float);
        var a = pt(vx, vy, -32, 0);
        var b = pt(vx, vy, 192, 0);
        dc.drawLine(a[0], a[1], b[0], b[1]);
        hub(dc);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(_c, _c, sc(3));
    }

    // ------------------------------------------------------------ always-on

    // Under 2 % lit pixels; the whole picture moves up to 3 px each minute.
    private function alwaysOn(dc as Graphics.Dc, t as System.ClockTime) as Void {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        if (dc has :setAntiAlias) { dc.setAntiAlias(true); }
        _night = night(t.hour * 60 + t.min) ? _cfg[Opt.NIGHT_MODE] : 0;
        var shift = AOD_SHIFT[t.min % 5];
        var cx = _c + shift[0];
        var cy = _c + shift[1];
        pen(dc, tone(0x4A535C), 3);
        for (var k = 0; k < 60; k += 5) {
            var x = _sin[k] * _s;
            var y = _cos[k] * _s;
            dc.drawLine(cx + x * 196, cy - y * 196, cx + x * 212, cy - y * 212);
        }
        var hands = tone(0x8E99A4);
        aodHand(dc, cx, cy, ((t.hour % 12) * 60 + t.min) * 0.5, 108, 5, hands);
        aodHand(dc, cx, cy, t.min * 6.0, 172, 3, hands);
        pen(dc, hands, 2);
        dc.drawCircle(cx, cy, sc(6));
    }

    private function aodHand(dc as Graphics.Dc, cx as Number, cy as Number, deg as Float,
                             len as Number, width as Number, color as Number) as Void {
        var a = Math.toRadians(deg);
        var x = Math.sin(a) * _s;
        var y = Math.cos(a) * _s;
        pen(dc, color, width);
        dc.drawLine(cx + x * 7, cy - y * 7, cx + x * len, cy - y * len);
    }

    // ------------------------------------------------------------ helpers

    private function night(m as Number) as Boolean {
        if (_cfg[Opt.NIGHT_MODE] == 0 || _nightFrom < 0 || _nightTo < 0 || _nightFrom == _nightTo) {
            return false;
        }
        return _nightFrom < _nightTo ? (m >= _nightFrom && m < _nightTo)
                                     : (m >= _nightFrom || m < _nightTo);
    }

    private function minutes(d as Time.Duration or Null) as Number {
        return d != null ? d.value() / 60 : -1;
    }

    private function col(index as Number) as Number { return tone(Opt.COLORS[index]); }

    // Night mode: 1 = dimmed to 45 %, 2 = red monochrome.
    private function tone(c as Number) as Number {
        if (_night == 1) { return shade(c, 45); }
        if (_night == 2) {
            var r = (c >> 16) & 0xFF;
            var g = (c >> 8) & 0xFF;
            var b = c & 0xFF;
            var l = r > g ? r : g;
            l = l > b ? l : b;
            return (l * 70 / 100) << 16;
        }
        return c;
    }

    private function shade(c as Number, pct as Number) as Number {
        return ((((c >> 16) & 0xFF) * pct / 100) << 16) |
               ((((c >> 8) & 0xFF) * pct / 100) << 8) |
               ((c & 0xFF) * pct / 100);
    }

    private function smallIcon(k as Number, data as Boolean) {
        if (_small[k] == null) {
            var ids = [Rez.Drawables.S_alarm, Rez.Drawables.S_dnd, Rez.Drawables.S_btoff,
                       Rez.Drawables.S_bell, Rez.Drawables.S_battery, Rez.Drawables.I_sunset];
            _small[k] = WatchUi.loadResource(ids[k]);
        }
        return _small[k];
    }

    private function icon(dc as Graphics.Dc, bmp, x as Number, y as Number, color as Number) as Void {
        if (bmp == null) { return; }
        var bx = x - bmp.getWidth() / 2;
        var by = y - bmp.getHeight() / 2;
        if (dc has :drawBitmap2) {
            dc.drawBitmap2(bx, by, bmp, {:tintColor => color});
        } else {
            dc.drawBitmap(bx, by, bmp);
        }
    }

    private function text(dc as Graphics.Dc, x as Numeric, y as Numeric, fnt, s as String, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, fnt, s, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function pen(dc as Graphics.Dc, color as Number, width as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        var w = (width * _s + 0.5).toNumber();
        dc.setPenWidth(w < 1 ? 1 : w);
    }

    private function radial(dc as Graphics.Dc, k as Number, r1 as Number, r2 as Number) as Void {
        dc.drawLine(px(k, r1, true), px(k, r1, false), px(k, r2, true), px(k, r2, false));
    }

    // Point on the dial at minute position k and radius r (reference px).
    private function px(k as Number, r as Number, isX as Boolean) as Number {
        return isX ? (_c + _sin[k] * r * _s).toNumber() : (_c - _cos[k] * r * _s).toNumber();
    }

    // Point along a hand: `along` from the centre, `across` perpendicular.
    private function pt(vx, vy, along, across) as Array {
        return [_c + (vx * along - vy * across) * _s, _c + (vy * along + vx * across) * _s];
    }

    private function sc(v as Numeric) as Number { return (v * _s + 0.5).toNumber(); }

    private function font(size as Number, fallback) {
        if (Graphics has :getVectorFont) {
            var f = Graphics.getVectorFont({
                :face => ["RobotoCondensedBold", "RobotoBold", "RobotoRegular"],
                :size => (size * _s + 0.5).toNumber()
            });
            if (f != null) { return f; }
        }
        return fallback;
    }
}
