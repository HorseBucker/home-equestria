"""Lift Sgt. Reckless's cutie mark off the user's clean picture of it (mark_source.png: flat colours
on her coat, slightly tilted) and write the mod's two copies of it:

  mods/sgt_reckless/marks/sgt_reckless.png  the flank sheet, turned 90 degrees counter-clockwise:
      the game lays mark sheets on the flank transposed (hybrid_mark_fit.gd), and turned this way
      the sun rises upright on both flanks;
  mods/sgt_reckless/marks/map_icon.png      the map's 96 px cell, upright as drawn.

The picture has four paint colours (orange flames, cream sun ring, peach sun, brown strap) on a
coat-brown background. Each pixel is matched to its nearest paint colour; its alpha is how far it
sits from the background toward that paint (so the drawing's own anti-aliased edges stay soft),
and its colour is the pure paint (no background mixed in, so no fringe of any colour). The picture
is then turned so the sun's base is level, enlarged, and centred.

    python tools/mods/sgt_reckless/cut_mark.py [--preview <png>]
"""
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
MARKS = os.path.join(ROOT, "mods", "sgt_reckless", "marks")

PAINTS = {   # sampled from the picture
	"orange": (0xFD, 0x7C, 0x35),
	"cream": (0xFF, 0xF5, 0xAE),
	"peach": (0xFF, 0xCF, 0x82),
	"strap": (0x60, 0x3F, 0x31),
}
UPSCALE = 4          # work at 4x the picture before turning, for clean edges


def main():
	src = np.asarray(Image.open(os.path.join(HERE, "mark_source.png")).convert("RGB")).astype(float)
	h, w, _ = src.shape
	# The background: the coat colour around the mark, which shades a little across the picture.
	# Estimated per pixel from the pixels close to the coat colour, smoothed and filled in.
	coat = np.array([0x98, 0x69, 0x59], float)
	is_bg = np.linalg.norm(src - coat, axis=-1) < 30
	bg = np.zeros_like(src)
	weight = ndimage.gaussian_filter(is_bg.astype(float), 12) + 1e-6
	for c in range(3):
		bg[..., c] = ndimage.gaussian_filter(np.where(is_bg, src[..., c], 0.0), 12) / weight
	# Each pixel: the paint it leans toward, and how far along from the background it is.
	paints = np.array(list(PAINTS.values()), float)
	best_alpha = np.zeros((h, w)); best_paint = np.zeros((h, w, 3)); best_err = np.full((h, w), 1e9)
	for p in paints:
		d = p[None, None, :] - bg
		t = np.clip(((src - bg) * d).sum(-1) / np.maximum((d * d).sum(-1), 1e-6), 0, 1)
		err = np.linalg.norm(src - (bg + t[..., None] * d), axis=-1)
		better = err < best_err
		best_err = np.where(better, err, best_err)
		best_alpha = np.where(better, t, best_alpha)
		best_paint = np.where(better[..., None], p[None, None, :], best_paint)
	alpha = np.clip((best_alpha - 0.08) / 0.84, 0, 1)
	# Pixels between two paints (cream ring meets peach, flame meets ring) are fully painted:
	# a pixel far from the background is opaque whichever paint it is.
	far = np.linalg.norm(src - bg, axis=-1) > 60
	alpha = np.where(far, 1.0, alpha)
	colour = np.where(far[..., None], src, best_paint)
	# Only the mark: every real piece of paint (the straps hang apart from the sun), no specks.
	labels, count = ndimage.label(alpha > 0.5)
	if count > 1:
		sizes = ndimage.sum(np.ones((h, w)), labels, range(1, count + 1))
		real = np.isin(labels, 1 + np.nonzero(sizes >= 40)[0])
		keep = ndimage.binary_dilation(real, iterations=2)
		alpha = np.where(keep, alpha, 0.0)
	# Transparent pixels take the nearest painted colour (no dark or light rim when filtered).
	solid = alpha > 0.5
	_, (iy, ix) = ndimage.distance_transform_edt(~solid, return_indices=True)
	colour = np.where(solid[..., None], colour, colour[iy, ix])
	img = Image.fromarray(np.dstack([colour, alpha * 255]).clip(0, 255).astype(np.uint8), "RGBA")
	img = img.resize((w * UPSCALE, h * UPSCALE), Image.BICUBIC)
	# Level the sun's base: the bottom edge of the sun (cream and peach) across its middle.
	arr = np.asarray(img).astype(float)
	sun = (arr[..., 3] > 128) & (arr[..., 2] > 100) & (arr[..., 0] > 230)
	cols = np.nonzero(sun.any(0))[0]
	mid = cols[(cols > np.percentile(cols, 25)) & (cols < np.percentile(cols, 75))]
	bottoms = np.array([np.nonzero(sun[:, c])[0].max() for c in mid])
	slope = np.polyfit(mid, bottoms, 1)[0]
	angle = np.degrees(np.arctan(slope))
	img = img.rotate(angle, resample=Image.BICUBIC, expand=True)
	img = img.crop(img.getbbox())
	print("levelled by %.1f degrees" % angle)
	w2, h2 = img.size
	side = int(max(w2, h2) * 1.06)
	square = Image.new("RGBA", (side, side), (0, 0, 0, 0))
	square.paste(img, ((side - w2) // 2, (side - h2) // 2))
	square = _bleed(square.resize((512, 512), Image.LANCZOS))
	square.rotate(90, expand=True).save(os.path.join(MARKS, "sgt_reckless.png"))
	icon = img.copy()
	k = 88 / max(icon.size)
	icon = icon.resize((max(1, round(icon.width * k)), max(1, round(icon.height * k))), Image.LANCZOS)
	cell = Image.new("RGBA", (96, 96), (0, 0, 0, 0))
	cell.paste(icon, ((96 - icon.width) // 2, (96 - icon.height) // 2))
	_bleed(cell).save(os.path.join(MARKS, "map_icon.png"))
	if "--preview" in sys.argv:
		out = sys.argv[sys.argv.index("--preview") + 1]
		sheet = Image.new("RGBA", (1024, 512), (0x98, 0x69, 0x59, 255))
		sheet.alpha_composite(square)
		big = cell.resize((480, 480), Image.NEAREST)
		sheet.alpha_composite(big, (528, 16))
		sheet.save(out)
	print("written", MARKS)


def _bleed(img):
	"""Transparent pixels take the colour of the nearest painted one, so filtering and mipmaps never
	mix a foreign colour into the edge."""
	arr = np.asarray(img).astype(float)
	solid = arr[..., 3] > 127
	_, (iy, ix) = ndimage.distance_transform_edt(~solid, return_indices=True)
	rgb = arr[..., :3][iy, ix]
	return Image.fromarray(np.dstack([rgb, arr[..., 3]]).astype(np.uint8), "RGBA")


if __name__ == "__main__":
	main()
