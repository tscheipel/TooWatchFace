import Toybox.Application;
import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Application.WatchFaceConfig;
import Toybox.Complications;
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
//    Gradients, shadows and rounded shapes therefore cost nothing per second.
//  * Always-on: a separate minimal path (12 marks, thin hands, pixel shift),
//    no sensor or complication reads at all.
//
// Coordinates use the Forerunner 970 grid (454 x 454 px, centre 227) and are
// scaled with _s, so the simulator can also preview other round watches.
class Face extends WatchUi.WatchFace {
    // Main fields sit on the axes, halfway between centre and edge:
    // top, left, bottom. Small fields share the left column, mirrored
    // above and below the horizontal axis (block centre = icon + value).
    private const MAIN = [[227, 114], [114, 227], [227, 340]];
    private const SMALL = [[114, 117], [114, 337]];
    private const RING_R = 58;
    private const TIME_RIGHT = 382;   // right edge of the digital time column
    private const AOD_SHIFT = [[0, 0], [3, 0], [0, 3], [-3, 0], [0, -3]];
    // Half circle in 30 degree steps (cos / sin), used for round bar ends.
    private const CAP_C = [0.0, 0.5, 0.866, 1.0, 0.866, 0.5, 0.0];
    private const CAP_S = [-1.0, -0.866, -0.5, 0.0, 0.5, 0.866, 1.0];
    // Vertical rhythm of the time column (reference px).
    private const HOUR_Y = 186;
    private const MIN_Y = 243;

    private var _s as Float = 1.0;
    private var _size as Number = 454;
    private var _c as Number = 227;
    private var _sin as Array = [];
    private var _cos as Array = [];
    private var _fonts as Array = [];
    private var _fontCache as Dictionary = {};  // vector fonts by pixel size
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
    private var _hrSlot as Boolean = false;   // heart rate is on screen
    private var _hrShown as String = "";      // heart rate text in the cached image
    private var _hrSec as Number = -1;        // second of the last heart rate check
    // Dial geometry, rebuilt only when size or tick settings change.
    private var _tickPolys as Array = [];   // hour bars (polygons) or dots ([x, y])
    private var _tickNums as Array = [];    // numerals [x, y, text]
    private var _minTicks as Array = [];    // flat: x1, y1, x2, y2 (lines) or x, y (dots)
    // Native watch face editor (API 5.1)
    private var _configId = null;             // saved editor configuration to show
    private var _editMode as Boolean = false; // started inside the editor
    private var _editSlot as Number = 0;      // slot the editor highlights (1..5)
    private var _editingField as Boolean = false;
    private var _themeDone = null;            // theme whose colours are applied
    private var _sessionStart = null;         // editor state when the editor opened (no snapshot case)

    function initialize(configId, editMode as Boolean) {
        WatchFace.initialize();
        _configId = configId;
        _editMode = editMode;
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
            font(29, true, Graphics.FONT_SMALL),   // 0 dial numerals
            font(24, true, Graphics.FONT_TINY)     // 1 battery percent, race tags
        ];
        _fontCache = {};
        _buf = null;
        _stamp = -1;
        buildDial();
    }

    // Called on start and whenever a setting changed (app or watch menu).
    function reload() as Void {
        _cfg = [];
        for (var i = 0; i < Opt.COUNT; i++) { _cfg.add(Opt.read(i)); }
        var persist = !_editMode;
        _themeDone = Storage.getValue("theme");
        _fontCache = {};
        applyTheme(persist);
        if (Application has :WatchFaceConfig) {
            syncFromEditor(persist);
            if (persist) { syncToEditor(); }
        }
        buildDial();

        var data = [_cfg[Opt.F1_DATA], _cfg[Opt.F2_DATA], _cfg[Opt.F3_DATA],
                    _cfg[Opt.S1_DATA], _cfg[Opt.S2_DATA]];
        _hrSlot = data.indexOf(Met.HEART_RATE) >= 0;
        for (var i = 0; i < 5; i++) {
            var id = Opt.icon(data[i]);
            _icons[i] = id != null ? WatchUi.loadResource(id) : null;
        }

        var p = UserProfile.getProfile();
        _metrics.totalGoal = Opt.TOTAL_GOALS[_cfg[Opt.TOTAL_CAL_GOAL]];
        _metrics.activeGoal = Opt.ACTIVE_GOALS[_cfg[Opt.ACTIVE_CAL_GOAL]];
        _metrics.loadProfile(p);
        var nf = _cfg[Opt.NIGHT_FROM];
        var nt = _cfg[Opt.NIGHT_TO];
        _nightFrom = nf > 0 ? (nf - 1) * 60 : minutes(p.sleepTime);
        _nightTo = nt > 0 ? (nt - 1) * 60 : minutes(p.wakeTime);
        _stamp = -1;
    }

    // A newly selected colour theme writes its colours into the single colour
    // options once; afterwards they stay editable one by one.
    private function applyTheme(persist as Boolean) as Void {
        var th = _cfg[Opt.THEME];
        if (th > 0 && _themeDone != th) {
            var roles = Opt.THEME_ROLES;
            var vals = Opt.THEMES[th - 1];
            for (var k = 0; k < roles.size(); k++) {
                var key = roles[k];
                var v = vals[k];
                if (key == Opt.SEC_HAND) {
                    if (_cfg[key] == 0) { continue; }   // keep the second hand off
                    v += 1;
                }
                setOpt(key, v, persist);
            }
        }
        _themeDone = th;
        if (persist) { Storage.setValue("theme", th); }
    }

    private function setOpt(key as Number, v as Number, persist as Boolean) as Void {
        _cfg[key] = v;
        if (persist) { Properties.setValue(Opt.KEYS[key], v); }
    }

    // ------------------------------------------------------------ native editor
    //
    // The menu (watch menu / Connect app) holds the full settings and wins.
    // From the editor only what was changed there since the last snapshot is
    // taken over: style -> colour theme, data colour -> value colour, accent
    // colour -> hour and date colour, the five data slots -> field values.
    // Menu changes are written back into the editor where it can show them.

    // [style, data colour, accent colour, slot 1..5 complication types]; -1 = unset
    private function editorState(s as WatchFaceConfig.Settings) as Array {
        var st = [s.styleId != null ? s.styleId : -1, colorOf(s.complicationColor), colorOf(s.accentColor),
                  -1, -1, -1, -1, -1];
        var refs = s.complicationSettings;
        if (refs != null) {
            for (var i = 0; i < refs.size(); i++) {
                var id = refs[i].uniqueIdentifier;
                var cid = refs[i].complicationId;
                if (id != null && id >= 1 && id <= 5 && cid != null) { st[2 + id] = cid.getType(); }
            }
        }
        return st;
    }

    private function colorOf(c) as Number {
        return (c != null && c.color != null) ? c.color as Number : -1;
    }

    private function syncFromEditor(persist as Boolean) as Void {
        var s = WatchFaceConfig.getSettings(_configId);
        if (s == null && _configId != null) { s = WatchFaceConfig.getSettings(null); }
        if (s == null) { return; }
        var cur = editorState(s);
        var old = Storage.getValue("wfc");
        if (!(old instanceof Array) || old.size() != cur.size()) {
            if (persist) {
                // First start with editor support: adopt it without touching the menu settings.
                Storage.setValue("wfc", cur);
                return;
            }
            // Editor instance without a snapshot: always preview the style the
            // editor shows; colours and fields only once they differ from the
            // state the editor opened with.
            if (_sessionStart == null) { _sessionStart = cur.slice(0, null); }
            old = (_sessionStart as Array).slice(0, null);
            old[0] = -2;
        }
        if (cur[0] != old[0] && cur[0] >= 1 && cur[0] <= Opt.THEMES.size()) {
            setOpt(Opt.THEME, cur[0], persist);
            applyTheme(persist);
        }
        var custom = false;
        if (cur[1] != old[1] && cur[1] >= 0) {
            setOpt(Opt.VALUE_COLOR, paletteIndex(cur[1]), persist);
            custom = true;
        }
        if (cur[2] != old[2] && cur[2] >= 0) {
            var c = paletteIndex(cur[2]);
            setOpt(Opt.HOUR_COLOR, c, persist);
            setOpt(Opt.DATE_COLOR, c, persist);
            custom = true;
        }
        if (custom) {
            // A single colour changed: the theme becomes "Eigene", as in the menu.
            setOpt(Opt.THEME, 0, persist);
            _themeDone = 0;
            if (persist) { Storage.setValue("theme", 0); }
        }
        for (var k = 0; k < 5; k++) {
            if (cur[3 + k] != old[3 + k] && cur[3 + k] >= 0) {
                var m = Met.fromEditorType(cur[3 + k]);
                if (m > 0) { setOpt(Opt.SLOT_KEYS[k], m, persist); }
            }
        }
        if (persist) { Storage.setValue("wfc", cur); }
    }

    // Write the menu state into the editor where it can show it, then keep
    // what the editor really holds as the new snapshot.
    private function syncToEditor() as Void {
        if (!(WatchFaceConfig has :setSettings)) { return; }
        var s = WatchFaceConfig.getSettings(_configId);
        if (s == null) { return; }
        var cur = editorState(s);
        var want = cur.slice(0, null);
        if (_cfg[Opt.THEME] > 0) { want[0] = _cfg[Opt.THEME]; }
        want[1] = Opt.COLORS[_cfg[Opt.VALUE_COLOR]];
        want[2] = Opt.COLORS[_cfg[Opt.HOUR_COLOR]];
        for (var k = 0; k < 5; k++) {
            var t = Met.editorType(_cfg[Opt.SLOT_KEYS[k]]);
            if (t != null) { want[3 + k] = t; }
        }
        var differs = false;
        for (var i = 0; i < want.size(); i++) { if (want[i] != cur[i]) { differs = true; } }
        if (differs) {
            if (want[0] > 0) { s.styleId = want[0]; }
            if (s.complicationColor != null) { s.complicationColor.color = want[1]; }
            if (s.accentColor != null) { s.accentColor.color = want[2]; }
            var refs = s.complicationSettings;
            if (refs != null) {
                for (var i = 0; i < refs.size(); i++) {
                    var id = refs[i].uniqueIdentifier;
                    if (id != null && id >= 1 && id <= 5 && want[2 + id] >= 0 && want[2 + id] != cur[2 + id]) {
                        refs[i].complicationId = new Complications.Id(want[2 + id]);
                    }
                }
            }
            try {
                WatchFaceConfig.setSettings(_configId, s);
            } catch (e) {
                // Editor not writable here: the snapshot below keeps the menu in charge.
            }
            s = WatchFaceConfig.getSettings(_configId);
            if (s == null) { return; }
            cur = editorState(s);
        }
        Storage.setValue("wfc", cur);
    }

    // Palette index of an editor colour (exact, else the closest).
    private function paletteIndex(rgb as Number) as Number {
        var best = 0;
        var bestD = 999999;
        for (var i = 0; i < Opt.COLORS.size(); i++) {
            var c = Opt.COLORS[i];
            var d = (((c >> 16) & 0xFF) - ((rgb >> 16) & 0xFF)).abs() +
                    (((c >> 8) & 0xFF) - ((rgb >> 8) & 0xFF)).abs() +
                    ((c & 0xFF) - (rgb & 0xFF)).abs();
            if (d < bestD) { bestD = d; best = i; }
        }
        return best;
    }

    // Editor callbacks (WatchFaceDelegate). Inside the editor every change is
    // only previewed; it is stored when the face runs normally again.
    function editorEdited(configId, type) as Void {
        if (configId != null) { _configId = configId; }
        reload();
        _editingField = (type == WatchUi.WATCH_FACE_CONFIG_TYPE_COMPLICATION);
        _stamp = -1;
        WatchUi.requestUpdate();
    }

    // Drawable the editor animates for the selected slot; the face itself
    // leaves that slot out while it is being edited.
    function fieldDrawable(slot as Number) as WatchUi.Drawable {
        _editSlot = slot;
        _stamp = -1;
        var box;
        if (slot <= 3) {
            var r = sc(RING_R + 6);
            box = [sc(MAIN[slot - 1][0]) - r, sc(MAIN[slot - 1][1]) - r, 2 * r, 2 * r];
        } else {
            box = [sc(SMALL[slot - 4][0]) - sc(44), sc(SMALL[slot - 4][1]) - sc(38), sc(88), sc(76)];
        }
        return new FieldDrawable(self, slot, box);
    }

    function drawSlot(dc as Graphics.Dc, slot as Number) as Void {
        if (dc has :setAntiAlias) { dc.setAntiAlias(true); }
        _metrics.begin();
        if (slot <= 3) { mainField(dc, slot - 1); } else { smallField(dc, slot - 4); }
    }

    function onShow() as Void { _stamp = -1; }

    // Long press on a field opens the matching Garmin view (WatchFaceDelegate.onPress).
    function press(x as Number, y as Number) as Boolean {
        var m = fieldAt(x, y);
        if (m <= 0) { return false; }
        var type = Met.pressTarget(m);
        if (type == null) { return false; }
        try {
            Complications.exitTo(new Complications.Id(type));
            return true;
        } catch (e) {
            return false;
        }
    }

    // Metric of the field under (x, y), 0 if none.
    private function fieldAt(x as Number, y as Number) as Number {
        var slot = slotAt(x, y);
        return slot > 0 ? _cfg[Opt.SLOT_KEYS[slot - 1]] : 0;
    }

    // Field slot under (x, y): 1..3 main fields, 4..5 small fields, 0 none.
    function slotAt(x as Number, y as Number) as Number {
        var r = sc(RING_R + 6);
        for (var i = 0; i < 3; i++) {
            var dx = x - sc(MAIN[i][0]);
            var dy = y - sc(MAIN[i][1]);
            if (dx * dx + dy * dy <= r * r) { return i + 1; }
        }
        for (var i = 0; i < 2; i++) {
            if ((x - sc(SMALL[i][0])).abs() <= sc(44) && (y - sc(SMALL[i][1])).abs() <= sc(38)) {
                return i + 4;
            }
        }
        return 0;
    }
    function onExitSleep() as Void { _sleep = false; _stamp = -1; WatchUi.requestUpdate(); }
    function onEnterSleep() as Void { _sleep = true; WatchUi.requestUpdate(); }

    function onUpdate(dc as Graphics.Dc) as Void {
        var t = System.getClockTime();
        // Inside the native editor always show the full colour face, even if
        // the system puts the watch into low power: styles must be previewable.
        if (_sleep && !_editMode) {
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
            } else if (_hrSlot && t.sec % 5 == 0 && t.sec != _hrSec) {
                // Heart rate every 5 s while awake; redraw only if the number changed.
                _hrSec = t.sec;
                _metrics.begin();
                if (!(_metrics.read(Met.HEART_RATE)[0] as String).equals(_hrShown)) {
                    compose(bmp.getDc(), t);
                }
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
        for (var i = 0; i < 3; i++) {
            if (!(_editingField && _editSlot == i + 1)) { mainField(dc, i); }
        }
        for (var i = 0; i < 2; i++) {
            if (!(_editingField && _editSlot == i + 4)) { smallField(dc, i); }
        }
        timeBlock(dc, t);
        hands(dc, t);
    }

    // ------------------------------------------------------------ dial

    // Hour marks run to the very edge of the display; minute marks are short
    // and dim between them. The shapes are computed once in buildDial(), so
    // the per-minute redraw only fills ready-made polygons.
    private function buildDial() as Void {
        var ht = _cfg[Opt.HOUR_TICKS];
        var mt = _cfg[Opt.MIN_TICKS];
        _tickPolys = [];
        _tickNums = [];
        _minTicks = [];
        for (var k = 0; k < 60; k++) {
            var vx = _sin[k];
            var vy = -(_cos[k] as Float);
            if (k % 5 == 0) {
                if (ht == 0) { continue; }
                if (ht == 4 && k % 15 == 0) {
                    _tickNums.add([px(k, 198, true), px(k, 198, false), ["12", "3", "6", "9"][k / 15]]);
                } else if (ht == 3) {
                    _tickPolys.add([px(k, 217, true), px(k, 217, false)]);
                } else {
                    var from = ht == 2 ? 186 : 203;
                    if (k == 0) {
                        _tickPolys.add(tickPoly(vx, vy, from, -5.5, 2.5));
                        _tickPolys.add(tickPoly(vx, vy, from, 5.5, 2.5));
                    } else {
                        _tickPolys.add(tickPoly(vx, vy, from, 0, 3.2));
                    }
                }
            } else if (mt == 1) {
                _minTicks.addAll([px(k, 217, true), px(k, 217, false), px(k, 226, true), px(k, 226, false)]);
            } else if (mt == 2) {
                _minTicks.addAll([px(k, 221, true), px(k, 221, false)]);
            }
        }
    }

    // Hour bar from radius `from` to beyond the edge, round inner end only.
    private function tickPoly(vx, vy, from, off, hw) as Array {
        var pts = [pt(vx, vy, 232, off - hw), pt(vx, vy, 232, off + hw)];
        for (var i = 0; i < 7; i++) {
            pts.add(pt(vx, vy, from - hw * CAP_C[i], off - hw * CAP_S[i]));
        }
        return pts;
    }

    private function dial(dc as Graphics.Dc) as Void {
        var hc = col(_cfg[Opt.HOUR_TICK_COLOR]);
        dc.setColor(hc, Graphics.COLOR_TRANSPARENT);
        var dots = _cfg[Opt.HOUR_TICKS] == 3;
        for (var i = 0; i < _tickPolys.size(); i++) {
            var t = _tickPolys[i] as Array;
            if (dots) { dc.fillCircle(t[0], t[1], sc(6)); } else { dc.fillPolygon(t); }
        }
        for (var i = 0; i < _tickNums.size(); i++) {
            var t = _tickNums[i] as Array;
            text(dc, t[0], t[1], _fonts[0], t[2] as String, hc);
        }
        var mt = _cfg[Opt.MIN_TICKS];
        var mc = col(_cfg[Opt.MIN_TICK_COLOR]);
        if (mt == 1) {
            pen(dc, mc, 2);
            for (var i = 0; i < _minTicks.size(); i += 4) {
                dc.drawLine(_minTicks[i], _minTicks[i + 1], _minTicks[i + 2], _minTicks[i + 3]);
            }
        } else if (mt == 2) {
            dc.setColor(mc, Graphics.COLOR_TRANSPARENT);
            var r = sc(2);
            for (var i = 0; i < _minTicks.size(); i += 2) {
                dc.fillCircle(_minTicks[i], _minTicks[i + 1], r);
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
        if (m == Met.HEART_RATE) { _hrShown = d[0] as String; }

        var reached = ring == 1 && d[1] != null && (d[1] as Float) >= 1.0 && m != Met.HEART_RATE;
        var addOn = _cfg[Opt.OVER_ICON];   // 1 check + factor, 2 percent, 3 icon check, 4 icon factor, 5 factor below
        if (_cfg[Opt.FIELD_BG] == 1) {
            dc.setColor(shade(fc, 13), Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, y, r - sc(3));
        }
        if (ring > 0 && m != Met.HEART_RATE) {
            var f = d[1];
            if (ring == 1 && f != null) {
                // Thin dark track for what is still missing, gradient arc for progress.
                if (f < 0.999) {
                    pen(dc, shade(fc, 34), 2);
                    dc.drawCircle(x, y, r);
                }
                if (f > 0.004) { progressArc(dc, x, y, r, f, fc); }
            } else {
                pen(dc, fc, 4);
                dc.drawCircle(x, y, r);
            }
        }

        iconRow(dc, iconFor(i, m), d, x, y - sc(24), fc);
        var times = reached ? (d[1] as Float).toNumber() : 0;
        if (reached && (addOn == 3 || (addOn == 4 && times < 2))) {
            dc.setColor(fc, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x + sc(17), y - sc(14), sc(8));
            check(dc, x + sc(17), y - sc(14), sc(10), Graphics.COLOR_BLACK, 2);
        } else if (reached && addOn == 4) {
            // Factor in the filled badge from 2x on.
            var t = times + "\u00d7";
            var tf = fontAt(17, true);
            var bw = dc.getTextWidthInPixels(t, tf) + sc(8);
            var bh = sc(18);
            if (bw < bh) { bw = bh; }
            dc.setColor(fc, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(x + sc(17) - bw / 2, y - sc(14) - bh / 2, bw, bh, bh / 2);
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + sc(17), y - sc(14), tf, t, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }
        var value = d[0] as String;
        var p = pct(Opt.F1_SIZE + i);
        var fnt = fit(dc, value, sc(102), [fsz(40, p), fsz(33, p), fsz(26, p), fsz(21, p)]);
        text(dc, x, y + sc(15), fnt, value, col(_cfg[Opt.VALUE_COLOR]));
        if (reached && addOn == 2) {
            text(dc, x, y + sc(42), fontAt(fsz(18, p), true), ((d[1] as Float) * 100).toNumber() + " %", fc);
        } else if (reached && addOn == 5) {
            // Factor below the value from 2x on, a small check before that.
            if (times >= 2) {
                text(dc, x, y + sc(42), fontAt(fsz(18, p), true), times + "\u00d7", fc);
            } else {
                check(dc, x, y + sc(42), sc(12), fc, 2);
            }
        }
    }

    // Goal ring from 12 o'clock clockwise. Below 100 %: dark-to-bright gradient.
    // From 100 %: "Ring bei erreichtem Ziel" (gradient or solid), optionally
    // "Übererfüllung Ring" (keeps running over the first lap) and the
    // "Übererfüllung Zusatzicon" check + factor at 12 o'clock.
    private function progressArc(dc as Graphics.Dc, x as Number, y as Number, r as Number,
                                 f as Float, color as Number) as Void {
        if (f < 1.0) {
            gradArc(dc, x, y, r, f * 360.0, color, 8, true);
            return;
        }
        var full = _cfg[Opt.GOAL_RING] == 1;
        var over = f - 1.0;
        var rest = over - over.toNumber();       // part of the running lap
        var turn = _cfg[Opt.OVER_GRAD];
        if (_cfg[Opt.OVER_RING] == 1 && !full && turn > 0 && rest > 0.004) {
            // Gradient turns with the head instead of restarting at 12 o'clock.
            var head = rest * 360.0;
            // 360: darkest right behind the head. 540: the gradient spans one and a
            // half laps, so the visible lap starts mid-bright behind the head.
            // Optional bright head: right after the goal the new lap is fully
            // bright from 12 o'clock; once it is as long as the setting, the bright
            // part travels with the head and the gradient follows behind it.
            var core = [0, 60, 120, 180][_cfg[Opt.OVER_CORE]];
            // Grows only once, right after 100 % (total surplus, not the current
            // lap), so it keeps turning smoothly into the third lap and beyond.
            var grown = over * 360.0;
            var b = grown < core ? grown : core;
            // Same slope as without the bright head: the gradient (virtually 360
            // or 540 degrees long, 15 % -> 100 %) is shifted by the bright part,
            // so its dark end only reaches the brightness it has there.
            var span = turn == 1 ? 360.0 : 540.0;
            var lo = (100 - 85 * (360.0 - b) / span + 0.5).toNumber();
            gradFrom(dc, x, y, r, head, 360.0 - b, color, 8, lo);
            if (b > 0) {
                pen(dc, color, 8);
                dc.drawArc(x, y, r, Graphics.ARC_CLOCKWISE, wrap((90 - (head - b)).toNumber()), wrap((90 - head).toNumber()));
                var cap = ((8 * _s + 0.5).toNumber()) / 2.0 - 0.5;
                var e = Math.toRadians(90 - head);
                dc.setColor(color, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(x + r * Math.cos(e), y - r * Math.sin(e), cap);
            }
        } else {
            lap(dc, x, y, r, color, full);
        }
        if (_cfg[Opt.OVER_RING] == 1 && (full || turn == 0)) {
            if (rest > 0.004) {
                headShadow(dc, x, y, r, rest * 360.0, 8);
                if (full) {
                    solidArc(dc, x, y, r, rest * 360.0, color, 8);
                } else {
                    gradArc(dc, x, y, r, rest * 360.0, color, 8, true);
                }
            }
        }
        if (_cfg[Opt.OVER_ICON] == 1) {
            // Check mark at 12 o'clock, factor beside it from 2x on.
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, y - r, sc(10));
            check(dc, x, y - r, sc(12), Graphics.COLOR_WHITE, 3);
            var n = f.toNumber();
            if (n >= 2) {
                var t = n + "\u00d7";
                var tf = fontAt(18, true);
                var tw = dc.getTextWidthInPixels(t, tf);
                dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
                dc.fillRoundedRectangle(x + sc(10), y - r - sc(10), tw + sc(6), sc(20), sc(5));
                dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.drawText(x + sc(13), y - r, tf, t, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            }
        }
    }

    // Gradient arc starting `from` degrees clockwise of 12 o'clock, `deg` long,
    // from `lo` % brightness to full colour; bright round cap at the head.
    private function gradFrom(dc as Graphics.Dc, x as Number, y as Number, r as Number, from as Float,
                              deg as Float, color as Number, width as Number, lo as Number) as Void {
        var n = (deg / 18).toNumber() + 1;
        for (var k = 0; k < n; k++) {
            var a0 = (90 - (from + deg * k / n)).toNumber();
            var a1 = (90 - (from + deg * (k + 1) / n)).toNumber() - (k < n - 1 ? 1 : 0);
            pen(dc, shade(color, lo + (100 - lo) * (k + 1) / n), width);
            dc.drawArc(x, y, r, Graphics.ARC_CLOCKWISE, wrap(a0), wrap(a1));
        }
        var cap = ((width * _s + 0.5).toNumber()) / 2.0 - 0.5;
        var e = Math.toRadians(90 - from - deg);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x + r * Math.cos(e), y - r * Math.sin(e), cap);
    }

    // One full lap: solid, or the usual gradient.
    private function lap(dc as Graphics.Dc, x as Number, y as Number, r as Number, color as Number, solid as Boolean) as Void {
        if (solid) {
            pen(dc, color, 8);
            dc.drawCircle(x, y, r);
        } else {
            gradArc(dc, x, y, r, 360.0, color, 8, true);
        }
    }

    // Arc of `deg` degrees from 12 o'clock, dark-to-bright gradient, round caps.
    private function gradArc(dc as Graphics.Dc, x as Number, y as Number, r as Number,
                             deg as Float, color as Number, width as Number, caps as Boolean) as Void {
        var n = (deg / 18).toNumber() + 1;
        for (var k = 0; k < n; k++) {
            var a0 = 90 - (deg * k / n).toNumber();
            var a1 = 90 - (deg * (k + 1) / n).toNumber() - (k < n - 1 ? 1 : 0);
            pen(dc, shade(color, 35 + 65 * (k + 1) / n), width);
            dc.drawArc(x, y, r, Graphics.ARC_CLOCKWISE, wrap(a0), wrap(a1));
        }
        if (!caps) { return; }
        // Cap radius = exactly half the pen width, so the ends do not bulge.
        var cap = ((width * _s + 0.5).toNumber()) / 2.0 - 0.5;
        dc.setColor(shade(color, 35 + 65 / n), Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y - r, cap);
        var e = Math.toRadians(90 - deg);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x + r * Math.cos(e), y - r * Math.sin(e), cap);
    }

    private function solidArc(dc as Graphics.Dc, x as Number, y as Number, r as Number,
                              deg as Float, color as Number, width as Number) as Void {
        pen(dc, color, width);
        dc.drawArc(x, y, r, Graphics.ARC_CLOCKWISE, 90, wrap(90 - deg.toNumber()));
        var cap = ((width * _s + 0.5).toNumber()) / 2.0 - 0.5;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y - r, cap);
        var e = Math.toRadians(90 - deg);
        dc.fillCircle(x + r * Math.cos(e), y - r * Math.sin(e), cap);
    }

    // Dark crescent just ahead of the head of a running lap, so it reads on top.
    private function headShadow(dc as Graphics.Dc, x as Number, y as Number, r as Number, deg as Float, width as Number) as Void {
        var e = Math.toRadians(90 - deg - 4);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x + r * Math.cos(e), y - r * Math.sin(e), (width * _s) / 2.0 + sc(1));
    }

    // Check mark centred at (cx, cy), `size` px wide.
    private function check(dc as Graphics.Dc, cx as Number, cy as Number, size as Number, color as Number, width as Number) as Void {
        pen(dc, color, width);
        var h = size / 2.0;
        dc.drawLine(cx - h, cy, cx - h * 0.25, cy + h * 0.7);
        dc.drawLine(cx - h * 0.25, cy + h * 0.7, cx + h, cy - h * 0.6);
    }

    private function smallField(dc as Graphics.Dc, i as Number) as Void {
        var m = _cfg[Opt.S1_DATA + 2 * i];
        if (m == 0) { return; }
        var x = sc(SMALL[i][0]);
        var y = sc(SMALL[i][1]);
        var d = _metrics.read(m);
        if (m == Met.HEART_RATE) { _hrShown = d[0] as String; }
        iconRow(dc, iconFor(3 + i, m), d, x, y - sc(17), col(_cfg[Opt.S1_COLOR + 2 * i]));
        var value = d[0] as String;
        var p = pct(Opt.S1_SIZE + i);
        var fnt = fit(dc, value, sc(84), [fsz(30, p), fsz(24, p), fsz(21, p)]);
        text(dc, x, y + sc(18), fnt, value, col(_cfg[Opt.VALUE_COLOR]));
    }

    // Icon, or icon plus a small tag to its right (race predictions: 5K, 10K, HM, M).
    private function iconRow(dc as Graphics.Dc, bmp, d as Array, x as Number, y as Number, color as Number) as Void {
        if (d.size() < 3 || bmp == null) {
            icon(dc, bmp, x, y, color);
            return;
        }
        var tag = d[2] as String;
        var iw = bmp.getWidth();
        var gap = sc(4);
        var tw = dc.getTextWidthInPixels(tag, _fonts[1]);
        var x0 = x - (iw + gap + tw) / 2;
        icon(dc, bmp, x0 + iw / 2, y, color);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x0 + iw + gap, y, _fonts[1], tag, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // First size from the list (reference px) whose bold font fits the width.
    private function fit(dc as Graphics.Dc, s as String, room as Number, sizes as Array<Number>) {
        for (var k = 0; k < sizes.size() - 1; k++) {
            var f = fontAt(sizes[k], true);
            if (dc.getTextWidthInPixels(s, f) <= room) { return f; }
        }
        return fontAt(sizes[sizes.size() - 1], true);
    }

    // Font size setting of an element as a factor (0.70 .. 1.30).
    private function pct(opt as Number) as Float { return Opt.SCALES[_cfg[opt]] / 100.0; }

    // Font size in reference px for a base size and a size factor.
    private function fsz(base as Number, p as Float) as Number { return (base * p + 0.5).toNumber(); }

    // Vector font of a reference pixel size, loaded once and kept until settings change.
    private function fontAt(size as Number, bold as Boolean) {
        var key = size * 2 + (bold ? 1 : 0);
        var f = _fontCache.get(key);
        if (f == null) {
            f = font(size, bold, size >= 50 ? Graphics.FONT_NUMBER_MILD : (size >= 34 ? Graphics.FONT_MEDIUM : Graphics.FONT_SMALL));
            _fontCache.put(key, f);
        }
        return f;
    }

    // Right edge (screen px) of the top/bottom main field rings at height y,
    // so text in the time column can keep clear of them; 0 = nothing there.
    private function leftLimit(y as Numeric) as Number {
        var lim = 0;
        var r = sc(RING_R + 8);
        for (var i = 0; i < 3; i += 2) {
            if (_cfg[Opt.SLOT_KEYS[i]] == 0) { continue; }
            var dy = (y - sc(MAIN[i][1])).abs();
            if (dy < r) {
                var e = sc(MAIN[i][0]) + Math.sqrt(r * r - dy * dy).toNumber();
                if (e > lim) { lim = e; }
            }
        }
        return lim;
    }

    // Free width left of the time column for text centred at y with height h.
    private function room(xr as Number, y as Numeric, h as Numeric) as Number {
        var a = leftLimit(y - h / 2);
        var b = leftLimit(y);
        var c = leftLimit(y + h / 2);
        var lim = a > b ? a : b;
        lim = lim > c ? lim : c;
        // never reach under the hub in the centre of the dial
        var hub = sc(246);
        return xr - (lim > hub ? lim : hub);
    }

    private function iconFor(slot as Number, m as Number) {
        if (m == Met.NEXT_SUN && _metrics.sunsetNext) { return smallIcon(5); }
        return _icons[slot];
    }

    // ------------------------------------------------------------ time, date, status

    // Everything in this column is right-aligned to TIME_RIGHT.
    private function timeBlock(dc as Graphics.Dc, t as System.ClockTime) as Void {
        var ds = System.getDeviceSettings();
        var mode = _cfg[Opt.DIGITAL];
        var slim = _cfg[Opt.TIME_STYLE] == 1;
        var xr = sc(TIME_RIGHT);
        var h = t.hour;
        // "Stunde zweistellig": leading zero for the hour (24 h and 12 h).
        var hText = (ds.is24Hour ? h : (h + 11) % 12 + 1).format(_cfg[Opt.HOUR_ZERO] == 1 ? "%02d" : "%d");
        var mText = t.min.format("%02d");
        var hc = col(_cfg[Opt.HOUR_COLOR]);
        var mc = col(_cfg[Opt.MIN_COLOR]);
        var pt = pct(Opt.TIME_SIZE);
        var pd = pct(Opt.DATE_SIZE);
        var dateY = 227.0;
        var statusY = 190.0;

        if (mode == 1) {
            // Two lines around the same middle as at 100 %; spacing grows with the size.
            var hy = (HOUR_Y + MIN_Y) / 2.0 - (MIN_Y - HOUR_Y) / 2.0 * pt;
            var my = (HOUR_Y + MIN_Y) / 2.0 + (MIN_Y - HOUR_Y) / 2.0 * pt;
            var size = fsz(76, pt);
            var f = fontAt(size, !slim);
            var free = room(xr, sc((hy + my) / 2), sc(my - hy + 0.72 * size));
            while (size > 40 && (dc.getTextWidthInPixels(hText, f) > free || dc.getTextWidthInPixels(mText, f) > free)) {
                size -= 2;
                f = fontAt(size, !slim);
            }
            right(dc, xr, sc(hy), f, hText, hc);
            right(dc, xr, sc(my), f, mText, mc);
            dateY = my + 31 * pt + 13 * pd;
            statusY = hy - 27 * pt - 19;
        } else if (mode == 2) {
            var size = fsz(60, pt);
            var f = fontAt(size, !slim);
            var free = room(xr, sc(222), sc(0.72 * size));
            while (size > 32 && dc.getTextWidthInPixels(hText + ":" + mText, f) > free) {
                size -= 2;
                f = fontAt(size, !slim);
            }
            right(dc, xr, sc(222), f, mText, mc);
            right(dc, xr - dc.getTextWidthInPixels(mText, f), sc(222), f, hText + ":", hc);
            dateY = 222 + 22 * pt + 18 * pd;
            statusY = 222 - 22 * pt - 20;
        }

        if (_cfg[Opt.DATE_FORMAT] > 0) {
            var parts = dateParts();
            var size = fsz(29, pd);
            var df = fontAt(size, true);
            var free = room(xr, sc(dateY), sc(0.75 * size));
            while (size > 16 && partsWidth(dc, parts, df) > free) {
                size -= 2;
                df = fontAt(size, true);
            }
            var x = xr;
            var dColor = col(_cfg[Opt.DATE_COLOR]);
            var yColor = col(_cfg[Opt.DAY_COLOR]);
            for (var i = parts.size() - 2; i >= 0; i -= 2) {
                var s = parts[i] as String;
                right(dc, x, sc(dateY), df, s, parts[i + 1] ? yColor : dColor);
                x -= dc.getTextWidthInPixels(s, df);
            }
            dateY += 16 * pd + 13;
        }

        var limit = Opt.BATT_LIMITS[_cfg[Opt.BATT_LIMIT]];
        if (limit > 0) {
            var b = System.getSystemStats().battery.toNumber();
            if (b < limit) {
                var bc = b <= 15 ? tone(0xFF3B30) : col(_cfg[Opt.DATE_COLOR]);
                var label = b + "%";
                right(dc, xr, sc(dateY), _fonts[1], label, bc);
                var bmp = smallIcon(4);
                var tw = dc.getTextWidthInPixels(label, _fonts[1]);
                icon(dc, bmp, xr - tw - sc(4) - bmp.getWidth() / 2, sc(dateY), bc);
            }
        }

        // Status row above the digital time, right-aligned as well.
        var show = [];
        if (_cfg[Opt.SHOW_ALARM] == 1 && ds.alarmCount > 0) { show.add(0); }
        if (_cfg[Opt.SHOW_DND] == 1 && (ds has :doNotDisturb) && ds.doNotDisturb) { show.add(1); }
        if (_cfg[Opt.SHOW_BT] == 1 && !ds.phoneConnected) { show.add(2); }
        if (_cfg[Opt.SHOW_NOTIFY] == 1 && ds.notificationCount > 0) { show.add(3); }
        var n = show.size();
        if (n > 0) {
            var step = sc(27);
            var color = col(_cfg[Opt.STATUS_COLOR]);
            for (var i = 0; i < n; i++) {
                var bmp = smallIcon(show[i]);
                icon(dc, bmp, xr - bmp.getWidth() / 2 - (n - 1 - i) * step, sc(statusY), color);
            }
        }
    }

    private function partsWidth(dc as Graphics.Dc, parts as Array, f) as Number {
        var w = 0;
        for (var i = 0; i < parts.size(); i += 2) { w += dc.getTextWidthInPixels(parts[i] as String, f); }
        return w;
    }

    // Date as [text, isDay, text, isDay, ...] so month/weekday and day
    // number can have different colours.
    private function dateParts() as Array {
        var f = _cfg[Opt.DATE_FORMAT];
        var now = Time.now();
        var info = Gregorian.info(now, Time.FORMAT_MEDIUM);
        var wd = trimDot(info.day_of_week as String);
        var mon = trimDot(info.month as String);
        // "Datum zweistellig": leading zero for day and numeric month.
        var zero = _cfg[Opt.DATE_ZERO] == 1 ? "%02d" : "%d";
        var dd = (info.day as Number).format(zero);
        if (f == 1) { return [mon + " ", false, dd, true]; }
        if (f == 2) { return [dd, true, " " + mon, false]; }
        if (f == 3) { return [wd + " ", false, dd, true]; }
        if (f == 6) { return [wd + " ", false, dd, true, " " + mon, false]; }
        var num = "." + (Gregorian.info(now, Time.FORMAT_SHORT).month as Number).format(zero) + ".";
        return f == 4 ? [wd + " ", false, dd, true, num, false] : [dd, true, num, false];
    }

    private function trimDot(s as String) as String {
        var n = s.length();
        return (n > 1 && s.substring(n - 1, n).equals(".")) ? s.substring(0, n - 1) as String : s;
    }

    // ------------------------------------------------------------ hands

    private function hands(dc as Graphics.Dc, t as System.ClockTime) as Void {
        var style = _cfg[Opt.HAND_STYLE];
        _hub = col(_cfg[Opt.MIN_HAND]);
        hand(dc, ((t.hour % 12) * 60 + t.min) * 0.5, 116, 12, style, col(_cfg[Opt.HOUR_HAND]));
        hand(dc, t.min * 6.0, 184, 9, style, _hub);
        hub(dc);
    }

    // Styles: 0 modern (rounded, shadowed, dark lume channel), 1 stick,
    // 2 sword, 3 skeleton sword.
    private function hand(dc as Graphics.Dc, deg as Float, len as Number, width as Number,
                          style as Number, color as Number) as Void {
        var a = Math.toRadians(deg);
        var vx = Math.sin(a);
        var vy = -Math.cos(a);
        var w = width / 2.0;
        if (style <= 1) {
            if (style == 1) { w = w * 0.75; }
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            bar(dc, vx, vy, -16, len, 0, w + 2.5, true);
            dc.setColor(color, Graphics.COLOR_TRANSPARENT);
            bar(dc, vx, vy, -16, len, 0, w, true);
            if (style == 0) {
                dc.setColor(shade(color, 22), Graphics.COLOR_TRANSPARENT);
                bar(dc, vx, vy, len * 0.36, len - w * 1.3, 0, w * 0.4, true);
            }
            return;
        }
        var b = len * 0.28;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([pt(vx, vy, -16, -w * 0.5), pt(vx, vy, b, -w * 1.15), pt(vx, vy, len, 0),
                        pt(vx, vy, b, w * 1.15), pt(vx, vy, -16, w * 0.5)]);
        if (style == 3) {
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([pt(vx, vy, 16, -w * 0.35), pt(vx, vy, b, -w * 0.62),
                            pt(vx, vy, len - 15, 0), pt(vx, vy, b, w * 0.62), pt(vx, vy, 16, w * 0.35)]);
        }
    }

    private function hub(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(_c, _c, sc(13));
        dc.setColor(_hub, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(_c, _c, sc(10));
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(_c, _c, sc(4.5));
    }

    private function secondHand(dc as Graphics.Dc, sec as Number, color as Number) as Void {
        if (dc has :setAntiAlias) { dc.setAntiAlias(true); }
        var vx = _sin[sec];
        var vy = -(_cos[sec] as Float);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        bar(dc, vx, vy, -36, 196, 0, 1.2, false);
        bar(dc, vx, vy, -36, -16, 0, 2.6, true);   // counterweight
        hub(dc);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(_c, _c, sc(4));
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
            dc.drawLine(cx + x * 205, cy - y * 205, cx + x * 222, cy - y * 222);
        }
        var hands = tone(0x8E99A4);
        aodHand(dc, cx, cy, ((t.hour % 12) * 60 + t.min) * 0.5, 112, 5, hands);
        aodHand(dc, cx, cy, t.min * 6.0, 178, 3, hands);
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

    private function wrap(a as Number) as Number { return (a % 360 + 360) % 360; }

    private function smallIcon(k as Number) {
        if (_small[k] == null) {
            var ids = [Rez.Drawables.S_alarm, Rez.Drawables.S_dnd, Rez.Drawables.S_btoff,
                       Rez.Drawables.S_notify, Rez.Drawables.S_battery, Rez.Drawables.I_sunset];
            _small[k] = WatchUi.loadResource(ids[k]);
        }
        return _small[k];
    }

    private function icon(dc as Graphics.Dc, bmp, x as Numeric, y as Numeric, color as Number) as Void {
        if (bmp == null) { return; }
        var bx = (x - bmp.getWidth() / 2).toNumber();
        var by = (y - bmp.getHeight() / 2).toNumber();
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

    private function right(dc as Graphics.Dc, x as Numeric, y as Numeric, fnt, s as String, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, fnt, s, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function pen(dc as Graphics.Dc, color as Number, width as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        var w = (width * _s + 0.5).toNumber();
        dc.setPenWidth(w < 1 ? 1 : w);
    }

    // Filled bar along direction (vx, vy) from `from` to `to` (reference px),
    // shifted sideways by `off`, half width `hw`. Round ends are part of the
    // polygon (exact half circles), so they are never wider than the bar.
    // Uses the colour already set on dc.
    private function bar(dc as Graphics.Dc, vx, vy, from, to, off, hw, round as Boolean) as Void {
        if (!round) {
            dc.fillPolygon([pt(vx, vy, from, off - hw), pt(vx, vy, to, off - hw),
                            pt(vx, vy, to, off + hw), pt(vx, vy, from, off + hw)]);
            return;
        }
        var pts = [];
        for (var i = 0; i < 7; i++) {
            pts.add(pt(vx, vy, to + hw * CAP_C[i], off + hw * CAP_S[i]));
        }
        for (var i = 0; i < 7; i++) {
            pts.add(pt(vx, vy, from - hw * CAP_C[i], off - hw * CAP_S[i]));
        }
        dc.fillPolygon(pts);
    }

    // Point on the dial at minute position k and radius r (reference px).
    private function px(k as Number, r as Number, isX as Boolean) as Number {
        return isX ? (_c + _sin[k] * r * _s).toNumber() : (_c - _cos[k] * r * _s).toNumber();
    }

    // Point along a direction: `along` from the centre, `across` perpendicular.
    private function pt(vx, vy, along, across) as Array {
        return [_c + (vx * along - vy * across) * _s, _c + (vy * along + vx * across) * _s];
    }

    private function sc(v as Numeric) as Number { return (v * _s + 0.5).toNumber(); }

    private function font(size as Number, bold as Boolean, fallback) {
        if (Graphics has :getVectorFont) {
            var f = Graphics.getVectorFont({
                :face => bold ? ["RobotoCondensedBold", "RobotoRegular"]
                              : ["RobotoCondensedRegular", "RobotoRegular"],
                :size => (size * _s + 0.5).toNumber()
            });
            if (f != null) { return f; }
        }
        return fallback;
    }
}

// One data field as a drawable for the native editor's highlight animation.
class FieldDrawable extends WatchUi.Drawable {
    private var _face as Face;
    private var _slot as Number;

    function initialize(face as Face, slot as Number, box as Array) {
        Drawable.initialize({:locX => box[0], :locY => box[1], :width => box[2], :height => box[3]});
        _face = face;
        _slot = slot;
    }

    function draw(dc as Graphics.Dc) as Void {
        _face.drawSlot(dc, _slot);
    }
}
