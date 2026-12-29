"""Draw the logo, the app icons and their previews in the app. Run from the repository with:

uv run --with numpy --with pillow python design/icon.py [folder for a test instead of the app]
"""

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

SIZE = 1024
SCALE = 3  # Drawn larger, then made smaller for smooth edges.
SHARE = 0.66  # How much of the icon the logo fills.

STYLES = {
    # background from top to bottom, the sun, the boat, and how much they look like glass
    "Orange": (["ff9a2b", "ff7416", "f2541a"], "fff4e2", "fff4e2", 0),
    "Light": (["f6f1e7"], "ff7a1a", "1c1613", 0.45),
    "Dark": (["17130f"], "ff8a24", "fff4e2", 1),
}

# A boat at sunset. Every edge is part of a circle, and up is negative.
# Both sides of a gap are circles around one center, so the gap is as wide everywhere.
GAP = 11
TILT = 7  # degrees the bow points up
WIND = (-140, -140, 168)  # between the sun and the sail
SEAT = (0, -190, 212)  # between the sail and the hull


def smaller(circle, by):
    return (*circle[:2], circle[2] - by)


# The circles around each part, clockwise, whether the part is inside of them, and how round its corners are.
SUN = [((-9, -34, 68), True), (smaller(WIND, GAP), True)], 6
SAIL = [((0, -34, 82), True), (smaller(SEAT, GAP), True), (WIND, False)], 6
HULL = [((0, -34, 104), True), (SEAT, False)], 4


def crossings(a, b):
    (ax, ay, ar), (bx, by, br) = a, b
    away = np.array([bx - ax, by - ay], float)
    distance = np.hypot(*away)
    away /= distance
    along = (distance**2 + ar**2 - br**2) / (2 * distance)
    side = np.sqrt(ar**2 - along**2) * np.array([-away[1], away[0]])
    middle = np.array([ax, ay]) + along * away
    return middle + side, middle - side


def arcs(part):
    """The outline without its rounding, which is added as a line around it. Each arc is a circle, its start and its end."""
    edges, rounding = part
    circles = [smaller(circle, rounding if inside else -rounding) for circle, inside in edges]
    if len(circles) == 2:
        first, second = crossings(*circles)
        corners = [first, second]
    else:
        corners = []
        for i, circle in enumerate(circles):
            other, inside = circles[i - 2], edges[i - 2][1]
            found = crossings(circles[i - 1], circle)
            corners.append(next(p for p in found if (np.hypot(*(p - other[:2])) < other[2]) == inside))
    angle = np.radians(TILT)
    turn = np.array([[np.cos(angle), -np.sin(angle)], [np.sin(angle), np.cos(angle)]])
    ends = [corner @ turn for corner in corners]
    return [
        (np.array(circle[:2]) @ turn, circle[2], ends[i], ends[(i + 1) % len(ends)]) for i, circle in enumerate(circles)
    ]


def turned(center, start, end):
    """The angle where an arc starts, and how far it goes. None of them is longer than half a circle."""
    first, last = (np.arctan2(*(p - center)[::-1]) for p in (start, end))
    return first, (last - first + np.pi) % (2 * np.pi) - np.pi


def points(part):
    found = []
    for center, radius, start, end in arcs(part):
        first, way = turned(center, start, end)
        angles = first + way * np.linspace(0, 1, 500)
        found.append(center + radius * np.stack([np.cos(angles), np.sin(angles)], 1))
    return np.concatenate(found)


PARTS = [(points(part), part[1]) for part in (SUN, SAIL, HULL)]
LOW = np.min([(p - r).min(0) for p, r in PARTS], 0)
HIGH = np.max([(p + r).max(0) for p, r in PARTS], 0)


def rgb(colour):
    return np.array([int(colour[i : i + 2], 16) for i in (0, 2, 4)]) / 255


def cover(places, rounding):
    n = SIZE * SCALE
    zoom = SHARE * n / max(HIGH - LOW)
    places, r = places * zoom + n / 2 - (LOW + HIGH) / 2 * zoom, rounding * zoom
    image = Image.new("L", (n, n))
    pen = ImageDraw.Draw(image)
    pen.polygon([tuple(p) for p in places], fill=255)
    for x, y in places:
        pen.ellipse((x - r, y - r, x + r, y + r), fill=255)
    return np.asarray(image.resize((SIZE, SIZE), Image.LANCZOS))[..., None] / 255


def blurred(part, radius):
    """In fine steps. Pillow's blur has only 256 of them, which shows as bands in the light."""
    down, right = np.fft.fftfreq(SIZE)[:, None], np.fft.rfftfreq(SIZE)
    kept = np.exp(-2 * (np.pi * radius) ** 2 * (down**2 + right**2))
    return np.fft.irfft2(np.fft.rfft2(part[..., 0]) * kept, (SIZE, SIZE))[..., None]


def light(part, radius):
    """Above zero on edges that face the top left, below zero on those that face away."""
    down, right = np.gradient(blurred(part, radius)[..., 0])
    return (down * 0.8 + right * 0.6)[..., None]


def glassy(picture, part, colour, amount):
    """Lets some of the background through, with thin light along the edges, brightest at the top left."""
    y = np.linspace(0, 1, SIZE)[:, None, None]
    ink = rgb(colour)
    picture = picture * (1 - 0.20 * amount * np.roll(blurred(part, 20), 14, 0) * (1 - part))  # the shadow
    # Less see-through on black, where the colours would only turn gray.
    clear = amount * (0.06 + 0.34 * np.clip((y - 0.2) / 0.6, 0, 1)) * (0.35 + 0.65 * picture.mean(2, keepdims=True))
    body = ink * (1 - clear) + picture * clear
    body += (1 - body) * np.clip(light(part, 26) * 30, 0, 1) * 0.30 * amount  # a soft glow inside
    edge = light(part, 2) * 7 * amount
    rim = np.clip(edge, 0, 1) * 0.95 + np.clip(-edge, 0, 1) * 0.55
    body += (1 - body) * rim * (0.35 + 0.65 * ink.mean())
    return picture * (1 - part) + body.clip(0, 1) * part


def draw(background, sun, boat, glass):
    y = np.arange(SIZE) + 0.5 - SIZE / 2
    stops = np.linspace(-332, 332, len(background))
    column = np.stack([np.interp(y, stops, [rgb(c)[i] for c in background]) for i in range(3)], 1)
    picture = np.repeat(column[:, None], SIZE, 1)
    for shape, colour in zip(PARTS, (sun, boat, boat)):
        part = cover(*shape)
        picture = glassy(picture, part, colour, glass) if glass else picture * (1 - part) + rgb(colour) * part
    return Image.fromarray((picture.clip(0, 1) * 255).round().astype("uint8"))


def vector():
    lines = []
    for part in (SUN, SAIL, HULL):
        path = ""
        for center, radius, start, end in arcs(part):
            path = path or f"M{start[0]:.2f} {start[1]:.2f}"
            clockwise = int(turned(center, start, end)[1] > 0)
            path += f"A{radius:.2f} {radius:.2f} 0 0 {clockwise} {end[0]:.2f} {end[1]:.2f}"
        lines.append(f'  <path stroke-width="{2 * part[1]}" d="{path}Z"/>\n')
    wide, high = HIGH - LOW
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{LOW[0]:.2f} {LOW[1]:.2f} {wide:.2f} {high:.2f}"'
        f' fill="currentColor" stroke="currentColor" stroke-linejoin="round">\n{"".join(lines)}</svg>\n'
    )


if __name__ == "__main__":
    test = Path(sys.argv[1]) if len(sys.argv) > 1 else None
    assets = Path(__file__).parent.parent / "ios/Sources/Assets.xcassets"
    ((test or Path(__file__).parent) / "logo.svg").write_text(vector(), newline="\n")
    for name, style in STYLES.items():
        icon = draw(*style)
        if test:
            icon.save(test / f"{name}.png")
        else:
            icon.save(assets / f"AppIcon{'' if name == 'Orange' else name}.appiconset/icon.png")
            icon.save(assets / f"IconPreview{name}.imageset/icon.png")
