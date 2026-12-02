import Toybox.Lang;
import Toybox.Graphics;
import Toybox.Math;

// All text anchors are centered. Angles start at twelve and increase clockwise.
class DialInk {
    private var _dc;
    private var _fonts as Array<Graphics.FontType>;
    private var _ticks as Array<Array<Numeric>>;

    function initialize() {
        var sizes = [15, 23, 28, 35, 83, 55];
        _fonts = [];
        for (var i = 0; i < sizes.size(); i++) {
            var font = Graphics.getVectorFont({:face => "RobotoCondensedBold", :size => sizes[i]});
            _fonts.add(font == null ? Graphics.FONT_XTINY : font);
        }
        _ticks = [];
        for (var k = 0; k < 60; k++) {
            var angle = k * Math.PI / 30;
            var inner = k % 5 == 0 ? 205 : 214;
            _ticks.add([227+Math.sin(angle)*inner,227-Math.cos(angle)*inner,
                        227+Math.sin(angle)*220,227-Math.cos(angle)*220]);
        }
    }

    function begin(dc) {
        _dc = dc;
        _dc.setAntiAlias(true);
    }

    function clear() {
        _dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        _dc.clear();
    }

    function pen(color) { _dc.setColor(color, Graphics.COLOR_TRANSPARENT); }

    function line(x1,y1,x2,y2,width,color) {
        pen(color);
        _dc.setPenWidth(width);
        _dc.drawLine(x1,y1,x2,y2);
    }

    function disc(x,y,r,color) { pen(color); _dc.fillCircle(x,y,r); }
    function rim(x,y,r,width,color) { pen(color); _dc.setPenWidth(width); _dc.drawCircle(x,y,r); }
    function poly(points as Array, color) { pen(color); _dc.fillPolygon(points); }

    function arc(x,y,r,start,end,width,color) {
        var a = start.toNumber();
        var b = end.toNumber();
        if (b <= a) { return; }
        pen(color);
        _dc.setPenWidth(width);
        _dc.drawArc(x,y,r,Graphics.ARC_CLOCKWISE,(810-a)%360,(810-b)%360);
    }

    function text(x,y,font,value,color) {
        pen(color);
        _dc.drawText(x,y,_fonts[font],value,Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function path(x,y,points as Array<Array<Numeric>>,width,color) {
        pen(color);
        _dc.setPenWidth(width);
        for (var i = 1; i < points.size(); i++) {
            _dc.drawLine(x+points[i-1][0],y+points[i-1][1],x+points[i][0],y+points[i][1]);
        }
    }

    function chapter() {
        for (var i = 0; i < 60; i++) {
            var t = _ticks[i];
            var major = (i % 5 == 0);
            line(t[0],t[1],t[2],t[3],major ? 4 : 1,major ? 0xC2CFD5 : 0x647783);
        }
    }

    private function channel(lo,hi,t,shift) {
        var a=(lo >> shift) & 255;
        var b=(hi >> shift) & 255;
        return (a+(b-a)*t).toNumber() << shift;
    }

    function mix(lo,hi,t) { return channel(lo,hi,t,16) | channel(lo,hi,t,8) | channel(lo,hi,t,0); }

    private function point(vx,vy,along,across) {
        return [227 + vx*along - vy*across, 227 + vy*along + vx*across];
    }

    function blade(degrees,base,tip,width,color) {
        var a = degrees * Math.PI / 180;
        var vx=Math.sin(a);
        var vy=-Math.cos(a);
        poly([point(vx,vy,base,0),point(vx,vy,base+9,-width),point(vx,vy,tip-9,-width*0.68),
              point(vx,vy,tip,0),point(vx,vy,tip-9,width*0.68),point(vx,vy,base+9,width)],color);
    }

    function needle(degrees,base,tip,width,color) {
        var a=degrees*Math.PI/180;
        var vx=Math.sin(a);
        var vy=-Math.cos(a);
        line(227+vx*base,227+vy*base,227+vx*tip,227+vy*tip,width,color);
    }

    function finish() { _dc = null; }
}
