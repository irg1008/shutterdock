"""Paint the Ocean app icon: the logo in glass over a sea in brushstrokes. Run from the repository with:

uv run --with numpy --with pillow python design/ocean.py [file for a test instead of the app]

waves.jpg is the light on a sea made with Blender's ocean modifier. The colours, the sky and the strokes are made here.
"""

import sys
from pathlib import Path

import numpy as np
from icon import PARTS, SIZE, blurred, cover, light, rgb
from PIL import Image, ImageDraw

HERE = Path(__file__).parent
HORIZON = 560
SKY = ["1d3f7d", "5a62a8", "e0708a", "ff9a56"]  # from the top to the horizon
CLOUDS = ["fff0b0", "ff9d5c", "d8618a", "5b4f97"]  # from the sun outwards
SEA = ["06244f", "0b4a80", "1484a4", "5ec4bd", "ffd49a"]  # from dark to light
SUNLIGHT, GLINT, FOAM = "ffe9a0", "ffc65a", "fff3d8"
GLASS = [("ffe07a", 0.74), ("fff4e2", 0.72), ("fff4e2", 0.74)]  # the sun, the sail and the hull, and how solid they are
# width and length of the strokes, the space between them, how much their colours vary, and
# how wrong the painting must be to get one
BRUSHES = [(46, 190, 26, 0.03, 0), (24, 120, 15, 0.05, 0.10), (12, 64, 9, 0.06, 0.16), (6, 34, 8, 0.06, 0.24)]

random = np.random.default_rng(7)
Y, X = np.mgrid[0:SIZE, 0:SIZE].astype(float)
MASKS = [cover(*part) for part in PARTS]
SUN_Y, SUN_X = np.argwhere(MASKS[0][..., 0] > 0.5).mean(0) - (10, 6)


def soft(picture, radius):
    return np.concatenate([blurred(picture[..., i : i + 1], radius) for i in range(picture.shape[2])], 2)


def noise(size, seed, ratio=1.0):
    source, total = np.random.default_rng(seed), np.zeros((SIZE, SIZE))
    for octave in range(4):
        n = size * 2**octave
        spots = Image.fromarray(source.random((int(n * ratio), n)).astype("float32"))
        total += np.asarray(spots.resize((SIZE, SIZE), Image.BICUBIC)) / 2**octave
    return (total - total.min()) / np.ptp(total)


def ramp(value, colours):
    return np.stack([np.interp(value, np.linspace(0, 1, len(colours)), [rgb(c)[i] for c in colours]) for i in range(3)], -1)


def mix(picture, colour, amount):
    return picture * (1 - amount[..., None]) + (rgb(colour) if isinstance(colour, str) else colour) * amount[..., None]


def scene():
    """What the brushes copy."""
    distance = np.hypot(X - SUN_X, Y - SUN_Y) / SIZE
    height = (Y / HORIZON).clip(0, 1)
    clouds = ((noise(3, 3, 2.2) - 0.45) * 3.2).clip(0, 1) * (1 - 0.3 * height) * 0.75
    sky = mix(ramp(height, SKY), ramp((distance * 1.5).clip(0, 1), CLOUDS), clouds)
    sky = mix(sky, SUNLIGHT, np.exp(-((distance / 0.17) ** 2)) * 0.85)

    waves = np.asarray(Image.open(HERE / "waves.jpg").resize((SIZE, SIZE - HORIZON), Image.BICUBIC)) / 255
    low, high = np.percentile(waves, (2, 98))
    waves = np.pad(((waves - low) / (high - low)).clip(0, 1), ((HORIZON, 0), (0, 0)), mode="edge")
    waves = blurred(waves[..., None], 3)[..., 0] * 1.15 - 0.05
    # Closer together towards the horizon.
    swell = 0.5 + 0.5 * np.sin(26 * np.log((Y - HORIZON).clip(6, None)) + X / 150 + noise(3, 5) * 5)
    waves = (waves.clip(0, 1) * 0.55 + swell * 0.5).clip(0, 1)
    near = ((Y - HORIZON) / (SIZE - HORIZON)).clip(0, 1)
    sea = ramp(waves * 0.75 + 0.25 * (1 - near) - 0.06, SEA)
    path = np.exp(-(((X - SUN_X - 20) / (60 + 190 * near)) ** 2)) * (waves > 0.42 - 0.12 * (1 - near))
    sea = mix(mix(sea, GLINT, path * (0.95 - 0.35 * near)), FOAM, ((waves - 0.80) * 6).clip(0, 1) * near * 0.7)
    return np.where((Y < HORIZON)[..., None], sky, sea).clip(0, 1)


def paint(goal):
    canvas = Image.new("RGB", (SIZE * 2, SIZE * 2), tuple(int(v * 255) for v in goal.mean((0, 1))))
    thickness = Image.new("L", canvas.size, 110)
    pen, relief = ImageDraw.Draw(canvas), ImageDraw.Draw(thickness)
    bends = noise(3, 11)
    around = np.arctan2(Y - SUN_Y, X - SUN_X) + np.pi / 2 + (bends - 0.5) * 1.2
    rolling = np.sin(X / 70 + Y / 38 + bends * 5) * 0.30 + (bends - 0.5) * 0.4
    angles = np.where(Y < HORIZON, around, rolling)
    inside = lambda v: int(min(max(v, 0), SIZE - 1))

    for width, length, space, variety, limit in BRUSHES:
        wanted = soft(goal, width / 3.5)
        wrong = np.abs(np.asarray(canvas.resize((SIZE, SIZE), Image.BILINEAR)) / 255 - wanted).sum(2)
        spots = [(x, y) for y in range(-10, SIZE + 10, space) for x in range(-10, SIZE + 10, space)]
        random.shuffle(spots)
        for x, y in spots:
            x, y = x + random.uniform(-space, space) * 0.7, y + random.uniform(-space, space) * 0.7
            if wrong[inside(y), inside(x)] < limit:
                continue
            colour = wanted[inside(y), inside(x)] * (1 + random.normal(0, variety)) + random.normal(0, variety * 0.6, 3)
            line, (px, py) = [], (x, y)
            for _ in range(8):
                angle = angles[inside(py), inside(px)]
                line.append((px, py))
                px, py = px + np.cos(angle) * length / 8, py + np.sin(angle) * length / 8
                if (py < HORIZON) != (y < HORIZON):
                    break
            if len(line) < 3:
                continue
            line = np.array(line)
            back = (line[-1] - line[0]) / 2
            if ((line[0] - back)[1] < HORIZON) == (y < HORIZON):
                line = line - back
            along = np.gradient(line, axis=0)
            across = np.stack([-along[:, 1], along[:, 0]], 1) / np.hypot(*along.T)[:, None]
            hairs = max(3, int(width / 2.6))
            level = random.uniform(70, 170)
            for hair in range(hairs):
                shade = random.normal(0, 1)
                first, last = random.integers(0, 2), len(line) - random.integers(0, 2)
                places = [tuple(p) for p in (line + across * (hair / (hairs - 1) - 0.5) * width)[first:last] * 2]
                if len(places) < 2:
                    continue
                thick = int(width / hairs * 3.2) + 1
                tone = (colour * (1 + shade * 0.045)).clip(0, 1) * 255
                pen.line(places, fill=tuple(int(c) for c in tone), width=thick, joint="curve")
                relief.line(places, fill=int(np.clip(level + shade * 38, 0, 255)), width=thick, joint="curve")

    small = lambda image: np.asarray(image.resize((SIZE, SIZE), Image.LANCZOS)) / 255
    return (small(canvas) * (1 + light(small(thickness)[..., None], 1.1) * 1.3).clip(0.75, 1.3)).clip(0, 1)


def glass(picture, part, colour, solid):
    """Thicker than on the other icons: it blurs and bends the painting behind it."""
    slope = blurred(part, 16)[..., 0]
    down, right = np.gradient(slope)
    bend = (1 - ((slope - 0.5) * 2).clip(0, 1)) * 1560
    y, x = ((v + d * bend).clip(0, SIZE - 1).astype(int) for v, d in ((Y, down), (X, right)))
    behind = soft(picture, 5)[y, x]
    picture = picture * (1 - 0.42 * np.roll(blurred(part, 18), 16, 0) * (1 - part))
    solid = solid * (1.06 - 0.22 * Y[..., None] / SIZE)
    body = behind * (1 - solid) + rgb(colour) * solid
    body *= 1 + (behind.mean(2, keepdims=True) - behind.mean()) * 0.45
    glow, depth, edge = light(part, 22) * 26, light(part, 7) * 16, light(part, 2.2) * 7.5
    body += (1 - body) * (glow.clip(0, 1) * 0.45 + (-glow).clip(0, 1) * 0.18)
    body *= 1 - 0.16 * (-depth).clip(0, 1)
    body += (1 - body) * (edge.clip(0, 1) + (-edge).clip(0, 1) * 0.75)
    return picture * (1 - part) + body.clip(0, 1) * part


picture = paint(scene())
for part, look in zip(MASKS, GLASS):
    picture = glass(picture, part, *look)
icon = Image.fromarray((picture.clip(0, 1) * 255).round().astype("uint8"))
if len(sys.argv) > 1:
    icon.save(sys.argv[1])
else:
    assets = HERE.parent / "ios/Sources/Assets.xcassets"
    icon.save(assets / "AppIconOcean.appiconset/icon.png")
    icon.save(assets / "IconPreviewOcean.imageset/icon.png")
