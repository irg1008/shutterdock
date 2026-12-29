"""Run x30_test against a simulated camera. This checks the script, not the real X30.

The simulated camera follows the notes in libfuji and fujikit, and is strict about order.
"""

import socket
import struct
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest.mock import patch

import x30_test


def jpeg(width, height, size):
    frame = b"\xff\xd8\xff\xc0\x00\x11\x08" + struct.pack(">HH", height, width)
    return frame + b"j" * (size - len(frame))


real_sleep = time.sleep

THUMBNAIL = jpeg(160, 120, 5_000)
FILES = [
    ("DSCF0001.JPG", 0x3801, jpeg(4000, 3000, 1_500_000), "20261227T100000"),
    ("DSCF0002.RAF", 0xB103, b"FUJIFILMCCD-RAW" + b"r" * 2_500_000, "20261228T100000"),
    ("DSCF0003.JPG", 0x3801, jpeg(4000, 3000, 2_300_000), "20261228T110000"),
]


def text(value):
    return bytes([len(value) + 1]) + (value + "\0").encode("utf-16-le")


class FakeCamera:
    def __init__(self, state=6, waits=0, files=FILES, short=False, ignore_remote=False, ports=(0, 0, 0), strict=True):
        self.state, self.waits, self.files, self.short = state, waits, files, short
        self.ignore_remote, self.strict = ignore_remote, strict
        self.properties = {0xDF01: 0, 0xDF21: 3, 0xDF22: 3, 0xD227: 0}
        if state == 6:
            self.properties |= {0xDF24: 0x20002, 0xDF25: 1}
        self.codes, self.ready, self.said_goodbye, self.last_number = [], False, False, 0
        self.command, self.event, self.video = (
            socket.create_server(("127.0.0.1", port)) for port in ports
        )
        self.live_view = False
        self.thread = threading.Thread(target=self.serve, daemon=True)
        self.thread.start()

    def ports(self):
        return [server.getsockname()[1] for server in (self.command, self.event, self.video)]

    def close(self):
        for server in (self.command, self.event, self.video):
            server.close()

    def serve(self):
        while True:
            try:
                client, _ = self.command.accept()
            except OSError:
                return
            with client:
                try:
                    self.talk(client)
                except OSError:
                    continue

    def talk(self, client):
        self.ready, self.last_number = False, 0
        hello = x30_test.read_packet(client)
        assert len(hello) == 78 and hello[4:8] == bytes.fromhex("f2e4538f"), hello
        client.sendall(struct.pack("<3I", 12, 5, 0x2019))
        assert x30_test.read_packet(client) == hello
        name = "X30".encode("utf-16-le").ljust(40, b"\0")
        client.sendall(struct.pack("<3I16x", 68, 2, 0) + name)
        while packet := client.recv(4096):
            (length,) = struct.unpack_from("<I", packet)
            if packet[4:] == b"\xff\xff\xff\xff":
                self.said_goodbye = True
                return
            kind, code, number = struct.unpack_from("<HHI", packet, 4)
            assert kind == 1 and number == self.last_number + 1
            self.last_number = number
            # The real X30 never answered a request that arrived together with its data.
            if len(packet) != length and self.strict:
                print(f"Ignored request {code:#x}: it arrived together with its data", file=sys.stderr, flush=True)
                continue
            params = struct.unpack(f"<{(length - 12) // 4}I", packet[12:length])
            sent = (packet[length:] or client.recv(4096))[12:] if code == 0x1016 else b""
            if self.ignore_remote and params == (0xDF01,) and sent == b"\x05\x00":
                continue
            self.codes.append(code)
            result, data = self.answer(code, params, sent)
            if data is not None:
                client.sendall(struct.pack("<IHHI", 12 + len(data), 2, code, number) + data)
            client.sendall(struct.pack("<IHHI", 12, 3, result, number))

    def events(self):
        if self.waits:
            self.waits -= 1
            return struct.pack("<HHI", 1, 0xDF00, 0)
        return struct.pack("<HHIHI", 2, 0xDF00, self.state, 0xD222, len(self.files))

    def answer(self, code, params, sent):
        if code == 0x1015:
            if params[0] == 0xD212:
                return 0x2001, self.events()
            value = self.properties.get(params[0])
            return 0x2001, b"" if value is None else struct.pack("<I", value)
        if code == 0x1016:
            assert len(sent) == (4 if params[0] in (0xDF22, 0xDF24, 0xDF25) else 2)
            value = int.from_bytes(sent, "little")
            self.properties[params[0]] = value
            if params[0] == 0xDF01:
                self.ready = value in (2, 11)
            return 0x2001, None
        if code == 0x101C:
            assert self.properties[0xDF01] == 5
            self.live_view = self.last_number
        if code == 0x1018:
            assert params == (self.live_view,)
        if code in (0x1008, 0x100A, 0x101B):
            if not self.ready:
                return 0x200F, None
            name, kind, content, date = self.files[params[0] - 1]
            if code == 0x100A:
                return 0x2001, THUMBNAIL
            if code == 0x101B:
                end = len(content) // 2 if self.short else len(content)
                return 0x2001, content[params[1] : min(end, params[1] + params[2])]
            size = len(content) if self.properties[0xD227] else 100_000
            info = struct.pack("<IHHIHIIIIIIIHII", 1, kind, 0, size, 0x3801, 5000, 160, 120, 4000, 3000, 24, 0, 0, 0, 0)
            return 0x2001, info + text(name) + text(date) + text("")
        return 0x2001, None


class X30Test(unittest.TestCase):
    def run_camera(self, **options):
        camera = FakeCamera(**options)
        self.addCleanup(camera.close)
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        command, event, video = camera.ports()
        with (
            patch.multiple(x30_test, COMMAND_PORT=command, EVENT_PORT=event, VIDEO_PORT=video, REPLY_WAIT=1),
            patch("x30_test.time.sleep", lambda seconds: real_sleep(min(seconds, 0.02))),
            patch("builtins.print"),
        ):
            report = x30_test.Report(Path(folder.name))
            try:
                worked = x30_test.run(report, "127.0.0.1")
            finally:
                camera.close()
                camera.thread.join(5)
                self.assertTrue(camera.said_goodbye)
                # Never delete, take a photo, or write a file.
                self.assertFalse({0x100B, 0x100C, 0x100D, 0x100E} & set(camera.codes))
                self.assertEqual(camera.properties[0xD227], 0)
        return worked, report

    def test_downloads_newest_jpeg_and_raw(self):
        worked, report = self.run_camera()
        self.assertTrue(worked)
        self.assertEqual((report.folder / "JPEG-DSCF0003.JPG").read_bytes(), FILES[2][2])
        self.assertEqual((report.folder / "RAW-DSCF0002.RAF").read_bytes(), FILES[1][2])
        log = report.path.read_text(encoding="utf-8")
        self.assertIn("JPEG size: 4000x3000", log)
        self.assertNotIn("looks reduced", log)

    def test_camera_without_remote_control(self):
        self.assertTrue(self.run_camera(state=2)[0])

    def test_falls_back_when_remote_mode_is_ignored(self):
        worked, report = self.run_camera(ignore_remote=True)
        self.assertTrue(worked)
        self.assertIn("simple viewing mode", report.path.read_text(encoding="utf-8"))

    def test_waits_for_ok_on_camera(self):
        self.assertTrue(self.run_camera(waits=3)[0])

    def test_jpeg_only_camera(self):
        worked, report = self.run_camera(files=FILES[:1])
        self.assertTrue(worked)
        self.assertIn("RAW: not offered", report.path.read_text(encoding="utf-8"))

    def test_warns_about_reduced_photos(self):
        small = [("DSCF0001.JPG", 0x3801, jpeg(2048, 1536, 500_000), "")]
        _, report = self.run_camera(files=small)
        self.assertIn("looks reduced", report.path.read_text(encoding="utf-8"))

    def test_incomplete_download_is_not_success(self):
        worked, report = self.run_camera(short=True)
        self.assertFalse(worked)
        self.assertIn("JPEG: INCOMPLETE", report.path.read_text(encoding="utf-8"))

    def test_explains_sending_mode(self):
        with self.assertRaisesRegex(x30_test.TestFailed, "sending photos"):
            self.run_camera(state=1)

    def test_empty_card(self):
        with self.assertRaisesRegex(x30_test.TestFailed, "no photos"):
            self.run_camera(files=[])


if __name__ == "__main__":
    unittest.main()
