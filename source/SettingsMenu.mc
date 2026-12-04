// SPDX-FileCopyrightText: 2026 Tobias Scheipel
// SPDX-License-Identifier: MIT

import Toybox.Application;
import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Lang;
import Toybox.WatchUi;

// On-device settings: group list -> options of the group -> choices.
// All texts and tables come from Options.mc (generated).
module SettingsMenu {
    function root() as WatchUi.Menu2 {
        var menu = new WatchUi.Menu2({:title => Rez.Strings.AppName});
        var groups = Opt.groupTitles();
        for (var g = 0; g < groups.size(); g++) {
            menu.addItem(new WatchUi.MenuItem(groups[g], null, g, null));
        }
        return menu;
    }
}

class GroupDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() { Menu2InputDelegate.initialize(); }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var g = item.getId() as Number;
        var menu = new WatchUi.Menu2({:title => Opt.groupTitles()[g]});
        var options = Opt.groupItems(g);
        for (var i = 0; i < options.size(); i++) {
            var k = options[i];
            menu.addItem(new WatchUi.MenuItem(Opt.title(k), Opt.choices(k)[Opt.read(k)], k, null));
        }
        WatchUi.pushView(menu, new OptionDelegate(), WatchUi.SLIDE_LEFT);
    }
}

class OptionDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() { Menu2InputDelegate.initialize(); }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var k = item.getId() as Number;
        var labels = Opt.choices(k);
        var menu = new WatchUi.Menu2({:title => Opt.title(k)});
        for (var v = 0; v < labels.size(); v++) {
            menu.addItem(new WatchUi.MenuItem(labels[v], null, v, null));
        }
        menu.setFocus(Opt.read(k));
        WatchUi.pushView(menu, new ChoiceDelegate(item, k), WatchUi.SLIDE_LEFT);
    }
}

class ChoiceDelegate extends WatchUi.Menu2InputDelegate {
    private var _parent as WatchUi.MenuItem;
    private var _key as Number;

    function initialize(parent as WatchUi.MenuItem, key as Number) {
        Menu2InputDelegate.initialize();
        _parent = parent;
        _key = key;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var v = item.getId() as Number;
        Properties.setValue(Opt.KEYS[_key], v);
        if (_key == Opt.THEME && v != Opt.THEME_CUSTOM) {
            // Apply the theme right away (also re-applies the current one), so a
            // colour changed next in the same session starts from the theme.
            Theme.store(v);
        } else if (Opt.THEME_ROLES.indexOf(_key) >= 0) {
            // Changing a single colour turns the theme into "Eigene".
            Properties.setValue(Opt.KEYS[Opt.THEME], Opt.THEME_CUSTOM);
            Storage.setValue(Theme.STORE_KEY, Opt.THEME_CUSTOM);
        }
        _parent.setSubLabel(Opt.choices(_key)[v]);
        Application.getApp().onSettingsChanged();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}
