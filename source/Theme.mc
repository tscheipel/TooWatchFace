// SPDX-FileCopyrightText: 2026 Tobias Scheipel
// SPDX-License-Identifier: MIT

import Toybox.Application;
import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Lang;

// Colour themes. Choosing a theme writes its colours into the single colour
// options once; afterwards they stay editable one by one, and the theme then
// reads "Eigene" (custom). Shared by the face and the watch menu, so a theme
// picked in the menu is applied even when no face instance is running.
module Theme {
    const STORE_KEY = "theme";   // Storage: theme whose colours were applied last

    // Colour value of role k (index into Opt.THEME_ROLES) in theme th (1-based).
    // null = leave as is: a second hand that is switched off stays off.
    function roleValue(th as Number, k as Number, cur as Number) as Number or Null {
        var v = (Opt.THEMES[th - 1] as Array<Number>)[k];
        if (Opt.THEME_ROLES[k] == Opt.SEC_HAND) {
            return cur == Opt.COLOR_NONE ? null : v + 1;
        }
        return v;
    }

    // True while every role colour in cfg still is the one of theme th.
    function matches(th as Number, cfg as Array<Number>) as Boolean {
        var roles = Opt.THEME_ROLES;
        for (var k = 0; k < roles.size(); k++) {
            var v = roleValue(th, k, cfg[roles[k]]);
            if (v != null && v != cfg[roles[k]]) { return false; }
        }
        return true;
    }

    // Watch menu: write the colours of theme th straight into the settings.
    function store(th as Number) as Void {
        var roles = Opt.THEME_ROLES;
        for (var k = 0; k < roles.size(); k++) {
            var key = roles[k];
            var v = roleValue(th, k, Opt.read(key));
            if (v != null) { Properties.setValue(Opt.KEYS[key], v); }
        }
        Storage.setValue(STORE_KEY, th);
    }
}
