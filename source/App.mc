import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class TooApp extends Application.AppBase {
    private var _face as Face or Null;

    function initialize() { AppBase.initialize(); }

    function getInitialView() {
        _face = new Face();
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

// Touch and hold on a data field opens the matching Garmin view. Presses
// outside the fields are left to the system (watch face menu).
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
}
