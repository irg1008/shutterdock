"""Run gx8_test against a simulated camera. This checks the script, not the real GX8."""

import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch
from xml.sax.saxutils import escape

import gx8_test

JPEG = b"\xff\xd8\xff" + b"j" * 200_000
RAW = b"IIU\x00" + b"r" * 400_000


class FakeCamera(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, body, status=200, length=None):
        self.send_response(status)
        self.send_header("Content-Length", str(length or len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        camera = self.server
        if self.path.startswith("/cam.cgi"):
            camera.commands.append(self.path)
            if "accctrl" in self.path and camera.pending:
                camera.pending -= 1
                return self.reply(b"<camrply><result>ok_under_research</result></camrply>")
            if "accctrl" in self.path:
                return self.reply(f"ok,GX8-TEST,{camera.function},encrypted".encode())
            return self.reply(b"<camrply><result>ok</result></camrply>")
        if self.path.endswith(".RAW"):
            return self.reply(RAW)
        if self.path.endswith(".RW2"):
            return self.reply(RAW) if camera.has_raw else self.reply(b"", 404)
        self.reply(JPEG, length=len(JPEG) + 10 if camera.truncate else None)

    def do_HEAD(self):
        self.send_response(200)
        self.send_header("X-REC_DATE_TIME", "2026-12-28T12:00:00")
        self.end_headers()

    def do_POST(self):
        self.rfile.read(int(self.headers["Content-Length"]))
        base = f"http://127.0.0.1:{self.server.server_port}"
        names = ["DT0001.JPG", "DL0001.JPG", "DO0001.JPG"]
        if self.server.list_raw:
            names.append("DO0001.RW2")
        if self.server.raw_only:
            names.append("DO0002.RAW")
        res = "".join(f'<res protocolInfo="http-get:*:x:*">{base}/{name}</res>' for name in names)
        didl = f'<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/"><item id="1">{res}</item></DIDL-Lite>'
        self.reply(
            f"<Envelope><Result>{escape(didl)}</Result><TotalMatches>1</TotalMatches></Envelope>".encode()
        )


class Gx8Test(unittest.TestCase):
    def run_camera(
        self, pending=0, has_raw=True, list_raw=True, truncate=False, function="remote", raw_only=False
    ):
        server = ThreadingHTTPServer(("127.0.0.1", 0), FakeCamera)
        server.commands, server.pending, server.function = [], pending, function
        server.raw_only = raw_only
        server.has_raw, server.list_raw, server.truncate = has_raw, list_raw, truncate
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        port = server.server_port
        with (
            patch.multiple(gx8_test, API_PORT=port, BROWSE_PORT=port),
            patch("gx8_test.time.sleep"),
            patch("builtins.print"),
        ):
            report = gx8_test.Report(Path(folder.name))
            worked = gx8_test.run(report, "127.0.0.1")
        self.assertIn("recmode", server.commands[-1])
        return worked, report.path.read_text(encoding="utf-8")

    def test_downloads_everything(self):
        worked, text = self.run_camera()
        self.assertTrue(worked)
        self.assertEqual(text.count(" OK, "), 4)

    def test_downloads_raw_only_photo_and_reads_dates(self):
        text = self.run_camera(raw_only=True)[1]
        self.assertIn("RAW-only: OK", text)
        self.assertEqual(text.count("Date: 2026-12-28T12:00:00"), 2)

    def test_waits_for_approval(self):
        self.assertTrue(self.run_camera(pending=2)[0])

    def test_explains_wrong_wifi_function(self):
        with self.assertRaisesRegex(gx8_test.TestFailed, "'upload' mode"):
            self.run_camera(function="upload")

    def test_finds_unlisted_raw(self):
        text = self.run_camera(list_raw=False)[1]
        self.assertIn("RAW: OK", text)

    def test_reports_missing_raw(self):
        worked, text = self.run_camera(list_raw=False, has_raw=False)
        self.assertTrue(worked)
        self.assertIn("RAW: FAILED", text)

    def test_incomplete_download_is_not_success(self):
        worked, text = self.run_camera(truncate=True)
        self.assertFalse(worked)
        self.assertIn("JPEG: INCOMPLETE", text)

    def test_unreachable_camera(self):
        with (
            tempfile.TemporaryDirectory() as folder,
            patch.multiple(gx8_test, API_PORT=1, CONNECT_WAIT=0),
            patch("builtins.print"),
            self.assertRaisesRegex(gx8_test.TestFailed, "isn't accepting connections"),
        ):
            gx8_test.run(gx8_test.Report(Path(folder)), "127.0.0.1")


if __name__ == "__main__":
    unittest.main()
