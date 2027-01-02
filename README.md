<div align="center">

# DDUDash

**A Bosch DDU 10 style race dash for the Garw IC7**

<img src="docs/demo.gif" alt="The dash pulling through the gears, with the shift lights filling and flashing" width="800">

</div>

DDUDash gives the IC7 the look of a Bosch Motorsport DDU 10. The real unit has a lap time panel. This one uses that space for the lowest and highest RPM, speed, temperature and lambda since the dash powered up or you last reset them, so it's just as useful without lap timing.

## A closer look

<table>
<tr>
<td width="50%"><img src="docs/shift-lights.png" alt="Shift lights lit and the tacho red"><br><b>Shift lights</b><br>They fill green, yellow, then red. At your shift RPM they flash and the tacho turns red.</td>
<td width="50%"><img src="docs/second-page.png" alt="Second page with sensor figures, trip and tyres"><br><b>Second page</b><br>Exact readings, battery, oil pressure, odometer, trip and tyres.</td>
</tr>
<tr>
<td><img src="docs/alarm.png" alt="Coolant alarm under the gear"><br><b>Alarms</b><br>A red box under the gear for the oil pressure light, coolant, IAT or oil temp, battery and tyre pressure.</td>
<td><img src="docs/oil-temp.png" alt="Main page showing oil temp instead of IAT"><br><b>IAT or oil temp</b><br>One setting swaps the label. Each choice remembers its own limits.</td>
</tr>
<tr>
<td><img src="docs/settings-menu.png" alt="Settings menu with live preview"><br><b>Settings menu</b><br>A live preview and a short explanation of every setting.</td>
<td><img src="docs/colours.png" alt="The dash in red, amber, green and purple"><br><b>Your own colour</b><br>Bosch blue as standard, or mix any colour you like.</td>
</tr>
</table>

<sub>These pictures come from the dash itself, running on a computer with example data.</sub>

## Install

> [!IMPORTANT]
> Keep a copy of the dash files you have now, and check everything with the car parked before you drive.

1. Download this repository: **Code → Download ZIP**.
2. Copy `DDUDash.qml`, `DDUDash.qml.png` and the whole `assets` folder to the IC7, keeping them together. You don't need `docs` or `tools`.
3. Open the settings menu and work through [the first settings to check](#first-settings-to-check).

Tyre readings need IC7 firmware 6.03 or later and a tyre pressure receiver.

## Controls

| Button | On the dash | In the settings menu |
|:---:|---|---|
| **◀ ▶** | Not used, as the IC7 uses these to switch screens | Move between settings |
| **▲** | Open the settings menu | Raise the value (on EXIT & SAVE: save and close) |
| **▼** | Tap to change page. Hold for just over a second to reset the peaks | Lower the value |

## First settings to check

| Setting | Why |
|---|---|
| **SHIFT RPM** and **RPM LIMIT** | Match them to your engine. They start at 8750 and 9000. |
| **TEMP INPUT** | Tell the dash whether that sensor is IAT or oil temp. |
| **OIL PRESS UNITS** | Set to OFF if you have no oil pressure sensor. |
| **BATTERY OFFSET** | If the voltage reads high or low, adjust it until it matches a meter on the battery. |
| **FUEL HIGH** | If a full tank doesn't show 100%, set this to the reading you get when it's full. |

<details>
<summary><b>Every setting, with its range and starting value</b></summary>

<br>

| Setting | What it does | Range | Starts at |
|---|---|---|---|
| RED, GREEN, BLUE | Accent colour | 0 to 255 each | 0, 180, 255 |
| SHIFT RPM | Shift lights flash and the tacho turns red | 2000 to 12000 | 8750 |
| RPM LIMIT | Top of the tacho | 6000 to 12000 | 9000 |
| RPM DAMPING | Smooths the tacho; higher is smoother | 1 to 10 | 3 |
| SPEED UNITS | Speed units | MPH, KM/H | MPH |
| DIST UNITS | Odometer and trip units | KM, MILES, AUTO | AUTO (follows speed) |
| COOLANT HIGH | Coolant warning | 60 to 140 °C | 110 °C |
| COOLANT LOW | Where the coolant bar starts | 20 to 90 °C | 60 °C |
| COOLANT UNITS | Coolant units | CELSIUS, FAHRENHEIT | CELSIUS |
| FUEL HIGH | Sender reading that counts as full | 50 to 100% | 100% |
| FUEL LOW | Low fuel warning | 5 to 40% | 15% |
| FUEL DAMP | Steadies the fuel reading; 0 is off | 0 to 9 | 3 |
| TEMP INPUT | What the oil temp input is wired to | IAT, OIL TEMP | IAT |
| IAT / OIL TEMP HIGH | Temperature warning | 40 to 160 °C | IAT 75 °C, oil 130 °C |
| IAT / OIL TEMP LOW | Where the bar starts | 0 to 100 °C | IAT 10 °C, oil 40 °C |
| IAT / OIL TEMP UNITS | Units, or hide it | CELSIUS, FAHRENHEIT, OFF | CELSIUS |
| OIL PRESS HIGH | High oil pressure warning | 30 to 150 PSI | 90 PSI |
| OIL PRESS LOW | Low oil pressure warning | 5 to 50 PSI | 15 PSI |
| OIL PRESS UNITS | Units, or hide it | PSI, BAR, OFF | PSI |
| BATTERY HIGH | High voltage warning | 12.0 to 16.0 V | 14.8 V |
| BATTERY LOW | Low voltage warning | 9.0 to 13.0 V | 11.8 V |
| BATTERY OFFSET | Corrects the voltage reading | -2.0 to +2.0 V | 0.0 V |
| AFR HIGH | Lean warning, in lambda | 0.80 to 1.40 | 1.02 |
| AFR LOW | Rich warning, in lambda | 0.60 to 1.20 | 0.82 |
| AFR DISPLAY | How the mixture is shown | AFR, LAMBDA, OFF | LAMBDA |
| TYRES | Tyres on the second page | OFF, ON, AUTO | AUTO (if there's data) |
| TYRE PRESS UNITS | Tyre pressure units | PSI, BAR | PSI |
| TYRE TEMP UNITS | Tyre temperature units | CELSIUS, FAHRENHEIT | CELSIUS |
| TYRE TEMP COLD | Tyres show in the accent colour below this | 0 to 80 °C | 40 °C |
| TYRE TEMP HOT | Tyres show orange above this | up to 150 °C | 90 °C |
| NIGHTLIGHT | Brightness | 10 to 100% | 100% |
| V-SHIFT | Moves the dash up or down | -40 to +40 px | 0 |

Settings are saved when you leave through **EXIT & SAVE**.

</details>

## Also here

[RoundelDash](RoundelDash/README.md) is a separate dash with its own race car look and the same settings. It installs alongside this one.

## Credits

- The fuel filter, FUEL HIGH, NIGHTLIGHT, V-SHIFT, tyre readings and live preview menu come from [Dustin's version](https://github.com/dustinsterk/DDUDash).
- The lettering is Quantico and the gear is Sarpanch, both free fonts. Their licences are in `assets`.

This is a hobby project and isn't made or approved by Bosch or Garw.
