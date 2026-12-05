"""Brighter iris shading masks for the eye study (world/characters/openpony/show_eyes/tint_L/R.png).

The game's mask shades the iris colour by its red channel, 0.25 at the top to 0.65 at the bottom,
so every iris shows at a quarter to two thirds of its own colour. These keep the same gradient and
glint (green) but run it 0.60 -> 1.0, with a thin darker rim at the iris edge like the show's
outlined irises. Writes tools/mods/sgt_reckless/eye_study/tint_<side>_bright.png.

    python tools/mods/sgt_reckless/eye_masks.py
"""
import os

import numpy as np
from PIL import Image
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
SRC = os.path.join(ROOT, "world", "characters", "openpony", "show_eyes")
OUT = os.path.join(HERE, "eye_study")

LOW, HIGH = 0.25, 0.65          # the game's red range
NEW_LOW, NEW_HIGH = 0.60, 1.0   # the brighter range
RIM = 0.035                     # rim width as a share of the iris height
RIM_SHADE = 0.25                # how dark the rim is (multiplies the red)


def main():
	os.makedirs(OUT, exist_ok=True)
	for side in ("L", "R"):
		a = np.asarray(Image.open(os.path.join(SRC, "tint_%s.png" % side)).convert("RGBA")).astype(float) / 255
		r, g, alpha = a[..., 0], a[..., 1], a[..., 3]
		inside = alpha > 0.5
		t = np.clip((r - LOW) / (HIGH - LOW), 0, 1)
		r2 = NEW_LOW + (NEW_HIGH - NEW_LOW) * t
		# The rim: pixels within RIM of the iris edge, softened over a few pixels.
		dist = ndimage.distance_transform_edt(inside)
		rows = np.nonzero(inside.any(1))[0]
		height = rows.max() - rows.min() + 1
		width = RIM * height
		rim = 1.0 - np.clip((dist - width) / 3.0, 0, 1)
		r2 = r2 * (1.0 - rim * (1.0 - RIM_SHADE))
		out = np.dstack([np.where(inside, r2, r), g, a[..., 2], alpha])
		Image.fromarray((out * 255 + 0.5).clip(0, 255).astype(np.uint8), "RGBA").save(os.path.join(OUT, "tint_%s_bright.png" % side))
	print("written", OUT)


if __name__ == "__main__":
	main()
