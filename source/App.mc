import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class TooApp extends Application.AppBase {
    private var _face as Face or Null;

    function initialize() { AppBase.initialize(); }

    function getInitialView() {
        _face = new Face();
        return [_face];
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
