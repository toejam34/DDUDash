/*****************************************************************************
**  DDUDash.qml  -  Bosch Motorsport DDU 10 layout for the Garw IC7 (800x480)
**
**  Follows the DDU 10 product-photo page: LED bar, TEMP bars, central
**  tacho, fuel ring, speed and gear, with the LAP TIMES panel carrying the
**  session LOW / HIGH peaks instead. A second page holds the live sensor
**  figures, odometer, trip and tyres.
**
**  Pure QtQuick 2.7 core (no QtGraphicalEffects / Controls) for the IC7
**  (Qt 5.12). Static artwork is pre-rendered by tools/make_assets.py;
**  only quads and text move at run time.
**
**     Down (tap)          change display page (switches on release)
**     Down (Hold)         reset peak telemetry memory (no page change)
**     Up                  open the settings menu
**     Left / Right (menu)  move between settings
**     Up / Down           change the selected value (hold to ramp, 250 RPM steps)
**     EXIT row + Up       save to config path & close
*****************************************************************************/
import QtQuick 2.7
import FileIO 1.0

Item {
    id: root
    width: 800; height: 480

    // ---- data interface (real rpmtest field names, dot-notation) ----------
    property var d: (typeof rpmtest !== 'undefined') ? rpmtest : null
    property real rpm:       d ? d.rpmdata          : 0
    property real speed:     d ? d.speeddata        : 0      // km/h
    property real peakRpm:   0      // session high-water marks
    property real peakRpmMin:  1e9   // session low-water mark
    property real peakSpeed: 0      // km/h canonical -> reset on power cycle / hold-down
    property real peakSpeedMin: 1e9  // session min speed
    property real peakOilTemp:     -1e9   // session max, C canonical (IAT)
    property real peakOilTempMin:   1e9   // session min, C canonical (IAT)
    property real peakCoolant:     -1e9   // session max, C canonical
    property real peakOilPressMax: -1e9   // session max, PSI canonical
    property real peakOilPressMin:  1e9   // session min, PSI canonical
    property real peakAfrMax:      -1e9   // session max, AFR canonical
    property real peakAfrMin:       1e9   // session min, AFR canonical

    onSpeedChanged:     { if (speed > peakSpeed)   peakSpeed   = speed; if (speed < peakSpeedMin && speed > 0) peakSpeedMin = speed; }
    onOiltempChanged:   { if (oiltemp > peakOilTemp) peakOilTemp = oiltemp; if (oiltemp < peakOilTempMin) peakOilTempMin = oiltemp; }
    onWatertempChanged: if (watertemp > peakCoolant) peakCoolant = watertemp
    onAfrChanged:       { if (afr > peakAfrMax) peakAfrMax = afr;
                          if (afr < peakAfrMin) peakAfrMin = afr; }

    function resetPeaks() {
        peakRpm         = rpm;
        peakRpmMin      = rpm;
        peakSpeed       = speed;
        peakSpeedMin    = speed;
        peakOilTemp     = oiltemp;
        peakOilTempMin  = oiltemp;
        peakCoolant     = watertemp;
        peakOilPressMax = oilpress;
        peakOilPressMin = (rpm > 500) ? oilpress : 1e9;
        peakAfrMax      = afr;
        peakAfrMin      = afr;
    }

    property real watertemp: d ? d.watertempdata    : 0      // °C (native)
    property real fuelRaw:   d ? d.fueldata         : 0      // sender % (0..100)
    // FUEL HIGH = the sender reading for a full tank, so that reading shows 100%
    property real fuel:      Math.max(0, Math.min(100, fuelRaw * 100 / Math.max(1, fuelHigh)))
    property real odometer:  d ? (d.odometer0data    / 10) : 0   // km
    property real tripmeter: d ? (d.tripmileage0data / 10) : 0   // km (real so TRIP shows a decimal)
    property int  gearpos:   d ? d.geardata         : 0      // 0=N, 1..8=gears, 9=P, 10=R
    property int  inputs:    d ? d.inputsdata       : 0      // bitmask of telltales / buttons
    // turn-signal telltales mirror the flasher-relay bits (0x40 left / 0x80 right)
    // directly (no dash-side blink timer) so the arrows light/darken in sync with
    // the bulb -- refreshed each 40 ms by the input poll (evalEdges).
    property bool tLeftActive:  false
    property bool tRightActive: false

    property real oiltemp:   d ? d.oiltempdata      : 0      // °C (IAT or oil temp, see TEMP INPUT)
    property real oilpress:  d ? (d.oilpressuredata * 14.5038) : 0  // native BAR -> PSI
    property real oilPressShown: 0
    Behavior on oilPressShown { SmoothedAnimation { velocity: 60 } }
    onOilpressChanged: { oilPressShown = oilpress;
                         if (oilpress > peakOilPressMax) peakOilPressMax = oilpress;
                         if (rpm > 500 && oilpress < peakOilPressMin) peakOilPressMin = oilpress; }   // engine running only

    property real afr:       d ? (d.o2data * 14.7)  : 0      // native lambda -> AFR
    // BATTERY OFFSET corrects the IC7's voltage reading to match a meter at the battery;
    // it is applied here, so the readout and the HIGH/LOW warnings all use it
    property real batteryRaw: d ? d.batteryvoltagedata : 0    // volts, as reported
    property real battery:   batteryRaw > 0 ? batteryRaw + batteryOffset : 0
    property real batteryShown: 0

    // ---- TIRES (TPMS, IC7 firmware 6.03+) ------------------------------------
    //  The IC7 app provides a global "tpms" object from 6.03. Older firmware has no
    //  such object, so it is looked up the same safe way as rpmtest: tp is null there
    //  and every tire reading falls back to "--". Tyre order 0 FL, 1 FR, 2 RL, 3 RR.
    //  pressures[] are kPa gauge (-1 = no value yet), temperatures[] are deg C.
    property var tp: (typeof tpms !== 'undefined') ? tpms : null
    readonly property bool tpmsAvail: tp !== null && tp !== undefined
    readonly property bool tpmsLive:  tpmsAvail && tp.source !== "off"
    property int tireShow:       2     // 0 = OFF, 1 = ON, 2 = AUTO (only when TPMS data exists)
    property int tirePressUnits: 0     // 0 = PSI, 1 = BAR
    property int tireTempUnits:  0     // 0 = deg C, 1 = deg F
    property int tireTempCold:  40     // deg C: tire shows blue (cold) below this
    property int tireTempHot:   90     // deg C: tire shows orange (hot) above this; green in between
    readonly property color tireColCold: accent        // follows the RED / GREEN / BLUE accent
    readonly property color tireColOk:   "#00e640"
    readonly property color tireColHot:  "#ff8800"
    function tireTempBand(i) {    // -1 cold, 0 in window, 1 hot
        var c = tireArr("temperatures", i, 0);
        return c < root.tireTempCold ? -1 : (c > root.tireTempHot ? 1 : 0);
    }
    function fmtTireTemp(c) {
        return Math.round(root.tireTempUnits === 1 ? (c * 9/5 + 32) : c) + (root.tireTempUnits === 1 ? " F" : " C");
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
    //  SETTABLE CONFIG (37 variables, persisted to disk)
    // =======================================================================
    property int  rpmredline: 8750     // SHIFT RPM (calibrated 8750 max limit)
    property int  rpmmax:     9000     // RPM LIMIT (full scale 9000 RPM, integer 250 steps)
    property int  rpmDamp:    3        // RPM DAMPING (1..10)

    // Bosch DDU 10 Black & Blue default palette (0 / 180 / 255)
    property int  red:   0
    property int  green: 180
    property int  blue:  255

    property int  speedunits: 1        // 0 = km/h, 1 = mph
    property int  distunits:  2        // 0 = km, 1 = miles, 2 = AUTO (follow speed)
    property int  tempunits:  0        // 0 = °C, 1 = °F

    property real coolantHigh:   110   // °C
    property real coolantLow:    60    // °C
    property int  fuelHigh:      100   // sender % that reads as a full tank (100 = no scaling)
    property int  fuelLow:       15    // %
    property int  fuelDamp:      3
    property real oilTempHigh:   75    // °C
    property real oilTempLow:    10    // °C
    property int  oilTempUnits:  0     // 0 = °C, 1 = °F, 2 = OFF
    // TEMP INPUT: what is wired to the IC7 oil-temp channel. Each choice keeps its
    // own limits: oilTempHigh/Low are the live pair, altTempHigh/Low the other one's.
    property int  tempInput:     0     // 0 = IAT, 1 = OIL TEMP
    property real altTempHigh:   130   // °C
    property real altTempLow:    40    // °C
    readonly property bool isOil: tempInput === 1
    readonly property string tempName: isOil ? "OIL TEMP" : "IAT"
    function toggleTempInput() {
        var h = oilTempHigh, l = oilTempLow;
        oilTempHigh = altTempHigh; oilTempLow = altTempLow;
        altTempHigh = h; altTempLow = l;
        tempInput = isOil ? 0 : 1;
    }
    property real oilPressHigh:  90    // PSI
    property real oilPressLow:   15    // PSI
    property int  oilPressUnits: 0     // 0 = PSI, 1 = BAR, 2 = OFF
    property real batteryHigh:   14.8
    property real batteryLow:    11.8
    property real batteryOffset: 0.0     // volts added to the reading (-2.0 .. +2.0)
    property real afrHigh:       1.02   // Lambda limits
    property real afrLow:        0.82
    property int  nightlight:    100
    property int  afrSource:     1     // 0 = AFR, 1 = LAMBDA, 2 = OFF

    // ACCENT colour from the RED / GREEN / BLUE settings. At the default 0/180/255 the
    // artwork is shown exactly as drawn; any other colour re-tints its blue parts.
    readonly property bool accentCustom: !(red === 0 && green === 180 && blue === 255)
    readonly property color accent: Qt.rgba(red / 255, green / 255, blue / 255, 1)
    function tint(hex) {            // same sum as the shader below, for plain items
        if (!accentCustom) return hex;
        var c = Qt.darker(hex, 1.0);
        var m = Math.min(c.r, c.g, c.b), v = Math.max(c.r, c.g, c.b) - m;
        return Qt.rgba(m + accent.r * v, m + accent.g * v, m + accent.b * v, c.a);
    }
    Component {
        id: accentTint
        ShaderEffect {
            property color accent: root.accent
            fragmentShader: "
                varying highp vec2 qt_TexCoord0;
                uniform lowp sampler2D source;
                uniform lowp float qt_Opacity;
                uniform lowp vec4 accent;
                void main() {
                    lowp vec4 c = texture2D(source, qt_TexCoord0);
                    lowp float m = min(c.r, min(c.g, c.b));
                    lowp float v = max(c.r, max(c.g, c.b)) - m;
                    gl_FragColor = vec4(vec3(m) + accent.rgb * v, c.a) * qt_Opacity;
                }"
        }
    }

    readonly property real afrShown: afrSource === 1 ? afr / 14.7 : afr

    readonly property bool showOilTemp:  oilTempUnits  <= 1
    readonly property bool showOilPress: oilPressUnits !== 2
    readonly property bool showCoolant:  tempunits     !== 2
    readonly property bool showAfr:      afrSource     !== 2
    readonly property bool showPeak:     true
    property bool showPeakGauge:     true
    property int  peakGaugePosition: 2
    property bool peakShowRpm:      true
    property bool peakShowSpeed:    true
    property bool peakShowAfr:      true
    property bool peakShowOilTemp:  true
    property bool peakShowOilPress: true
    property bool peakShowCoolant:  true

    // Units conversion helpers
    readonly property int distUnitsEff: (distunits === 2) ? speedunits : distunits   // AUTO (2) follows the speed unit
    readonly property real distFactor: distUnitsEff === 0 ? 1.0 : 0.621371
    readonly property string distUnit: distUnitsEff === 0 ? " KM" : " MI"
    readonly property real speedFactor: speedunits === 0 ? 1.0 : 0.621371
    readonly property string speedUnit: speedunits === 0 ? "kph" : "mph"

    function fmtTemp(cVal, u) {
        if (cVal <= -1e8) return "--";
        var v = (u === 1) ? (cVal * 9/5 + 32) : cVal;
        return Math.round(v) + (u === 1 ? "\u00B0F" : "\u00B0C");
    }
    // number only (PEAKS table): the unit is already on the LIVE oil-pressure row
    function fmtPressNum(psiVal, u) {
        if (psiVal <= -1e8) return "--";
        return (u === 1) ? (psiVal / 14.5038).toFixed(1) : String(Math.round(psiVal));
    }
    function fmtDeg(cVal, u) { return Math.round(u === 1 ? cVal * 9/5 + 32 : cVal) + "\u00B0"; }
    function fmtPress(psiVal, u) {
        if (psiVal <= -1e8) return "--";
        var v = (u === 1) ? (psiVal / 14.5038) : psiVal;
        return (u === 1) ? v.toFixed(1) + " BAR" : Math.round(v) + " PSI";
    }

    // Spring damping & needle response
    readonly property real springVal: 3.5 + (11 - Math.max(1, Math.min(10, root.rpmDamp))) * 2.2
    readonly property real springDamp: 0.30 + springVal * 0.025
    property real rpmDisplay: 0
    Behavior on rpmDisplay { SpringAnimation { spring: root.springVal; damping: root.springDamp; epsilon: 1 } }
    onRpmChanged: { rpmDisplay = rpm; if (rpm > peakRpm) peakRpm = rpm; if (rpm > 0 && rpm < peakRpmMin) peakRpmMin = rpm; }

    // Startup: Bosch logo with every LED and telltale lit, then live data
    property bool booting: true
    readonly property real rpmShown: rpmDisplay
    Timer { id: bootTimer; interval: 1800; onTriggered: root.booting = false }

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

    // Shift point has a small hysteresis so the LEDs and arc don't chatter
    property bool shiftNow: false
    readonly property bool overrev: shiftNow
    onRpmShownChanged: {
        if (rpmShown >= rpmredline) shiftNow = true;
        else if (rpmShown < rpmredline - 100) shiftNow = false;
    }
    // rpm digits refresh at 10 Hz so they stay readable; the arc runs every frame
    property int rpmDigits: 0
    Timer { interval: 100; repeat: true; running: true; onTriggered: root.rpmDigits = Math.max(0, Math.round(root.rpmShown)) }

    // Display page: 0 = TEMP / PEAKS, 1 = SENSORS / TRIP
    property int page: 0

    property bool placementSwap: false
    property bool hideTachNums: false
    property int  vShift: 0        // V-SHIFT: move whole dash up/down (tall-driver aid), +/-40px
    property bool hideShiftLights: false
    property int  speedShown: (speedunits === 0) ? Math.round(speed) : Math.round(speed * 0.621371)

    property string gearLabel: {
        switch (gearpos) {
            case 0: return "N";
            case 9: return "P";
            case 10: return "R";
            default: return (gearpos >= 1 && gearpos <= 8) ? String(gearpos) : "N";
        }
    }

    // Bundled fonts (all free licences): Quantico is the closest match to the
    // DDU 10 lettering, Sarpanch to its gear digit; DejaVu supplies the arrows.
    FontLoader { id: uiFontQ; source: "assets/Quantico-Regular.ttf" }
    FontLoader { id: uiFontS; source: "assets/Sarpanch-SemiBold.ttf" }
    FontLoader { id: uiFontR; source: "assets/DejaVuSans.ttf" }
    readonly property string uiFont:    uiFontQ.status === FontLoader.Ready ? uiFontQ.name : "sans-serif"
    readonly property string gearFont:  uiFontS.status === FontLoader.Ready ? uiFontS.name : "sans-serif"
    readonly property string arrowFont: uiFontR.status === FontLoader.Ready ? uiFontR.name : "sans-serif"

    // Debounce & Blink timers
    property bool blinkOn: true
    Timer { interval: 400; repeat: true; running: true; onTriggered: root.blinkOn = !root.blinkOn }
    Timer {
        interval: 350; repeat: true; running: true
        onTriggered: {
            if (root.batteryShown === 0 || Math.abs(root.battery - root.batteryShown) >= 0.08)
                root.batteryShown = root.battery;
        }
    }

    // =======================================================================
    //  ALARMS  (DDU 10 style: opaque box in front of the page, one message at
    //  a time, several active alarms rotate every 1.5 s)
    // =======================================================================
    readonly property bool engineRunning: !booting && rpm > 400
    readonly property var alarms: {
        var a = [];
        if (!engineRunning) return a;
        if ((inputs & 0x200) !== 0)      a.push("OIL PRESSURE");
        if (watertemp >= coolantHigh)    a.push("COOLANT " + fmtTemp(watertemp, tempunits));
        if (showOilTemp && oiltemp >= oilTempHigh) a.push(tempName + " " + fmtTemp(oiltemp, oilTempUnits));
        if (batteryShown > 0 && (batteryShown < batteryLow || batteryShown > batteryHigh))
            a.push("BATTERY " + batteryShown.toFixed(1) + "V");
        for (var i = 0; i < 4; i++)
            if (tpmsLive && tireArr("alarms", i, 0) > 0) { a.push("TYRE PRESSURE"); break; }
        return a;
    }
    readonly property bool alarmActive: alarms.length > 0
    property int alarmSlot: 0
    Timer { interval: 1500; repeat: true; running: root.alarms.length > 1; onTriggered: root.alarmSlot++ }

    property bool flashOn: true
    Timer {
        interval: 70; repeat: true; running: root.shiftNow
        onTriggered: root.flashOn = !root.flashOn
        onRunningChanged: root.flashOn = true
    }

    function peakAfrText(v) { return root.afrSource === 1 ? (v / 14.7).toFixed(2) : v.toFixed(1); }
    function peakSpeedText(v) { return String(Math.round(v * root.speedFactor)); }

    Item { id: dashView          // everything the menu's live preview shows
        anchors.fill: parent
        Rectangle { anchors.fill: parent; color: "#000000" }   // stays put under V-SHIFT
        Item { id: dashShift
            anchors.fill: parent
            transform: Translate { y: root.vShift }   // V-SHIFT lives here so the preview shows it

            // =======================================================================
            //  STATIC ARTWORK (rendered by tools/make_assets.py)
            //  Everything below shares its geometry: dial centre 400,246
            // =======================================================================
            Rectangle { anchors.fill: parent; color: "#000000" }
            Image { source: "assets/ddu_face.png"; width: 800; height: 480; layer.enabled: root.accentCustom; layer.effect: accentTint }

            // =======================================================================
            //  LEDS  (10 top in 2-6-2 groups, 5 each side)
            //  Top: 6 green, 2 yellow, 2 red from 50 % of SHIFT RPM; all flash at it
            // =======================================================================
            Repeater {
                model: 10
                Item {
                    visible: !root.hideShiftLights
                    readonly property real cx: 400 + (index - 4.5) * 37 + (index < 2 ? -31 : index > 7 ? 31 : 0)
                    x: cx - 22
                    y: 42 + Math.pow((cx - 400) / 198, 2) * 6 - 14
                    width: 44; height: 28
                    readonly property bool lit: root.booting
                        || (root.rpmShown >= root.rpmredline * (0.5 + 0.05 * (index + 1)) && root.flashOn)
                        || (root.shiftNow && root.flashOn)
                    Rectangle { anchors.centerIn: parent; width: 22; height: 8; radius: 1; color: "#3a3b42"; visible: !parent.lit }
                    Image {
                        visible: parent.lit
                        source: "assets/ddu_led_" + (index < 6 ? "green" : index < 8 ? "yellow" : "red") + ".png"
                    }
                }
            }
            Repeater {   // side LEDs: steady blue as on the DDU 10, all flash red on an alarm
                model: 10
                Item {
                    readonly property bool onLeft: index < 5
                    readonly property int  row:  index % 5
                    readonly property bool blue: row >= (onLeft ? 3 : 2)
                    readonly property bool lit:  root.alarmActive ? root.blinkOn : (blue || root.booting)
                    x: (onLeft ? 21 : 779) - 22
                    y: 130 + row * 31 - 14
                    width: 44; height: 28
                    Rectangle { anchors.centerIn: parent; width: 22; height: 7; radius: 1; color: "#3a3b42"; visible: !parent.lit }
                    Image { visible: parent.lit; source: root.alarmActive ? "assets/ddu_led_red.png" : "assets/ddu_led_blue.png"
                            layer.enabled: root.accentCustom && !root.alarmActive; layer.effect: accentTint }
                }
            }

            // =======================================================================
            //  SHARED PARTS
            // =======================================================================
            // Smooth ring sector: one half-ring texture turned under two fixed clips,
            // so the sweep costs four quads and no repaint. Starts at 135 deg.
            Component {
                id: ringSweep
                Item {
                    property real   sweep: 0          // degrees, 0..360
                    property string art:   ""
                    property bool   warn:  false      // red artwork is never tinted
                    property real   size:  0
                    width: 0; height: 0
                    rotation: 135; transformOrigin: Item.TopLeft
                    Item {
                        x: -width / 2; y: 0; width: parent.size; height: parent.size / 2; clip: true
                        Image {
                            source: parent.parent.art; y: -height / 2
                            layer.enabled: root.accentCustom && !parent.parent.warn; layer.smooth: true; layer.effect: accentTint
                            width: parent.parent.size; height: width
                            smooth: true; antialiasing: true
                            visible: parent.parent.sweep > 0
                            rotation: Math.min(182, parent.parent.sweep) - 180
                        }
                    }
                    Item {
                        x: -width / 2; y: -height; width: parent.size; height: parent.size / 2; clip: true
                        visible: parent.sweep > 180
                        Image {
                            source: parent.parent.art; y: 0
                            layer.enabled: root.accentCustom && !parent.parent.warn; layer.smooth: true; layer.effect: accentTint
                            width: parent.parent.size; height: width
                            smooth: true; antialiasing: true
                            rotation: parent.parent.sweep - 180
                        }
                    }
                }
            }

            // =======================================================================
            //  TACHOMETER  (0..RPM LIMIT over 270 deg)
            // =======================================================================
            Item {
                id: tach
                x: 400; y: 246
                readonly property real sweep: Math.max(0, Math.min(1, root.rpmShown / Math.max(1, root.rpmmax))) * 270

                Loader {
                    sourceComponent: ringSweep
                    onLoaded: {
                        item.size = 280;
                        item.warn = Qt.binding(function() { return root.overrev; });
                        item.sweep = Qt.binding(function() { return tach.sweep; });
                        item.art = Qt.binding(function() { return root.overrev ? "assets/ddu_arc_red.png" : "assets/ddu_arc_blue.png"; });
                    }
                }
                Item {   // white pointer on the leading edge
                    rotation: 135 + tach.sweep; transformOrigin: Item.TopLeft
                    Image { source: "assets/ddu_needle.png"; x: 69; y: -4; smooth: true; antialiasing: true }
                }

                Repeater {   // major ticks each 1000 rpm, minor each 250
                    model: Math.floor(root.rpmmax / 250) + 1
                    Item {
                        readonly property bool major: index % 4 === 0
                        rotation: 135 + index * 250 / root.rpmmax * 270; transformOrigin: Item.TopLeft
                        Rectangle {
                            x: parent.major ? 129 : 131; y: -height / 2
                            width: parent.major ? 11 : 6; height: parent.major ? 3 : 1.5
                            color: "#f4f7fa"; antialiasing: true
                        }
                    }
                }
                Repeater {
                    model: root.hideTachNums ? 0 : Math.floor(root.rpmmax / 1000) + 1
                    Text {
                        readonly property real a: (135 + index * 1000 / root.rpmmax * 270) * Math.PI / 180
                        x: 153 * Math.cos(a) - width / 2; y: 153 * Math.sin(a) - height / 2
                        text: index; color: "#f4f7fa"
                        font.family: root.uiFont; font.pixelSize: 16
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.left; y: -51
                    text: root.rpmDigits; color: "#ffffff"
                    font.family: root.uiFont; font.pixelSize: 35
                }
                Text {
                    anchors.horizontalCenter: parent.left; y: -14
                    text: "rpm"; color: "#ffffff"
                    font.family: root.uiFont; font.pixelSize: 22
                }
            }

            Text {   // gear, narrowed to the DDU 10 digit shape
                id: gearText
                anchors.horizontalCenter: parent.horizontalCenter
                y: 341 - height / 2
                text: root.gearLabel; color: "#ffffff"
                font.family: root.gearFont; font.weight: Font.DemiBold; font.pixelSize: 124
                transform: Scale { origin.x: gearText.width / 2; xScale: 0.82 }
            }

            // =======================================================================
            //  FUEL + SPEED (shown on every page)
            // =======================================================================
            Text { x: 72; y: 301; text: "FUEL"; color: "#ffffff"; font.family: root.uiFont; font.pixelSize: 16 }
            Item {
                id: fuelGauge
                x: 156; y: 364
                readonly property bool warn: root.fuelLevel < root.fuelLow
                readonly property real sweep: Math.max(0, Math.min(100, root.fuelLevel)) / 100 * 280
                Loader {
                    sourceComponent: ringSweep
                    onLoaded: {
                        item.size = 112;
                        item.warn = Qt.binding(function() { return fuelGauge.warn; });
                        item.sweep = Qt.binding(function() { return fuelGauge.sweep; });
                        item.art = Qt.binding(function() { return fuelGauge.warn ? "assets/ddu_fuel_red.png" : "assets/ddu_fuel_blue.png"; });
                    }
                }
                Item {
                    rotation: 135 + fuelGauge.sweep; transformOrigin: Item.TopLeft
                    Image { source: "assets/ddu_needle.png"; x: 30; y: -3; width: 24; height: 6; smooth: true; antialiasing: true }
                }
                Row {
                    anchors.horizontalCenter: parent.left
                    y: -15
                    Text { id: fuelNum; text: Math.round(root.fuelLevel); color: fuelGauge.warn ? "#ff5a5a" : "#ffffff"; font.family: root.uiFont; font.pixelSize: 24 }
                    Text { anchors.baseline: fuelNum.baseline; text: "%"; color: fuelNum.color; font.family: root.uiFont; font.pixelSize: 14 }
                }
            }

            Text { x: 594; y: 301; text: "SPEED"; color: "#ffffff"; font.family: root.uiFont; font.pixelSize: 16 }
            Text {
                anchors.horizontalCenter: speedUnitText.horizontalCenter; y: 326
                text: root.speedShown; color: "#ffffff"
                font.family: root.uiFont; font.pixelSize: 52
            }
            Text { id: speedUnitText; x: 643 - width / 2; y: 382; text: root.speedUnit; color: "#ffffff"; font.family: root.uiFont; font.pixelSize: 22 }

            // =======================================================================
            //  PAGE 1 LEFT: TEMP bars (IAT, coolant) and live lambda
            // =======================================================================
            Text {
                x: 66; y: 66
                text: root.page === 0 ? "TEMP" : "SENSORS"
                color: "#ffffff"; font.family: root.uiFont; font.pixelSize: 17
            }

            Repeater {
                model: [ { kind: "iat", y: 115 }, { kind: "coolant", y: 170 }, { kind: "lambda", y: 225 } ]
                Item {
                    id: bar
                    x: 92; y: modelData.y; width: 142; height: 24
                    readonly property bool iat: modelData.kind === "iat"
                    readonly property bool lam: modelData.kind === "lambda"
                    visible: root.page === 0 && (iat ? root.showOilTemp : lam ? root.showAfr : true)
                    // lambda runs on a fixed 0.80 .. 1.20 scale; its limits only set the warning
                    readonly property real val:  lam ? root.afr / 14.7 : iat ? root.oiltemp     : root.watertemp
                    readonly property real low:  lam ? 0.80            : iat ? root.oilTempLow  : root.coolantLow
                    readonly property real high: lam ? 1.20            : iat ? root.oilTempHigh : root.coolantHigh
                    readonly property real frac: Math.max(0, Math.min(1, (val - low) / (lam ? 0.40 : Math.max(1, high - low))))
                    readonly property bool warn: lam ? root.engineRunning && (val < root.afrLow || val > root.afrHigh) : val >= high

                    Text {
                        readonly property bool sym: bar.lam && root.afrSource === 1
                        visible: (bar.iat && !root.isOil) || bar.lam
                        anchors.right: parent.left; anchors.rightMargin: sym ? 11 : 8; anchors.verticalCenter: parent.verticalCenter
                        text: bar.iat ? "IAT" : sym ? "\u03BB" : "AFR"
                        color: "#ffffff"; font.family: sym ? root.arrowFont : root.uiFont; font.pixelSize: sym ? 22 : 14
                    }
                    Image {
                        visible: !bar.lam && (!bar.iat || root.isOil)
                        source: bar.iat ? "assets/ddu_oil.png" : "assets/ddu_thermo.png"
                        anchors.right: parent.left; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                    }

                    Repeater {   // soft glow above and below the rails
                        model: 2
                        Rectangle {
                            x: -4; width: bar.width + 8; height: 8
                            y: index === 0 ? -6 : bar.height - 2
                            opacity: 0.5
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#00104060" }
                                GradientStop { position: 0.5; color: bar.warn ? "#90801020" : root.tint("#90106a94") }
                                GradientStop { position: 1.0; color: "#00104060" }
                            }
                        }
                    }
                    Rectangle { x: -2; y: -2; width: parent.width + 4; height: 1; color: bar.warn ? "#ff7a7a" : root.tint("#7fd0ee") }
                    Rectangle { x: -2; y: parent.height + 1; width: parent.width + 4; height: 1; color: bar.warn ? "#ff7a7a" : root.tint("#7fd0ee") }
                    Repeater {
                        model: 28
                        Rectangle {
                            x: index * 5.2; y: 1; width: 2; height: 22
                            color: index / 27 <= bar.frac ? (bar.warn ? "#ff3038" : root.tint("#1e90e6")) : root.tint("#0a2f4a")
                        }
                    }
                    Rectangle { x: parent.width * bar.frac - 4; y: -7; width: 8; height: 38; radius: 3; color: bar.warn ? "#ff3038" : root.tint("#22b4ee"); opacity: 0.4 }
                    Rectangle { x: parent.width * bar.frac - 2; y: -6; width: 4; height: 36; color: bar.warn ? "#ffd0d0" : root.tint("#a8ecff") }
                    Text { x: -1; y: 29; text: bar.lam ? root.peakAfrText(0.80 * 14.7) : "C"; color: "#d5dde4"; font.family: root.uiFont; font.pixelSize: 9 }
                    Text { anchors.right: parent.right; y: 29; text: bar.lam ? root.peakAfrText(1.20 * 14.7) : "H"; color: "#d5dde4"; font.family: root.uiFont; font.pixelSize: 9 }
                    Text {   // live reading
                        visible: bar.lam
                        anchors.horizontalCenter: parent.horizontalCenter; y: 29
                        text: root.peakAfrText(root.afr); color: bar.warn ? "#ff5a5a" : "#ffffff"
                        font.family: root.uiFont; font.pixelSize: 16
                    }
                }
            }

            // =======================================================================
            //  PAGE 1 RIGHT: PEAKS, in the DDU 10 lap-times panel
            // =======================================================================
            Text {
                anchors.right: parent.right; anchors.rightMargin: 58; y: 66
                text: root.page === 0 ? "PEAKS" : "TRIP"
                color: "#ffffff"; font.family: root.uiFont; font.pixelSize: 17
            }

            Item {
                anchors.fill: parent
                visible: root.page === 0
                Text { x: 636; width: 46; y: 99; horizontalAlignment: Text.AlignRight; text: "LOW";  color: root.tint("#4cc4ee"); font.family: root.uiFont; font.pixelSize: 10 }
                Text { x: 690; width: 58; y: 99; horizontalAlignment: Text.AlignRight; text: "HIGH"; color: root.tint("#4cc4ee"); font.family: root.uiFont; font.pixelSize: 10 }
                Repeater {
                    model: 4     // fixed rows; only the texts rebind as values move
                    Item {
                        readonly property var r: index === 0 ? ({ label: "RPM",   cy: 133,
                          lo: root.peakRpmMin < 1e8 ? String(Math.round(root.peakRpmMin)) : "--",
                          hi: root.peakRpm > 0 ? String(Math.round(root.peakRpm)) : "--", warn: false })
                            : index === 1 ? ({ label: "SPEED", cy: 172,
                          lo: root.peakSpeedMin < 1e8 ? root.peakSpeedText(root.peakSpeedMin) : "--",
                          hi: root.peakSpeed > 0 ? root.peakSpeedText(root.peakSpeed) : "--", warn: false })
                            : index === 2 ? ({ label: root.isOil ? "OIL" : "IAT",   cy: 211,
                          lo: root.peakOilTempMin < 1e8 ? root.fmtDeg(root.peakOilTempMin, root.oilTempUnits) : "--",
                          hi: root.peakOilTemp > -1e8 ? root.fmtDeg(root.peakOilTemp, root.oilTempUnits) : "--",
                          warn: root.peakOilTemp >= root.oilTempHigh })
                            : ({ label: root.afrSource === 1 ? "LAMBDA" : "AFR", cy: 251,
                          lo: root.peakAfrMin < 1e8 ? root.peakAfrText(root.peakAfrMin) : "--",
                          hi: root.peakAfrMax > -1e8 ? root.peakAfrText(root.peakAfrMax) : "--", warn: false })
                        y: r.cy
                        Text { x: 588; anchors.verticalCenter: parent.top; text: r.label; color: "#ffffff"; font.family: root.uiFont; font.pixelSize: 13 }
                        Text { x: 632; width: 50; anchors.verticalCenter: parent.top; horizontalAlignment: Text.AlignRight; text: r.lo; color: root.tint("#4cc4ee"); font.family: root.uiFont; font.pixelSize: 14 }
                        Text { x: 688; width: 60; anchors.verticalCenter: parent.top; horizontalAlignment: Text.AlignRight; text: r.hi; color: r.warn ? "#ff5a5a" : "#ffffff"; font.family: root.uiFont; font.pixelSize: 20 }
                    }
                }
            }

            // =======================================================================
            //  PAGE 2: live sensor figures, odometer, trip and tyres (Left / Right to switch)
            // =======================================================================
            Item {
                anchors.fill: parent
                visible: root.page === 1
                Repeater {
                    model: 5     // fixed rows; only the texts rebind as values move
                    Item {
                        readonly property var r: index === 0 ? ({ label: root.tempName, show: root.showOilTemp, val: root.fmtTemp(root.oiltemp, root.oilTempUnits),    warn: root.oiltemp >= root.oilTempHigh })
                            : index === 1 ? ({ label: "COOLANT", show: true,             val: root.fmtTemp(root.watertemp, root.tempunits),     warn: root.watertemp >= root.coolantHigh })
                            : index === 2 ? ({ label: root.afrSource === 1 ? "LAMBDA" : "AFR", show: root.showAfr, val: root.peakAfrText(root.afr),
                          warn: root.engineRunning && (root.afr / 14.7 < root.afrLow || root.afr / 14.7 > root.afrHigh) })
                            : index === 3 ? ({ label: "BATTERY", show: true, val: root.batteryShown > 0 ? root.batteryShown.toFixed(1) + "V" : "--",
                          warn: root.batteryShown > 0 && (root.batteryShown < root.batteryLow || root.batteryShown > root.batteryHigh) })
                            : ({ label: "OIL PRESS", show: root.showOilPress, val: root.fmtPress(root.oilPressShown, root.oilPressUnits),
                                 warn: (root.engineRunning && root.oilpress < root.oilPressLow) || root.oilpress > root.oilPressHigh })
                        y: root.showOilPress ? 114 + index * 34 : 125 + index * 40
                        visible: r.show
                        Text { x: 66; anchors.verticalCenter: parent.top; text: r.label; color: "#ffffff"; font.family: root.uiFont; font.pixelSize: 13 }
                        Text { x: 146; width: 84; anchors.verticalCenter: parent.top; horizontalAlignment: Text.AlignRight; text: r.val; color: r.warn ? "#ff5a5a" : "#ffffff"; font.family: root.uiFont; font.pixelSize: 19 }
                        Text {   // oil pressure keeps its session low / high here
                            visible: index === 4; x: 66; y: 9
                            text: "LOW " + (root.peakOilPressMin < 1e8 ? root.fmtPressNum(root.peakOilPressMin, root.oilPressUnits) : "--")
                                  + "   HIGH " + (root.peakOilPressMax > -1e8 ? root.fmtPressNum(root.peakOilPressMax, root.oilPressUnits) : "--")
                            color: root.tint("#4cc4ee"); font.family: root.uiFont; font.pixelSize: 10
                        }
                    }
                }
                Text { x: 588; y: 133 - height / 2; text: "ODO"; color: "#ffffff"; font.family: root.uiFont; font.pixelSize: 13 }
                Text { x: 628; width: 120; y: 133 - height / 2; horizontalAlignment: Text.AlignRight; text: Math.floor(root.odometer * root.distFactor) + root.distUnit; color: "#ffffff"; font.family: root.uiFont; font.pixelSize: 17 }
                Text { x: 588; y: 172 - height / 2; text: "TRIP"; color: "#ffffff"; font.family: root.uiFont; font.pixelSize: 13 }
                Text { x: 628; width: 120; y: 172 - height / 2; horizontalAlignment: Text.AlignRight; text: (Math.floor(root.tripmeter * root.distFactor * 10) / 10).toFixed(1) + root.distUnit; color: root.tint("#4cc4ee"); font.family: root.uiFont; font.pixelSize: 17 }

                // Tyres FL FR / RL RR: blue cold, green in window, orange hot, grey not heard,
                // flashing red alarm; yellow edge and BATT = sensor battery low (CAN receiver)
                Repeater {
                    model: root.showTires ? 4 : 0
                    Item {
                        x: 588 + (index % 2) * 84; y: 196 + (index >= 2 ? 41 : 0); width: 76; height: 36
                        readonly property bool alarm: root.tpmsLive && root.tireArr("alarms", index, 0) > 0
                        readonly property bool known: root.tpmsLive && root.tireArr("pressures", index, -1) >= 0
                        readonly property bool stale: root.tireArr("statuses", index, 0) === 3
                        readonly property bool lowBatt: root.tpmsLive && root.tp.source === "can" && root.tireArr("lowBatteries", index, false) === true
                        readonly property int  band:  known ? root.tireTempBand(index) : 0
                        Rectangle {
                            x: 0; y: 4; width: 8; height: 28; radius: 2
                            color: parent.alarm ? "#ff3344" : (!parent.known || parent.stale) ? "#4a5a6c"
                                 : parent.band < 0 ? root.tireColCold : parent.band > 0 ? root.tireColHot : root.tireColOk
                            border.color: "#ffcc00"; border.width: parent.lowBatt ? 1.5 : 0
                            opacity: parent.alarm && !root.blinkOn ? 0.35 : (root.tireArr("statuses", index, 0) === 1 ? 0.55 : 1)
                        }
                        Text { x: 14; y: 0;  text: root.tirePressText(index); color: parent.alarm ? "#ff5a5a" : parent.known && !parent.stale ? "#ffffff" : "#5f7389"; font.family: root.uiFont; font.pixelSize: 17 }
                        Text { x: 14; y: 21; text: root.tireTempText(index);  color: root.tint("#4cc4ee"); font.family: root.uiFont; font.pixelSize: 11 }
                        Text { x: 48; y: 22; visible: parent.lowBatt; text: "BATT"; color: "#ffcc00"; font.family: root.uiFont; font.pixelSize: 9 }
                    }
                }
            }

            // =======================================================================
            //  STARTUP LOGO, then the telltales in front of it for their bulb check
            // =======================================================================
            Rectangle {
                x: 40; y: 62; width: 720; height: 418; color: "#000000"
                visible: root.booting
                Image { source: "assets/ddu_splash.png"; anchors.horizontalCenter: parent.horizontalCenter; y: 136 }
            }

            Row {   // telltales: dark until lit, like the DDU 10 bezel
                anchors.horizontalCenter: parent.horizontalCenter; y: 448
                spacing: 10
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
                        { src: "tc_warning",           bit: 0x10000 | 0x10000000 },   // active or switched off
                        { src: "mil_warning",          bit: 0x40000 },
                        { src: "airbag_warning",       bit: 0x8000 },
                        { src: "door_open",            bit: 0x4000 }
                    ]
                    Image {
                        source: "assets/" + modelData.src + ".png"
                        height: 22
                        width: Math.min(32, implicitHeight > 0 ? 22 * implicitWidth / implicitHeight : 28)
                        fillMode: Image.PreserveAspectFit; smooth: true
                        opacity: (root.booting || (root.inputs & modelData.bit) !== 0) ? 1 : 0
                    }
                }
            }

            Rectangle {   // alarm box
                x: 307; y: 397; width: 186; height: 38; radius: 3
                visible: root.alarmActive
                color: root.blinkOn ? "#d8101c" : "#5a060c"
                border.color: "#ffffff"; border.width: 1.5
                Text {
                    anchors.centerIn: parent
                    text: root.alarmActive ? root.alarms[root.alarmSlot % root.alarms.length] : ""
                    color: "#ffffff"; font.family: root.uiFont; font.pixelSize: 18
                }
            }

            // ---- turn-signal arrows (top corners), blinking with the flasher relay ----
            Image {   // left indicator (inputsdata 0x40)
                source: "assets/left_indicator.png"
                x: 48; y: 32; height: 30; fillMode: Image.PreserveAspectFit; smooth: true
                visible: root.tLeftActive
            }
            Image {   // right indicator (inputsdata 0x80)
                source: "assets/right_indicator.png"
                anchors.right: parent.right; anchors.rightMargin: 48
                y: 32; height: 30; fillMode: Image.PreserveAspectFit; smooth: true
                visible: root.tRightActive
            }
        }   // end dashShift
        // ---- NIGHTLIGHT dimmer: inside dashView so it shows in the preview; brightness %
        Rectangle {
            anchors.fill: parent
            color: "#000000"
            opacity: (100 - root.nightlight) / 100 * 0.8
            visible: root.nightlight < 100
        }
    }   // ---- end dashView (live-preview source)

    // =======================================================================
    //  FILEIO & CONFIG PERSISTENCE
    // =======================================================================
    FileIO { id: cfg; source: root.cfgPath }
    property string cfgPath: "/opt/Garw_IC7/screen_configs/DDUDash.txt"
    property var cfgCandidates: [
        "/opt/Garw_IC7/screen_configs/DDUDash.txt",
        "/opt/IC7/screen_configs/DDUDash.txt",
        "/home/root/DDUDash.txt"
    ]

    function rline(i) {
        cfg.openforreading();
        var s = cfg.readopenfile(i);
        cfg.close();
        return s;
    }
    // Settings live in screen_configs/DDUDash.txt. On first run they are imported from
    // the dash.cfg this dash used before, which is only read and never changed.
    readonly property var oldCfgCandidates: [
        "/opt/Garw_IC7/dash.cfg",
        "/opt/IC7/dash.cfg",
        "/home/root/dash.cfg"
    ]
    function cfgExists(path) {
        root.cfgPath = path;
        var s = rline(0);
        return s !== "" && s !== undefined && s !== null;
    }
    function setupConfig() {
        var i, other = "", done = false;
        for (i = 0; i < root.cfgCandidates.length; i++) {
            if (!cfgExists(root.cfgCandidates[i])) continue;
            if (cfgHasKey("tempInput")) { loadConfig(); clampConfig(); return; }
            if (other === "") other = root.cfgCandidates[i];     // written by dustinsterk/DDUDash
        }
        for (i = 0; i < root.oldCfgCandidates.length && !done; i++)
            if (cfgExists(root.oldCfgCandidates[i])) { importOldConfig(); done = true; }
        if (!done && other !== "") {
            root.cfgPath = other; loadConfig();
            root.tempInput = 1; root.altTempHigh = 75; root.altTempLow = 10;   // that dash means oil temp
        }
        clampConfig();
        for (i = 0; i < root.cfgCandidates.length; i++) {
            root.cfgPath = root.cfgCandidates[i];
            saveConfig();
            if (cfgHasKey("tempInput")) return;
        }
    }
    function cfgHasKey(k) {
        for (var i = 0; i < 80; i++) {
            var s = rline(i);
            if (s === "" || s === undefined || s === null) return false;
            if (String(s).indexOf(k + "=") === 0) return true;
        }
        return false;
    }
    function clampConfig() {
        root.rpmmax     = Math.max(6000, Math.min(12000, Math.round(root.rpmmax / 1000) * 1000));
        root.rpmredline = Math.max(2000, Math.min(12000, root.rpmredline));
    }
    // Config is stored as key=value lines (hand-editable, order-independent). An
    // older positional DDUDash.txt is detected (no "=") and read once, then rewritten
    // in the new format on the next save, so existing files migrate.
    function loadConfig() {
        function pI(s, def) { return (s !== "" && s !== undefined && s !== null) ? parseInt(s)   : def; }
        function pF(s, def) { return (s !== "" && s !== undefined && s !== null) ? parseFloat(s) : def; }
        var map = {}, any = false, sawEq = false, i, s, eq;
        for (i = 0; i < 80; i++) {
            s = rline(i);
            if (s === "" || s === undefined || s === null) break;
            any = true;
            eq = String(s).indexOf("=");
            if (eq > 0) { sawEq = true; map[String(s).slice(0, eq).trim()] = String(s).slice(eq + 1).trim(); }
        }
        if (!any) return false;
        if (sawEq) {
            function gI(k, def) { return (k in map) ? pI(map[k], def) : def; }
            function gF(k, def) { return (k in map) ? pF(map[k], def) : def; }
            function gB(k, def) { return (k in map) ? (pI(map[k], def ? 1 : 0) !== 0) : def; }
            root.red            = gI("red",            root.red);
            root.green          = gI("green",          root.green);
            root.blue           = gI("blue",           root.blue);
            root.rpmredline     = gI("rpmredline",     root.rpmredline);
            root.rpmmax         = gI("rpmmax",         root.rpmmax);
            root.rpmDamp        = gI("rpmDamp",        root.rpmDamp);
            root.speedunits     = gI("speedunits",     root.speedunits);
            root.distunits      = gI("distunits",      root.distunits);
            root.coolantHigh    = gF("coolantHigh",    root.coolantHigh);
            root.coolantLow     = gF("coolantLow",     root.coolantLow);
            root.tempunits      = gI("tempunits",      root.tempunits);
            root.fuelHigh       = gI("fuelHigh",       root.fuelHigh);
            root.fuelLow        = gI("fuelLow",        root.fuelLow);
            root.fuelDamp       = gI("fuelDamp",       root.fuelDamp);
            root.oilTempHigh    = gF("oilTempHigh",    root.oilTempHigh);
            root.oilTempLow     = gF("oilTempLow",     root.oilTempLow);
            root.oilTempUnits   = gI("oilTempUnits",   root.oilTempUnits);
            root.oilPressHigh   = gF("oilPressHigh",   root.oilPressHigh);
            root.oilPressLow    = gF("oilPressLow",    root.oilPressLow);
            root.oilPressUnits  = gI("oilPressUnits",  root.oilPressUnits);
            root.batteryHigh    = gF("batteryHigh",    root.batteryHigh);
            root.batteryLow     = gF("batteryLow",     root.batteryLow);
            root.batteryOffset  = clampOffset(gF("batteryOffset", root.batteryOffset));
            root.tempInput      = gI("tempInput",      root.tempInput) === 1 ? 1 : 0;
            root.altTempHigh    = gF("altTempHigh",    root.altTempHigh);
            root.altTempLow     = gF("altTempLow",     root.altTempLow);
            root.afrHigh        = gF("afrHigh",        root.afrHigh);
            root.afrLow         = gF("afrLow",         root.afrLow);
            root.nightlight     = gI("nightlight",     root.nightlight);
            root.afrSource      = gI("afrSource",      root.afrSource);
            root.placementSwap     = gB("placementSwap",     root.placementSwap);
            root.hideTachNums      = gB("hideTachNums",      root.hideTachNums);
            root.hideShiftLights   = gB("hideShiftLights",   root.hideShiftLights);
            root.showPeakGauge     = gB("showPeakGauge",     root.showPeakGauge);
            root.peakGaugePosition = gI("peakGaugePosition", root.peakGaugePosition);
            root.peakShowRpm       = gB("peakShowRpm",       root.peakShowRpm);
            root.peakShowSpeed     = gB("peakShowSpeed",     root.peakShowSpeed);
            root.peakShowAfr       = gB("peakShowAfr",       root.peakShowAfr);
            root.peakShowOilTemp   = gB("peakShowOilTemp",   root.peakShowOilTemp);
            root.peakShowOilPress  = gB("peakShowOilPress",  root.peakShowOilPress);
            root.peakShowCoolant   = gB("peakShowCoolant",   root.peakShowCoolant);
            root.vShift         = gI("vShift",         root.vShift);
            root.tireShow       = Math.max(0, Math.min(2, gI("tireShow",       root.tireShow)));
            root.tirePressUnits = gI("tirePressUnits", root.tirePressUnits) === 1 ? 1 : 0;
            root.tireTempUnits  = gI("tireTempUnits",  root.tireTempUnits)  === 1 ? 1 : 0;
            root.tireTempCold   = Math.max(0,  Math.min(80,  gI("tireTempCold", root.tireTempCold)));
            root.tireTempHot    = Math.max(root.tireTempCold + 5, Math.min(150, gI("tireTempHot", root.tireTempHot)));
            return true;
        }
        // ---- migration: no "=" seen -> read the old positional schema once ----
        root.red          = pI(rline(0),   root.red);
        root.green        = pI(rline(1),   root.green);
        root.blue         = pI(rline(2),   root.blue);
        root.rpmredline   = pI(rline(3),   root.rpmredline);
        root.rpmmax       = pI(rline(4),   root.rpmmax);
        root.rpmDamp      = pI(rline(5),   root.rpmDamp);
        root.speedunits   = pI(rline(6),   root.speedunits);
        root.distunits    = pI(rline(7),   root.distunits);
        root.coolantHigh  = pF(rline(8),   root.coolantHigh);
        root.coolantLow   = pF(rline(9),   root.coolantLow);
        root.tempunits    = pI(rline(10),  root.tempunits);
        root.fuelHigh     = pI(rline(11),  root.fuelHigh);
        root.fuelLow      = pI(rline(12),  root.fuelLow);
        root.fuelDamp     = pI(rline(13),  root.fuelDamp);
        root.oilTempHigh  = pF(rline(14),  root.oilTempHigh);
        root.oilTempLow   = pF(rline(15),  root.oilTempLow);
        root.oilTempUnits = pI(rline(16),  root.oilTempUnits);
        root.oilPressHigh = pF(rline(17),  root.oilPressHigh);
        root.oilPressLow  = pF(rline(18),  root.oilPressLow);
        root.oilPressUnits= pI(rline(19),  root.oilPressUnits);
        root.batteryHigh  = pF(rline(20),  root.batteryHigh);
        root.batteryLow   = pF(rline(21),  root.batteryLow);
        root.afrHigh      = pF(rline(22),  root.afrHigh);
        root.afrLow       = pF(rline(23),  root.afrLow);
        root.nightlight   = pI(rline(24),  root.nightlight);
        root.afrSource    = pI(rline(25),  root.afrSource);
        root.placementSwap    = pI(rline(26), root.placementSwap ? 1 : 0) !== 0;
        root.hideTachNums     = pI(rline(27), root.hideTachNums ? 1 : 0) !== 0;
        root.hideShiftLights  = pI(rline(28), root.hideShiftLights ? 1 : 0) !== 0;
        root.showPeakGauge    = pI(rline(29), root.showPeakGauge ? 1 : 0) !== 0;
        root.peakGaugePosition= pI(rline(30), root.peakGaugePosition);
        root.peakShowRpm      = pI(rline(31), root.peakShowRpm      ? 1 : 0) !== 0;
        root.peakShowSpeed    = pI(rline(32), root.peakShowSpeed    ? 1 : 0) !== 0;
        root.peakShowAfr      = pI(rline(33), root.peakShowAfr      ? 1 : 0) !== 0;
        root.peakShowOilTemp  = pI(rline(34), root.peakShowOilTemp  ? 1 : 0) !== 0;
        root.peakShowOilPress = pI(rline(35), root.peakShowOilPress ? 1 : 0) !== 0;
        root.peakShowCoolant  = pI(rline(36), root.peakShowCoolant  ? 1 : 0) !== 0;
        root.vShift           = pI(rline(37), root.vShift);
        return true;
    }
    // Positional dash.cfg. RED / GREEN / BLUE, FUEL HIGH and NIGHTLIGHT are left out: they
    // had no effect in that version, so importing them would change how the dash looks now.
    function importOldConfig() {
        function pI(s, def) { return (s !== "" && s !== undefined && s !== null) ? parseInt(s)   : def; }
        function pF(s, def) { return (s !== "" && s !== undefined && s !== null) ? parseFloat(s) : def; }
        root.rpmredline   = pI(rline(3),   root.rpmredline);
        root.rpmmax       = pI(rline(4),   root.rpmmax);
        root.rpmDamp      = pI(rline(5),   root.rpmDamp);
        root.speedunits   = pI(rline(6),   root.speedunits);
        root.distunits    = pI(rline(7),   root.distunits);
        root.coolantHigh  = pF(rline(8),   root.coolantHigh);
        root.coolantLow   = pF(rline(9),   root.coolantLow);
        root.tempunits    = pI(rline(10),  root.tempunits);
        root.fuelLow      = pI(rline(12),  root.fuelLow);
        root.fuelDamp     = pI(rline(13),  root.fuelDamp);
        root.oilTempHigh  = pF(rline(14),  root.oilTempHigh);
        root.oilTempLow   = pF(rline(15),  root.oilTempLow);
        root.oilTempUnits = pI(rline(16),  root.oilTempUnits);
        root.oilPressHigh = pF(rline(17),  root.oilPressHigh);
        root.oilPressLow  = pF(rline(18),  root.oilPressLow);
        root.oilPressUnits= pI(rline(19),  root.oilPressUnits);
        root.batteryHigh  = pF(rline(20),  root.batteryHigh);
        root.batteryLow   = pF(rline(21),  root.batteryLow);
        root.afrHigh      = pF(rline(22),  root.afrHigh);
        root.afrLow       = pF(rline(23),  root.afrLow);
        root.afrSource    = pI(rline(25),  root.afrSource);
        root.placementSwap= pI(rline(26),  root.placementSwap ? 1 : 0) !== 0;
        root.hideTachNums = pI(rline(27),  root.hideTachNums ? 1 : 0) !== 0;
        root.hideShiftLights = pI(rline(28), root.hideShiftLights ? 1 : 0) !== 0;
        root.showPeakGauge   = pI(rline(29), root.showPeakGauge ? 1 : 0) !== 0;
        root.peakGaugePosition = pI(rline(30), root.peakGaugePosition);
        root.peakShowRpm      = pI(rline(31), root.peakShowRpm      ? 1 : 0) !== 0;
        root.peakShowSpeed    = pI(rline(32), root.peakShowSpeed    ? 1 : 0) !== 0;
        root.peakShowAfr      = pI(rline(33), root.peakShowAfr      ? 1 : 0) !== 0;
        root.peakShowOilTemp  = pI(rline(34), root.peakShowOilTemp  ? 1 : 0) !== 0;
        root.peakShowOilPress = pI(rline(35), root.peakShowOilPress ? 1 : 0) !== 0;
        root.peakShowCoolant  = pI(rline(36), root.peakShowCoolant  ? 1 : 0) !== 0;
        // lines 37+ are missing from older files, which then keep the defaults
        root.tempInput     = pI(rline(37), root.tempInput) === 1 ? 1 : 0;
        root.batteryOffset = clampOffset(pF(rline(38), root.batteryOffset));
        root.altTempHigh   = pF(rline(39), root.altTempHigh);
        root.altTempLow    = pF(rline(40), root.altTempLow);
        if (root.rpmmax < 9000) root.rpmmax = 9000;            // as that version did at start-up
        if (root.rpmredline < 8000) root.rpmredline = 8750;
    }
    function clampOffset(v) { return isNaN(v) ? 0 : Math.round(Math.max(-2, Math.min(2, v)) * 10) / 10; }
    function saveConfig() {
        try {
            var out =
                "red="              + root.red                    + "\n" +
                "green="            + root.green                  + "\n" +
                "blue="             + root.blue                   + "\n" +
                "rpmredline="       + root.rpmredline             + "\n" +
                "rpmmax="           + root.rpmmax                 + "\n" +
                "rpmDamp="          + root.rpmDamp                + "\n" +
                "speedunits="       + root.speedunits             + "\n" +
                "distunits="        + root.distunits              + "\n" +
                "coolantHigh="      + root.coolantHigh.toFixed(1) + "\n" +
                "coolantLow="       + root.coolantLow.toFixed(1)  + "\n" +
                "tempunits="        + root.tempunits              + "\n" +
                "fuelHigh="         + root.fuelHigh               + "\n" +
                "fuelLow="          + root.fuelLow                + "\n" +
                "fuelDamp="         + root.fuelDamp               + "\n" +
                "oilTempHigh="      + root.oilTempHigh.toFixed(1) + "\n" +
                "oilTempLow="       + root.oilTempLow.toFixed(1)  + "\n" +
                "oilTempUnits="     + root.oilTempUnits           + "\n" +
                "oilPressHigh="     + root.oilPressHigh.toFixed(1)+ "\n" +
                "oilPressLow="      + root.oilPressLow.toFixed(1) + "\n" +
                "oilPressUnits="    + root.oilPressUnits          + "\n" +
                "batteryHigh="      + root.batteryHigh.toFixed(1) + "\n" +
                "batteryLow="       + root.batteryLow.toFixed(1)  + "\n" +
                "batteryOffset="    + root.batteryOffset.toFixed(1) + "\n" +
                "tempInput="        + root.tempInput              + "\n" +
                "altTempHigh="      + root.altTempHigh.toFixed(1) + "\n" +
                "altTempLow="       + root.altTempLow.toFixed(1)  + "\n" +
                "afrHigh="          + root.afrHigh.toFixed(2)     + "\n" +
                "afrLow="           + root.afrLow.toFixed(2)      + "\n" +
                "nightlight="       + root.nightlight             + "\n" +
                "afrSource="        + root.afrSource              + "\n" +
                "placementSwap="    + (root.placementSwap ? 1 : 0)    + "\n" +
                "hideTachNums="     + (root.hideTachNums ? 1 : 0)     + "\n" +
                "hideShiftLights="  + (root.hideShiftLights ? 1 : 0)  + "\n" +
                "showPeakGauge="    + (root.showPeakGauge ? 1 : 0)    + "\n" +
                "peakGaugePosition="+ root.peakGaugePosition          + "\n" +
                "peakShowRpm="      + (root.peakShowRpm ? 1 : 0)      + "\n" +
                "peakShowSpeed="    + (root.peakShowSpeed ? 1 : 0)    + "\n" +
                "peakShowAfr="      + (root.peakShowAfr ? 1 : 0)      + "\n" +
                "peakShowOilTemp="  + (root.peakShowOilTemp ? 1 : 0)  + "\n" +
                "peakShowOilPress=" + (root.peakShowOilPress ? 1 : 0) + "\n" +
                "peakShowCoolant="  + (root.peakShowCoolant ? 1 : 0)  + "\n" +
                "vShift="           + root.vShift                 + "\n" +
                "tireShow="         + root.tireShow               + "\n" +
                "tirePressUnits="   + root.tirePressUnits         + "\n" +
                "tireTempUnits="    + root.tireTempUnits          + "\n" +
                "tireTempCold="     + root.tireTempCold           + "\n" +
                "tireTempHot="      + root.tireTempHot            + "\n";
            cfg.open();
            cfg.writetoopenfile(out);
            cfg.close();
        } catch (e) { console.log("DDUDash: could not write config (" + e + ")"); }
    }

    Component.onCompleted: {
        if (root.d) { try { root.d.DISABLE_WARNING_OVERLAY = "YES_WARNINGS_HANDLED_LOCALLY"; } catch (e) {} }
        setupConfig();
        fuelDisplay = fuel;
        fuelFiltered = fuel;   // seed the trimmed-mean filter
        oilPressShown = oilpress;
        bootTimer.start();
        ready = true;
    }

    // =======================================================================
    //  D-PAD INPUT & SETTINGS MENU SYSTEM (250 RPM integer steps)
    // =======================================================================
    function udp()    { return (root.d && root.d.udp_packetdata !== undefined) ? root.d.udp_packetdata : 0; }
    function dUp()    { return ((root.inputs & 0x20) !== 0)       || ((udp() & 0x01) !== 0); }
    function dDown()  { return ((root.inputs & 0x2000) !== 0)     || ((udp() & 0x02) !== 0); }
    function dLeft()  { return ((root.inputs & 0x20000000) !== 0) || ((udp() & 0x04) !== 0); }
    function dRight() { return ((root.inputs & 0x40000000) !== 0) || ((udp() & 0x08) !== 0); }

    property bool menuOpen: false
    property int  sel: 0
    property int  settingsRev: 0
    property real pulse: 0
    property bool pUp: false
    property bool pDown: false
    property bool pLeft: false
    property bool pRight: false
    property int  upHold: 0
    property real downHold: 0     // ms when Down was pressed, -1 once acted on
    property bool upArmed: false
    property bool downArmed: false

    readonly property var menuRows: [
        { k: "red",           label: "RED" },
        { k: "green",         label: "GREEN" },
        { k: "blue",          label: "BLUE" },
        { k: "rpmredline",    label: "SHIFT RPM" },
        { k: "rpmmax",        label: "RPM LIMIT" },
        { k: "rpmDamp",       label: "RPM DAMPING" },
        { k: "speedunits",    label: "SPEED UNITS" },
        { k: "distunits",     label: "DIST UNITS" },
        { k: "coolantHigh",   label: "COOLANT HIGH" },
        { k: "coolantLow",    label: "COOLANT LOW" },
        { k: "tempunits",     label: "COOLANT UNITS" },
        { k: "fuelHigh",      label: "FUEL HIGH" },
        { k: "fuelLow",       label: "FUEL LOW" },
        { k: "fuelDamp",      label: "FUEL DAMP" },
        { k: "tempInput",     label: "TEMP INPUT" },
        { k: "oilTempHigh",   label: "HIGH" },
        { k: "oilTempLow",    label: "LOW" },
        { k: "oilTempUnits",  label: "UNITS" },
        { k: "oilPressHigh",  label: "OIL PRESS HIGH" },
        { k: "oilPressLow",   label: "OIL PRESS LOW" },
        { k: "oilPressUnits", label: "OIL PRESS UNITS" },
        { k: "batteryHigh",   label: "BATTERY HIGH" },
        { k: "batteryLow",    label: "BATTERY LOW" },
        { k: "batteryOffset", label: "BATTERY OFFSET" },
        { k: "afrHigh",       label: "AFR HIGH" },
        { k: "afrLow",        label: "AFR LOW" },
        { k: "afrSource",     label: "AFR DISPLAY" },
        { k: "tireShow",      label: "TYRES" },
        { k: "tirePressUnits",label: "TYRE PRESS UNITS" },
        { k: "tireTempUnits", label: "TYRE TEMP UNITS" },
        { k: "tireTempCold",  label: "TYRE TEMP COLD" },
        { k: "tireTempHot",   label: "TYRE TEMP HOT" },
        { k: "nightlight",    label: "NIGHTLIGHT" },
        { k: "vshift",        label: "V-SHIFT" },
        { k: "exit",          label: "EXIT & SAVE" }
    ]

    // limits are stored in C / PSI and shown in the unit selected for that gauge
    function limTemp(c, u)  { return u === 1 ? Math.round(c * 9/5 + 32) + " F" : Math.round(c) + " C"; }
    function limPress(psi)  { return root.oilPressUnits === 1 ? (psi / 14.5038).toFixed(2) + " BAR" : Math.round(psi) + " PSI"; }

    function getVal(k) {
        if (k === "red")           return String(root.red);
        if (k === "green")         return String(root.green);
        if (k === "blue")          return String(root.blue);
        if (k === "rpmredline")    return String(Math.round(root.rpmredline));
        if (k === "rpmmax")        return String(Math.round(root.rpmmax));
        if (k === "rpmDamp")       return String(root.rpmDamp);
        if (k === "speedunits")    return root.speedunits === 0 ? "KM/H" : "MPH";
        if (k === "distunits")     return root.distunits === 0 ? "KM" : (root.distunits === 1 ? "MILES" : "AUTO");
        if (k === "coolantHigh")   return root.limTemp(root.coolantHigh, root.tempunits);
        if (k === "coolantLow")    return root.limTemp(root.coolantLow,  root.tempunits);
        if (k === "tempunits")     return root.tempunits === 0 ? "CELSIUS" : "FAHRENHEIT";
        if (k === "fuelHigh")      return String(root.fuelHigh) + " %";
        if (k === "fuelLow")       return String(root.fuelLow) + " %";
        if (k === "fuelDamp")      return String(root.fuelDamp);
        if (k === "tempInput")     return root.tempName;
        if (k === "oilTempHigh")   return root.limTemp(root.oilTempHigh, root.oilTempUnits);
        if (k === "oilTempLow")    return root.limTemp(root.oilTempLow,  root.oilTempUnits);
        if (k === "oilTempUnits")  return root.oilTempUnits === 0 ? "CELSIUS" : root.oilTempUnits === 1 ? "FAHRENHEIT" : "OFF";
        if (k === "oilPressHigh")  return root.limPress(root.oilPressHigh);
        if (k === "oilPressLow")   return root.limPress(root.oilPressLow);
        if (k === "oilPressUnits") return root.oilPressUnits === 0 ? "PSI" : root.oilPressUnits === 1 ? "BAR" : "OFF";
        if (k === "batteryHigh")   return root.batteryHigh.toFixed(1) + " V";
        if (k === "batteryLow")    return root.batteryLow.toFixed(1) + " V";
        // offset row also shows the resulting voltage, to set it against a meter
        if (k === "batteryOffset") return (root.batteryOffset > 0 ? "+" : "") + root.batteryOffset.toFixed(1) + " V"
                                          + (root.battery > 0 ? "  (" + root.battery.toFixed(1) + " V)" : "");
        if (k === "afrHigh")       return root.afrHigh.toFixed(2);
        if (k === "afrLow")        return root.afrLow.toFixed(2);
        if (k === "afrSource")     return root.afrSource === 0 ? "AFR" : root.afrSource === 1 ? "LAMBDA" : "OFF";
        if (k === "tireShow")      return root.tireShow === 0 ? "OFF" : (root.tireShow === 1 ? "ON" : "AUTO");
        if (k === "tirePressUnits") return root.tirePressUnits === 1 ? "BAR" : "PSI";
        if (k === "tireTempUnits") return root.tireTempUnits === 1 ? "FAHRENHEIT" : "CELSIUS";
        if (k === "tireTempCold")  return root.fmtTireTemp(root.tireTempCold);
        if (k === "tireTempHot")   return root.fmtTireTemp(root.tireTempHot);
        if (k === "nightlight")    return String(root.nightlight) + " %";
        if (k === "vshift")        return (root.vShift > 0 ? "+" : "") + root.vShift + " px";
        if (k === "exit")          return "UP TO SAVE";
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
        else if (k === "nightlight")   root.nightlight = Math.max(10, Math.min(100, root.nightlight + dir * 5));
        else if (k === "vshift")       root.vShift = Math.max(-40, Math.min(40, root.vShift + dir * 2));
        root.settingsRev++;
    }

    function helpText(k) {
        if (k === "red" || k === "green" || k === "blue") return "Accent colour (0-255) for the tach and highlights. 0 / 180 / 255 is the genuine Bosch blue.";
        if (k === "rpmredline")    return "Shift point: all shift lights flash and the tach turns red.";
        if (k === "rpmmax")        return "Full-scale RPM at the top of the tach (6000-12000, 1000 steps).";
        if (k === "rpmDamp")       return "Needle smoothing (1 = sharp, 10 = smooth).";
        if (k === "speedunits")    return "Speed readout units (KM/H or MPH).";
        if (k === "distunits")     return "ODO / TRIP units; AUTO follows the speed unit.";
        if (k === "coolantHigh")   return "Coolant warns above this temperature.";
        if (k === "coolantLow")    return "Coolant bar starts at this temperature.";
        if (k === "tempunits")     return "Coolant temperature units.";
        if (k === "fuelHigh")      return "Fuel sender reading for a full tank (shown as 100%). 100 = no scaling.";
        if (k === "fuelLow")       return "Low-fuel warning below this level.";
        if (k === "fuelDamp")      return "Fuel-gauge smoothing (0 = raw, 9 = smooth).";
        if (k === "tempInput")     return "What is wired to the oil-temp input: IAT or OIL TEMP. Each keeps its own limits.";
        if (k === "oilTempHigh")   return root.tempName + " warning above this.";
        if (k === "oilTempLow")    return root.tempName + " bar starts at this temperature.";
        if (k === "oilTempUnits")  return root.tempName + " units (or OFF to hide it).";
        if (k === "oilPressHigh")  return "Oil-pressure warning above this.";
        if (k === "oilPressLow")   return "Low oil-pressure warning below this.";
        if (k === "oilPressUnits") return "Oil-pressure units on the second page (or OFF to hide it).";
        if (k === "batteryHigh")   return "Battery warning above this voltage.";
        if (k === "batteryLow")    return "Battery warning below this voltage.";
        if (k === "batteryOffset") return "Added to the IC7's battery reading so it matches a meter at the battery (-2.0 to +2.0 V).";
        if (k === "afrHigh")       return "AFR warning above this (lean).";
        if (k === "afrLow")        return "AFR warning below this (rich).";
        if (k === "afrSource")     return "AFR readout: AFR, Lambda, or OFF.";
        if (k === "tireShow")      return "Tyre pressure / temp on the second page. AUTO shows it only when TPMS data is available (IC7 6.03+, receiver set in the IC7 TPMS settings).";
        if (k === "tirePressUnits") return "Tyre pressure units (PSI or BAR).";
        if (k === "tireTempUnits") return "Tyre temperature units.";
        if (k === "tireTempCold")  return "Tyres show BLUE (cold) below this temperature, GREEN between cold and hot.";
        if (k === "tireTempHot")   return "Tyres show ORANGE (hot) above this temperature. Pressure alarms still flash RED.";
        if (k === "nightlight")    return "Display brightness (100% = full bright).";
        if (k === "vshift")        return "Move the whole dash up / down for your seating height.";
        if (k === "exit")          return "Save all settings and close the menu.";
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

    // =======================================================================
    //  SETTINGS MENU OVERLAY
    // =======================================================================
    Rectangle {
        id: menuOverlay
        anchors.fill: parent
        visible: root.menuOpen
        color: "#f0020712"
        z: 999

        Rectangle {
            id: panel
            anchors.centerIn: parent
            width: 772; height: 452; radius: 6
            color: "#051120"; border.color: root.tint("#1eb8ff"); border.width: 1.5
            property int visibleRows: 11
            property int rowH: 30

            Text {
                anchors.top: parent.top; anchors.topMargin: 12
                anchors.horizontalCenter: parent.horizontalCenter
                text: "DDU 10 DASH SETTINGS"
                color: root.tint("#1eb8ff"); font.family: root.uiFont
                font.pixelSize: 18; font.letterSpacing: 2
            }
            Rectangle { x: 24; y: 44; width: parent.width - 48; height: 2; color: root.tint("#1eb8ff"); opacity: 0.5 }

            // ----- LEFT: settings list -----
            ListView {
                id: menuList
                x: 20; y: 56
                width: 360; height: panel.visibleRows * panel.rowH
                clip: true
                interactive: false
                model: root.menuRows
                currentIndex: root.sel
                highlightMoveDuration: 0
                highlightRangeMode: ListView.ApplyRange
                preferredHighlightBegin: 5 * panel.rowH
                preferredHighlightEnd:   6 * panel.rowH
                delegate: Rectangle {
                    width: menuList.width; height: panel.rowH; radius: 3
                    readonly property bool isSelected: index === root.sel
                    color: isSelected ? "#0a3055" : (index % 2 === 0 ? "#030a14" : "transparent")
                    border.color: isSelected ? root.tint("#1eb8ff") : "transparent"; border.width: 1
                    Text {
                        anchors.left: parent.left; anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        // the oilTemp rows are named after whatever TEMP INPUT is set to
                        text: (modelData.k.indexOf("oilTemp") === 0 ? root.tempName + " " : "") + modelData.label
                        color: parent.isSelected ? "#ffffff" : "#7aa6cd"
                        font.family: root.uiFont; font.pixelSize: 13
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: { var dummy = root.settingsRev; return getVal(modelData.k); }
                        color: parent.isSelected ? root.tint("#1eb8ff") : "#d0e8ff"
                        font.family: root.uiFont; font.pixelSize: 13
                    }
                }
            }
            Rectangle {   // scrollbar
                visible: menuList.contentHeight > menuList.height
                x: 386; y: 56; width: 4; height: panel.visibleRows * panel.rowH
                radius: 2; color: "#102840"
                Rectangle { x: 0; width: 4; radius: 2; color: root.tint("#1eb8ff")
                    y: parent.height * menuList.visibleArea.yPosition
                    height: Math.max(24, parent.height * menuList.visibleArea.heightRatio) }
            }

            // ----- RIGHT: live preview of the running dash + per-row help -----
            Text { x: 406; y: 48; text: "LIVE PREVIEW"; color: "#4a7a9e"
                   font.family: root.uiFont; font.pixelSize: 12; font.letterSpacing: 1 }
            Rectangle {
                x: 406; y: 68; width: 344; height: 206
                color: "#02060c"; border.color: root.tint("#1eb8ff"); border.width: 1; radius: 4; clip: true
                ShaderEffectSource {
                    anchors.fill: parent; anchors.margins: 1
                    sourceItem: dashView
                    live: root.menuOpen
                    hideSource: false
                }
            }
            Text {   // per-row help
                x: 406; y: 288; width: 344; wrapMode: Text.WordWrap
                text: root.helpText(root.menuRows[root.sel].k)
                color: "#cfe0f5"; font.family: root.uiFont; font.pixelSize: 14
            }

            Text {
                anchors.bottom: parent.bottom; anchors.bottomMargin: 12
                anchors.horizontalCenter: parent.horizontalCenter
                text: "\u25C0 \u25B6 MOVE   \u25B2 \u25BC CHANGE   EXIT ROW + \u25B2 SAVE"
                color: "#4a7a9e"; font.family: root.arrowFont; font.pixelSize: 11
            }
        }
    }
}
