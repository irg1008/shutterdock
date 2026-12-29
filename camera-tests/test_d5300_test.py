"""Run d5300_test against a simulated camera. This checks the script, not the real D5300."""

import socket
import struct
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import patch

import d5300_test
import x30_test
from test_x30_test import jpeg, text

THUMBNAIL = jpeg(160, 120, 8_000)
PREVIEW = jpeg(640, 424, 60_000)
JPEG = jpeg(6000, 4000, 2_300_000)
RAW = b"MM\x00*" + b"r" * 3_500_000
FOLDER = (0x3001, "101D5300", b"", "")
# RAW and JPEG of the same shot share the lower bits, as on other Nikon cameras.
ITEMS = {
    0x08194000: FOLDER,
    0x09190001: (0x3801, "DSC_0001.JPG", jpeg(6000, 4000, 1_000), "20260101T100000"),
    0x09190002: (0x3801, "DSC_0002.JPG", JPEG, "20261228T100000"),
    0x09110002: (0x3000, "DSC_0002.NEF", RAW, "20261228T100000"),
}


class FakeCamera:
    def __init__(self, items=ITEMS, number=7, refuse=False, short=False, reject_number=False, port=0):
        self.items, self.number, self.refuse, self.short = items, number, refuse, short
        self.reject_number = reject_number
        self.server = socket.create_server(("127.0.0.1", port))
        self.codes, self.probed, self.closed = [], False, False
        self.thread = threading.Thread(target=self.serve, daemon=True)
        self.thread.start()

    def send(self, connection, kind, body=b""):
        connection.sendall(d5300_test.packet(kind, body))

    def serve(self):
        connection, _ = self.server.accept()
        with connection:
            hello = x30_test.read_packet(connection)
            assert hello[:4] == b"\x01\0\0\0" and hello.endswith(b"\0\0\0\0\x01\0"), hello
            if self.refuse:
                return self.send(connection, 5, struct.pack("<I", 1))
            name = "D5300\0".encode("utf-16-le")
            self.send(connection, 2, struct.pack("<I16x", self.number) + name + struct.pack("<I", 0x10000))
            events, _ = self.server.accept()
            with events:
                assert x30_test.read_packet(events) == struct.pack("<II", 3, self.number)
                self.send(events, 4)
                assert x30_test.read_packet(events) == struct.pack("<I", 13)
                self.send(events, 14)
                try:
                    while not self.closed:
                        self.answer(connection, x30_test.read_packet(connection))
                except ConnectionError:
                    pass

    def answer(self, connection, request):
        kind, phase, code, number = struct.unpack_from("<IIHI", request)
        assert (kind, phase, number) == (6, 1, len(self.codes))
        params = struct.unpack(f"<{(len(request) - 14) // 4}I", request[14:])
        self.codes.append(code)
        self.closed = code == 0x1003
        result, data = self.look_up(code, params)
        if data is not None:
            self.send(connection, 9, struct.pack("<IQ", number, len(data)))
            half = len(data) // 2
            self.send(connection, 10, struct.pack("<I", number) + data[:half])
            self.send(connection, 13)
            assert x30_test.read_packet(connection) == struct.pack("<I", 14)
            self.send(connection, 12, struct.pack("<I", number) + data[half:])
        self.send(connection, 7, struct.pack("<HI", result, number))

    def look_up(self, code, params):
        if code == 0x1002:
            return (0x201D if self.reject_number and params != (1,) else 0x2001), None
        if code == 0x1004:
            return 0x2001, struct.pack("<3I", 2, 0x00010001, 0x00020000)
        if code == 0x1007:
            assert params == (0x00010001, 0, 0)
            return 0x2001, struct.pack(f"<{len(self.items) + 1}I", len(self.items), *self.items)
        if code in (0x1008, 0x100A, 0x90C4, 0x101B):
            kind, name, content, date = self.items[params[0]]
            if code == 0x100A:
                return 0x2001, THUMBNAIL
            if code == 0x90C4:
                return 0x2001, PREVIEW
            if code == 0x101B:
                end = len(content) // 2 if self.short else len(content)
                return 0x2001, content[params[1] : min(end, params[1] + params[2])]
            info = struct.pack(
                "<IHHIHIIIIIIIHII", 0x10001, kind, 0, len(content), 0x3801, 8000, 160, 120, 6000, 4000, 24, 0, 0, 0, 0
            )
            return 0x2001, info + text(name) + text(date) + text("")
        return 0x2001, None


class D5300Test(unittest.TestCase):
    def run_camera(self, **options):
        camera = FakeCamera(**options)
        self.addCleanup(camera.server.close)
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        with (
            patch.multiple(d5300_test, PORT=camera.server.getsockname()[1], REPLY_WAIT=3),
            patch("d5300_test.time.sleep"),
            patch("builtins.print"),
        ):
            report = d5300_test.Report(Path(folder.name))
            try:
                worked = d5300_test.run(report, "127.0.0.1")
            finally:
                camera.thread.join(5)
                # Only session, listing and reading requests are allowed.
                allowed = {0x1001, 0x1002, 0x1003, 0x1004, 0x1007, 0x1008, 0x100A, 0x101B, 0x90C4}
                self.assertLessEqual(set(camera.codes), allowed)
                self.assertEqual(camera.closed, not camera.refuse)
        return worked, report

    def test_downloads_everything(self):
        worked, report = self.run_camera()
        self.assertTrue(worked)
        self.assertEqual((report.folder / "JPEG-DSC_0002.JPG").read_bytes(), JPEG)
        self.assertEqual((report.folder / "RAW-DSC_0002.NEF").read_bytes(), RAW)
        log = report.path.read_text(encoding="utf-8")
        self.assertIn("JPEG size: 6000x4000", log)
        self.assertNotIn("did not work", log)

    def test_uses_session_one_when_the_offered_number_fails(self):
        self.assertTrue(self.run_camera(reject_number=True)[0])
        self.assertTrue(self.run_camera(number=0)[0])

    def test_jpeg_only_card(self):
        items = {handle: item for handle, item in ITEMS.items() if item[0] != 0x3000}
        worked, report = self.run_camera(items=items)
        self.assertTrue(worked)
        self.assertIn("RAW: none in the photos checked", report.path.read_text(encoding="utf-8"))

    def test_incomplete_download_is_not_success(self):
        worked, report = self.run_camera(short=True)
        self.assertFalse(worked)
        self.assertIn("JPEG: INCOMPLETE", report.path.read_text(encoding="utf-8"))

    def test_refused_connection(self):
        with self.assertRaisesRegex(d5300_test.TestFailed, "no phone is connected"):
            self.run_camera(refuse=True)

    def test_empty_card(self):
        with self.assertRaisesRegex(d5300_test.TestFailed, "no photos"):
            self.run_camera(items={})


if __name__ == "__main__":
    unittest.main()
