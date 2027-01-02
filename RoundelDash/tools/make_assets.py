#!/usr/bin/env python3
"""Draws assets/roundel_face.png for RoundelDash.qml (needs numpy + pillow).

    python3 tools/make_assets.py

The face is black shading over transparency, so the paint colour chosen in the
menu shows through it. The track geometry must match trackX/trackY in the QML:
hairpin centre 176,192, midline radius 121, 38 px wide.
"""
import os
import numpy as np
from PIL import Image, ImageDraw

SS, W, H = 4, 800, 480
CX, CY, R, T = 176, 192, 121, 38
X0, X1 = 300, 768                       # ends of the lower lead-in / top straight
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "roundel_face.png")


def track_mask(grow):
    """Hairpin + two straights as a greyscale mask, grown by `grow` px."""
    im = Image.new("L", (W * SS, H * SS), 0)
    d = ImageDraw.Draw(im)
    o, i = R + T / 2 + grow, R - T / 2 - grow
    box = lambda r: [(CX - r) * SS, (CY - r) * SS, (CX + r) * SS - 1, (CY + r) * SS - 1]
    d.pieslice(box(o), 90, 270, fill=255)
    d.ellipse(box(i), fill=0)
    d.rectangle([CX * SS, (CY - o) * SS, (X1 + grow) * SS - 1, (CY - i) * SS - 1], fill=255)
    d.rectangle([CX * SS, (CY + i) * SS, (X0 + grow) * SS - 1, (CY + o) * SS - 1], fill=255)
    return np.asarray(im.resize((W, H), Image.BOX)).astype(float) / 255


y, x = np.mgrid[0:H, 0:W] + 0.5
# bodywork: light falls from the upper left, edges roll away into shadow
d = np.hypot((x - 330) / 560, (y - 190) / 330)
shade = 0.10 + 0.72 * np.clip(d, 0, 1.15) ** 2.2
shade += np.random.default_rng(7).uniform(-.006, .006, shade.shape)    # hides banding
shade = np.clip(shade, 0, .94)
rgb = np.zeros((H, W, 3))
alpha = shade


def over(colour, a):
    global rgb, alpha
    out = a + alpha * (1 - a)
    rgb = (np.array(colour) * a[..., None] + rgb * (alpha * (1 - a))[..., None]) / np.maximum(out, 1e-6)[..., None]
    alpha = out


# metallic sheen: a soft sky reflection along the top edge and a faint crease lower down
u = y - 10 * np.sin(x / 800 * np.pi)                # both bow slightly, like a door skin
fade = np.clip(1 - np.abs(x - 360) / 620, 0, 1)
sheen = .34 * np.exp(-((u - 14) / 17) ** 2) + .10 * np.exp(-((u - 205) / 75) ** 2) + .13 * np.exp(-((u - 338) / 5) ** 2)
over((236, 242, 250), sheen * fade)
pin, gap, inner = track_mask(5), track_mask(3.4), track_mask(0)
over((244, 234, 211), (pin - gap) * .55)           # pinstripe either side of the track
over((0, 0, 0), inner * .58)                       # unlit track
over((6, 6, 5), (y >= 441) * 1.0)                  # black sill behind the telltales
Image.fromarray(np.dstack([rgb, alpha * 255]).clip(0, 255).astype("uint8"), "RGBA").save(OUT, optimize=True)
