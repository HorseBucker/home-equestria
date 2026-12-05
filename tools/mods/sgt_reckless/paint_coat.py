"""Paint Sgt. Reckless's markings (four stockings and a blaze) as overlay layers in the UV space of
the game's pony body (body.glb MareBody) and head (openpony.glb Head).

Inputs: the geometry dumps written by probe.gd (<probe>/body_0.bin, head_0..7.bin).
Outputs: mods/sgt_reckless/textures/body_marks.png and head_marks.png, RGBA: the marking colour,
with alpha for how much of it covers the coat. The pony script lays each over her coat colour at
load (reckless_pony.gd), so the coat colour can change without repainting.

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

MARK = np.array([0xEE, 0xE4, 0xDC]) / 255.0     # warm cream, between her two reference pictures

# Stockings: top height (m, rest pose) per leg pair; streaky feathered edge.
SOCK_FRONT_TOP = 0.215      # just below the knee (pony_wrist at 0.239)
SOCK_BACK_TOP = 0.300       # just below the hock (pony_legLower at 0.35)
SOCK_FADE = 0.050           # height of the soft fade at the top
SOCK_STREAK = 0.010         # how far single strokes reach up or down
LEGS = {  # leg axis (x, z) at sock height, rest pose
	"front": [(-0.068, -0.010), (0.068, -0.010)],
	"back": [(-0.072, 0.315), (0.072, 0.315)],
}

# Blaze, after the first reference picture: one soft band of even width with rounded ends, from the
# top of the snout's bridge (above the nose tip) up between the eyes, ending just past their tops.
# It is laid out along the face's own curve: s is the angle about a point inside the head (in the
# y-z plane), so the band runs on over the bend from snout to forehead without a seam.
BLAZE_CENTRE = (0.80, -0.30)  # (y, z) the angle is measured about
BLAZE_RADIUS = 0.15           # metres per radian of that angle, near the face
BLAZE_FROM_DEG = 29.0         # lower end: the top of the bridge, above the nose tip
BLAZE_TO_DEG = 56.0           # upper end: up the forehead toward the forelock
BLAZE_HALF = 0.036            # half width
BLAZE_SOFT = 0.011            # soft edge (each side of the outline)
BLAZE_END_ROUND = 2.5         # ends rounder than flat but shorter than a half circle (this squeezes them)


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
	facing = smooth(0.80, 0.50, np.abs(n[:, 0])) * np.clip(np.maximum(-n[:, 2], n[:, 1]) * 2.0, 0, 1)
	angle = np.degrees(np.arctan2(y - BLAZE_CENTRE[0], -(z - BLAZE_CENTRE[1])))
	s0 = np.radians(BLAZE_FROM_DEG) * BLAZE_RADIUS
	s1 = np.radians(BLAZE_TO_DEG) * BLAZE_RADIUS
	along = np.radians(angle) * BLAZE_RADIUS
	# Distance to the band's centre segment (a capsule): even width, round ends.
	beyond = np.maximum(np.maximum(s0 - along, along - s1), 0.0)
	d = np.hypot(x, beyond * BLAZE_END_ROUND) - BLAZE_HALF
	return facing * (1.0 - smooth(-BLAZE_SOFT, BLAZE_SOFT, d))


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
	rgba = np.zeros(amount.shape + (4,))
	rgba[..., :3] = MARK
	rgba[..., 3] = np.clip(amount, 0, 1)
	Image.fromarray((rgba * 255 + 0.5).astype(np.uint8), "RGBA").save(path)


def main():
	probe = sys.argv[1]
	preview = sys.argv[sys.argv.index("--preview") + 1] if "--preview" in sys.argv else None
	os.makedirs(OUT, exist_ok=True)
	body = paint([load(os.path.join(probe, "body_0.bin"))], 2048, sock_mask)
	save(body, os.path.join(OUT, "body_marks.png"))
	heads = paint([load(os.path.join(probe, "head_%d.bin" % s)) for s in range(8)], 1024, blaze_mask)
	save(heads, os.path.join(OUT, "head_marks.png"))
	for old in ("body_coat.png", "head_coat.png"):
		for suffix in ("", ".import"):
			path = os.path.join(OUT, old + suffix)
			if os.path.exists(path): os.remove(path)
	if preview:
		Image.fromarray((body * 255).astype(np.uint8)).save(os.path.join(preview, "sock_mask.png"))
		Image.fromarray((heads * 255).astype(np.uint8)).save(os.path.join(preview, "blaze_mask.png"))
	print("written", OUT)


if __name__ == "__main__":
	main()
