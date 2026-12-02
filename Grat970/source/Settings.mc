import Toybox.Lang;
import Toybox.Application;
import Toybox.Application.Properties;
import Toybox.WatchUi;

// Menu entries persist in the app properties, including when the PRG is sideloaded.
module Options {
    const KEYS = ["palette", "topSlot", "leftSlot", "bottomSlot", "seconds", "hands", "digital"];
    const TITLES = ["Farbwelt", "Feld oben", "Feld links", "Feld unten", "Sekundenzeiger", "Zeigerstil", "Digitale Uhrzeit"];
    const METRICS = ["Schritte", "Kalorien", "Herzfrequenz", "Uhrenakku", "Body Battery", "Distanz", "Stockwerke"];
    const PALETTES = ["Polar", "Kupfer", "Jade", "Violett"];
    const SWITCH = ["Aus", "Ein"];
    const STYLES = ["Skelett", "Massiv"];
    const DEFAULTS = [0, 0, 1, 2, 1, 0, 1];

    function choices(index as Number) as Array<String> {
        if (index == 0) { return PALETTES; }
        if (index <= 3) { return METRICS; }
        if (index == 5) { return STYLES; }
        return SWITCH;
    }

    function read(index as Number) as Number {
        var value = Properties.getValue(KEYS[index]);
        if (value instanceof Toybox.Lang.Number && value >= 0 && value < choices(index).size()) {
            return value;
        }
        return DEFAULTS[index];
    }
}

class FaceSettings extends WatchUi.Menu2InputDelegate {
    function initialize() { Menu2InputDelegate.initialize(); }

    function buildMenu() {
        var menu = new WatchUi.Menu2({:title => "Grat 970"});
        for (var i = 0; i < Options.KEYS.size(); i++) {
            menu.addItem(new WatchUi.MenuItem(Options.TITLES[i], Options.choices(i)[Options.read(i)], i, null));
        }
        return menu;
    }

    function onSelect(item as WatchUi.MenuItem) {
        var index = item.getId() as Number;
        var values = Options.choices(index);
        var menu = new WatchUi.Menu2({:title => Options.TITLES[index]});
        for (var i = 0; i < values.size(); i++) {
            menu.addItem(new WatchUi.MenuItem(values[i], null, i, null));
        }
        menu.setFocus(Options.read(index));
        WatchUi.pushView(menu, new ChoiceDelegate(item, index), WatchUi.SLIDE_UP);
    }
}

class ChoiceDelegate extends WatchUi.Menu2InputDelegate {
    private var _parent as WatchUi.MenuItem;
    private var _index as Number;
    function initialize(parent as WatchUi.MenuItem, index as Number) {
        Menu2InputDelegate.initialize();
        _parent = parent;
        _index = index;
    }

    function onSelect(item as WatchUi.MenuItem) {
        var value = item.getId() as Number;
        Properties.setValue(Options.KEYS[_index], value);
        _parent.setSubLabel(Options.choices(_index)[value]);
        Application.getApp().onSettingsChanged();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
    }
}
