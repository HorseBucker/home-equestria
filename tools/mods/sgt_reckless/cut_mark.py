"""Cut Sgt. Reckless's cutie mark out of its grey background (mark_source.png, the user's picture)
and write the mod's two copies of it:

  mods/sgt_reckless/marks/sgt_reckless.png  the flank sheet, turned 90 degrees counter-clockwise:
      the game lays mark sheets on the flank transposed (hybrid_mark_fit.gd), and turned this way
      the sun rises upright on both flanks;
  mods/sgt_reckless/marks/map_icon.png      the map's 96 px cell, upright as drawn.

The mark is the warm paint (orange flames, cream sun, brown strap) and the white lower half of the
sun's dome; the background is a neutral grey. Edge pixels keep the colour of the nearest solid paint, and the final alpha is fully on or
off (see _solid), so no pale fringe shows as an outline on the flank.

    python tools/mods/sgt_reckless/cut_mark.py
"""
import os

import numpy as np
from PIL import Image
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
MARKS = os.path.join(ROOT, "mods", "sgt_reckless", "marks")


def main():
	a = np.asarray(Image.open(os.path.join(HERE, "mark_source.png")).convert("RGB")).astype(float) / 255
	r, g, b = a[..., 0], a[..., 1], a[..., 2]
	warm = r - b
	alpha = np.clip((warm - 0.07) / 0.09, 0, 1)
	# The sun's lower half fades to white, brighter than the grey around it (at most ~0.93). Only
	# inside the sun's dome: the white glow around the flames is not part of the mark.
	lum = a.mean(-1)
	cream = (r > 0.9) & (g > 0.75) & (b > 0.5) & (b < 0.8)
	# Only the sun's arch itself (the largest cream piece), not cream specks in the flames.
	labels, count = ndimage.label(cream)
	if count > 1:
		sizes = ndimage.sum(np.ones_like(cream, float), labels, range(1, count + 1))
		cream = labels == (1 + int(np.argmax(sizes)))
	dome = np.zeros_like(cream)
	for row in range(cream.shape[0]):
		cols = np.nonzero(cream[row])[0]
		if cols.size >= 2: dome[row, cols[0]:cols[-1] + 1] = True
	alpha = np.maximum(alpha, np.where(dome, np.clip((lum - 0.955) / 0.025, 0, 1), 0.0))
	# Stray strokes of the neighbouring art in two corners (a dark green line, a black blob).
	h, w = alpha.shape
	alpha[:40, 300:] = 0; alpha[250:, :40] = 0
	# Keep only the mark itself: the largest connected piece and anything close to it.
	labels, count = ndimage.label(alpha > 0.5)
	if count > 1:
		sizes = ndimage.sum(np.ones_like(alpha), labels, range(1, count + 1))
		keep = ndimage.binary_dilation(labels == (1 + int(np.argmax(sizes))), iterations=25)
		alpha[~keep] = 0
	# A slightly tighter edge, then every pixel takes the colour of the nearest solid paint.
	alpha = np.clip((alpha - 0.25) / 0.75, 0, 1)
	# Colours come from solid paint only, never the white glow: inside the arch the white takes
	# the sun's own colour, so no white shows on the flank.
	solid = (alpha > 0.9) & (lum < 0.95)
	_, (iy, ix) = ndimage.distance_transform_edt(~solid, return_indices=True)
	rgb = a[iy, ix]
	img = Image.fromarray((np.dstack([rgb, alpha]) * 255 + 0.5).astype(np.uint8), "RGBA")
	img = img.crop(img.getbbox())
	w, h = img.size
	side = int(max(w, h) * 1.08)
	square = Image.new("RGBA", (side, side), (0, 0, 0, 0))
	square.paste(img, ((side - w) // 2, (side - h) // 2))
	upright = _solid(square.resize((512, 512), Image.LANCZOS))
	upright.rotate(90, expand=True).save(os.path.join(MARKS, "sgt_reckless.png"))
	icon = img.copy()
	k = 88 / max(icon.size)
	icon = icon.resize((max(1, round(icon.width * k)), max(1, round(icon.height * k))), Image.LANCZOS)
	cell = Image.new("RGBA", (96, 96), (0, 0, 0, 0))
	cell.paste(icon, ((96 - icon.width) // 2, (96 - icon.height) // 2), icon)
	_solid(cell).save(os.path.join(MARKS, "map_icon.png"))
	print("written", MARKS)


def _solid(img):
	"""Every pixel fully mark or fully clear, without specks. The flank patch is a lit, blended
	layer: half-transparent texels there drew pale lines along the edges and through the brush
	grain (the game's own marks are clean-edged art with no half-transparent texels)."""
	rgba = np.asarray(img).astype(float)
	inside = rgba[..., 3] >= 128
	inside = ndimage.binary_opening(inside, iterations=1)
	inside = ndimage.binary_closing(inside, iterations=1)
	# Small holes in the paint (the brush grain) are paint too; the flames' real openings stay.
	holes = ndimage.binary_fill_holes(inside) & ~inside
	labels, count = ndimage.label(holes)
	if count:
		sizes = ndimage.sum(np.ones_like(holes, float), labels, range(1, count + 1))
		small = np.isin(labels, 1 + np.nonzero(sizes < 0.0004 * inside.size)[0])
		inside |= small
	rgba[..., 3] = np.where(inside, 255, 0)
	return Image.fromarray(rgba.astype(np.uint8), "RGBA")


if __name__ == "__main__":
	main()
