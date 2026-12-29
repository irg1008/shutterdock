"""Check whether photos can be listed and downloaded from a Fujifilm X30 over wifi.

Read-only: it never deletes or changes a photo and never takes one. Needs only Python.
The protocol comes from libfuji (https://github.com/petabyt/libfuji, MIT).
"""

import re
import socket
import struct
import sys
import time
from dataclasses import dataclass

from gx8_test import Report, TestFailed, collect_clues, main

CAMERA_HOST = "192.168.0.1"
COMMAND_PORT = 55740
EVENT_PORT = 55741
VIDEO_PORT = 55742
CLIENT_NAME = "CameraWifiTest"
CONNECT_WAIT = 30
# Someone may have to press OK on the camera.
ACCESS_WAIT = 60
REPLY_WAIT = 30
# The X30 ignores a request that arrives in the same packet as its data.
DATA_GAP = 0.02
CHUNK = 0x100000
# How many photos to describe at each end of the card, since the order isn't known.
SAMPLE = 15

# Operations
GET_OBJECT_INFO = 0x1008
GET_THUMB = 0x100A
OPEN_SESSION = 0x1002
CLOSE_SESSION = 0x1003
GET_PROPERTY = 0x1015
SET_PROPERTY = 0x1016
END_OPEN_CAPTURE = 0x1018
GET_PARTIAL_OBJECT = 0x101B
START_OPEN_CAPTURE = 0x101C
GET_PROPERTY_LIST = 0x902B

# Properties
EVENTS = 0xD212
PHOTO_COUNT = 0xD222
REAL_SIZES = 0xD227
PHOTO_COUNT_REMOTE = 0xD401
CAMERA_STATE = 0xDF00
CLIENT_STATE = 0xDF01
IMAGE_VERSION = 0xDF21
VIEW_VERSION = 0xDF22
REMOTE_VERSION = 0xDF24
REMOTE_VIEW_VERSION = 0xDF25

STATE_SENDING_SELECTED = 1
STATE_VIEW = 2
STATE_PC_SAVE = 3
STATE_REMOTE = 6
CLIENT_VIEW = 2
CLIENT_REMOTE = 5
CLIENT_REMOTE_VIEW = 11
# What Fujifilm's app reports, according to libfuji.
APP_REMOTE_VERSION = 0x2000C
APP_REMOTE_VIEW_VERSION = 5

OK = 0x2001
JPEG_FORMAT = 0x3801
# Fujifilm RAF, then the TIFF header that Nikon NEF files use.
RAW_STARTS = (b"FUJIFILMCCD-RAW", b"MM\x00*", b"II*\x00")


class Refused(Exception):
    """The camera answered, but not with OK."""


@dataclass
class Photo:
    handle: int
    name: str
    format: int
    size: int
    width: int
    height: int
    date: str

    @property
    def kind(self):
        if self.name.upper().endswith((".RAF", ".NEF")):
            return "RAW"
        if self.format == JPEG_FORMAT or self.name.upper().endswith((".JPG", ".JPEG")):
            return "JPEG"
        return "other"


def read_exact(connection, length):
    data = bytearray()
    while len(data) < length:
        part = connection.recv(min(length - len(data), 256 * 1024))
        if not part:
            raise ConnectionError("the camera closed the connection")
        data += part
    return bytes(data)


def read_packet(connection):
    (length,) = struct.unpack("<I", read_exact(connection, 4))
    if not 8 <= length <= 64 * 1024 * 1024:
        raise ConnectionError(f"the camera sent an impossible packet length ({length})")
    return read_exact(connection, length - 4)


def open_connection(report, host, port):
    deadline = time.monotonic() + CONNECT_WAIT
    waiting = False
    while True:
        try:
            connection = socket.create_connection((host, port), timeout=5)
            connection.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            return connection
        except OSError as error:
            report.log(f"  connection failed: {error!r}")
            if time.monotonic() > deadline:
                collect_clues(report, host)
                raise TestFailed(
                    f"The camera at {host} isn't accepting connections. Go back to your "
                    "normal wifi; the clues are saved."
                ) from error
        if not waiting:
            report.say(f"  No connection yet, retrying for {CONNECT_WAIT} seconds...")
            waiting = True
        time.sleep(2)


class Camera:
    def __init__(self, report, host):
        self.report = report
        self.host = host
        self.transaction = 0
        self.extra_connections = []
        self.values = {}
        self.connection = open_connection(report, host, COMMAND_PORT)

    def introduce(self):
        name = CLIENT_NAME.encode("utf-16-le").ljust(54, b"\0")
        request = struct.pack(
            "<7I", 82, 1, 0x8F53E4F2, 0x5D48A5AD, 0x0B7FB287, 0xD0DED5D3, 0
        ) + name
        self.connection.settimeout(ACCESS_WAIT)
        self.report.say("  Reached the camera. If it asks to allow a connection, press OK.")
        # It answers "busy" until someone presses OK on it.
        deadline = time.monotonic() + ACCESS_WAIT
        while time.monotonic() < deadline:
            self.connection.sendall(request)
            reply = read_packet(self.connection)
            self.report.log(f"  introduction reply: {reply.hex()}")
            (kind,) = struct.unpack_from("<I", reply)
            if kind == 2:
                self.connection.settimeout(REPLY_WAIT)
                return reply[24:].decode("utf-16-le", "replace").split("\0")[0]
            time.sleep(1)
        raise TestFailed("The camera refused the connection. Restart its wifi and try again.")

    def request(self, code, *params, data=None):
        self.transaction += 1
        number = self.transaction
        packet = struct.pack(f"<IHHI{len(params)}I", 12 + 4 * len(params), 1, code, number, *params)
        shown = " ".join(f"{value:#x}" for value in params)
        sent = f" data={data.hex()}" if data is not None else ""
        # Logged before sending, so that an ignored request can be told apart.
        self.report.log(f"  {code:#x} {shown}{sent}")
        self.connection.sendall(packet)
        if data is not None:
            time.sleep(DATA_GAP)
            self.connection.sendall(struct.pack("<IHHI", 12 + len(data), 2, code, number) + data)
        received = b""
        while True:
            reply = read_packet(self.connection)
            kind, reply_code, reply_number = struct.unpack_from("<HHI", reply)
            if reply_number != number:
                raise ConnectionError(f"reply {reply_number} doesn't match request {number}")
            if kind == 2:
                received = reply[8:]
            elif kind == 3:
                break
            else:
                raise ConnectionError(f"unexpected packet type {kind}")
        preview = received[:200].hex() + ("..." if len(received) > 200 else "")
        self.report.log(f"    -> {reply_code:#x}, {len(received)} bytes {preview}")
        if reply_code != OK:
            raise Refused(f"the camera answered {reply_code:#x} to {code:#x} {shown}")
        return received

    def get(self, prop):
        """Return the value of a property, or None if this camera doesn't have it."""
        try:
            data = self.request(GET_PROPERTY, prop)
        except Refused:
            return None
        return int.from_bytes(data[:4], "little") if data else None

    def set(self, prop, value, size):
        self.request(SET_PROPERTY, prop, data=value.to_bytes(size, "little"))

    def update(self):
        """Read the camera's list of changed values."""
        data = self.request(GET_PROPERTY, EVENTS)
        if len(data) >= 2:
            count = min(struct.unpack_from("<H", data)[0], (len(data) - 2) // 6)
            for index in range(count):
                prop, value = struct.unpack_from("<HI", data, 2 + 6 * index)
                self.values[prop] = value

    def close(self):
        try:
            self.connection.settimeout(5)
            self.request(CLOSE_SESSION)
            self.connection.sendall(struct.pack("<II", 8, 0xFFFFFFFF))
        except (OSError, Refused) as error:
            self.report.log(f"  Could not say goodbye: {error!r}")
        finally:
            for connection in (*self.extra_connections, self.connection):
                connection.close()


def wait_for_access(camera):
    deadline = time.monotonic() + ACCESS_WAIT
    told = False
    while True:
        camera.update()
        state = camera.values.get(CAMERA_STATE, 0)
        if state:
            return state
        if time.monotonic() > deadline:
            raise TestFailed("The camera didn't grant access. Run it again and press OK on it.")
        if not told:
            camera.report.say("  Waiting for the camera. Press OK on it to allow access.")
            told = True
        time.sleep(0.2)


def enter_remote_gallery(camera):
    """Cameras with remote control only show their photos after live view has run once."""
    camera.set(REMOTE_VERSION, APP_REMOTE_VERSION, 4)
    try:
        camera.request(GET_PROPERTY_LIST)
    except Refused as error:
        camera.report.log(f"  No property list: {error}")
    # This only opens live view. Taking a photo is a different request, never sent here.
    camera.request(START_OPEN_CAPTURE, 0, 0)
    capture = camera.transaction
    camera.update()
    time.sleep(0.1)
    for port in (EVENT_PORT, VIDEO_PORT):
        camera.extra_connections.append(socket.create_connection((camera.host, port), timeout=5))
    camera.update()
    camera.request(END_OPEN_CAPTURE, capture)

    camera.update()
    camera.set(CAMERA_STATE, STATE_REMOTE, 2)
    camera.update()
    camera.update()
    camera.set(CLIENT_STATE, CLIENT_REMOTE_VIEW, 2)
    camera.update()
    if camera.get(REMOTE_VIEW_VERSION) is not None:
        camera.set(REMOTE_VIEW_VERSION, APP_REMOTE_VIEW_VERSION, 4)
    camera.update()


def start(camera, allow_remote=True):
    """Get the camera ready to show its photos, and return how many it has."""
    name = camera.introduce()
    camera.report.say(f"  Connected to {name}")
    # The camera ignores a session opened less than 50 ms after the introduction.
    time.sleep(0.2)
    camera.request(OPEN_SESSION, 1)
    state = wait_for_access(camera)
    if state == STATE_SENDING_SELECTED:
        raise TestFailed(
            "The camera is sending photos picked on its own screen. Start wireless communication "
            "from the shooting screen or the playback menu instead."
        )
    if state == STATE_PC_SAVE:
        raise TestFailed("The camera is in PC AUTO SAVE. Use WIRELESS COMMUNICATION instead.")
    camera.get(IMAGE_VERSION)
    view_version = camera.get(VIEW_VERSION)
    remote = camera.get(REMOTE_VERSION) is not None and state == STATE_REMOTE and allow_remote
    mode = "remote control" if remote else "simple viewing"
    camera.report.say(f"  Access granted (state {state}), trying {mode} mode")

    camera.set(CLIENT_STATE, CLIENT_REMOTE if remote else CLIENT_VIEW, 2)
    camera.update()
    if remote:
        enter_remote_gallery(camera)
    elif view_version is not None:
        camera.set(VIEW_VERSION, view_version, 4)
    return camera.values.get(PHOTO_COUNT) or camera.values.get(PHOTO_COUNT_REMOTE) or 0


def read_text(data, offset):
    """Read a length-prefixed UTF-16 text, and return it with the offset after it."""
    if offset >= len(data):
        return "", offset
    end = offset + 1 + 2 * data[offset]
    return data[offset + 1 : end].decode("utf-16-le", "replace").rstrip("\0"), end


def describe(camera, handle):
    data = camera.request(GET_OBJECT_INFO, handle)
    if len(data) < 52:
        raise Refused(f"photo {handle} has a description of only {len(data)} bytes")
    name, offset = read_text(data, 52)
    date, _ = read_text(data, offset)
    return Photo(
        handle=handle,
        name=name,
        format=struct.unpack_from("<H", data, 4)[0],
        size=struct.unpack_from("<I", data, 8)[0],
        width=struct.unpack_from("<I", data, 26)[0],
        height=struct.unpack_from("<I", data, 30)[0],
        date=date,
    )


def list_photos(camera, count):
    """Describe the photos at both ends of the card."""
    handles = sorted({*range(1, min(count, SAMPLE) + 1), *range(max(1, count - SAMPLE + 1), count + 1)})
    photos = []
    for handle in handles:
        try:
            photo = describe(camera, handle)
        except Refused as error:
            camera.report.log(f"  photo {handle}: {error}")
            continue
        camera.report.log(f"  {photo}")
        photos.append(photo)
    if photos:
        for label, photo in (("First", photos[0]), ("Last", photos[-1])):
            camera.report.say(f"  {label}: {photo.name}, date {photo.date or 'not given'}")
    counts = {}
    for photo in photos:
        counts[photo.kind] = counts.get(photo.kind, 0) + 1
    camera.report.say(f"  {count} photos on the card; in the {len(photos)} checked: {counts}")
    return photos


def jpeg_dimensions(data):
    """Return the width and height in a JPEG's own header, or None."""
    offset = 2
    while offset + 9 <= len(data) and data[offset] == 0xFF:
        marker = data[offset + 1]
        if 0xC0 <= marker <= 0xCF and marker not in (0xC4, 0xC8, 0xCC):
            height, width = struct.unpack_from(">HH", data, offset + 5)
            return width, height
        offset += 2 + struct.unpack_from(">H", data, offset + 2)[0]
    return None


def save_name(photo):
    return re.sub(r"[^A-Za-z0-9._-]", "_", photo.name) or f"photo-{photo.handle}"


def download_thumbnail(camera, photo):
    data = camera.request(GET_THUMB, photo.handle)
    if not data.startswith(b"\xff\xd8\xff"):
        camera.report.say(f"  thumbnail: not a JPEG (starts with {data[:8]!r})")
        return False
    camera.report.save(f"thumbnail-{save_name(photo)}.jpg", data)
    camera.report.say(f"  thumbnail: OK, {len(data) / 1000:.0f} KB, {jpeg_dimensions(data)}")
    return True


def fetch_photo(camera, photo):
    """Return the photo's bytes and how many seconds they took."""
    data = bytearray()
    started = time.monotonic()
    while len(data) < photo.size:
        wanted = min(CHUNK, photo.size - len(data))
        part = camera.request(GET_PARTIAL_OBJECT, photo.handle, len(data), wanted)
        if not part:
            break
        data += part
    return data, max(time.monotonic() - started, 0.001)


def save_photo(report, photo, data, seconds):
    """Save a photo and return True only if it is complete and the right type."""
    target = f"{photo.kind}-{save_name(photo)}"
    report.save(target, data)
    if not data or len(data) != photo.size:
        report.say(f"  {photo.kind}: INCOMPLETE, {len(data)} of {photo.size} bytes")
        return False
    if not data.startswith(RAW_STARTS if photo.kind == "RAW" else b"\xff\xd8\xff"):
        report.say(f"  {photo.kind}: not a {photo.kind} file (starts with {bytes(data[:8])!r})")
        return False
    megabytes = len(data) / 1_000_000
    speed = f"{megabytes:.1f} MB in {seconds:.1f} s ({megabytes / seconds:.1f} MB/s)"
    report.say(f"  {photo.kind}: OK, {speed} -> {target}")
    if photo.kind == "JPEG" and (size := jpeg_dimensions(data)):
        report.say(f"  JPEG size: {size[0]}x{size[1]}")
    return True


def download(camera, photo):
    """Download one photo and return True only if it is complete and the right type."""
    camera.update()
    # Without this the camera reports every photo as about 100 KB.
    camera.set(REAL_SIZES, 1, 2)
    try:
        photo = describe(camera, photo.handle)
        data, seconds = fetch_photo(camera, photo)
    finally:
        camera.update()
        camera.set(REAL_SIZES, 0, 2)
    if not save_photo(camera.report, photo, data, seconds):
        return False
    if photo.kind == "JPEG" and (size := jpeg_dimensions(data)) and max(size) < 3000:
        camera.report.say(
            "  That looks reduced. On the camera, turn off RESIZE IMAGE FOR SMARTPHONE in "
            "the wireless settings and run this again."
        )
    return True


def attempt(report, label, action, *args):
    """Run one download, so that a refused one doesn't stop the others."""
    try:
        return action(*args)
    except Refused as error:
        report.say(f"  {label}: FAILED ({error})")
        return False


def run(report: Report, host):
    report.say("1. Connecting")
    camera = Camera(report, host)
    try:
        try:
            count = start(camera)
        except (Refused, OSError) as error:
            report.say(f"  That didn't work ({error}). Reconnecting in simple viewing mode...")
            camera.close()
            time.sleep(2)
            camera = Camera(report, host)
            count = start(camera, allow_remote=False)
        report.say("2. Listing photos")
        if not count:
            raise TestFailed("Connected, but the camera reported no photos.")
        photos = list_photos(camera, count)
        if not photos:
            raise TestFailed("The camera reported photos but wouldn't describe any.")

        report.say("3. Downloading one of each")
        # The date is year first, so the latest sorts last; without dates the highest handle wins.
        newest = sorted(photos, key=lambda photo: (photo.date, photo.handle), reverse=True)
        jpeg = next((photo for photo in newest if photo.kind == "JPEG"), None)
        raw = next((photo for photo in newest if photo.kind == "RAW"), None)
        results = {
            "thumbnail": attempt(report, "thumbnail", download_thumbnail, camera, jpeg or newest[0]),
        }
        for kind, photo in (("JPEG", jpeg), ("RAW", raw)):
            if photo is None:
                report.say(f"  {kind}: not offered by the camera")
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
