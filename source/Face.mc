// SPDX-FileCopyrightText: 2026 Tobias Scheipel
// SPDX-License-Identifier: MIT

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
    private const EDITOR_KEY = "wfc";   // Storage: editor state at the last sync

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
    private var _iconMetric as Array<Number> = [-1, -1, -1, -1, -1];   // metric each icon was loaded for
    private var _small as Array = [null, null, null, null, null, null];
    private var _buf = null;
    private var _hasBuf as Boolean = false;   // device can buffer the picture
    private var _aa as Boolean = false;       // device draws anti-aliased
    private var _stamp as Number = -1;
    private var _sleep as Boolean = false;
    private var _night as Number = 0;
    private var _hub as Number = 0xFFFFFF;
    private var _hrSlot as Boolean = false;   // heart rate is on screen
    private var _hrShown = null;              // heart rate in the cached image
    private var _hrBox as Array = [null, null, null, null, null];   // its text box per slot [x, y, w, h]
    private var _hrSec as Number = -1;        // second of the last heart rate check
    // Night window from the user profile: minute of day of the next sleep and
    // wake time, their moments (epoch s) and when to read the profile again.
    private var _sleepMin as Number = -1;
    private var _wakeMin as Number = -1;
    private var _sleepAt as Number = 0;
    private var _wakeAt as Number = 0;
    private var _profileAt as Number = 0;
    // Dial geometry, rebuilt only when size or tick settings change.
    private var _dialKey as Number = -1;
    private var _tickPolys as Array = [];   // hour bars (polygons) or dots ([x, y])
    private var _tickNums as Array = [];    // numerals [x, y, text]
    private var _minTicks as Array = [];    // flat: x1, y1, x2, y2 (lines) or x, y (dots)
    // Point buffers for bars and hands, reused so the per-second path allocates nothing.
    private var _p4 as Array = [];
    private var _p14 as Array = [];
    // Native watch face editor (API 5.1)
    private var _configId = null;             // saved editor configuration to show
    private var _editMode as Boolean = false; // started inside the editor
    private var _editSlot as Number = 0;      // slot the editor highlights (1..5)
    private var _editingField as Boolean = false;
    private var _themeDone = null;            // theme whose colours are applied
    private var _wfc = null;                  // editor snapshot as stored
    private var _sessionStart = null;         // editor state when the editor opened (no snapshot case)

    function initialize(configId, editMode as Boolean) {
        WatchFace.initialize();
        _configId = configId;
        _editMode = editMode;
        _metrics = new Metrics();
        _hasBuf = Graphics has :createBufferedBitmap;
        for (var k = 0; k < 60; k++) {
            var a = k * Math.PI / 30;
            _sin.add(Math.sin(a));
            _cos.add(Math.cos(a));
        }
        for (var k = 0; k < 14; k++) {
            _p14.add([0.0, 0.0]);
            if (k < 4) { _p4.add([0.0, 0.0]); }
        }
        reload();
    }

    function onLayout(dc as Graphics.Dc) as Void {
        _size = dc.getWidth();
        _c = _size / 2;
        _s = _size / 454.0;
        _aa = dc has :setAntiAlias;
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
        _themeDone = Storage.getValue(Theme.STORE_KEY);
        // Sizes that are no longer used would otherwise pile up in the cache.
        if (_fontCache.size() > 24) { _fontCache = {}; }
        applyTheme(persist);
        if (Application has :WatchFaceConfig) {
            syncFromEditor(persist);
            if (persist) { syncToEditor(); }
        }
        buildDial();

        _hrSlot = false;
        for (var i = 0; i < 5; i++) {
            var m = _cfg[Opt.SLOT_KEYS[i]];
            if (m == Met.HEART_RATE) { _hrSlot = true; }
            if (m != _iconMetric[i]) {
                var id = Opt.icon(m);
                _icons[i] = id != null ? WatchUi.loadResource(id) : null;
                _iconMetric[i] = m;
            }
        }

        _metrics.totalGoal = Opt.TOTAL_GOALS[_cfg[Opt.TOTAL_CAL_GOAL]];
        _metrics.activeGoal = Opt.ACTIVE_GOALS[_cfg[Opt.ACTIVE_CAL_GOAL]];
        _metrics.loadProfile(UserProfile.getProfile());
        _profileAt = 0;   // read the night times from the profile again
        _stamp = -1;
    }

    // A newly selected colour theme writes its colours into the single colour
    // options once; afterwards they stay editable one by one.
    private function applyTheme(persist as Boolean) as Void {
        var th = _cfg[Opt.THEME];
        var stored = _themeDone;
        if (th != Opt.THEME_CUSTOM && th == _themeDone && !Theme.matches(th, _cfg)) {
            // A single colour was changed elsewhere (Connect app): the theme is
            // "Eigene" now, so choosing it again applies its colours again.
            th = Opt.THEME_CUSTOM;
            setOpt(Opt.THEME, th, persist);
        } else if (th != Opt.THEME_CUSTOM && th != _themeDone) {
            var roles = Opt.THEME_ROLES;
            for (var k = 0; k < roles.size(); k++) {
                var v = Theme.roleValue(th, k, _cfg[roles[k]]);
                if (v != null) { setOpt(roles[k], v, persist); }
            }
        }
        _themeDone = th;
        if (persist && stored != th) { Storage.setValue(Theme.STORE_KEY, th); }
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

    // Editor settings of the configuration shown, else of the active one (a
    // stale configuration id then is dropped for the rest of the session).
    private function editorSettings() as WatchFaceConfig.Settings or Null {
        var s = WatchFaceConfig.getSettings(_configId);
        if (s == null && _configId != null) {
            s = WatchFaceConfig.getSettings(null);
            if (s != null) { _configId = null; }
        }
        return s;
    }

    private function syncFromEditor(persist as Boolean) as Void {
        var s = editorSettings();
        if (s == null) { return; }
        var cur = editorState(s);
        _wfc = Storage.getValue(EDITOR_KEY);
        var old = _wfc;
        if (!(old instanceof Array) || old.size() != cur.size()) {
            if (persist) {
                // No snapshot yet (fresh install, possibly edited in the editor
                // before the first normal start): compare with the defaults the
                // editor starts from, so those edits are taken over too.
                old = Opt.editorDefaults();
            } else {
                // Editor instance without a snapshot: always preview the style the
                // editor shows; colours and fields only once they differ from the
                // state the editor opened with.
                if (_sessionStart == null) { _sessionStart = cur.slice(0, null); }
                old = (_sessionStart as Array).slice(0, null);
                old[0] = -2;
            }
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
            setOpt(Opt.THEME, Opt.THEME_CUSTOM, persist);
            if (persist && _themeDone != Opt.THEME_CUSTOM) { Storage.setValue(Theme.STORE_KEY, Opt.THEME_CUSTOM); }
            _themeDone = Opt.THEME_CUSTOM;
        }
        for (var k = 0; k < 5; k++) {
            if (cur[3 + k] != old[3 + k] && cur[3 + k] >= 0) {
                var m = Met.fromEditorType(cur[3 + k]);
                if (m > 0) { setOpt(Opt.SLOT_KEYS[k], m, persist); }
            }
        }
        if (persist) { storeSnapshot(cur); }
    }

    // Write the menu state into the editor where it can show it, then keep
    // what the editor really holds as the new snapshot. Only fields the editor
    // has are compared, so nothing is written when there is nothing to change.
    private function syncToEditor() as Void {
        if (!(WatchFaceConfig has :setSettings)) { return; }
        var s = editorSettings();
        if (s == null) { return; }
        var cur = editorState(s);
        var want = cur.slice(0, null);
        if (cur[0] >= 0 && _cfg[Opt.THEME] != Opt.THEME_CUSTOM) { want[0] = _cfg[Opt.THEME]; }
        if (cur[1] >= 0) { want[1] = Opt.COLORS[_cfg[Opt.VALUE_COLOR]]; }
        if (cur[2] >= 0) { want[2] = Opt.COLORS[_cfg[Opt.HOUR_COLOR]]; }
        for (var k = 0; k < 5; k++) {
            var t = Met.editorType(_cfg[Opt.SLOT_KEYS[k]]);
            if (cur[3 + k] >= 0 && t != null) { want[3 + k] = t; }
        }
        if (!same(want, cur)) {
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
            s = editorSettings();
            if (s == null) { return; }
            cur = editorState(s);
        }
        storeSnapshot(cur);
    }

    // Persist the editor snapshot, but only if it changed (flash writes).
    private function storeSnapshot(cur as Array) as Void {
        if (!same(cur, _wfc)) {
            Storage.setValue(EDITOR_KEY, cur);
            _wfc = cur;
        }
    }

    private function same(a as Array, b) as Boolean {
        if (!(b instanceof Array) || a.size() != b.size()) { return false; }
        for (var i = 0; i < a.size(); i++) {
            if (a[i] != b[i]) { return false; }
        }
        return true;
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

    function onShow() as Void {
        _stamp = -1;
        // Shown again while the watch already is in always-on (e.g. after an
        // app or widget closed): no onEnterSleep follows, so ask the display.
        if (System has :getDisplayMode) {
            _sleep = System.getDisplayMode() == System.DISPLAY_MODE_LOW_POWER;
        }
    }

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
                if (_metrics.heartRate() != _hrShown) { redrawHeartRate(bmp.getDc(), t); }
            }
            dc.drawBitmap(0, 0, bmp);
        }
        var sec = _cfg[Opt.SEC_HAND];
        if (sec != Opt.COLOR_NONE) { secondHand(dc, t.sec, col(sec - 1)); }
    }

    // ------------------------------------------------------------ cache

    // New heart rate: redraw only the box of its value text, clipped, with what
    // can overlap it there (field background, icon, dial, hands), instead of
    // the whole picture. First the box of the old value; if the new value is
    // wider, its box once more. The time column keeps clear of the fields.
    private function redrawHeartRate(dc as Graphics.Dc, t as System.ClockTime) as Void {
        _metrics.begin();
        if (_aa) { dc.setAntiAlias(true); }
        for (var slot = 0; slot < 5; slot++) {
            if (_cfg[Opt.SLOT_KEYS[slot]] != Met.HEART_RATE || (_editingField && _editSlot == slot + 1)) {
                continue;
            }
            var b = _hrBox[slot] as Array<Number> or Null;
            if (b == null) {
                compose(dc, t);
                return;
            }
            redrawIn(dc, t, slot, b);
            var nb = _hrBox[slot] as Array<Number>;
            if (nb[0] < b[0] || nb[1] < b[1] || nb[0] + nb[2] > b[0] + b[2] || nb[1] + nb[3] > b[1] + b[3]) {
                redrawIn(dc, t, slot, nb);
            }
        }
    }

    private function redrawIn(dc as Graphics.Dc, t as System.ClockTime, slot as Number, b as Array<Number>) as Void {
        dc.setClip(b[0], b[1], b[2], b[3]);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.fillRectangle(b[0], b[1], b[2], b[3]);
        dial(dc);
        if (slot < 3) { mainField(dc, slot); } else { smallField(dc, slot - 3); }
        hands(dc, t);
        dc.clearClip();
    }

    // Box [x, y, w, h] around centred text, with a small margin for anti-aliasing.
    private function textBox(dc as Graphics.Dc, x as Number, y as Number, f, s as String) as Array<Number> {
        var w = dc.getTextWidthInPixels(s, f) + 6;
        var h = dc.getFontHeight(f) + 4;
        return [x - w / 2, y - h / 2, w, h];
    }

    private function cache() {
        if (!_hasBuf) { return null; }
        var b = _buf != null ? _buf.get() : null;
        if (b == null) {
            _buf = Graphics.createBufferedBitmap({:width => _size, :height => _size});
            b = _buf.get();
            _stamp = -1;
        }
        return b;
    }

    private function compose(dc as Graphics.Dc, t as System.ClockTime) as Void {
        _night = night(t) ? _cfg[Opt.NIGHT_MODE] : Opt.NIGHT_OFF;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        if (_aa) { dc.setAntiAlias(true); }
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
        // Runs on start, on layout and on every settings change: only rebuild
        // when the screen size or a tick style really changed.
        var key = (_size * 8 + ht) * 8 + mt;
        if (key == _dialKey) { return; }
        _dialKey = key;
        _tickPolys = [];
        _tickNums = [];
        _minTicks = [];
        for (var k = 0; k < 60; k++) {
            var vx = _sin[k];
            var vy = -(_cos[k] as Float);
            if (k % 5 == 0) {
                if (ht == Opt.HT_OFF) { continue; }
                if (ht == Opt.HT_NUMERALS && k % 15 == 0) {
                    _tickNums.add([px(k, 198, true), px(k, 198, false), ["12", "3", "6", "9"][k / 15]]);
                } else if (ht == Opt.HT_DOTS) {
                    _tickPolys.add([px(k, 217, true), px(k, 217, false)]);
                } else {
                    var from = ht == Opt.HT_LONG_BARS ? 186 : 203;
                    if (k == 0) {
                        _tickPolys.add(tickPoly(vx, vy, from, -5.5, 2.5));
                        _tickPolys.add(tickPoly(vx, vy, from, 5.5, 2.5));
                    } else {
                        _tickPolys.add(tickPoly(vx, vy, from, 0, 3.2));
                    }
                }
            } else if (mt == Opt.MT_LINES) {
                _minTicks.addAll([px(k, 217, true), px(k, 217, false), px(k, 226, true), px(k, 226, false)]);
            } else if (mt == Opt.MT_DOTS) {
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
        var dots = _cfg[Opt.HOUR_TICKS] == Opt.HT_DOTS;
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
        if (mt == Opt.MT_LINES) {
            pen(dc, mc, 2);
            for (var i = 0; i < _minTicks.size(); i += 4) {
                dc.drawLine(_minTicks[i], _minTicks[i + 1], _minTicks[i + 2], _minTicks[i + 3]);
            }
        } else if (mt == Opt.MT_DOTS) {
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
        if (m == Met.HEART_RATE) { _hrShown = _metrics.lastHeartRate; }

        var reached = ring == Opt.RING_GOAL && d[1] != null && (d[1] as Float) >= 1.0 && m != Met.HEART_RATE;
        var addOn = _cfg[Opt.OVER_ICON];
        if (_cfg[Opt.FIELD_BG] == Opt.ON) {
            dc.setColor(shade(fc, 13), Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, y, r - sc(3));
        }
        if (ring != Opt.RING_OFF && m != Met.HEART_RATE) {
            var f = d[1];
            if (ring == Opt.RING_GOAL && f != null) {
                // Thin dark track for what is still missing, gradient arc for progress.
                // A goal metric without a value has f = 0: the track alone.
                if (f < 0.999) {
                    pen(dc, shade(fc, 34), 2);
                    dc.drawCircle(x, y, r);
                }
                if (f > 0.004) { progressArc(dc, x, y, r, f, fc); }
            } else {
                // "Voller Kreis", and metrics that have no goal at all.
                pen(dc, fc, 4);
                dc.drawCircle(x, y, r);
            }
        }

        iconRow(dc, iconFor(i, m), d, x, y - sc(24), fc);
        var times = reached ? (d[1] as Float).toNumber() : 0;
        if (reached && (addOn == Opt.ICON_BADGE_CHECK || (addOn == Opt.ICON_BADGE_FACTOR && times < 2))) {
            dc.setColor(fc, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x + sc(17), y - sc(14), sc(8));
            check(dc, x + sc(17), y - sc(14), sc(10), Graphics.COLOR_BLACK, 2);
        } else if (reached && addOn == Opt.ICON_BADGE_FACTOR) {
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
        if (m == Met.HEART_RATE) { _hrBox[i] = textBox(dc, x, y + sc(15), fnt, value); }
        if (reached && addOn == Opt.ICON_PERCENT) {
            text(dc, x, y + sc(42), fontAt(fsz(18, p), true), ((d[1] as Float) * 100).toNumber() + " %", fc);
        } else if (reached && addOn == Opt.ICON_FACTOR_BELOW) {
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
            grad(dc, x, y, r, 0.0, f * 360.0, color, 35, true);
            return;
        }
        var full = _cfg[Opt.GOAL_RING] == Opt.GOAL_SOLID;
        var over = f - 1.0;
        var rest = over - over.toNumber();       // part of the running lap
        var turn = _cfg[Opt.OVER_GRAD];
        var run = _cfg[Opt.OVER_RING] == Opt.OVER_RUN;
        if (run && !full && turn != Opt.GRAD_RESTART && rest > 0.004) {
            // Gradient turns with the head instead of restarting at 12 o'clock.
            var head = rest * 360.0;
            // 360: darkest right behind the head. 540: the gradient spans one and a
            // half laps, so the visible lap starts mid-bright behind the head.
            // Optional bright head: right after the goal the new lap is fully
            // bright from 12 o'clock; once it is as long as the setting, the bright
            // part travels with the head and the gradient follows behind it.
            var core = Opt.OVER_CORE_DEG[_cfg[Opt.OVER_CORE]];
            // Grows only once, right after 100 % (total surplus, not the current
            // lap), so it keeps turning smoothly into the third lap and beyond.
            var grown = over * 360.0;
            var b = grown < core ? grown : core;
            // Same slope as without the bright head: the gradient (virtually 360
            // or 540 degrees long, 15 % -> 100 %) is shifted by the bright part,
            // so its dark end only reaches the brightness it has there.
            var span = turn == Opt.GRAD_TURN_360 ? 360.0 : 540.0;
            var lo = (100 - 85 * (360.0 - b) / span + 0.5).toNumber();
            grad(dc, x, y, r, head, 360.0 - b, color, lo, false);
            if (b > 0) {
                pen(dc, color, 8);
                dc.drawArc(x, y, r, Graphics.ARC_CLOCKWISE, wrap((90 - (head - b)).toNumber()), wrap((90 - head).toNumber()));
                dc.setColor(color, Graphics.COLOR_TRANSPARENT);
                dot(dc, x, y, r, head, capR(8));
            }
        } else if (full) {
            pen(dc, color, 8);
            dc.drawCircle(x, y, r);
        } else {
            grad(dc, x, y, r, 0.0, 360.0, color, 35, true);
        }
        if (run && (full || turn == Opt.GRAD_RESTART) && rest > 0.004) {
            headShadow(dc, x, y, r, rest * 360.0, 8);
            if (full) {
                solidArc(dc, x, y, r, rest * 360.0, color);
            } else {
                grad(dc, x, y, r, 0.0, rest * 360.0, color, 35, true);
            }
        }
        if (_cfg[Opt.OVER_ICON] == Opt.ICON_CHECK_FACTOR) {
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

    // Goal ring arc (8 px) starting `from` degrees clockwise of 12 o'clock,
    // `deg` long, from `lo` % brightness to full colour in 18 degree steps;
    // bright round cap at the head, with `start` also a dim cap at the start.
    private function grad(dc as Graphics.Dc, x as Number, y as Number, r as Number, from as Float,
                          deg as Float, color as Number, lo as Number, start as Boolean) as Void {
        var n = (deg / 18).toNumber() + 1;
        pen(dc, color, 8);
        for (var k = 0; k < n; k++) {
            var a0 = 90 - (from + deg * k / n).toNumber();
            var a1 = 90 - (from + deg * (k + 1) / n).toNumber() - (k < n - 1 ? 1 : 0);
            dc.setColor(shade(color, lo + (100 - lo) * (k + 1) / n), Graphics.COLOR_TRANSPARENT);
            dc.drawArc(x, y, r, Graphics.ARC_CLOCKWISE, wrap(a0), wrap(a1));
        }
        var cap = capR(8);
        if (start) {
            dc.setColor(shade(color, lo + (100 - lo) / n), Graphics.COLOR_TRANSPARENT);
            dot(dc, x, y, r, from, cap);
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dot(dc, x, y, r, from + deg, cap);
    }

    // Solid 8 px arc of `deg` degrees from 12 o'clock with round ends.
    private function solidArc(dc as Graphics.Dc, x as Number, y as Number, r as Number,
                              deg as Float, color as Number) as Void {
        pen(dc, color, 8);
        dc.drawArc(x, y, r, Graphics.ARC_CLOCKWISE, 90, wrap(90 - deg.toNumber()));
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        var cap = capR(8);
        dot(dc, x, y, r, 0.0, cap);
        dot(dc, x, y, r, deg, cap);
    }

    // Cap radius of an arc end: exactly half the pen width, so ends do not bulge.
    private function capR(width as Number) as Float {
        return ((width * _s + 0.5).toNumber()) / 2.0 - 0.5;
    }

    // Filled dot on the ring at `deg` degrees clockwise of 12 o'clock (colour already set).
    private function dot(dc as Graphics.Dc, x as Number, y as Number, r as Number, deg as Float, rad as Float) as Void {
        var e = Math.toRadians(90 - deg);
        dc.fillCircle(x + r * Math.cos(e), y - r * Math.sin(e), rad);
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
        if (m == Met.HEART_RATE) { _hrShown = _metrics.lastHeartRate; }
        iconRow(dc, iconFor(3 + i, m), d, x, y - sc(17), col(_cfg[Opt.S1_COLOR + 2 * i]));
        var value = d[0] as String;
        var p = pct(Opt.S1_SIZE + i);
        var fnt = fit(dc, value, sc(84), [fsz(30, p), fsz(24, p), fsz(21, p)]);
        text(dc, x, y + sc(18), fnt, value, col(_cfg[Opt.VALUE_COLOR]));
        if (m == Met.HEART_RATE) { _hrBox[3 + i] = textBox(dc, x, y + sc(18), fnt, value); }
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

    // Everything in this column is right-aligned to TIME_RIGHT: status icons,
    // digital time, date, battery (top to bottom).
    private function timeBlock(dc as Graphics.Dc, t as System.ClockTime) as Void {
        var ds = _metrics.ds();
        var xr = sc(TIME_RIGHT);
        var ys = digitalTime(dc, t, ds, xr);
        var dateY = dateLine(dc, xr, ys[0]);
        batteryLine(dc, xr, dateY);
        statusRow(dc, ds, xr, ys[1]);
    }

    // Digital time; returns [y of the date line, y of the status row] (reference px).
    private function digitalTime(dc as Graphics.Dc, t as System.ClockTime, ds as System.DeviceSettings,
                                 xr as Number) as Array<Float> {
        var mode = _cfg[Opt.DIGITAL];
        var bold = _cfg[Opt.TIME_STYLE] != Opt.TIME_SLIM;
        var h = t.hour;
        // "Stunde zweistellig": leading zero for the hour (24 h and 12 h).
        var hText = (ds.is24Hour ? h : (h + 11) % 12 + 1).format(_cfg[Opt.HOUR_ZERO] == Opt.ON ? "%02d" : "%d");
        var mText = t.min.format("%02d");
        var hc = col(_cfg[Opt.HOUR_COLOR]);
        var mc = col(_cfg[Opt.MIN_COLOR]);
        var pt = pct(Opt.TIME_SIZE);
        var pd = pct(Opt.DATE_SIZE);
        if (mode == Opt.DIGITAL_TWO_LINES) {
            // Two lines around the same middle as at 100 %; spacing grows with the size.
            var hy = (HOUR_Y + MIN_Y) / 2.0 - (MIN_Y - HOUR_Y) / 2.0 * pt;
            var my = (HOUR_Y + MIN_Y) / 2.0 + (MIN_Y - HOUR_Y) / 2.0 * pt;
            var size = fsz(76, pt);
            var free = room(xr, sc((hy + my) / 2), sc(my - hy + 0.72 * size));
            var f = fontAt(fitSize(dc, [hText, mText], size, 40, free, bold), bold);
            right(dc, xr, sc(hy), f, hText, hc);
            right(dc, xr, sc(my), f, mText, mc);
            return [my + 31 * pt + 13 * pd, hy - 27 * pt - 19];
        }
        if (mode == Opt.DIGITAL_ONE_LINE) {
            var size = fsz(60, pt);
            var free = room(xr, sc(222), sc(0.72 * size));
            var f = fontAt(fitSize(dc, [hText + ":" + mText], size, 32, free, bold), bold);
            right(dc, xr, sc(222), f, mText, mc);
            right(dc, xr - dc.getTextWidthInPixels(mText, f), sc(222), f, hText + ":", hc);
            return [222 + 22 * pt + 18 * pd, 222 - 22 * pt - 20];
        }
        return [227.0, 190.0];
    }

    // Date line at y (reference px); returns the y below it.
    private function dateLine(dc as Graphics.Dc, xr as Number, y as Float) as Float {
        if (_cfg[Opt.DATE_FORMAT] == Opt.DATE_OFF) { return y; }
        var pd = pct(Opt.DATE_SIZE);
        var parts = dateParts();
        var all = "";
        for (var i = 0; i < parts.size(); i += 2) { all += parts[i] as String; }
        var size = fsz(29, pd);
        var df = fontAt(fitSize(dc, [all], size, 16, room(xr, sc(y), sc(0.75 * size)), true), true);
        var x = xr;
        var dColor = col(_cfg[Opt.DATE_COLOR]);
        var yColor = col(_cfg[Opt.DAY_COLOR]);
        for (var i = parts.size() - 2; i >= 0; i -= 2) {
            var s = parts[i] as String;
            right(dc, x, sc(y), df, s, parts[i + 1] ? yColor : dColor);
            x -= dc.getTextWidthInPixels(s, df);
        }
        return y + 16 * pd + 13;
    }

    // Battery below the date when it is under the chosen limit; red from 15 %.
    private function batteryLine(dc as Graphics.Dc, xr as Number, y as Float) as Void {
        var limit = Opt.BATT_LIMITS[_cfg[Opt.BATT_LIMIT]];
        if (limit == 0) { return; }
        var b = _metrics.round(System.getSystemStats().battery);
        if (b >= limit) { return; }
        var bc = b <= 15 ? col(Opt.COLOR_RED) : col(_cfg[Opt.DATE_COLOR]);
        var label = b + "%";
        right(dc, xr, sc(y), _fonts[1], label, bc);
        var bmp = smallIcon(4);
        var tw = dc.getTextWidthInPixels(label, _fonts[1]);
        icon(dc, bmp, xr - tw - sc(4) - bmp.getWidth() / 2, sc(y), bc);
    }

    // Status icons above the digital time.
    private function statusRow(dc as Graphics.Dc, ds as System.DeviceSettings, xr as Number, y as Float) as Void {
        var show = [];
        if (_cfg[Opt.SHOW_ALARM] == Opt.ON && ds.alarmCount > 0) { show.add(0); }
        if (_cfg[Opt.SHOW_DND] == Opt.ON && (ds has :doNotDisturb) && ds.doNotDisturb) { show.add(1); }
        if (_cfg[Opt.SHOW_BT] == Opt.ON && !ds.phoneConnected) { show.add(2); }
        if (_cfg[Opt.SHOW_NOTIFY] == Opt.ON && ds.notificationCount > 0) { show.add(3); }
        var n = show.size();
        var step = sc(27);
        var color = col(_cfg[Opt.STATUS_COLOR]);
        for (var i = 0; i < n; i++) {
            var bmp = smallIcon(show[i]);
            icon(dc, bmp, xr - bmp.getWidth() / 2 - (n - 1 - i) * step, sc(y), color);
        }
    }

    // Largest size (reference px, stepping by 2 from `size`, not below `min`)
    // at which the widest of `strs` fits into `free` px. Text width grows about
    // linearly with the size, so one measurement gives the size and one or two
    // more confirm it, instead of measuring every step.
    private function fitSize(dc as Graphics.Dc, strs as Array<String>, size as Number, min as Number,
                             free as Number, bold as Boolean) as Number {
        var w = widest(dc, strs, size, bold);
        if (w <= free || size <= min) { return size; }
        var n = size - (size - size * free / w + 1) / 2 * 2;
        if (n < min) { n = min; }
        while (n + 2 < size && widest(dc, strs, n + 2, bold) <= free) { n += 2; }
        while (n > min && widest(dc, strs, n, bold) > free) { n -= 2; }
        return n;
    }

    private function widest(dc as Graphics.Dc, strs as Array<String>, size as Number, bold as Boolean) as Number {
        var f = fontAt(size, bold);
        var w = 0;
        for (var i = 0; i < strs.size(); i++) {
            var x = dc.getTextWidthInPixels(strs[i], f);
            if (x > w) { w = x; }
        }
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
        var zero = _cfg[Opt.DATE_ZERO] == Opt.ON ? "%02d" : "%d";
        var dd = (info.day as Number).format(zero);
        if (f == Opt.DATE_MON_DAY) { return [mon + " ", false, dd, true]; }
        if (f == Opt.DATE_DAY_MON) { return [dd, true, " " + mon, false]; }
        if (f == Opt.DATE_WD_DAY) { return [wd + " ", false, dd, true]; }
        if (f == Opt.DATE_WD_DAY_MON) { return [wd + " ", false, dd, true, " " + mon, false]; }
        var num = "." + (Gregorian.info(now, Time.FORMAT_SHORT).month as Number).format(zero) + ".";
        return f == Opt.DATE_WD_DAY_NUM ? [wd + " ", false, dd, true, num, false] : [dd, true, num, false];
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

    // Styles: modern (rounded, shadowed, dark lume channel), stick, sword,
    // skeleton sword.
    private function hand(dc as Graphics.Dc, deg as Float, len as Number, width as Number,
                          style as Number, color as Number) as Void {
        var a = Math.toRadians(deg);
        var vx = Math.sin(a);
        var vy = -Math.cos(a);
        var w = width / 2.0;
        if (style == Opt.HAND_MODERN || style == Opt.HAND_STICK) {
            if (style == Opt.HAND_STICK) { w = w * 0.75; }
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            bar(dc, vx, vy, -16, len, 0, w + 2.5, true);
            dc.setColor(color, Graphics.COLOR_TRANSPARENT);
            bar(dc, vx, vy, -16, len, 0, w, true);
            if (style == Opt.HAND_MODERN) {
                dc.setColor(shade(color, 22), Graphics.COLOR_TRANSPARENT);
                bar(dc, vx, vy, len * 0.36, len - w * 1.3, 0, w * 0.4, true);
            }
            return;
        }
        var b = len * 0.28;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([pt(vx, vy, -16, -w * 0.5), pt(vx, vy, b, -w * 1.15), pt(vx, vy, len, 0),
                        pt(vx, vy, b, w * 1.15), pt(vx, vy, -16, w * 0.5)]);
        if (style == Opt.HAND_SKELETON) {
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
        if (_aa) { dc.setAntiAlias(true); }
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
        if (_aa) { dc.setAntiAlias(true); }
        _night = night(t) ? _cfg[Opt.NIGHT_MODE] : Opt.NIGHT_OFF;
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

    // Night mode window. "Schlafenszeit/Weckzeit (Uhr)" follow the sleep
    // schedule of the user profile (per weekday where the watch has one).
    private function night(t as System.ClockTime) as Boolean {
        if (_cfg[Opt.NIGHT_MODE] == Opt.NIGHT_OFF) { return false; }
        var nf = _cfg[Opt.NIGHT_FROM];
        var nt = _cfg[Opt.NIGHT_TO];
        if (nf == Opt.NIGHT_PROFILE || nt == Opt.NIGHT_PROFILE) {
            profileTimes();
            if (nf == Opt.NIGHT_PROFILE && nt == Opt.NIGHT_PROFILE && _sleepAt > 0 && _wakeAt > 0) {
                // Asleep while the next wake-up comes before the next bedtime.
                return _wakeAt < _sleepAt;
            }
        }
        var from = nf != Opt.NIGHT_PROFILE ? (nf - 1) * 60 : _sleepMin;
        var to = nt != Opt.NIGHT_PROFILE ? (nt - 1) * 60 : _wakeMin;
        if (from < 0 || to < 0 || from == to) { return false; }
        var m = t.hour * 60 + t.min;
        return from < to ? (m >= from && m < to) : (m >= from || m < to);
    }

    // Sleep and wake time from the profile, read again only once the next of
    // them has passed (or every hour on watches without per-day times).
    private function profileTimes() as Void {
        var now = Time.now().value();
        if (_profileAt > 0 && now < _profileAt) { return; }
        var p = UserProfile.getProfile();
        var sleep = (p has :upcomingSleepTime) ? p.upcomingSleepTime : null;
        var wake = (p has :upcomingWakeTime) ? p.upcomingWakeTime : null;
        if (sleep != null && wake != null) {
            _sleepAt = sleep.value();
            _wakeAt = wake.value();
            _sleepMin = minuteOfDay(sleep);
            _wakeMin = minuteOfDay(wake);
            _profileAt = (_sleepAt < _wakeAt ? _sleepAt : _wakeAt) + 1;
        } else {
            _sleepAt = 0;
            _wakeAt = 0;
            _sleepMin = p.sleepTime != null ? p.sleepTime.value() / 60 : -1;
            _wakeMin = p.wakeTime != null ? p.wakeTime.value() / 60 : -1;
            _profileAt = now + 3600;
        }
        if (_profileAt <= now) { _profileAt = now + 60; }
    }

    private function minuteOfDay(m as Time.Moment) as Number {
        var i = Gregorian.info(m, Time.FORMAT_SHORT);
        return (i.hour as Number) * 60 + (i.min as Number);
    }

    private function col(index as Number) as Number { return tone(Opt.COLORS[index]); }

    // Night mode: dimmed to 45 %, or red monochrome.
    private function tone(c as Number) as Number {
        if (_night == Opt.NIGHT_DIM) { return shade(c, 45); }
        if (_night == Opt.NIGHT_RED) {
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
    // The points go into the reused buffers _p4 / _p14, so this allocates nothing.
    private function bar(dc as Graphics.Dc, vx, vy, from, to, off, hw, round as Boolean) as Void {
        if (!round) {
            put(_p4[0], vx, vy, from, off - hw);
            put(_p4[1], vx, vy, to, off - hw);
            put(_p4[2], vx, vy, to, off + hw);
            put(_p4[3], vx, vy, from, off + hw);
            dc.fillPolygon(_p4);
            return;
        }
        for (var i = 0; i < 7; i++) {
            put(_p14[i], vx, vy, to + hw * CAP_C[i], off + hw * CAP_S[i]);
            put(_p14[7 + i], vx, vy, from - hw * CAP_C[i], off - hw * CAP_S[i]);
        }
        dc.fillPolygon(_p14);
    }

    // pt() written into an existing [x, y] array.
    private function put(p as Array, vx, vy, along, across) as Void {
        p[0] = _c + (vx * along - vy * across) * _s;
        p[1] = _c + (vy * along + vx * across) * _s;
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
