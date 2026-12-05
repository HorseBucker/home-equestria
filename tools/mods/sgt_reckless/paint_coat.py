"""Paint Sgt. Reckless's markings (four stockings and a blaze) as overlay layers in the UV space of
the game's pony body (body.glb MareBody) and head (openpony.glb Head).

Inputs: the geometry dumps written by probe.gd (<probe>/body_0.bin, head_0..7.bin).
Outputs, in mods/sgt_reckless/textures/:
  body_marks.png  1024 px grey mask, white where the stockings cover the coat. The body's coat
                  shader (cel-shader-base) colours it itself with its two-colour palette (her coat for
                  black, the marking colour for white; reckless_pony.gd), so nothing is built at load.
  head_coat.png   1024 px, her head coat with the blaze, in colour: the head's coat shader
                  (cel-shader-occlusion) has no palette, so it is baked here, in COAT and MARK. Change
                  COAT with her .tres coat_fill and run this again.

    python tools/mods/sgt_reckless/paint_coat.py <probe dir> [--preview <dir>]

Every pixel is painted from the rest-pose 3D point under it (barycentric), so the shapes are exact
on the model and the same on both sides (the head's left and right halves share UVs). Edges are
feathered like brush strokes, after her reference art (soft, streaky, not a clean line).
"""
import os
import struct
import sys

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
OUT = os.path.join(ROOT, "mods", "sgt_reckless", "textures")

# Her coat (sgt_reckless.tres coat_fill) and the marking colour (reckless_pony.gd MARK), for the head.
COAT = np.array([0xC9, 0x9D, 0x6C]) / 255.0
MARK = np.array([0xEE, 0xE4, 0xDC]) / 255.0

# Stockings: top height (m, rest pose) per leg pair; streaky feathered edge.
SOCK_FRONT_TOP = 0.215      # just below the knee (pony_wrist at 0.239)
SOCK_BACK_TOP = 0.300       # just below the hock (pony_legLower at 0.35)
SOCK_FADE = 0.050           # height of the soft fade at the top
SOCK_STREAK = 0.010         # how far single strokes reach up or down
LEGS = {  # leg axis (x, z) at sock height, rest pose
	"front": [(-0.068, -0.010), (0.068, -0.010)],
	"back": [(-0.072, 0.315), (0.072, 0.315)],
}

# Blaze, after the user's drawings over her face (2026-12-05) and the reference: from over the tip of
# the nose (a little onto the muzzle's forward-facing front), up the bridge between the eyes, ending
# in a blunt tip under the forelock. The sides run nearly parallel (flaring a touch toward the muzzle)
# until BLAZE_NARROW_FROM of the way up, then ease in to a blunt tip. The edges are clean but wobble
# very slightly, a little differently on each side, like a real marking.
# It is laid out along the face's own curve: s is the angle about a point inside the head (in the
# y-z plane), so the band runs on over the bend from snout to forehead without a seam.
BLAZE_CENTRE = (0.80, -0.30)  # (y, z) the angle is measured about
BLAZE_RADIUS = 0.15           # metres per radian of that angle, near the face
BLAZE_FROM_DEG = 24.0         # lower end: over the nose tip, clear of the nostrils
BLAZE_TO_DEG = 57.0           # upper end: the tip, below the forelock
BLAZE_HALF = 0.031            # half width along the bridge
BLAZE_FLARE = 0.004           # extra half width at the muzzle end
BLAZE_NARROW_FROM = 0.63      # share of the length where the sides start (gently) to draw in
BLAZE_HALF_TOP = 0.013        # half width at the tip (blunt)
BLAZE_SOFT = 0.0015           # soft edge along the sides
BLAZE_SOFT_TOP = 0.002        # soft edge at the tip
BLAZE_WOBBLE = 0.0007         # edge wobble (m)
BLAZE_BOTTOM = 0.0487        # the lower edge (s, m): flat across the top of the nose, as before
BLAZE_CORNER_X = 0.013        # the lower corners' rounding: across (m) ...
BLAZE_CORNER_S = 0.016        # ... and along the face (m; longer, the nose top is seen foreshortened)
BLAZE_TIP_ROUND = 1.0         # the tip: a half circle


def load(path):
	data = open(path, "rb").read()
	nv, ni, nu = struct.unpack("<3I", data[:12])
	o = 12
	P = np.frombuffer(data, "<f4", nv * 3, o).reshape(-1, 3); o += nv * 12
	N = np.frombuffer(data, "<f4", nv * 3, o).reshape(-1, 3); o += nv * 12
	U = np.frombuffer(data, "<f4", nu * 2, o).reshape(-1, 2); o += nu * 8
	I = np.frombuffer(data, "<u4", ni, o).reshape(-1, 3)
	return P, N, U, I


def smooth(e0, e1, x):
	t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3 - 2 * t)


def streaks(t, seed, octaves=((23, 1.0), (57, 0.55), (131, 0.3))):
	"""Brush-stroke noise in -1..1 along t (radians or metres scaled by the caller)."""
	rng = np.random.default_rng(seed)
	out = np.zeros_like(t)
	norm = 0.0
	for freq, amp in octaves:
		phase = rng.uniform(0, 2 * np.pi)
		out += amp * np.sin(t * freq + phase) * np.sign(np.sin(t * freq * 0.37 + phase * 2))
		norm += amp
	return out / norm


def sock_mask(p, n):
	x, y, z = p[:, 0], p[:, 1], p[:, 2]
	out = np.zeros(len(p))
	centres = [(pair, cx, cz) for pair in LEGS for cx, cz in LEGS[pair]]
	dist = np.stack([np.hypot(x - cx, z - cz) for _, cx, cz in centres])
	nearest = dist.argmin(0)
	for k, (pair, cx, cz) in enumerate(centres):
		top = SOCK_FRONT_TOP if pair == "front" else SOCK_BACK_TOP
		# The nearest leg owns the point (the hooves splay wide at the ground).
		near = (nearest == k) & (dist[k] < 0.2)
		angle = np.arctan2(z - cz, x - cx)
		edge = top + SOCK_STREAK * streaks(angle, 11 + k, ((5, 1.0), (11, 0.5)))
		m = 1.0 - smooth(edge - SOCK_FADE, edge + SOCK_FADE * 0.25, y)
		out = np.maximum(out, np.where(near, m, 0.0))
	return out


def blaze_mask(p, n):
	x, y, z = p[:, 0], p[:, 1], p[:, 2]
	# Front and top surfaces only: the snout's sides and the cheeks stay coat.
	# (A late, short fade: an early one blurred the blaze's sides on the rounded snout.)
	facing = smooth(0.92, 0.86, np.abs(n[:, 0])) * np.clip(np.maximum(-n[:, 2], n[:, 1]) * 4.0, 0, 1)
	angle = np.degrees(np.arctan2(y - BLAZE_CENTRE[0], -(z - BLAZE_CENTRE[1])))
	s0 = np.radians(BLAZE_FROM_DEG) * BLAZE_RADIUS
	s1 = np.radians(BLAZE_TO_DEG) * BLAZE_RADIUS
	along = np.radians(angle) * BLAZE_RADIUS
	t = np.clip((along - s0) / (s1 - s0), 0.0, 1.0)
	# Width: a slight flare toward the muzzle, even up the bridge, then drawn in toward the tip.
	u = np.clip((t - BLAZE_NARROW_FROM) / (1.0 - BLAZE_NARROW_FROM), 0.0, 1.0)
	inward = u * u * (3.0 - 2.0 * u)   # eases in: no sudden shoulder where it starts
	half = BLAZE_HALF + BLAZE_FLARE * (1.0 - t) ** 2
	half = half + (BLAZE_HALF_TOP - half) * inward
	# A slight, uneven wobble of each edge (different phases left and right).
	side = np.sign(x)
	half = half + BLAZE_WOBBLE * (np.sin(along * 95.0 + 1.3 * side) * 0.65 + np.sin(along * 230.0 + 2.1 + 0.7 * side) * 0.35) * (1.0 - u)
	beyond_high = np.maximum(along - s1, 0.0)
	d = np.hypot(np.abs(x), beyond_high * BLAZE_TIP_ROUND) - half
	# The lower end: straight sides down to a flat edge, with rounded (oval) corners.
	qx = np.abs(x) - (half - BLAZE_CORNER_X)
	qs = (BLAZE_BOTTOM + BLAZE_CORNER_S) - along
	corner = (np.hypot(np.maximum(qx, 0.0) / BLAZE_CORNER_X, np.maximum(qs, 0.0) / BLAZE_CORNER_S) - 1.0) * BLAZE_CORNER_X
	edge = np.maximum(np.abs(x) - half, BLAZE_BOTTOM - along)
	low = np.where((qx > 0.0) & (qs > 0.0), corner, edge)
	d = np.where(along < BLAZE_BOTTOM + BLAZE_CORNER_S, low, d)
	soft = BLAZE_SOFT + (BLAZE_SOFT_TOP - BLAZE_SOFT) * u
	shape = 1.0 - smooth(-soft, soft, d)
	return facing * shape


def paint(parts, size, mask_fn):
	"""parts: list of (P, N, U, I). Returns the coverage amount (size x size)."""
	cover = np.zeros((size, size), bool)
	amount = np.zeros((size, size))
	for P, N, U, I in parts:
		uv = U * size
		for tri in I:
			a, b, c = uv[tri[0]], uv[tri[1]], uv[tri[2]]
			x0, x1 = int(np.floor(min(a[0], b[0], c[0]))) - 1, int(np.ceil(max(a[0], b[0], c[0]))) + 1
			y0, y1 = int(np.floor(min(a[1], b[1], c[1]))) - 1, int(np.ceil(max(a[1], b[1], c[1]))) + 1
			x0, y0 = max(x0, 0), max(y0, 0); x1, y1 = min(x1, size - 1), min(y1, size - 1)
			if x1 < x0 or y1 < y0: continue
			xs, ys = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
			den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
			if abs(den) < 1e-12: continue
			w0 = ((b[1] - c[1]) * (xs - c[0]) + (c[0] - b[0]) * (ys - c[1])) / den
			w1 = ((c[1] - a[1]) * (xs - c[0]) + (a[0] - c[0]) * (ys - c[1])) / den
			w2 = 1 - w0 - w1
			pad = -0.02   # cover pixel centres just outside the edge too (no seams)
			inside = (w0 >= pad) & (w1 >= pad) & (w2 >= pad)
			if not inside.any(): continue
			W = np.stack([w0[inside], w1[inside], w2[inside]], 1)
			p = W @ P[tri]
			nn = W @ N[tri]
			nn /= np.maximum(np.linalg.norm(nn, axis=1, keepdims=True), 1e-6)
			yy, xx = ys[inside].astype(int), xs[inside].astype(int)
			amount[yy, xx] = mask_fn(p, nn)
			cover[yy, xx] = True
	# Bleed painted texels outward a few pixels so filtering never reaches unpainted ones.
	for _ in range(6):
		grown = cover.copy()
		for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
			shifted = np.roll(np.roll(cover, dy, 0), dx, 1)
			src = np.roll(np.roll(amount, dy, 0), dx, 1)
			take = shifted & ~grown
			amount[take] = src[take]
			grown |= take
		cover = grown
	return amount


def save(amount, path):
	"""A grey mask: white where the marking covers the coat. The coat shader reads its texture as sRGB
	colour and blends her coat and marking colours by it (replace_texture_palette), so the amount is
	stored sRGB-encoded: it reads back as the amount itself."""
	a = np.clip(amount, 0, 1)
	encoded = np.where(a <= 0.0031308, a * 12.92, 1.055 * np.power(a, 1 / 2.4) - 0.055)
	Image.fromarray((encoded * 255 + 0.5).astype(np.uint8), "L").save(path)


def save_coat(amount, path):
	"""The coat with the marking laid over it by amount, as sRGB colour (like Image.blend_rect)."""
	a = np.clip(amount, 0, 1)[..., None]
	rgb = COAT * (1.0 - a) + MARK * a
	Image.fromarray((rgb * 255 + 0.5).astype(np.uint8), "RGB").save(path)


def main():
	probe = sys.argv[1]
	preview = sys.argv[sys.argv.index("--preview") + 1] if "--preview" in sys.argv else None
	os.makedirs(OUT, exist_ok=True)
	# 1024 px each: the soft socks need no more, and the blaze's edge holds at it (its old softness
	# came from the facing fade, not the size). The head was 2048 px RGBA baked at load (22 MB).
	body = paint([load(os.path.join(probe, "body_0.bin"))], 1024, sock_mask)
	save(body, os.path.join(OUT, "body_marks.png"))
	heads = paint([load(os.path.join(probe, "head_%d.bin" % s)) for s in range(8)], 1024, blaze_mask)
	save_coat(heads, os.path.join(OUT, "head_coat.png"))
	for old in ("body_coat.png", "head_marks.png"):
		for suffix in ("", ".import"):
			path = os.path.join(OUT, old + suffix)
			if os.path.exists(path): os.remove(path)
	if preview:
		Image.fromarray((body * 255).astype(np.uint8)).save(os.path.join(preview, "sock_mask.png"))
		Image.fromarray((heads * 255).astype(np.uint8)).save(os.path.join(preview, "blaze_mask.png"))
	print("written", OUT)


if __name__ == "__main__":
	main()
