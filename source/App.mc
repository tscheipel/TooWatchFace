// SPDX-FileCopyrightText: 2026 Tobias Scheipel
// SPDX-License-Identifier: MIT

import Toybox.Application;
import Toybox.Application.WatchFaceConfig;
import Toybox.Lang;
import Toybox.WatchUi;

class TooApp extends Application.AppBase {
    private var _face as Face or Null;
    private var _configId = null;             // saved editor configuration to show
    private var _editMode as Boolean = false; // started by the native watch face editor

    function initialize() { AppBase.initialize(); }

    function onStart(state as Dictionary or Null) as Void {
        if (state != null) {
            _configId = state[:configId];
            _editMode = state[:launchedFromWatchFaceSettingsEditor] == true;
        }
    }

    function getInitialView() {
        _face = new Face(_configId, _editMode);
        return [_face, new FaceDelegate(_face)];
    }

    // "Anpassen" in the watch face list opens this menu on the watch.
    function getSettingsView() {
        return [SettingsMenu.root(), new GroupDelegate()];
    }

    // Garmin Connect app or the watch menu changed a setting.
    function onSettingsChanged() as Void {
        if (_face != null) { _face.reload(); }
        WatchUi.requestUpdate();
    }
}

// Normal use: touch and hold on a data field opens the matching Garmin view;
// presses outside the fields are left to the system (watch face menu).
// Inside the native watch face editor: tapping a field selects it, the field
// is handed to the editor for its highlight, and edits are previewed live.
class FaceDelegate extends WatchUi.WatchFaceDelegate {
    private var _face as Face;

    function initialize(face as Face) {
        WatchFaceDelegate.initialize();
        _face = face;
    }

    function onPress(clickEvent as WatchUi.ClickEvent) as Boolean {
        var xy = clickEvent.getCoordinates();
        return _face.press(xy[0], xy[1]);
    }

    function onTap(clickEvent as WatchUi.ClickEvent) as Boolean {
        var xy = clickEvent.getCoordinates();
        var slot = _face.slotAt(xy[0], xy[1]);
        if (slot > 0) {
            setSelectedComplication(slot);
            return true;
        }
        return false;
    }

    function getComplicationDrawable(complication as WatchFaceConfig.ComplicationRef)
            as WatchUi.Drawable or WatchUi.ComplicationDrawableRef or Null {
        var id = complication.uniqueIdentifier;
        return (id != null && id >= 1 && id <= 5) ? _face.fieldDrawable(id) : null;
    }

    function onWatchFaceConfigEdited(options as {:configId as WatchFaceConfig.Id, :type as WatchUi.WatchFaceConfigType or Null, :committed as Boolean}) as Void {
        _face.editorEdited(options[:configId], options[:type]);
    }
}
