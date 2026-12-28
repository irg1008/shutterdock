"""Run simulated versions of all three cameras, for the app's tests and screenshots.

They reuse the strict fakes behind the laptop tests, with generated pictures as photos.
Needs Pillow. Ports: X30 55740-55742, D5300 15740, GX8 8054.
"""

import io
import math
import os
import random
import re
import struct
import sys
import threading
from http.server import ThreadingHTTPServer
from pathlib import Path
from xml.sax.saxutils import escape

from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import test_d5300_test  # noqa: E402
import test_gx8_test  # noqa: E402
import test_x30_test  # noqa: E402

PALETTES = [
    ((250, 190, 130), (120, 90, 150), (45, 40, 80)),
    ((190, 225, 245), (90, 150, 170), (25, 70, 75)),
    ((255, 220, 160), (215, 120, 80), (90, 45, 45)),
    ((60, 75, 130), (35, 45, 90), (12, 16, 40)),
    ((225, 235, 225), (130, 165, 130), (40, 75, 55)),
    ((245, 205, 215), (180, 120, 150), (80, 50, 90)),
]


def orientation(seed):
    """Some photos are taken with the camera on its side."""
    return 8 if seed % 5 == 4 else 1


def picture(seed, size=(1800, 1200), tagged=True):
    """A made-up landscape: a sky, a sun and some hills."""
    rand = random.Random(seed)
    sky, middle, front = PALETTES[seed % len(PALETTES)]
    width, height = 900, 600
    image = Image.new("RGB", (width, height))
    draw = ImageDraw.Draw(image)
    for y in range(height):
        draw.line((0, y, width, y), tuple(int(s + (255 - s) * y / height * 0.6) for s in sky))
    x, y, r = rand.randint(150, 750), rand.randint(100, 260), rand.randint(28, 60)
    draw.ellipse((x - r, y - r, x + r, y + r), (255, 246, 220))
    image = image.filter(ImageFilter.GaussianBlur(3))
    draw = ImageDraw.Draw(image)
    for layer in range(5):
        mix = layer / 4
        colour = tuple(int(m + (f - m) * mix) for m, f in zip(middle, front))
        waves = [(rand.uniform(0.003, 0.02), rand.uniform(0, 6), rand.uniform(8, 38)) for _ in range(3)]
        top = 300 + layer * 60
        ridge = [(x, top + sum(a * math.sin(f * x + p) for f, p, a in waves)) for x in range(0, width + 1, 4)]
        draw.polygon([*ridge, (width, height), (0, height)], colour)
    if orientation(seed) == 8:
        # Stored on its side, like a real camera does.
        image = image.crop((250, 0, 650, 600)).rotate(-90, expand=True)
    exif = Image.Exif()
    if tagged:
        exif[0x112] = orientation(seed)
    out = io.BytesIO()
    image.resize(size).save(out, "JPEG", quality=88, exif=exif)
    return out.getvalue()


FULL = [picture(seed) for seed in range(24)]
MEDIUM = [picture(seed, (1200, 800), tagged=False) for seed in range(24)]
SMALL = [picture(seed, (320, 214), tagged=False) for seed in range(24)]
RAW = [
    b"MM\0*" + struct.pack(">IHHHIHHI", 8, 1, 0x112, 3, 1, orientation(seed), 0, 0) + b"r" * 1_400_000
    for seed in range(24)
]
# Not checked on the real GX8: whether its thumbnails say how it was held.
TAGGED = [picture(seed, (320, 214)) for seed in range(24)]
# A real three-second clip, so that Photos accepts it, padded to need several requests.
CLIP = (Path(__file__).parent / "clip.mov").read_bytes() + struct.pack(">I4s", 1_500_008, b"free") + bytes(1_500_000)
LUMIX_RAW = b"IIU\x00" + b"r" * 1_400_000


def taken(index):
    """Newest first: a few photos a day, going back in time."""
    return f"202612{28 - index // 7:02}T{18 - index % 7:02}{(index * 17) % 60:02}00"


class X30(test_x30_test.FakeCamera):
    def __init__(self):
        files = [(f"DSCF{2350 - i}.JPG", 0x3801, FULL[i], taken(i)) for i in range(24)]
        files[5] = ("DSCF2345.MOV", 0x300D, CLIP, taken(5))
        self.originals = files
        self.copies = [
            (name, kind, content if name.endswith("MOV") else MEDIUM[i], date)
            for i, (name, kind, content, date) in enumerate(files)
        ]
        # A slow computer can read two packets as one, although the app sent them apart.
        strict = "SLOW_COMPUTER" not in os.environ
        super().__init__(files=files, ports=(55740, 55741, 55742), strict=strict)
        self.properties[0xD226] = 0

    def answer(self, code, params, sent):
        self.files = self.copies if self.properties[0xD226] == 1 else self.originals
        result, data = super().answer(code, params, sent)
        if code == 0x1008 and data:
            data += test_x30_test.text(f"Orientation:{orientation(params[0] - 1)}")
        return result, SMALL[params[0] - 1] if code == 0x100A and self.ready else data


class D5300(test_d5300_test.FakeCamera):
    def __init__(self):
        items, self.pictures = {0x111A0000: test_d5300_test.FOLDER}, {}
        for i in reversed(range(24)):
            number, seed = 776 - i, (i * 5 + 2) % 24
            self.pictures |= {0x291A0000 + number: seed, 0x091A0000 + number: seed}
            if i == 4:
                items[0x091A0000 + number] = (0x300D, f"DSC_{number:04}.MOV", CLIP, taken(i))
                continue
            # Every third photo is RAW only, as on the owner's card.
            if i % 3 != 2:
                items[0x291A0000 + number] = (0x3801, f"DSC_{number:04}.JPG", FULL[seed], taken(i))
            items[0x091A0000 + number] = (0x3000, f"DSC_{number:04}.NEF", RAW[seed], taken(i))
        super().__init__(items=items, port=15740)
        threading.Thread(target=self.keep_serving, daemon=True).start()

    def keep_serving(self):
        """The original fake stops after one connection."""
        while True:
            self.thread.join()
            self.codes, self.closed = [], False
            self.thread = threading.Thread(target=self.serve, daemon=True)
            self.thread.start()

    def look_up(self, code, params):
        result, data = super().look_up(code, params)
        if code in (0x100A, 0x90C4):
            data = SMALL[self.pictures[params[0]]]
        return result, data


class GX8(test_gx8_test.FakeCamera):
    # Oldest first. The last one has no JPEG, and the camera calls its RAW file .RAW.
    COUNT = 60

    def do_GET(self):
        if match := re.fullmatch(r"/D([TLO])(\d{4})\.JPG", self.path):
            seed = int(match[2]) % 24
            return self.reply(TAGGED[seed] if match[1] == "T" else FULL[seed])
        if self.path.endswith((".RW2", ".RAW")):
            return self.reply(LUMIX_RAW)
        if self.path.endswith(".MP4"):
            return self.reply(CLIP)
        super().do_GET()

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"])).decode()
        start, count = (
            int(re.search(rf"<{name}>(\d+)<", body)[1]) for name in ("StartingIndex", "RequestedCount")
        )
        base = f"http://127.0.0.1:{self.server.server_port}"
        items, size = "", f' size="{len(CLIP)}"'
        for number in range(self.COUNT)[start : start + min(count, 50)]:
            names = [f"DT{number:04}.JPG", f"DL{number:04}.JPG"]
            if number == self.COUNT - 1:
                names.append(f"DO{number:04}.RAW")
            elif number == self.COUNT - 4:
                # Not checked on the real GX8: how it lists videos.
                names = [f"DT{number:04}.JPG", f"DO{number:04}.MP4"]
            else:
                names += [f"DO{number:04}.JPG", f"DO{number:04}.RW2"]
            links = "".join(
                f'<res protocolInfo="http-get:*:x:*"{size if name.endswith("MP4") else ""}>{base}/{name}</res>'
                for name in names
            )
            items += f'<item id="{number}">{links}</item>'
        didl = f'<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">{items}</DIDL-Lite>'
        self.reply(
            f"<Envelope><Result>{escape(didl)}</Result><TotalMatches>{self.COUNT}</TotalMatches></Envelope>".encode()
        )


def main():
    X30()
    D5300()
    server = ThreadingHTTPServer(("127.0.0.1", 8054), GX8)
    server.commands, server.function = [], "remote"
    # Long enough for a screenshot of the app asking to accept on the camera.
    server.pending = 6 if "SLOW_COMPUTER" in os.environ else 1
    server.has_raw = server.list_raw = server.raw_only = True
    server.truncate = False
    print("ready", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
