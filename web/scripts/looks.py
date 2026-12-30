"""Draws the photos of the website with the app's own film looks.

The numbers and the math are those of ios/CameraKit/Sources/EditKit (FilmLook, ColorEdit and Curve).
Run it from web/ after changing a look: uv run --with pillow --with numpy --with opencv-python-headless scripts/looks.py <photo>
"""

import sys

import cv2
import numpy as np
from PIL import Image, ImageOps

LUMA = np.array([0.2126, 0.7152, 0.0722])

LOOKS = {
    "harbor": (
        dict(warmth=0.12, contrast=-0.05, highlights=-0.3, shadows=0.2, saturation=-0.12),
        dict(
            all=[(0, 0.035), (0.25, 0.24), (0.75, 0.78), (1, 0.97)],
            red=[(0, 0), (0.25, 0.235), (0.75, 0.765), (1, 1)],
            blue=[(0, 0.03), (0.3, 0.31), (0.8, 0.77), (1, 0.95)],
        ),
    ),
    "postcard": (
        dict(contrast=0.35, saturation=0.18, vibrance=0.2, warmth=0.08, blacks=-0.35),
        dict(blue=[(0, 0), (0.25, 0.265), (0.75, 0.74), (1, 0.98)]),
    ),
    "matinee": (
        dict(contrast=0.15, saturation=-0.1, highlights=-0.2),
        dict(
            red=[(0, 0), (0.25, 0.2), (0.75, 0.79), (1, 1)],
            green=[(0, 0.01), (0.25, 0.255), (0.75, 0.75), (1, 0.98)],
            blue=[(0, 0.045), (0.25, 0.305), (0.75, 0.69), (1, 0.9)],
        ),
    ),
    "attic": (
        dict(contrast=-0.1, saturation=-0.25, warmth=0.2),
        dict(
            all=[(0, 0.09), (0.25, 0.28), (0.75, 0.76), (1, 0.93)],
            red=[(0, 0.02), (0.5, 0.53), (1, 1)],
            blue=[(0, 0.02), (0.5, 0.47), (1, 0.9)],
        ),
    ),
    "daybreak": (
        dict(exposure=0.12, contrast=-0.2, shadows=0.35, highlights=-0.25, saturation=-0.18, tint=0.08),
        dict(all=[(0, 0.05), (0.5, 0.54), (1, 0.98)], blue=[(0, 0.03), (0.5, 0.515), (1, 0.97)]),
    ),
    "night-bus": (
        dict(warmth=-0.3, tint=-0.08, contrast=0.2, shadows=0.1, saturation=-0.05),
        dict(red=[(0, 0), (0.3, 0.27), (0.8, 0.83), (1, 1)], blue=[(0, 0.05), (0.4, 0.43), (0.85, 0.8), (1, 0.93)]),
    ),
    "newsprint": (
        dict(saturation=-1, contrast=0.55, shadows=-0.1, whites=0.3),
        dict(all=[(0, 0.03), (0.5, 0.5), (1, 1)]),
    ),
    "silver": (
        dict(saturation=-1, contrast=0.1, shadows=0.2, highlights=-0.2),
        dict(
            all=[(0, 0.04), (0.5, 0.51), (1, 0.98)],
            red=[(0, 0.012), (0.5, 0.515), (1, 1)],
            blue=[(0, 0), (0.5, 0.485), (1, 0.965)],
        ),
    ),
}


def color(x, exposure=0, contrast=0, highlights=0, shadows=0, whites=0, blacks=0, warmth=0, tint=0, saturation=0, vibrance=0):
    light = np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4)
    light = light * 2 ** (2 * exposure) * np.array([1 + 0.25 * warmth, 1 - 0.15 * tint, 1 - 0.25 * warmth])
    x = np.where(light <= 0.0031308, light * 12.92, 1.055 * np.maximum(light, 1e-9) ** (1 / 2.4) - 0.055)
    luma = np.minimum(1, x @ LUMA)[..., None]
    rest = 1 - luma
    lifted = luma + 0.9 * shadows * luma * rest**3 + 0.9 * highlights * luma**3 * rest
    x = np.clip(x * np.where(luma > 0, lifted / np.maximum(luma, 1e-9), 1), 0, 1)
    x = np.clip(x + 0.15 * whites * x**4 + 0.12 * blacks * (1 - x) ** 4, 0, 1)
    x = x + 0.8 * contrast * x * (1 - x) * (2 * x - 1)
    grey = (x @ LUMA)[..., None]
    high = x.max(-1, keepdims=True)
    colorfulness = np.where(high > 0, (high - x.min(-1, keepdims=True)) / np.maximum(high, 1e-9), 0)
    return np.clip(grey + (x - grey) * (1 + saturation) * (1 + vibrance * (1 - colorfulness)), 0, 1)


def curve(x, points):
    px, py = np.array(points, float).T
    steps = np.diff(py) / np.maximum(np.diff(px), 1e-4)
    inner = [0 if a * b <= 0 else (a + b) / 2 for a, b in zip(steps, steps[1:])]
    slopes = np.array([steps[0], *inner, steps[-1]])
    for i, step in enumerate(steps):
        if step == 0:
            slopes[i] = slopes[i + 1] = 0
            continue
        length = np.hypot(slopes[i] / step, slopes[i + 1] / step)
        if length > 3:
            slopes[i : i + 2] *= 3 / length
    i = np.clip(np.searchsorted(px, x) - 1, 0, len(px) - 2)
    width = np.diff(px)[i]
    t = np.clip((x - px[i]) / width, 0, 1)
    y = (2 * t**3 - 3 * t**2 + 1) * py[i] + (t**3 - 2 * t**2 + t) * width * slopes[i]
    return np.clip(y + (3 * t**2 - 2 * t**3) * py[i + 1] + (t**3 - t**2) * width * slopes[i + 1], 0, 1)


def look(x, light, curves):
    x = color(x, **light)
    x = curve(x, curves.get("all", [(0, 0), (1, 1)]))
    return np.stack([curve(x[..., i], curves.get(name, [(0, 0), (1, 1)])) for i, name in enumerate(("red", "green", "blue"))], -1)


def save(image, name, widths=(1400, 700), **options):
    for width in widths:
        size = (width, round(image.height * width / image.width))
        suffix = "" if width == widths[0] else f"-{width}"
        image.resize(size, Image.LANCZOS).save(f"public/photos/{name}{suffix}.webp", method=6, **{"quality": 80, **options})


def without_sky(photo):
    """The mountains and everything before them, so that the name can stand behind the peak."""
    scale = photo.width / 1000
    area = lambda *points: np.array([[x * scale, y * scale] for x, y in points], np.int32)
    # Surely sky and surely land, roughly, for this one photo. The edge is somewhere between the two.
    sky = area((0, 0), (1000, 0), (1000, 150), (960, 155), (900, 215), (840, 250), (720, 280), (690, 275), (605, 232),
               (570, 275), (520, 370), (480, 420), (400, 475), (330, 470), (200, 435), (0, 385))
    land = area((0, 425), (130, 450), (330, 520), (420, 505), (500, 470), (560, 350), (605, 270), (680, 315), (730, 315),
                (850, 275), (910, 240), (985, 185), (1000, 185), (1000, 1094), (0, 1094))
    parts = np.full((photo.height, photo.width), cv2.GC_PR_BGD, np.uint8)
    cv2.fillPoly(parts, [land], cv2.GC_FGD)
    cv2.fillPoly(parts, [sky], cv2.GC_BGD)
    pixels = cv2.cvtColor(np.asarray(photo), cv2.COLOR_RGB2BGR)
    cv2.grabCut(pixels, parts, None, np.zeros((1, 65)), np.zeros((1, 65)), 6, cv2.GC_INIT_WITH_MASK)
    kept = np.isin(parts, (cv2.GC_FGD, cv2.GC_PR_FGD)).astype(np.uint8) * 255
    # Only the largest piece of each, so that no crumbs of cloud stay and no holes.
    for _ in range(2):
        _, pieces, sizes, _ = cv2.connectedComponentsWithStats(kept)
        kept = 255 - np.where(pieces == 1 + np.argmax(sizes[1:, cv2.CC_STAT_AREA]), 255, 0).astype(np.uint8)
    kept = cv2.GaussianBlur(cv2.erode(kept, np.ones((3, 3))), (0, 0), 1.1)
    return Image.fromarray(np.dstack([np.asarray(photo), kept]))


photo = ImageOps.exif_transpose(Image.open(sys.argv[1])).convert("RGB")
save(photo, "original", quality=84)
save(without_sky(photo), "front", quality=86, alpha_quality=95)
pixels = np.asarray(photo, float) / 255
drawn = {name: Image.fromarray((look(pixels, light, curves) * 255).round().astype("uint8")) for name, (light, curves) in LOOKS.items()}
for name, image in drawn.items():
    save(image, name, quality=76)

# One photo with a strip of each look, twice as wide as high.
strips = photo.copy()
part = photo.width / len(drawn)
for place, image in enumerate(drawn.values()):
    left, right = round(place * part), round((place + 1) * part)
    strips.paste(image.crop((left, 0, right, photo.height)), (left, 0))
top = round((photo.height - photo.width / 2) * 0.34)
save(strips.crop((0, top, photo.width, top + photo.width // 2)), "strips", quality=82)
