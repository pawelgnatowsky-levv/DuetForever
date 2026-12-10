#!/usr/bin/env python3
"""Generate DuetForever/Textures/Parchment.tga (512x512, uncompressed 32-bit) - aged parchment for the recipe book pages.
Clean warm cream centre with gentle clouding, softly aged brown edges and corners, very faint fibres (no specks or blotches,
so text on it stays crisp). Seeded, so the output is reproducible.
Usage: python3 scripts/gen_parchment.py [out.tga] [out.png]"""
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

N = 512
SEED = 540
rng = np.random.default_rng(SEED)


def noise(octave_cells):
    """Smooth value noise in 0..1: a small random grid upscaled bicubically."""
    g = rng.random((octave_cells, octave_cells)).astype(np.float32)
    im = Image.fromarray((g * 255).astype(np.uint8)).resize((N, N), Image.BICUBIC)
    return np.asarray(im, dtype=np.float32) / 255.0


def fbm(base=4, octaves=6, gain=0.55):
    tot, amp, norm = np.zeros((N, N), np.float32), 1.0, 0.0
    for o in range(octaves):
        tot += amp * noise(base * 2 ** o)
        norm += amp
        amp *= gain
    tot /= norm
    return (tot - tot.min()) / (tot.max() - tot.min())


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
u, v = (xx + 0.5) / N, (yy + 0.5) / N

# base colour: warm tan with large and fine mottling
cloud = fbm(3, 6)
fine = fbm(24, 3)
light, mid, dark = np.array([240, 219, 174]), np.array([229, 204, 158]), np.array([212, 183, 136])
t = cloud[..., None]
base = np.where(t < 0.5, mid + (dark - mid) * (0.5 - t) * 1.4, mid + (light - mid) * (t - 0.5) * 1.4)
base = base * (0.985 + 0.03 * fine[..., None])

# stains: a few faint blotches with a slightly darker rim
stain = np.zeros((N, N), np.float32)
for cx, cy, r, a in [(0.72, 0.66, 0.16, 0.05), (0.24, 0.80, 0.10, 0.04)]:
    d = np.sqrt((u - cx) ** 2 + (v - cy) ** 2) / (r * (0.75 + 0.5 * cloud))
    stain += a * (smooth(1.0, 0.2, d) * 0.6 + np.exp(-((d - 0.85) ** 2) / 0.02) * 0.5)
stain_col = np.array([150, 104, 56])
base = base + (stain_col - base) * np.clip(stain, 0, 0.45)[..., None]

# burnt edges: distance to the nearest edge, wobbled by noise so the border is irregular, corners burn deeper
wob = fbm(5, 5) - 0.5
d_edge = np.minimum(np.minimum(u, 1 - u), np.minimum(v, 1 - v))
du, dv = np.minimum(u, 1 - u), np.minimum(v, 1 - v)
d_corner = np.sqrt(du ** 2 + dv ** 2)
dist = d_edge + 0.030 * wob
burn = smooth(0.16, 0.0, dist) ** 1.9
burn = np.clip(burn + 0.22 * smooth(0.26, 0.0, d_corner + 0.05 * wob) ** 1.6, 0, 1)
rim = smooth(0.030, 0.0, dist + 0.010 * wob) ** 1.3  # darker rim
burn_col = np.array([158, 112, 62])
rim_col = np.array([112, 72, 36])
img = base + (burn_col - base) * (burn * 0.80)[..., None]
img = img + (rim_col - img) * (rim * 0.80)[..., None]
# paper fibres
fib = Image.new("L", (N, N), 0)
dr = ImageDraw.Draw(fib)
for _ in range(500):
    x0, y0 = rng.random() * N, rng.random() * N
    ang, ln = rng.random() * np.pi, 4 + rng.random() * 14
    dr.line([(x0, y0), (x0 + np.cos(ang) * ln, y0 + np.sin(ang) * ln)], fill=int(25 + rng.random() * 40), width=1)
fib = np.asarray(fib.filter(ImageFilter.GaussianBlur(0.6)), np.float32) / 255
img = img * (1 - 0.07 * fib[..., None] * (1 - burn[..., None] * 0.7))
# fine grain
img = img * (0.99 + 0.02 * rng.random((N, N, 1)))

rgb = np.clip(img, 0, 255).astype(np.uint8)
out = Image.fromarray(rgb, "RGB").convert("RGBA")
tga = sys.argv[1] if len(sys.argv) > 1 else "DuetForever/Textures/Parchment.tga"
png = sys.argv[2] if len(sys.argv) > 2 else "/tmp/parch/Parchment.png"
out.save(png)
out.save(tga, compression=None)  # uncompressed, 32-bit
back = Image.open(tga).convert("RGBA")
assert back.size == (N, N) and np.array_equal(np.asarray(back), np.asarray(out)), "TGA does not match the PNG (orientation?)"
print("ok", tga, png)
