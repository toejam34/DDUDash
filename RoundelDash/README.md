<div align="center">

# RoundelDash

**A dash painted like a race car, for the Garw IC7**

<img src="docs/demo.gif" alt="The dash pulling through the gears" width="800">

</div>

The gear sits in a number roundel. The tacho is a racing stripe that runs through a hairpin around it and down the straight, towards a red and white kerb. The kerb fills over the last 2,000 RPM before your shift point, then the stripe and roundel turn red.

<table>
<tr>
<td width="50%"><img src="docs/shift.png" alt="Stripe and roundel red at the shift point"><br><b>Shift</b><br>Everything around the gear turns red and the kerb flashes.</td>
<td width="50%"><img src="docs/warnings.png" alt="Coolant in red and fuel in yellow"><br><b>Warnings</b><br>Flag colours: red for a problem, yellow for caution. The message replaces the odometer line.</td>
</tr>
<tr>
<td><img src="docs/peaks-tyres.png" alt="Second page with peaks and tyres"><br><b>Second page</b><br>Low and high peaks, oil pressure and tyres. The yellow mark on the stripe is your highest RPM.</td>
<td><img src="docs/night.png" alt="Dark roundel with the sidelights on"><br><b>Night</b><br>The roundel goes dark when your sidelights are on.</td>
</tr>
<tr>
<td><img src="docs/menu.png" alt="Settings menu"><br><b>Settings</b><br>Every DDUDash setting, with a live preview.</td>
<td><img src="docs/paint.png" alt="The dash in red, blue, green and orange"><br><b>Your paint</b><br>It starts in silver. Paint red, green and blue set the colour, so you can match your car.</td>
</tr>
</table>

<sub>These pictures come from the dash running on a computer with example data. It hasn't been run on an IC7 yet.</sub>

## Install

1. Copy `RoundelDash.qml`, `RoundelDash.qml.png` and the `assets` folder to the IC7, keeping them together. You don't need `docs` or `tools`.
2. Check everything with the car parked before you drive.

The first time it starts, it copies your settings from DDUDash, except the colour. After that the two dashes keep separate settings.

## Controls

| Button | On the dash | In the settings menu |
|:---:|---|---|
| **Left / Right** | Not used, as the IC7 uses these to switch screens | Move between settings |
| **Up** | Open the settings menu | Raise the value (on Exit & save: save and close) |
| **Down** | Tap to change page. Hold for just over a second to reset the peaks | Lower the value |

## Settings

The settings, ranges and starting values are the same as in [DDUDash](../README.md), with these differences:

| Setting | What it does | Range | Starts at |
|---|---|---|---|
| Paint red, green, blue | Colour of the dash. Bright colours are darkened so the readings stay clear | 0 to 255 each | 150, 155, 165 (silver) |
| Roundel | Disc behind the gear. Auto is dark when the sidelights are on | Auto, Light, Dark | Auto |

An oil pressure reading over 500 PSI is treated as no sensor and shown as `--`. To hide the row, set Oil press units to Off.

The lettering is [Jost](https://github.com/indestructible-type/Jost), a free font with its licence in `assets`, adjusted here so every digit is the same width.
