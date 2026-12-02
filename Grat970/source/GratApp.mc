import Toybox.Application;
import Toybox.WatchUi;

class GratApp extends Application.AppBase {
    private var _face;
    function initialize() { AppBase.initialize(); }

    function getInitialView() {
        _face = new GratView();
        return [_face];
    }

    function getSettingsView() {
        var settings = new FaceSettings();
        return [settings.buildMenu(), settings];
    }

    function onSettingsChanged() {
        if (_face != null) { _face.reload(); }
        WatchUi.requestUpdate();
    }
}
