"""Check whether photos can be listed and downloaded from a Nikon D5300 over wifi.

Read-only: it never deletes or changes a photo and never takes one. Needs only Python.
The camera speaks standard PTP/IP. The Nikon quirks come from airnef's documentation
(https://github.com/horshack-dpreview/airnef) and a D5300 report in ptpip-d5300
(https://github.com/DethCount/ptpip-d5300).
"""

import struct
import sys
import time

from gx8_test import Report, TestFailed, main
from x30_test import (
    CLIENT_NAME,
    CLOSE_SESSION,
    GET_THUMB,
    OK,
    OPEN_SESSION,
    Refused,
    attempt,
    describe,
    fetch_photo,
    jpeg_dimensions,
    open_connection,
    read_packet,
    save_name,
    save_photo,
)

CAMERA_HOST = "192.168.1.1"
PORT = 15740
# Describing the first photos after switching the camera on can be slow.
REPLY_WAIT = 30
CLIENT_ID = bytes.fromhex("4d4549300100100080010a1b2c3d4e5f")
SAMPLE = 15

# Packet types
INTRODUCE, INTRODUCED = 1, 2
OPEN_EVENTS, EVENTS_OPEN = 3, 4
REQUEST, RESPONSE = 6, 7
DATA_START, DATA, DATA_END = 9, 10, 12
PROBE, PROBE_REPLY = 13, 14

# Operations
GET_DEVICE_INFO = 0x1001
GET_STORAGE_IDS = 0x1004
GET_HANDLES = 0x1007
GET_PREVIEW = 0x90C4


def packet(kind, body=b""):
    return struct.pack("<II", 8 + len(body), kind) + body


class Camera:
    def __init__(self, report, host):
        self.report = report
        self.host = host
        self.transaction = 0
        self.session_started = None
        self.events = None
        self.connection = open_connection(report, host, PORT)
        self.connection.settimeout(REPLY_WAIT)

    def exchange(self, connection, kind, body, expected):
        connection.sendall(packet(kind, body))
        reply = read_packet(connection)
        self.report.log(f"  packet {kind} -> {reply.hex()}")
        (answered,) = struct.unpack_from("<I", reply)
        if answered != expected:
            raise TestFailed(
                f"The camera refused the connection (answer {answered} to {kind}). Turn its wifi "
                "off and on, make sure no phone is connected to it, and try again."
            )
        return reply[4:]

    def start(self):
        name = (CLIENT_NAME + "\0").encode("utf-16-le")
        body = CLIENT_ID + name + struct.pack("<I", 0x00010000)
        reply = self.exchange(self.connection, INTRODUCE, body, INTRODUCED)
        (number,) = struct.unpack_from("<I", reply)
        self.report.say(f"  Connected to {reply[20:].decode('utf-16-le', 'replace').split(chr(0))[0]}")

        self.events = open_connection(self.report, self.host, PORT)
        self.events.settimeout(REPLY_WAIT)
        self.exchange(self.events, OPEN_EVENTS, struct.pack("<I", number), EVENTS_OPEN)
        # Without this, Nikon cameras can hang when the session opens.
        self.exchange(self.events, PROBE, b"", PROBE_REPLY)

        try:
            self.request(OPEN_SESSION, number or 1)
        except Refused:
            if number in (0, 1):
                raise
            self.request(OPEN_SESSION, 1)
        self.session_started = time.monotonic()

    def request(self, code, *params):
        number = self.transaction
        self.transaction += 1
        shown = " ".join(f"{value:#x}" for value in params)
        self.report.log(f"  {code:#x} {shown}")
        self.connection.sendall(
            packet(REQUEST, struct.pack(f"<IHI{len(params)}I", 1, code, number, *params))
        )
        received = bytearray()
        while True:
            reply = read_packet(self.connection)
            (kind,) = struct.unpack_from("<I", reply)
            if kind in (DATA, DATA_END):
                received += reply[8:]
            elif kind == RESPONSE:
                reply_code, reply_number = struct.unpack_from("<HI", reply, 4)
                break
            elif kind == PROBE:
                self.connection.sendall(packet(PROBE_REPLY))
            elif kind != DATA_START:
                raise ConnectionError(f"unexpected packet type {kind}")
        if reply_number != number:
            raise ConnectionError(f"reply {reply_number} doesn't match request {number}")
        preview = received[:200].hex() + ("..." if len(received) > 200 else "")
        self.report.log(f"    -> {reply_code:#x}, {len(received)} bytes {preview}")
        if reply_code != OK:
            raise Refused(f"the camera answered {reply_code:#x} to {code:#x} {shown}")
        return bytes(received)

    def numbers(self, code, *params):
        """Return a request's answer as a list of numbers."""
        data = self.request(code, *params)
        count = struct.unpack_from("<I", data)[0] if len(data) >= 4 else 0
        if len(data) < 4 + 4 * count:
            raise Refused(f"the list for {code:#x} is cut short")
        return struct.unpack_from(f"<{count}I", data, 4)

    def close(self):
        try:
            if self.session_started is not None:
                # Ending a session within a second can leave Nikon wifi stuck.
                time.sleep(max(0, 1 - (time.monotonic() - self.session_started)))
                self.connection.settimeout(5)
                self.request(CLOSE_SESSION)
        except (OSError, Refused) as error:
            self.report.log(f"  Could not say goodbye: {error!r}")
        finally:
            for connection in (self.events, self.connection):
                if connection:
                    connection.close()


def log_camera_details(camera):
    """Save what the camera says it can do, for building the app later."""
    try:
        camera.request(GET_DEVICE_INFO)
    except Refused as error:
        camera.report.log(f"  No camera details: {error}")


def list_photos(camera):
    """Describe a sample of the photos, including the newest ones."""
    handles = []
    for storage in camera.numbers(GET_STORAGE_IDS):
        # The lower half is zero when a slot has no card.
        if storage & 0xFFFF:
            handles += camera.numbers(GET_HANDLES, storage, 0, 0)
    if not handles:
        raise TestFailed("Connected, but the camera listed no photos. Is the card in?")

    # On other Nikons the low bits are the file number, and a RAW and its JPEG share it.
    by_number = sorted(handles, key=lambda handle: handle & 0x3FFF)
    sample = dict.fromkeys(handles[:5] + handles[-SAMPLE:] + by_number[-SAMPLE:])
    photos = []
    for handle in sample:
        try:
            photo = describe(camera, handle)
        except Refused as error:
            camera.report.log(f"  item {handle:#x}: {error}")
            continue
        camera.report.log(f"  {handle:#x} {photo}")
        if photo.kind != "other":
            photos.append(photo)
    counts = {}
    for photo in photos:
        counts[photo.kind] = counts.get(photo.kind, 0) + 1
    camera.report.say(
        f"  {len(handles)} items on the card, folders included; in the {len(sample)} checked: {counts}"
    )
    photos.sort(key=lambda photo: (photo.date, photo.name), reverse=True)
    if photos:
        camera.report.say(f"  Newest checked: {photos[0].name}, date {photos[0].date or 'not given'}")
    return photos


def download_small(camera, label, code, photo):
    data = camera.request(code, photo.handle)
    if not data.startswith(b"\xff\xd8\xff"):
        camera.report.say(f"  {label}: not a JPEG (starts with {data[:8]!r})")
        return False
    camera.report.save(f"{label}-{save_name(photo)}.jpg", data)
    camera.report.say(f"  {label}: OK, {len(data) / 1000:.0f} KB, {jpeg_dimensions(data)}")
    return True


def download(camera, photo):
    return save_photo(camera.report, photo, *fetch_photo(camera, photo))


def run(report: Report, host):
    report.say("1. Connecting")
    camera = Camera(report, host)
    try:
        camera.start()
        log_camera_details(camera)
        report.say("2. Listing photos (can take a minute)")
        photos = list_photos(camera)
        if not photos:
            raise TestFailed("The camera listed items, but none of those checked was a photo.")

        report.say("3. Downloading one of each")
        results = {}
        for label, code in (("thumbnail", GET_THUMB), ("preview", GET_PREVIEW)):
            results[label] = attempt(report, label, download_small, camera, label, code, photos[0])
        for kind in ("JPEG", "RAW"):
            photo = next((photo for photo in photos if photo.kind == kind), None)
            if photo is None:
                report.say(f"  {kind}: none in the photos checked")
            results[kind] = photo is not None and attempt(report, kind, download, camera, photo)
    except (Refused, OSError) as error:
        raise TestFailed(f"The conversation with the camera broke: {error}") from error
    finally:
        camera.close()

    report.say()
    report.say("Summary")
    for kind, worked in results.items():
        report.say(f"  {kind:<10} {'works' if worked else 'did not work'}")
    return results["JPEG"]


if __name__ == "__main__":
    sys.exit(main(run, CAMERA_HOST, __doc__))
