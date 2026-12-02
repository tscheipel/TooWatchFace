import Toybox.Lang;
// Fixed 454 × 454 coordinate system of the Forerunner 970.
// Geometry, typography and color palettes live here; telemetry is in GratView.
module Dial {
    const WHITE = 0xEFF5F8;
    const SILVER = 0xACBFCB;
    const DIM = 0x788D9B;
    const SHADOW = 0x06090D;
    const COLORS = [
        [0x79F1F1, 0x4FAAFF, 0xAB9FFF, 0x214D61],
        [0xFFD095, 0xFF916C, 0xF5BD72, 0x634331],
        [0xA7F1B3, 0x33CCAD, 0xB1DE81, 0x294C43],
        [0xE2B8FF, 0xAE8DFA, 0xF5A2CF, 0x4D375F]
    ];
    const LABELS = ["SCHRITTE", "KCAL", "BPM", "AKKU %", "BODY BAT.", "KM", "ETAGEN"];

    function active(p, hour, minute, second, hours, minutes, date, charge, cfg as Array<Number>, values as Array<String>, progress as Array<Numeric>) {
        var c = COLORS[cfg[0]];
        p.clear();
        p.disc(227, 227, 226, 0x111820);
        p.rim(227, 227, 224, 1, 0x3E4C57);
        p.disc(227, 227, 205, 0x0C1218);
        p.rim(227, 227, 202, 1, 0x27323B);
        p.rim(227, 227, 198, 1, 0x19232B);
        p.chapter();
        p.poly([[222,26],[232,26],[227,36]], c[0]);
        p.text(227, 48, 1, "12", SILVER);
        p.text(409, 227, 1, "3", SILVER);
        p.text(227, 408, 1, "6", SILVER);
        p.text(45, 227, 1, "9", SILVER);

        subdial(p, 219, 118, 49, cfg[1], values, progress, c[0], c[3]);
        subdial(p, 110, 228, 49, cfg[2], values, progress, c[1], c[3]);
        subdial(p, 219, 337, 49, cfg[3], values, progress, c[2], c[3]);

        // Battery and date belong to the time block and stay visible in analog mode.
        var bx = 310;
        p.line(bx-9, 144, bx+3, 144, 1, DIM);
        p.line(bx-9, 150, bx+3, 150, 1, DIM);
        p.line(bx-9, 144, bx-9, 150, 1, DIM);
        p.line(bx+3, 144, bx+3, 150, 1, DIM);
        p.line(bx+5, 146, bx+5, 148, 1, DIM);
        p.text(341, 147, 0, charge + "%", SILVER);
        if (cfg[6] == 1) {
            p.text(329, 188, 4, hours, c[0]);
            p.text(329, 250, 4, minutes, WHITE);
        }
        p.line(295, 290, 362, 290, 1, 0x37434E);
        p.text(329, 305, 0, date, SILVER);

        var ha = (hour % 12) * 30 + minute * 0.5;
        var ma = minute * 6 + second * 0.1;
        hand(p, ha, 106, 8, cfg[5], SILVER, c[0]);
        hand(p, ma, 163, 6, cfg[5], WHITE, c[0]);
        if (cfg[4] == 1) {
            p.needle(second * 6, -29, 182, 2, c[1]);
            p.needle(second * 6, -34, -18, 5, c[1]);
        }
        p.disc(227, 227, 10, SHADOW);
        p.disc(227, 227, 7, 0xA5B6C2);
        p.disc(227, 227, 4, c[1]);
    }

    function hand(p, a, length, width, style, metal, lume) {
        p.blade(a, -13, length + 2, width + 2, SHADOW);
        p.blade(a, -11, length, width, metal);
        if (style == 0) {
            // The dark spine leaves a bright, continuous outline around the hand.
            p.blade(a, 16, length - 10, width * 0.55, 0x263540);
        }
        p.needle(a, length * 0.72, length - 8, 2, lume);
    }

    function subdial(p, x, y, r, metric as Number, values as Array<String>, progress as Array<Numeric>, hi, low) {
        p.disc(x, y+2, r+4, 0x070A0F);
        p.disc(x, y, r+3, 0x18232C);
        p.rim(x, y, r+3, 1, 0x3D4D5A);
        p.disc(x, y, r-2, 0x101920);
        p.rim(x, y, r-5, 1, 0x273744);
        // Color on goal/percentage fields grows with the reading. On absolute
        // fields the gradient is a decorative frame without a numerical scale.
        var fraction = progress[metric];
        var hasValue = !values[metric].equals("--");
        var span = 0;
        if (hasValue) { span = fraction < 0 ? 292 : fraction * 292; }
        p.arc(x,y,r,214,506,3,0x35444F);
        if (span > 0) {
            var n = 12;
            for (var k = 0; k < n; k++) {
                var start = 214 + span * k / n;
                var end = 214 + span * (k+1) / n;
                p.arc(x,y,r,start,end,3,p.mix(low,hi,(k+1.0)/n));
            }
        }
        icon(p,x,y-23,metric,hi);
        var value = values[metric];
        var font = value.length() >= 5 ? 2 : 3;
        p.text(x, y+1, font, value, WHITE);
        p.text(x, y+25, 0, LABELS[metric], SILVER);
        p.line(x-6,y+r-2,x+6,y+r-2,2,hi);
    }

    function icon(p,x,y,metric,col) {
        if (metric == 0) {
            p.path(x,y,[[-9,0],[-4,0],[0,-5],[2,-4],[2,1],[9,4],[9,6],[-9,6],[-9,0]],2,col);
            p.line(x-3,y+1,x,y+3,1,col);
        } else if (metric == 1) {
            p.path(x,y,[[0,-8],[1,-3],[5,-5],[7,0],[6,4],[2,7],[-3,7],[-7,3],[-7,0],[-3,-4],[0,-8]],2,col);
        } else if (metric == 2) {
            p.path(x,y,[[-10,1],[-6,1],[-3,-4],[0,6],[4,-6],[6,1],[10,1]],2,col);
        } else if (metric == 3) {
            p.path(x,y,[[-8,-4],[6,-4],[6,4],[-8,4],[-8,-4]],2,col);
            p.line(x+9,y-1,x+9,y+1,2,col);
        } else if (metric == 4) {
            p.poly([[x+2,y-8],[x-6,y+1],[x-1,y+1],[x-3,y+8],[x+7,y-2],[x+2,y-2]],col);
        } else if (metric == 5) {
            p.path(x,y,[[-9,5],[-5,5],[2,-5],[8,-5]],2,col);
            p.rim(x-9,y+5,2,1,col);
            p.rim(x+8,y-5,2,1,col);
        } else {
            p.path(x,y,[[-9,6],[-5,6],[-5,2],[0,2],[0,-2],[5,-2],[5,-6],[10,-6]],2,col);
        }
    }

    function standby(p, hours, minutes, minute) {
        p.clear();
        var y = (minute % 2 == 0) ? 169 : 281;
        p.text(227, y, 5, hours + ":" + minutes, 0x7C8C98);
    }
}
