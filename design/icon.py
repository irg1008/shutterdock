"""Draw the three app icons and their previews in the app. Run from the repository with:

uv run --with numpy --with pillow python design/icon.py [folder for a test instead of the app]
"""

import sys
from pathlib import Path

import numpy as np
from PIL import Image

SIZE = 1024
SCALE = 2  # Drawn larger, then made smaller for smooth edges.

STYLES = {
    # background from top to bottom, the five lines from left to right, and whether they look like glass
    "Dark": (["17130f"], ["ffd277", "ff9a2c", "fff4e2", "f4551a", "cf3216"], True),
    "Light": (["f6f1e7"], ["ffb02e", "ff8a1c", "1c1613", "f4551a", "cf3216"], False),
    "Orange": (["ff9a2b", "ff7416", "f2541a"], ["fff4e2"] * 5, False),
}


def rgb(colour):
    return np.array([int(colour[i : i + 2], 16) for i in (0, 2, 4)]) / 255


def draw(background, colours, glass):
    n = SIZE * SCALE
    y, x = (np.mgrid[0:n, 0:n] + 0.5) / SCALE - SIZE / 2
    stops = np.linspace(-332, 332, len(background))
    picture = np.dstack([np.interp(y, stops, [rgb(c)[i] for c in background]) for i in range(3)])

    # The lines narrow like light through a lens. That curve has no kink, and lines and gaps narrow together.
    waist, length, opening = 92, 330, 1.3
    root = np.sqrt(1 + (y / length) ** 2)
    spread = 1 + opening * (root - 1)
    slope = opening * y / (length**2 * root)

    for i, colour in enumerate(colours):
        lean = (i - 2) * waist * slope
        half = 27 * spread**0.85
        across = (x - (i - 2) * waist * spread) / np.sqrt(1 + lean**2)  # distance from the middle of the line
        cover = np.clip((half - np.abs(across)) * SCALE + 0.5, 0, 1)[..., None]
        line = np.broadcast_to(rgb(colour), picture.shape)
        if glass:
            u = np.clip(across / half, -1, 1)
            shadow = np.exp(-(np.maximum(np.abs(across - 9) - half, 0) / 11) ** 2)
            picture = picture * (1 - 0.45 * shadow[..., None])
            # Rounded edges: lighter towards the lamp at the top left, and darker on the other side.
            line = line * (1 - 0.22 * np.maximum(u, 0) ** 2.5 + 0.10 * np.maximum(-u, 0) ** 2.5)[..., None]
            along = 0.30 + 0.70 * np.exp(-(((y + 330) / 260) ** 2))
            shine = 0.62 * np.exp(-(((u + 0.62) / 0.13) ** 2)) * along
            glow = 0.16 * np.exp(-(((u - 0.80) / 0.12) ** 2)) * (1.3 - along)
            line = np.clip(line + glow[..., None] * np.array([1, 0.6, 0.25]), 0, 1)
            line = line + (np.array([1, 0.98, 0.94]) - line).clip(0) * shine[..., None]
        picture = picture * (1 - cover) + line * cover

    picture = Image.fromarray((np.clip(picture, 0, 1) * 255).round().astype("uint8"))
    return picture.resize((SIZE, SIZE), Image.LANCZOS)


assets = Path(__file__).parent.parent / "ios/Sources/Assets.xcassets"
for name, style in STYLES.items():
    icon = draw(*style)
    if len(sys.argv) > 1:
        icon.save(Path(sys.argv[1]) / f"{name}.png")
    else:
        icon.save(assets / f"AppIcon{'' if name == 'Orange' else name}.appiconset/icon.png")
        icon.save(assets / f"IconPreview{name}.imageset/icon.png")
