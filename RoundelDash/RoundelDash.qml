/*****************************************************************************
**  RoundelDash.qml  -  race car livery dash for the Garw IC7 (800x480)
**
**  The screen is a painted body panel. The tacho is a racing stripe that runs
**  through a hairpin around the gear, which sits in a number roundel, then down
**  the top straight to a kerb that fills as you near the shift point.
**
**  QtQuick 2.7 core only, for the IC7 (Qt 5.12). The dash itself uses no shaders,
**  canvas or rotated clipping: the lit stripe is two rectangles plus short
**  overlapping slats, and only the slats it crosses change.
**
**     Down (tap)           change page (on release)
**     Down (hold)          reset the peaks
**     Up                   open the settings menu
**     Left / Right (menu)  move between settings; unused outside the menu,
**                          because the IC7 switches screens with them
**     Up / Down (menu)     change the value; Up on the last row saves and closes
*****************************************************************************/
import QtQuick 2.7
import FileIO 1.0

Item {
    id: root
    width: 800; height: 480

    // =======================================================================
    //  LIVE DATA
    // =======================================================================
    property var  d: (typeof rpmtest !== 'undefined') ? rpmtest : null
    property real rpm:        d ? d.rpmdata       : 0
    property real speed:      d ? d.speeddata     : 0      // km/h
    property real watertemp:  d ? d.watertempdata : 0      // deg C
    property real oiltemp:    d ? d.oiltempdata   : 0      // deg C (IAT or oil temp, see TEMP INPUT)
    property real afr:        d ? d.o2data * 14.7 : 0      // native lambda -> AFR
    property real fuelRaw:    d ? d.fueldata      : 0      // sender %
    property real fuel:       Math.max(0, Math.min(100, fuelRaw * 100 / Math.max(1, fuelHigh)))
    property real odometer:   d ? d.odometer0data / 10    : 0   // km
    property real tripmeter:  d ? d.tripmileage0data / 10 : 0   // km
    property int  gearpos:    d ? d.geardata   : 0         // 0 N, 1..8, 9 P, 10 R
    property int  inputs:     d ? d.inputsdata : 0         // telltale / button bits
    property real oilpress:   d ? d.oilpressuredata * 14.5038 : 0   // bar -> PSI
    // an unconnected sensor reads tens of thousands of PSI: treat that as no reading
    readonly property bool oilPressOk: oilpress >= 0 && oilpress < 500
    property real batteryRaw: d ? d.batteryvoltagedata : 0
    property real battery:    batteryRaw > 0 ? batteryRaw + batteryOffset : 0
    property real batteryShown: 0
    property bool tLeftActive:  false
    property bool tRightActive: false

    // ---- session peaks ----------------------------------------------------
    property real peakRpm: 0
    property real peakRpmMin: 1e9
    property real peakSpeed: 0
    property real peakSpeedMin: 1e9
    property real peakOilTemp: -1e9
    property real peakOilTempMin: 1e9
    property real peakCoolant: -1e9
    property real peakCoolantMin: 1e9
    property real peakOilPressMax: -1e9
    property real peakOilPressMin: 1e9
    property real peakAfrMax: -1e9
    property real peakAfrMin: 1e9
    function trackRpm()   { if (rpm > peakRpm) peakRpm = rpm; if (rpm > 0 && rpm < peakRpmMin) peakRpmMin = rpm; }
    function trackSpeed() { if (speed > peakSpeed) peakSpeed = speed; if (speed > 0 && speed < peakSpeedMin) peakSpeedMin = speed; }
    function trackTemp()  { if (oiltemp > peakOilTemp) peakOilTemp = oiltemp; if (oiltemp < peakOilTempMin) peakOilTempMin = oiltemp; }
    function trackWater() { if (watertemp > peakCoolant) peakCoolant = watertemp; if (watertemp < peakCoolantMin) peakCoolantMin = watertemp; }
    function trackAfr()   { if (afr > peakAfrMax) peakAfrMax = afr; if (afr > 0 && afr < peakAfrMin) peakAfrMin = afr; }
    function trackPress() {
        if (!oilPressOk || rpm <= 500) return;             // engine running only
        if (oilpress > peakOilPressMax) peakOilPressMax = oilpress;
        if (oilpress < peakOilPressMin) peakOilPressMin = oilpress;
    }
    onRpmChanged:       { rpmDisplay = rpm; trackRpm(); }
    onSpeedChanged:     trackSpeed()
    onOiltempChanged:   trackTemp()
    onWatertempChanged: trackWater()
    onAfrChanged:       trackAfr()
    onOilpressChanged:  trackPress()
    function resetPeaks() {
        peakRpm = 0;            peakRpmMin = 1e9;
        peakSpeed = 0;          peakSpeedMin = 1e9;
        peakOilTemp = -1e9;     peakOilTempMin = 1e9;
        peakCoolant = -1e9;     peakCoolantMin = 1e9;
        peakOilPressMax = -1e9; peakOilPressMin = 1e9;
        peakAfrMax = -1e9;      peakAfrMin = 1e9;
        trackRpm(); trackSpeed(); trackTemp(); trackWater(); trackAfr(); trackPress();
    }

    // ---- tyres (TPMS, IC7 firmware 6.03+). Order FL, FR, RL, RR; kPa, deg C ---
    property var tp: (typeof tpms !== 'undefined') ? tpms : null
    readonly property bool tpmsAvail: tp !== null && tp !== undefined
    readonly property bool tpmsLive:  tpmsAvail && tp.source !== "off"
    property int tireShow:       2     // 0 = OFF, 1 = ON, 2 = AUTO (only when TPMS data exists)
    property int tirePressUnits: 0     // 0 = PSI, 1 = BAR
    property int tireTempUnits:  0     // 0 = deg C, 1 = deg F
    property int tireTempCold:  40     // deg C: tire shows blue (cold) below this
    property int tireTempHot:   90     // deg C: tire shows orange (hot) above this; green in between
    readonly property color tireColCold: "#6cc4f5"
    readonly property color tireColOk:   "#00e640"
    readonly property color tireColHot:  "#ff8800"
    function tireTempBand(i) {    // -1 cold, 0 in window, 1 hot
        var c = tireArr("temperatures", i, 0);
        return c < root.tireTempCold ? -1 : (c > root.tireTempHot ? 1 : 0);
    }
    function fmtTireTemp(c) {
        return Math.round(root.tireTempUnits === 1 ? (c * 9/5 + 32) : c) + (root.tireTempUnits === 1 ? "\u00B0F" : "\u00B0C");
    }
    readonly property bool showTires: tireShow === 1 || (tireShow === 2 && tpmsLive)
    function tireArr(name, i, def) {
        if (!root.tpmsAvail) return def;
        var a = root.tp[name];
        return (a && a.length > i && a[i] !== undefined) ? a[i] : def;
    }
    function tirePressText(i) {
        var kpa = tireArr("pressures", i, -1);
        if (!root.tpmsLive || kpa < 0) return "--";
        return root.tirePressUnits === 1 ? (kpa / 100).toFixed(2) : (kpa * 0.145038).toFixed(1);
    }
    function tireTempText(i) {
        if (!root.tpmsLive || tireArr("pressures", i, -1) < 0 || tireArr("statuses", i, 0) === 0) return "";
        var c = tireArr("temperatures", i, 0);
        return Math.round(root.tireTempUnits === 1 ? (c * 9/5 + 32) : c) + (root.tireTempUnits === 1 ? "\u00B0F" : "\u00B0C");
    }

    // =======================================================================
    //  SETTINGS
    // =======================================================================
    property int  red:   150           // paint colour (silver)
    property int  green: 155
    property int  blue:  165
    property int  rpmredline: 8750     // SHIFT RPM
    property int  rpmmax:     9000     // RPM LIMIT
    property int  rpmDamp:    3
    property int  speedunits: 1        // 0 km/h, 1 mph
    property int  distunits:  2        // 0 km, 1 miles, 2 follow speed
    property int  tempunits:  0        // 0 C, 1 F
    property real coolantHigh: 110
    property real coolantLow:  60
    property int  fuelHigh:    100     // sender % that reads as a full tank
    property int  fuelLow:     15
    property int  fuelDamp:    3
    property int  tempInput:   0       // 0 IAT, 1 OIL TEMP
    property real oilTempHigh: 75      // limits for the input in use...
    property real oilTempLow:  10
    property real altTempHigh: 130     // ...and for the other one
    property real altTempLow:  40
    property int  oilTempUnits:  0     // 0 C, 1 F, 2 off
    property real oilPressHigh:  90
    property real oilPressLow:   15
    property int  oilPressUnits: 0     // 0 PSI, 1 bar, 2 off
    property real batteryHigh:   14.8
    property real batteryLow:    11.8
    property real batteryOffset: 0.0
    property real afrHigh:       1.02  // lambda
    property real afrLow:        0.82
    property int  afrSource:     1     // 0 AFR, 1 lambda, 2 off
    property int  roundelMode:   0     // 0 auto (dark with sidelights), 1 light, 2 dark
    property int  nightlight:    100
    property int  vShift:        0

    readonly property bool   isOil:    tempInput === 1
    readonly property string tempName: isOil ? "Oil temp" : "IAT"
    function toggleTempInput() {
        var h = oilTempHigh, l = oilTempLow;
        oilTempHigh = altTempHigh; oilTempLow = altTempLow;
        altTempHigh = h; altTempLow = l;
        tempInput = isOil ? 0 : 1;
    }

    // =======================================================================
    //  PAINT
    // =======================================================================
    readonly property color ivory:  "#f4ead3"
    readonly property color faded:  "#cfcec4"      // secondary text
    readonly property color ink:    "#12110e"
    readonly property color flagRed:    "#e2231a"
    readonly property color flagYellow: "#f5c518"
    // bright paint is darkened so ivory lettering always stands out on it
    readonly property color paint: {
        function lin(v) { v /= 255; return v <= 0.04 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }
        var l = 0.2126 * lin(red) + 0.7152 * lin(green) + 0.0722 * lin(blue);
        var k = l > 0.077 ? Math.pow(0.077 / l, 1 / 2.2) : 1;
        return Qt.rgba(red / 255 * k, green / 255 * k, blue / 255 * k, 1);
    }
    FontLoader { id: fBold;   source: "assets/roundel_bold.ttf" }
    FontLoader { id: fMedium; source: "assets/roundel_medium.ttf" }
    readonly property string bold:   fBold.status   === FontLoader.Ready ? fBold.name   : "sans-serif"
    readonly property string medium: fMedium.status === FontLoader.Ready ? fMedium.name : "sans-serif"

    // =======================================================================
    //  DERIVED VALUES
    // =======================================================================
    readonly property bool showTemp:     oilTempUnits !== 2
    readonly property bool showAfr:      afrSource !== 2
    readonly property bool showOilPress: oilPressUnits !== 2
    readonly property int    distUnitsEff: distunits === 2 ? speedunits : distunits
    readonly property real   distFactor:   distUnitsEff === 0 ? 1.0 : 0.621371
    readonly property string distUnit:     distUnitsEff === 0 ? " km" : " mi"
    readonly property real   speedFactor:  speedunits === 0 ? 1.0 : 0.621371
    readonly property string speedUnit:    speedunits === 0 ? "km/h" : "mph"
    readonly property int    speedShown:   Math.round(speed * speedFactor)
    readonly property string gearLabel: gearpos === 9 ? "P" : gearpos === 10 || (inputs & 0x4000000) !== 0 ? "R"
                                        : gearpos >= 1 && gearpos <= 8 ? String(gearpos) : "N"
    function degNum(c, u)  { return String(Math.round(u === 1 ? c * 9 / 5 + 32 : c)); }
    function degUnit(u)    { return u === 1 ? "\u00B0F" : "\u00B0C"; }
    function afrText(v)    { return afrSource === 1 ? (v / 14.7).toFixed(2) : v.toFixed(1); }
    function pressText(p)  { return oilPressUnits === 1 ? (p / 14.5038).toFixed(1) : String(Math.round(p)); }
    function thousands(n) {
        var t = String(n), i = t.length - 3;
        for (; i > 0; i -= 3) t = t.slice(0, i) + "," + t.slice(i);
        return t;
    }

    // ---- tacho movement ---------------------------------------------------
    readonly property real springVal: 3.5 + (11 - Math.max(1, Math.min(10, rpmDamp))) * 2.2
    property real rpmDisplay: 0
    Behavior on rpmDisplay { SpringAnimation { spring: root.springVal; damping: 0.30 + root.springVal * 0.025; epsilon: 1 } }
    // start-up: the stripe paints itself once along the track and back, all telltales lit
    property bool booting: true
    property real bootFrac: 0
    SequentialAnimation {
        id: bootAnim
        NumberAnimation { target: root; property: "bootFrac"; to: 1; duration: 900; easing.type: Easing.InOutCubic }
        NumberAnimation { target: root; property: "bootFrac"; to: 0; duration: 700; easing.type: Easing.InOutCubic }
        ScriptAction { script: root.booting = false }
    }
    readonly property real rpmShown: booting ? bootFrac * rpmmax : Math.max(0, rpmDisplay)

    // small hysteresis so the shift cue doesn't chatter
    property bool shiftNow: false
    function checkShift() {
        if (booting) shiftNow = false;
        else if (rpmShown >= rpmredline) shiftNow = true;
        else if (rpmShown < rpmredline - 100) shiftNow = false;
    }
    onRpmShownChanged: checkShift()
    onRpmredlineChanged: checkShift()
    property int rpmDigits: 0      // 10 Hz and to the nearest 10, so it can be read
    Timer { interval: 100; repeat: true; running: true
            onTriggered: root.rpmDigits = Math.max(0, Math.round(root.rpmDisplay / 10) * 10) }

    // Fuel smoothing
    readonly property real fuelVel: Math.max(8.0, 75.0 - (fuelDamp - 1) * 8.0)
    property real fuelDisplay: 0
    Behavior on fuelDisplay { SmoothedAnimation { velocity: root.fuelVel } }
    // ---- trimmed-mean (median-window) fuel filter --------------------------
    //  Ring buffer of raw samples, sorted each tick; only the CENTER slice is
    //  averaged, so slosh spikes/dropouts sort to the ends and get discarded
    //  (no matching opposite transient needed to cancel them). fuelDamp sets the
    //  window: 0 = raw/off, 1 -> 6 samples (~1.5s) ... 9 -> 30 (~7.5s). The
    //  filtered value feeds the smooth glide above.
    property var  fuelBuf: []
    readonly property int fuelWin: (fuelDamp <= 0) ? 1 : (3 + fuelDamp * 3)
    property real fuelFiltered: 0
    function fuelSampleTick() {
        if (fuelDamp <= 0) return;                             // raw mode: filter idle
        var b = root.fuelBuf;
        b.push(root.fuel);
        while (b.length > root.fuelWin) b.shift();
        root.fuelBuf = b;
        var n = b.length;
        var a = b.slice().sort(function(x, y){ return x - y; });
        var center = Math.max(1, Math.round(n * 0.4));   // keep ~40% of the window
        var trim = Math.floor((n - center) / 2);         // drop the low/high ends
        var sum = 0, cnt = 0;
        for (var i = trim; i < n - trim; i++) { sum += a[i]; cnt++; }
        root.fuelFiltered = cnt > 0 ? sum / cnt : a[Math.floor(n / 2)];
    }
    Timer { interval: 250; repeat: true; running: root.fuelDamp > 0; onTriggered: root.fuelSampleTick() }
    onFuelFilteredChanged: fuelDisplay = fuelFiltered
    readonly property real fuelLevel: (fuelDamp <= 0) ? fuel : fuelDisplay

    property int page: 0           // 0 speed, 1 peaks / tyres

    property bool blinkOn: true
    Timer { interval: 400; repeat: true; running: true; onTriggered: root.blinkOn = !root.blinkOn }
    property bool flashOn: true    // kerb only: a small area, so the fast flash isn't a strobe
    Timer { interval: 70; repeat: true; running: root.shiftNow
            onTriggered: root.flashOn = !root.flashOn
            onRunningChanged: root.flashOn = true }
    Timer { interval: 350; repeat: true; running: true; triggeredOnStart: true
            onTriggered: if (root.batteryShown === 0 || Math.abs(root.battery - root.batteryShown) >= 0.08)
                             root.batteryShown = root.battery }

    // =======================================================================
    //  WARNINGS
    // =======================================================================
    readonly property bool engineRunning: !booting && rpm > 400
    readonly property bool coolantHot: !booting && watertemp >= coolantHigh
    readonly property bool tempHot:    !booting && showTemp && oiltemp >= oilTempHigh
    readonly property bool fuelIsLow:  !booting && fuelLevel <= fuelLow
    readonly property bool battBad:    batteryShown > 0 && (batteryShown < batteryLow || batteryShown > batteryHigh)
    readonly property bool pressBad:   engineRunning && oilPressOk && (oilpress < oilPressLow || oilpress > oilPressHigh)
    // mixture must stay out of range for a moment, so gearchanges don't set it off
    readonly property int  mixNow: !engineRunning || !showAfr || afr <= 0 ? 0 : afr / 14.7 > afrHigh ? 1 : afr / 14.7 < afrLow ? -1 : 0
    property int mix: 0            // 1 lean, -1 rich
    onMixNowChanged: { if (mixNow === 0) mix = 0; mixTimer.restart(); }
    Timer { id: mixTimer; interval: 600; onTriggered: root.mix = root.mixNow }

    readonly property var alarms: {
        var a = [];
        if (!engineRunning) return a;
        if ((inputs & 0x200) !== 0) a.push("Oil pressure low");
        if (coolantHot) a.push("Coolant " + degNum(watertemp, tempunits) + degUnit(tempunits));
        if (tempHot)    a.push(tempName + " " + degNum(oiltemp, oilTempUnits) + degUnit(oilTempUnits));
        if (battBad)    a.push("Battery " + batteryShown.toFixed(1) + " V");
        for (var i = 0; i < 4; i++)
            if (showTires && tpmsLive && tireArr("alarms", i, 0) > 0) { a.push("Tyre pressure"); break; }
        return a;
    }
    readonly property bool alarmActive: alarms.length > 0
    property int alarmSlot: 0
    Timer { interval: 1500; repeat: true; running: root.alarms.length > 1; onTriggered: root.alarmSlot++ }

    // =======================================================================
    //  TRACK: lower lead-in (right to left), hairpin, top straight.
    //  s is the distance travelled along its midline. Matches tools/make_assets.py
    // =======================================================================
    readonly property real cx: 176
    readonly property real cy: 192
    readonly property real tr: 121                 // midline radius
    readonly property real tw: 38                  // width
    readonly property real sLead: 124
    readonly property real sArc:  Math.PI * tr
    readonly property real sTop:  592
    readonly property real sAll:  sLead + sArc + sTop
    function rpmS(r) { return Math.max(0, Math.min(1, r / rpmmax)) * sAll; }
    function trackA(s) { return Math.max(0, Math.min(Math.PI, (s - sLead) / tr)); }   // angle through the hairpin
    function trackX(s) { return s < sLead ? cx + sLead - s : s > sLead + sArc ? cx + s - sLead - sArc : cx - tr * Math.sin(trackA(s)); }
    function trackY(s) { return cy + tr * Math.cos(trackA(s)); }

    readonly property real litS: rpmS(rpmShown)
    readonly property int  slats: 96
    readonly property int  slatsLit: Math.floor(Math.max(0, Math.min(1, (litS - sLead) / sArc)) * slats + 0.001)
    readonly property color stripe: shiftNow ? flagRed : ivory

    readonly property bool darkRoundel: roundelMode === 2 || (roundelMode === 0 && (inputs & 0x800) !== 0)

    // Text is placed by its baseline throughout, so mixed sizes line up.
    Item { id: dashView            // everything the menu's preview shows
        anchors.fill: parent
        Rectangle { anchors.fill: parent; color: root.paint }
        Item {
            anchors.fill: parent
            transform: Translate { y: root.vShift }
            Rectangle { x: 0; y: 480; width: 800; height: 40; color: "#060605" }   // sill, when shifted up
            Image { source: "assets/roundel_face.png"; width: 800; height: 480 }

            // ---------------------------------------------------------------
            //  TACHO
            // ---------------------------------------------------------------
            Rectangle {   // past the shift point
                x: Math.max(root.cx, root.trackX(root.rpmS(root.rpmredline)))
                y: root.cy - root.tr - root.tw / 2
                width: Math.max(0, root.cx + root.sTop - x); height: root.tw
                color: root.flagRed; opacity: 0.6
            }
            Rectangle {   // lead-in
                width: Math.min(root.sLead, root.litS) + (root.slatsLit > 0 ? 1 : 0); height: root.tw
                x: root.cx + root.sLead - Math.min(root.sLead, root.litS); y: root.cy + root.tr - root.tw / 2
                color: root.stripe
            }
            Repeater {    // hairpin: solid slats that overlap, so no joins show
                model: root.slats
                Rectangle {
                    readonly property real a: (index + 0.5) * Math.PI / root.slats
                    width: root.tr * 1.0 * Math.PI / root.slats * 1.16 + 2.2; height: root.tw
                    x: root.cx - root.tr * Math.sin(a) - width / 2
                    y: root.cy + root.tr * Math.cos(a) - height / 2
                    rotation: a * 180 / Math.PI
                    antialiasing: true
                    color: root.stripe
                    visible: index < root.slatsLit
                }
            }
            Rectangle {   // top straight
                x: root.cx; y: root.cy - root.tr - root.tw / 2
                width: Math.max(0, root.litS - root.sLead - root.sArc); height: root.tw
                color: root.stripe
            }
            Rectangle {   // tell-tale: highest RPM since the peaks were reset
                readonly property real s: root.rpmS(root.peakRpm)
                visible: root.peakRpm > 500 && !root.booting
                width: 4; height: root.tw + 10; radius: 1
                x: root.trackX(s) - 2; y: root.trackY(s) - height / 2
                rotation: root.trackA(s) * 180 / Math.PI
                antialiasing: true; color: root.flagYellow
            }
            Repeater {    // thousands, painted on the stripe
                model: Math.round(root.rpmmax / 1000)
                Text {
                    readonly property real at: (index + 1) * 1000
                    readonly property real s: Math.min(root.sAll - 5 - width / 2, root.rpmS(at))
                    readonly property bool covered: root.litS >= s
                    x: root.trackX(s) - width / 2
                    y: root.trackY(s) + 9 - baselineOffset
                    text: index + 1
                    color: covered && !root.shiftNow ? root.ink : root.ivory
                    font.family: root.bold; font.pixelSize: 26
                }
            }

            // kerb: fills over the last 2000 RPM before the shift point
            Repeater {
                id: kerb
                model: 16
                readonly property real r0: Math.max(0, root.rpmredline - 2000)
                readonly property real x1: Math.max(480, root.trackX(root.rpmS(root.rpmredline)))
                readonly property real x0: Math.max(336, Math.min(x1 - 128, root.trackX(root.rpmS(r0))))
                Rectangle {
                    readonly property real w: (kerb.x1 - kerb.x0) / 16
                    readonly property bool lit: root.shiftNow ? root.flashOn
                        : root.rpmShown >= kerb.r0 + (index + 1) / 16 * (root.rpmredline - kerb.r0) - 1
                    x: kerb.x0 + index * w; y: 96; width: w + 0.5; height: 12
                    color: index % 2 ? root.flagRed : root.ivory
                    opacity: lit ? 1 : index % 2 ? 0.30 : 0.14
                }
            }

            // ---------------------------------------------------------------
            //  GEAR ROUNDEL
            // ---------------------------------------------------------------
            Rectangle {
                x: root.cx - 84; y: root.cy - 84; width: 168; height: 168; radius: 84
                antialiasing: true
                color: root.shiftNow ? root.flagRed : root.darkRoundel ? "#0b0b09" : root.ivory
                border.color: root.ivory; border.width: root.darkRoundel || root.shiftNow ? 5 : 0
                Text {
                    x: (parent.width - width) / 2; y: 84 + 52 - baselineOffset
                    text: root.gearLabel
                    color: root.darkRoundel || root.shiftNow ? root.ivory : root.ink
                    font.family: root.bold; font.pixelSize: 148
                }
            }

            // ---------------------------------------------------------------
            //  PAGE 1: speed
            // ---------------------------------------------------------------
            Item {
                visible: root.page === 0
                Text { id: rpmNum; x: 336; y: 140 - baselineOffset; width: 100; horizontalAlignment: Text.AlignRight
                       text: root.rpmDigits; color: root.ivory; font.family: root.bold; font.pixelSize: 36 }
                Text { x: 444; y: 140 - baselineOffset; text: "rpm"; color: root.faded; font.family: root.medium; font.pixelSize: 22 }
                Text { x: 300; width: 400; y: 284 - baselineOffset; horizontalAlignment: Text.AlignRight
                       text: root.speedShown; color: root.ivory; font.family: root.bold; font.pixelSize: 182 }
                Text { x: 708; y: 284 - baselineOffset; text: root.speedUnit; color: root.faded; font.family: root.medium; font.pixelSize: 26 }
            }

            // ---------------------------------------------------------------
            //  PAGE 2: peaks, oil pressure and tyres beside a smaller speed
            // ---------------------------------------------------------------
            Item {
                id: page2
                visible: root.page === 1
                readonly property real cLow:  root.showTires ? 486 : 620
                readonly property real cHigh: root.showTires ? 566 : 760
                Text { id: spd2; x: 336; y: 143 - baselineOffset; text: root.speedShown; color: root.ivory; font.family: root.bold; font.pixelSize: 46 }
                Text { x: spd2.x + spd2.width + 6; y: 143 - baselineOffset; text: root.speedUnit; color: root.faded; font.family: root.medium; font.pixelSize: 20 }
                Text { x: page2.cLow - width; y: 166 - baselineOffset; text: "Low"; color: root.faded; font.family: root.medium; font.pixelSize: 17 }
                Text { x: page2.cHigh - width; y: 166 - baselineOffset; text: "High"; color: root.faded; font.family: root.medium; font.pixelSize: 17 }
                Repeater {
                    model: 6
                    Item {
                        readonly property var r:
                              index === 0 ? { on: true, n: "RPM",      lo: root.peakRpmMin < 1e8 ? Math.round(root.peakRpmMin) : "--",  hi: root.peakRpm > 0 ? Math.round(root.peakRpm) : "--" }
                            : index === 1 ? { on: true, n: "Speed",    lo: root.peakSpeedMin < 1e8 ? Math.round(root.peakSpeedMin * root.speedFactor) : "--", hi: root.peakSpeed > 0 ? Math.round(root.peakSpeed * root.speedFactor) : "--" }
                            : index === 2 ? { on: true, n: "Coolant",  lo: root.peakCoolantMin < 1e8 ? root.degNum(root.peakCoolantMin, root.tempunits) + "\u00B0" : "--", hi: root.peakCoolant > -1e8 ? root.degNum(root.peakCoolant, root.tempunits) + "\u00B0" : "--" }
                            : index === 3 ? { on: root.showTemp, n: root.tempName, lo: root.peakOilTempMin < 1e8 ? root.degNum(root.peakOilTempMin, root.oilTempUnits) + "\u00B0" : "--", hi: root.peakOilTemp > -1e8 ? root.degNum(root.peakOilTemp, root.oilTempUnits) + "\u00B0" : "--" }
                            : index === 4 ? { on: root.showAfr, n: root.afrSource === 1 ? "Lambda" : "AFR", lo: root.peakAfrMin < 1e8 ? root.afrText(root.peakAfrMin) : "--", hi: root.peakAfrMax > -1e8 ? root.afrText(root.peakAfrMax) : "--" }
                            :               { on: root.showOilPress, n: "Oil press", lo: root.peakOilPressMin < 1e8 ? root.pressText(root.peakOilPressMin) : "--", hi: root.peakOilPressMax > -1e8 ? root.pressText(root.peakOilPressMax) : "--" }
                        y: 187 + index * 20
                        visible: r.on
                        Text { x: 336; y: -baselineOffset; text: r.n; color: root.faded; font.family: root.medium; font.pixelSize: 19 }
                        Text { x: page2.cLow - width;  y: -baselineOffset; text: r.lo; color: root.faded; font.family: root.bold; font.pixelSize: 20 }
                        Text { x: page2.cHigh - width; y: -baselineOffset; text: r.hi; color: root.ivory; font.family: root.bold; font.pixelSize: 20 }
                    }
                }
                Repeater {    // tyres: FL FR / RL RR
                    model: root.showTires ? 4 : 0
                    Item {
                        id: tyre
                        readonly property bool onLeft: index % 2 === 0
                        readonly property bool alarm: root.tpmsLive && root.tireArr("alarms", index, 0) > 0
                        readonly property bool known: root.tpmsLive && root.tireArr("pressures", index, -1) >= 0
                        readonly property bool stale: root.tireArr("statuses", index, 0) === 3
                        readonly property bool lowBatt: root.tpmsLive && root.tp.source === "can" && root.tireArr("lowBatteries", index, false) === true
                        readonly property int  band:  known ? root.tireTempBand(index) : 0
                        x: onLeft ? 596 : 690; y: index < 2 ? 126 : 212; width: 78; height: 74
                        Rectangle {   // the tyre itself, on the inside edge so the four make a car
                            x: tyre.onLeft ? 64 : 0; y: 2; width: 14; height: 62; radius: 4
                            color: tyre.alarm ? root.flagRed : !tyre.known || tyre.stale ? "#5d665c"
                                 : tyre.band < 0 ? root.tireColCold : tyre.band > 0 ? root.tireColHot : root.tireColOk
                            border.color: root.ivory; border.width: tyre.alarm ? 2 : 0
                            opacity: tyre.alarm && !root.blinkOn ? 0.45 : 1
                        }
                        Text { x: tyre.onLeft ? 58 - width : 20; y: 30 - baselineOffset; text: root.tirePressText(index)
                               color: tyre.known && !tyre.stale ? root.ivory : root.faded; font.family: root.bold; font.pixelSize: 25 }
                        Text { x: tyre.onLeft ? 58 - width : 20; y: 54 - baselineOffset; text: tyre.lowBatt ? "Batt low" : root.tireTempText(index)
                               color: tyre.lowBatt ? root.flagYellow : root.faded; font.family: root.medium; font.pixelSize: tyre.lowBatt ? 14 : 18 }
                    }
                }
            }

            // ---------------------------------------------------------------
            //  ODOMETER LINE, replaced by a red flag while something is wrong
            // ---------------------------------------------------------------
            Item {
                x: 336; y: 300; width: 432; height: 32
                visible: !root.alarmActive
                Text { id: odoL; y: 23 - baselineOffset; text: "Odo"; color: root.faded; font.family: root.medium; font.pixelSize: 18 }
                Text { id: odoV; x: odoL.width + 7; y: 23 - baselineOffset; text: root.thousands(Math.floor(root.odometer * root.distFactor)) + root.distUnit
                       color: root.ivory; font.family: root.bold; font.pixelSize: 20 }
                Text { id: trL; x: Math.max(184, odoV.x + odoV.width + 16); y: 23 - baselineOffset; text: "Trip"; color: root.faded; font.family: root.medium; font.pixelSize: 18 }
                Text { x: trL.x + trL.width + 7; y: 23 - baselineOffset; text: (Math.floor(root.tripmeter * root.distFactor * 10) / 10).toFixed(1) + root.distUnit
                       color: root.ivory; font.family: root.bold; font.pixelSize: 20 }
                Rectangle { anchors.fill: volt; anchors.margins: -5; anchors.topMargin: 0; anchors.bottomMargin: 0; color: root.flagRed; visible: root.battBad && !root.booting }
                Text { id: volt; x: 432 - width; y: 23 - baselineOffset; text: root.batteryShown > 0 ? root.batteryShown.toFixed(1) + " V" : "-- V"
                       color: root.ivory; font.family: root.bold; font.pixelSize: 20 }
            }
            Rectangle {
                x: 336; y: 297; width: 432; height: 37
                visible: root.alarmActive
                color: root.blinkOn ? root.flagRed : "#8e130d"
                border.color: root.ivory; border.width: 2
                Text { x: (parent.width - width) / 2; y: 28 - baselineOffset
                       text: root.alarmActive ? root.alarms[root.alarmSlot % root.alarms.length] : ""
                       color: "#ffffff"; font.family: root.bold; font.pixelSize: 27 }
            }

            // ---------------------------------------------------------------
            //  GAUGES: the ones in use share the width
            // ---------------------------------------------------------------
            Row {
                x: 36; y: 346; spacing: 20
                readonly property int  n: 2 + (root.showTemp ? 1 : 0) + (root.showAfr ? 1 : 0)
                readonly property real w: (732 - (n - 1) * spacing) / n
                id: gauges
                Repeater {
                    model: 4     // coolant, IAT / oil, mixture, fuel
                    Item {
                        id: g
                        width: gauges.w; height: 88
                        visible: index === 1 ? root.showTemp : index === 2 ? root.showAfr : true
                        readonly property int flag: index === 0 ? (root.coolantHot ? 2 : 0) : index === 1 ? (root.tempHot ? 2 : 0)
                                                  : index === 2 ? (root.mix > 0 ? 2 : root.mix < 0 ? 1 : 0) : (root.fuelIsLow ? 1 : 0)
                        readonly property real frac: Math.max(0, Math.min(1,
                              index === 0 ? (root.watertemp - root.coolantLow) / Math.max(1, root.coolantHigh - root.coolantLow)
                            : index === 1 ? (root.oiltemp - root.oilTempLow) / Math.max(1, root.oilTempHigh - root.oilTempLow)
                            : index === 2 ? (root.afr / 14.7 - g.lamLo) / Math.max(0.1, g.lamHi - g.lamLo)
                            : root.fuelLevel / 100))
                        readonly property real lamLo: root.afrLow - 0.1
                        readonly property real lamHi: root.afrHigh + 0.1
                        readonly property color fg: flag === 1 ? root.ink : root.ivory
                        Rectangle { x: -9; width: parent.width + 18; height: 90; visible: g.flag > 0
                                    color: g.flag === 2 ? root.flagRed : root.flagYellow }
                        Text { y: 20 - baselineOffset; color: g.flag ? g.fg : root.faded; font.family: root.medium; font.pixelSize: 20
                               text: index === 0 ? "Coolant" : index === 1 ? root.tempName : index === 2 ? (root.afrSource === 1 ? "Lambda" : "AFR") : "Fuel" }
                        Text { id: val; y: 64 - baselineOffset; color: g.fg; font.family: root.bold; font.pixelSize: 48
                               text: index === 0 ? root.degNum(root.watertemp, root.tempunits) : index === 1 ? root.degNum(root.oiltemp, root.oilTempUnits)
                                   : index === 2 ? root.afrText(root.afr) : Math.round(root.fuelLevel) }
                        Text { x: val.width + 5; y: 64 - baselineOffset; color: g.flag ? g.fg : root.faded; font.family: root.medium; font.pixelSize: 24
                               text: index === 0 ? root.degUnit(root.tempunits) : index === 1 ? root.degUnit(root.oilTempUnits) : index === 2 ? "" : "%" }
                        Rectangle { y: 74; width: parent.width; height: 9; color: "#000000"; opacity: 0.55 }
                        Rectangle { y: 74; height: 9; width: parent.width * g.frac; color: g.fg; visible: index !== 2 }
                        Rectangle {   // mixture: the good range, with a marker on it
                            visible: index === 2; y: 74; height: 9; opacity: 0.45; color: g.fg
                            x: parent.width * 0.1 / (g.lamHi - g.lamLo); width: parent.width - 2 * x
                        }
                        Rectangle { visible: index === 2; x: (parent.width - 6) * g.frac; y: 70; width: 6; height: 17; color: g.fg }
                    }
                }
            }

            // ---------------------------------------------------------------
            //  SILL: telltales (dark until lit) and indicators
            // ---------------------------------------------------------------
            Row {
                x: (800 - width) / 2; y: 448; spacing: 13
                Repeater {
                    model: [
                        { src: "high_beam",            bit: 0x10 },
                        { src: "sidelight",            bit: 0x800 },
                        { src: "rear_fog",             bit: 0x08 },
                        { src: "brake_warning",        bit: 0x8000100 },
                        { src: "oil_pressure_warning", bit: 0x200 },
                        { src: "battery_warning",      bit: 0x02 },
                        { src: "seatbelt_warning",     bit: 0x400 },
                        { src: "abs_warning",          bit: 0x20000 },
                        { src: "tc_warning",           bit: 0x10000 | 0x10000000 },
                        { src: "mil_warning",          bit: 0x40000 },
                        { src: "airbag_warning",       bit: 0x8000 },
                        { src: "door_open",            bit: 0x4000 }
                    ]
                    Image {
                        source: "assets/" + modelData.src + ".png"
                        height: 25
                        width: Math.min(36, implicitHeight > 0 ? 25 * implicitWidth / implicitHeight : 30)
                        fillMode: Image.PreserveAspectFit; smooth: true
                        opacity: root.booting || (root.inputs & modelData.bit) !== 0 ? 1 : 0
                    }
                }
            }
            Image { source: "assets/left_indicator.png";  x: 48; y: 445; height: 30; fillMode: Image.PreserveAspectFit; smooth: true
                    visible: root.tLeftActive || root.booting }
            Image { source: "assets/right_indicator.png"; x: 752 - width; y: 445; height: 30; fillMode: Image.PreserveAspectFit; smooth: true
                    visible: root.tRightActive || root.booting }
        }
        Rectangle {   // nightlight
            anchors.fill: parent; color: "#000000"
            opacity: (100 - root.nightlight) / 100 * 0.8
            visible: root.nightlight < 100
        }
    }

    // =======================================================================
    //  SETTINGS FILE
    //  IC7 FileIO gives one line per open, and doesn't create a file on a read.
    // =======================================================================
    FileIO { id: cfg; source: root.cfgPath }
    readonly property var cfgDirs: ["/opt/Garw_IC7/screen_configs/", "/opt/IC7/screen_configs/", "/home/root/"]
    property string cfgPath: cfgDirs[0] + "RoundelDash.txt"
    // key and decimal places; names match DDUDash.txt, so its settings can be imported
    readonly property var cfgKeys: [
        ["red", 0], ["green", 0], ["blue", 0], ["rpmredline", 0], ["rpmmax", 0], ["rpmDamp", 0],
        ["speedunits", 0], ["distunits", 0], ["coolantHigh", 1], ["coolantLow", 1], ["tempunits", 0],
        ["fuelHigh", 0], ["fuelLow", 0], ["fuelDamp", 0], ["tempInput", 0], ["oilTempHigh", 1], ["oilTempLow", 1],
        ["altTempHigh", 1], ["altTempLow", 1], ["oilTempUnits", 0], ["oilPressHigh", 1], ["oilPressLow", 1],
        ["oilPressUnits", 0], ["batteryHigh", 1], ["batteryLow", 1], ["batteryOffset", 1], ["afrHigh", 2],
        ["afrLow", 2], ["afrSource", 0], ["tireShow", 0], ["tirePressUnits", 0], ["tireTempUnits", 0],
        ["tireTempCold", 0], ["tireTempHot", 0], ["roundelMode", 0], ["nightlight", 0], ["vShift", 0]
    ]
    function readMap(path) {       // {} if the file is missing or isn't key=value
        root.cfgPath = path;
        var map = {};
        for (var i = 0; i < 80; i++) {
            cfg.openforreading();
            var s = cfg.readopenfile(i);
            cfg.close();
            if (s === "" || s === undefined || s === null) break;
            s = String(s);
            var eq = s.indexOf("=");
            if (eq > 0) map[s.slice(0, eq).trim()] = s.slice(eq + 1).trim();
        }
        return map;
    }
    function applyMap(map, skip) {
        for (var i = 0; i < cfgKeys.length; i++) {
            var k = cfgKeys[i][0], v = parseFloat(map[k]);
            if (isNaN(v) || skip.indexOf(k) >= 0) continue;
            root[k] = cfgKeys[i][1] === 0 ? Math.round(v) : v;
        }
        clampConfig();
    }
    function clampConfig() {       // a hand-edited file can't break the dash
        function c(k, lo, hi) { root[k] = Math.max(lo, Math.min(hi, root[k])); }
        c("red", 0, 255); c("green", 0, 255); c("blue", 0, 255);
        rpmmax = Math.round(rpmmax / 1000) * 1000;
        c("rpmmax", 6000, 12000); c("rpmredline", 2000, 12000); c("rpmDamp", 1, 10);
        c("speedunits", 0, 1); c("distunits", 0, 2); c("tempunits", 0, 1);
        c("coolantHigh", 60, 140); c("coolantLow", 20, 90);
        c("fuelHigh", 50, 100); c("fuelLow", 5, 40); c("fuelDamp", 0, 9);
        c("tempInput", 0, 1); c("oilTempUnits", 0, 2);
        c("oilTempHigh", 40, 160); c("oilTempLow", 0, 100); c("altTempHigh", 40, 160); c("altTempLow", 0, 100);
        c("oilPressUnits", 0, 2); c("oilPressHigh", 30, 150); c("oilPressLow", 5, 50);
        c("batteryHigh", 12, 16); c("batteryLow", 9, 13); batteryOffset = clampOffset(batteryOffset);
        c("afrHigh", 0.8, 1.4); c("afrLow", 0.6, 1.2); c("afrSource", 0, 2);
        c("tireShow", 0, 2); c("tirePressUnits", 0, 1); c("tireTempUnits", 0, 1);
        c("tireTempCold", 0, 80); c("tireTempHot", tireTempCold + 5, 150);
        c("roundelMode", 0, 2); c("nightlight", 10, 100); c("vShift", -40, 40);
    }
    function clampOffset(v) { return isNaN(v) ? 0 : Math.round(Math.max(-2, Math.min(2, v)) * 10) / 10; }
    function setupConfig() {
        var i, m;
        for (i = 0; i < cfgDirs.length; i++) {
            m = readMap(cfgDirs[i] + "RoundelDash.txt");
            if ("roundelMode" in m) { applyMap(m, []); return; }
        }
        // first run: start from the DDUDash settings, except its colour
        for (i = 0; i < cfgDirs.length; i++) {
            m = readMap(cfgDirs[i] + "DDUDash.txt");
            if (!("rpmredline" in m)) continue;
            if (!("tempInput" in m)) { m.tempInput = 1; m.altTempHigh = 75; m.altTempLow = 10; }   // Dustin's: always oil temp
            applyMap(m, ["red", "green", "blue"]);
            break;
        }
        for (i = 0; i < cfgDirs.length; i++) {      // keep the first place that can be written
            cfgPath = cfgDirs[i] + "RoundelDash.txt";
            saveConfig();
            if ("roundelMode" in readMap(cfgPath)) return;
        }
    }
    function saveConfig() {
        try {
            var out = "";
            for (var i = 0; i < cfgKeys.length; i++)
                out += cfgKeys[i][0] + "=" + Number(root[cfgKeys[i][0]]).toFixed(cfgKeys[i][1]) + "\n";
            cfg.open();
            cfg.writetoopenfile(out);
            cfg.close();
        } catch (e) { console.log("RoundelDash: could not write settings (" + e + ")"); }
    }

    Component.onCompleted: {
        if (root.d) { try { root.d.DISABLE_WARNING_OVERLAY = "YES_WARNINGS_HANDLED_LOCALLY"; } catch (e) {} }
        setupConfig();
        fuelDisplay = fuel;
        fuelFiltered = fuel;
        trackTemp(); trackWater();
        bootAnim.start();
        ready = true;
    }

    // =======================================================================
    //  BUTTONS AND MENU
    // =======================================================================
    function udp()    { return (root.d && root.d.udp_packetdata !== undefined) ? root.d.udp_packetdata : 0; }
    function dUp()    { return ((root.inputs & 0x20) !== 0)       || ((udp() & 0x01) !== 0); }
    function dDown()  { return ((root.inputs & 0x2000) !== 0)     || ((udp() & 0x02) !== 0); }
    function dLeft()  { return ((root.inputs & 0x20000000) !== 0) || ((udp() & 0x04) !== 0); }
    function dRight() { return ((root.inputs & 0x40000000) !== 0) || ((udp() & 0x08) !== 0); }

    property bool menuOpen: false
    property int  sel: 0
    property int  settingsRev: 0
    property bool pUp: false
    property bool pDown: false
    property bool pLeft: false
    property bool pRight: false
    property real downHold: 0     // ms when Down was pressed, -1 once acted on

    readonly property var menuRows: [
        { k: "red",           label: "Paint red" },
        { k: "green",         label: "Paint green" },
        { k: "blue",          label: "Paint blue" },
        { k: "rpmredline",    label: "Shift RPM" },
        { k: "rpmmax",        label: "RPM limit" },
        { k: "rpmDamp",       label: "RPM damping" },
        { k: "speedunits",    label: "Speed units" },
        { k: "distunits",     label: "Dist units" },
        { k: "coolantHigh",   label: "Coolant high" },
        { k: "coolantLow",    label: "Coolant low" },
        { k: "tempunits",     label: "Coolant units" },
        { k: "fuelHigh",      label: "Fuel high" },
        { k: "fuelLow",       label: "Fuel low" },
        { k: "fuelDamp",      label: "Fuel damp" },
        { k: "tempInput",     label: "Temp input" },
        { k: "oilTempHigh",   label: "High" },
        { k: "oilTempLow",    label: "Low" },
        { k: "oilTempUnits",  label: "Units" },
        { k: "oilPressHigh",  label: "Oil press high" },
        { k: "oilPressLow",   label: "Oil press low" },
        { k: "oilPressUnits", label: "Oil press units" },
        { k: "batteryHigh",   label: "Battery high" },
        { k: "batteryLow",    label: "Battery low" },
        { k: "batteryOffset", label: "Battery offset" },
        { k: "afrHigh",       label: "AFR high" },
        { k: "afrLow",        label: "AFR low" },
        { k: "afrSource",     label: "AFR display" },
        { k: "tireShow",      label: "Tyres" },
        { k: "tirePressUnits",label: "Tyre press units" },
        { k: "tireTempUnits", label: "Tyre temp units" },
        { k: "tireTempCold",  label: "Tyre temp cold" },
        { k: "tireTempHot",   label: "Tyre temp hot" },
        { k: "roundelMode",   label: "Roundel" },
        { k: "nightlight",    label: "Nightlight" },
        { k: "vshift",        label: "V-shift" },
        { k: "exit",          label: "Exit & save" }
    ]

    // limits are stored in C / PSI and shown in the unit selected for that gauge
    function limTemp(c, u)  { return u === 1 ? Math.round(c * 9/5 + 32) + "\u00B0F" : Math.round(c) + "\u00B0C"; }
    function limPress(psi)  { return root.oilPressUnits === 1 ? (psi / 14.5038).toFixed(2) + " bar" : Math.round(psi) + " psi"; }

    function getVal(k) {
        if (k === "red")           return String(root.red);
        if (k === "green")         return String(root.green);
        if (k === "blue")          return String(root.blue);
        if (k === "rpmredline")    return String(Math.round(root.rpmredline));
        if (k === "rpmmax")        return String(Math.round(root.rpmmax));
        if (k === "rpmDamp")       return String(root.rpmDamp);
        if (k === "speedunits")    return root.speedunits === 0 ? "km/h" : "mph";
        if (k === "distunits")     return root.distunits === 0 ? "km" : (root.distunits === 1 ? "Miles" : "Auto");
        if (k === "coolantHigh")   return root.limTemp(root.coolantHigh, root.tempunits);
        if (k === "coolantLow")    return root.limTemp(root.coolantLow,  root.tempunits);
        if (k === "tempunits")     return root.tempunits === 0 ? "Celsius" : "Fahrenheit";
        if (k === "fuelHigh")      return String(root.fuelHigh) + " %";
        if (k === "fuelLow")       return String(root.fuelLow) + " %";
        if (k === "fuelDamp")      return String(root.fuelDamp);
        if (k === "tempInput")     return root.tempName;
        if (k === "oilTempHigh")   return root.limTemp(root.oilTempHigh, root.oilTempUnits);
        if (k === "oilTempLow")    return root.limTemp(root.oilTempLow,  root.oilTempUnits);
        if (k === "oilTempUnits")  return root.oilTempUnits === 0 ? "Celsius" : root.oilTempUnits === 1 ? "Fahrenheit" : "Off";
        if (k === "oilPressHigh")  return root.limPress(root.oilPressHigh);
        if (k === "oilPressLow")   return root.limPress(root.oilPressLow);
        if (k === "oilPressUnits") return root.oilPressUnits === 0 ? "psi" : root.oilPressUnits === 1 ? "bar" : "Off";
        if (k === "batteryHigh")   return root.batteryHigh.toFixed(1) + " V";
        if (k === "batteryLow")    return root.batteryLow.toFixed(1) + " V";
        // offset row also shows the resulting voltage, to set it against a meter
        if (k === "batteryOffset") return (root.batteryOffset > 0 ? "+" : "") + root.batteryOffset.toFixed(1) + " V"
                                          + (root.battery > 0 ? "  (" + root.battery.toFixed(1) + " V)" : "");
        if (k === "afrHigh")       return root.afrHigh.toFixed(2);
        if (k === "afrLow")        return root.afrLow.toFixed(2);
        if (k === "afrSource")     return root.afrSource === 0 ? "AFR" : root.afrSource === 1 ? "Lambda" : "Off";
        if (k === "tireShow")      return root.tireShow === 0 ? "Off" : (root.tireShow === 1 ? "On" : "Auto");
        if (k === "tirePressUnits") return root.tirePressUnits === 1 ? "bar" : "psi";
        if (k === "tireTempUnits") return root.tireTempUnits === 1 ? "Fahrenheit" : "Celsius";
        if (k === "tireTempCold")  return root.fmtTireTemp(root.tireTempCold);
        if (k === "tireTempHot")   return root.fmtTireTemp(root.tireTempHot);
        if (k === "roundelMode")   return root.roundelMode === 0 ? "Auto" : (root.roundelMode === 1 ? "Light" : "Dark");
        if (k === "nightlight")    return String(root.nightlight) + " %";
        if (k === "vshift")        return (root.vShift > 0 ? "+" : "") + root.vShift + " px";
        if (k === "exit")          return "Press Up";
        return "";
    }

    function modVal(k, dir) {
        if (k === "red")           root.red = Math.max(0, Math.min(255, root.red + dir * 5));
        else if (k === "green")    root.green = Math.max(0, Math.min(255, root.green + dir * 5));
        else if (k === "blue")     root.blue = Math.max(0, Math.min(255, root.blue + dir * 5));
        else if (k === "rpmredline") root.rpmredline = Math.round(Math.max(2000, Math.min(12000, root.rpmredline + dir * 250)));
        else if (k === "rpmmax")   { root.rpmmax = Math.max(6000, Math.min(12000, Math.round(root.rpmmax / 1000) * 1000 + dir * 1000)); }
        else if (k === "rpmDamp")  root.rpmDamp = Math.max(1, Math.min(10, root.rpmDamp + dir));
        else if (k === "speedunits") root.speedunits = root.speedunits === 0 ? 1 : 0;
        else if (k === "distunits")  root.distunits = ((root.distunits + dir) % 3 + 3) % 3;
        else if (k === "coolantHigh") root.coolantHigh = Math.max(60, Math.min(140, root.coolantHigh + dir));
        else if (k === "coolantLow")  root.coolantLow = Math.max(20, Math.min(90, root.coolantLow + dir));
        else if (k === "tempunits")   root.tempunits = root.tempunits === 0 ? 1 : 0;
        else if (k === "fuelHigh")    root.fuelHigh = Math.max(50, Math.min(100, root.fuelHigh + dir * 5));
        else if (k === "fuelLow")     root.fuelLow = Math.max(5, Math.min(40, root.fuelLow + dir));
        else if (k === "fuelDamp")    root.fuelDamp = Math.max(0, Math.min(9, root.fuelDamp + dir));
        else if (k === "tempInput")   toggleTempInput();
        else if (k === "oilTempHigh") root.oilTempHigh = Math.max(40, Math.min(160, root.oilTempHigh + dir));
        else if (k === "oilTempLow")  root.oilTempLow = Math.max(0, Math.min(100, root.oilTempLow + dir));
        else if (k === "oilTempUnits") { root.oilTempUnits = (root.oilTempUnits + dir + 3) % 3; }
        else if (k === "oilPressHigh") root.oilPressHigh = Math.max(30, Math.min(150, root.oilPressHigh + dir * 5));
        else if (k === "oilPressLow")  root.oilPressLow = Math.max(5, Math.min(50, root.oilPressLow + dir));
        else if (k === "oilPressUnits") { root.oilPressUnits = (root.oilPressUnits + dir + 3) % 3; }
        else if (k === "batteryHigh") root.batteryHigh = Math.max(12.0, Math.min(16.0, root.batteryHigh + dir * 0.1));
        else if (k === "batteryLow")  root.batteryLow = Math.max(9.0, Math.min(13.0, root.batteryLow + dir * 0.1));
        else if (k === "batteryOffset") root.batteryOffset = clampOffset(root.batteryOffset + dir * 0.1);
        else if (k === "afrHigh")     root.afrHigh = Math.max(0.8, Math.min(1.4, root.afrHigh + dir * 0.01));
        else if (k === "afrLow")      root.afrLow = Math.max(0.6, Math.min(1.2, root.afrLow + dir * 0.01));
        else if (k === "afrSource")   { root.afrSource = (root.afrSource + dir + 3) % 3; }
        else if (k === "tireShow")     root.tireShow = ((root.tireShow + dir) % 3 + 3) % 3;
        else if (k === "tirePressUnits") root.tirePressUnits = 1 - root.tirePressUnits;
        else if (k === "tireTempUnits")  root.tireTempUnits  = 1 - root.tireTempUnits;
        else if (k === "tireTempCold")   root.tireTempCold = Math.max(0, Math.min(Math.min(80, root.tireTempHot - 5), root.tireTempCold + dir));
        else if (k === "tireTempHot")    root.tireTempHot  = Math.max(root.tireTempCold + 5, Math.min(150, root.tireTempHot + dir));
        else if (k === "roundelMode") root.roundelMode = ((root.roundelMode + dir) % 3 + 3) % 3;
        else if (k === "nightlight")   root.nightlight = Math.max(10, Math.min(100, root.nightlight + dir * 5));
        else if (k === "vshift")       root.vShift = Math.max(-40, Math.min(40, root.vShift + dir * 2));
        root.settingsRev++;
    }

    function helpText(k) {
        if (k === "red" || k === "green" || k === "blue") return "The colour the dash is painted. Match it to your car. Bright colours are darkened so the readings stay clear.";
        if (k === "rpmredline")    return "Shift point. The kerb fills over the 2000 RPM before it, then the stripe and roundel turn red.";
        if (k === "rpmmax")        return "The end of the stripe, 6000 to 12000 RPM.";
        if (k === "rpmDamp")       return "Smooths the stripe. 1 is sharp, 10 is smooth.";
        if (k === "speedunits")    return "Units for the speed readout.";
        if (k === "distunits")     return "Units for the odometer and trip. Auto follows the speed units.";
        if (k === "coolantHigh")   return "Coolant turns red at this temperature.";
        if (k === "coolantLow")    return "Coolant bar starts at this temperature.";
        if (k === "tempunits")     return "Coolant temperature units.";
        if (k === "fuelHigh")      return "The sender reading you get with a full tank, shown as 100%.";
        if (k === "fuelLow")       return "Fuel turns yellow at this level.";
        if (k === "fuelDamp")      return "Steadies the fuel reading against slosh. 0 is off.";
        if (k === "tempInput")     return "What is wired to the oil temp input: IAT or oil temp. Each keeps its own limits.";
        if (k === "oilTempHigh")   return root.tempName + " turns red at this temperature.";
        if (k === "oilTempLow")    return root.tempName + " bar starts at this temperature.";
        if (k === "oilTempUnits")  return root.tempName + " units, or Off to hide it.";
        if (k === "oilPressHigh")  return "Oil pressure shows red above this.";
        if (k === "oilPressLow")   return "Oil pressure shows red below this with the engine running.";
        if (k === "oilPressUnits") return "Oil pressure units on the second page. Choose Off if you have no sensor.";
        if (k === "batteryHigh")   return "Warns above this voltage.";
        if (k === "batteryLow")    return "Warns below this voltage.";
        if (k === "batteryOffset") return "Added to the battery reading so it matches a meter on the battery.";
        if (k === "afrHigh")       return "Lean limit in lambda. The mixture shows red above this.";
        if (k === "afrLow")        return "Rich limit in lambda. The mixture shows yellow below this.";
        if (k === "afrSource")     return "Show the mixture as AFR or lambda, or turn it off.";
        if (k === "tireShow")      return "Tyres on the second page. Auto shows them only when the IC7 has tyre data (firmware 6.03 or later).";
        if (k === "tirePressUnits") return "Tyre pressure units.";
        if (k === "tireTempUnits") return "Tyre temperature units.";
        if (k === "tireTempCold")  return "Tyres show blue below this temperature.";
        if (k === "tireTempHot")   return "Tyres show orange above this temperature.";
        if (k === "roundelMode")   return "The disc behind the gear. Auto turns it dark when your sidelights are on, so it doesn't glare at night.";
        if (k === "nightlight")    return "Screen brightness.";
        if (k === "vshift")        return "Moves the whole dash up or down to suit your seating height.";
        if (k === "exit")          return "Press Up to save every setting and close the menu.";
        return "";
    }

    function evalEdges() {
        var u = dUp(), d = dDown(), l = dLeft(), r = dRight();
        var roseU = u && !pUp, roseD = d && !pDown;
        var roseL = l && !pLeft, roseR = r && !pRight;
        var wasD = pDown;
        pUp = u; pDown = d; pLeft = l; pRight = r;      // first, as a change below can re-enter

        if (d) {
            if (downHold === 0) downHold = Date.now();
            if (downHold > 0 && Date.now() - downHold >= 1200) {
                if (!menuOpen) resetPeaks();
                downHold = -1;            // once per press
            }
        } else {
            // Down released: a short tap changes page; after a hold (downHold = -1,
            // peaks already reset) it does nothing more
            if (wasD && downHold > 0 && !menuOpen) page = 1 - page;
            downHold = 0;
        }

        if (!menuOpen) {
            if (roseU) {
                menuOpen = true;
                if (root.d) { try { root.d.settings_on_offdata = 1; } catch (e) {} }
            }
        } else {
            if (roseL) { sel = (sel - 1 + menuRows.length) % menuRows.length; }
            if (roseR) { sel = (sel + 1) % menuRows.length; }
            if (roseU) {
                if (menuRows[sel].k === "exit") {
                    saveConfig();
                    menuOpen = false;
                    if (root.d) { try { root.d.settings_on_offdata = 0; } catch (e) {} }
                } else {
                    modVal(menuRows[sel].k, 1);
                }
            }
            if (roseD) {
                modVal(menuRows[sel].k, -1);
            }
        }

        // mirror the flasher/bulb state (poll-driven; robust on backends that
        // don't emit change signals)
        root.tLeftActive  = ((root.inputs & 0x40) !== 0);
        root.tRightActive = ((root.inputs & 0x80) !== 0);
    }

    Timer { interval: 30; repeat: true; running: true; onTriggered: evalEdges() }
    // act on a press straight away instead of waiting for the next poll
    property bool ready: false
    property int  udpNow: (d && d.udp_packetdata !== undefined) ? d.udp_packetdata : 0
    onInputsChanged: if (ready) evalEdges()
    onUdpNowChanged: if (ready) evalEdges()

    Rectangle {
        id: menu
        anchors.fill: parent
        visible: root.menuOpen
        color: Qt.darker(root.paint, 2.6)
        z: 999
        MouseArea { anchors.fill: parent }

        ListView {
            id: menuList
            x: 36; y: 44; width: 372; height: 11 * 35
            clip: true; interactive: false
            model: root.menuRows
            currentIndex: root.sel
            highlightMoveDuration: 0
            highlightRangeMode: ListView.ApplyRange
            preferredHighlightBegin: 5 * 35; preferredHighlightEnd: 6 * 35
            delegate: Rectangle {
                readonly property bool on: index === root.sel
                width: menuList.width; height: 35
                color: on ? root.ivory : "transparent"
                Text { x: 12; y: 24 - baselineOffset
                       text: (modelData.k.indexOf("oilTemp") === 0 ? root.tempName + " " + modelData.label.toLowerCase() : modelData.label)
                       color: parent.on ? root.ink : root.faded; font.family: root.medium; font.pixelSize: 20 }
                Text { x: parent.width - width - 12; y: 24 - baselineOffset
                       text: { root.settingsRev; return root.getVal(modelData.k); }
                       color: parent.on ? root.ink : root.ivory; font.family: root.bold; font.pixelSize: 20 }
            }
        }
        Rectangle { x: 416; y: 44; width: 4; height: menuList.height; color: "#000000"; opacity: 0.4 }
        Rectangle { x: 416; width: 4; color: root.ivory
                    y: 44 + menuList.height * menuList.visibleArea.yPosition
                    height: menuList.height * menuList.visibleArea.heightRatio }

        Rectangle {
            x: 440; y: 44; width: 328; height: 198; color: "transparent"
            border.color: root.ivory; border.width: 1.5
            ShaderEffectSource { anchors.fill: parent; anchors.margins: 2; sourceItem: dashView; live: root.menuOpen; hideSource: false }
        }
        Text { x: 440; width: 328; y: 272 - baselineOffset; wrapMode: Text.WordWrap
               text: root.helpText(root.menuRows[root.sel].k)
               color: root.ivory; font.family: root.medium; font.pixelSize: 20; lineHeight: 0.9 }
        Text { x: 36; y: 458 - baselineOffset; text: "Left / Right: move     Up / Down: change     Exit & save: last row, or Left from the top"
               color: root.faded; font.family: root.medium; font.pixelSize: 17 }
    }
}
