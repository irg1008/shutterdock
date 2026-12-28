"""Check whether photos can be listed and downloaded from a Panasonic GX8 over wifi.

Read-only: it never deletes or changes anything on the card. Needs only Python.
Everything it learns goes to results/<date>/, so it can be reviewed back online.
"""

import argparse
import re
import socket
import subprocess
import sys
import time
import traceback
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path

CAMERA_HOST = "192.168.54.1"
API_PORT = 80
BROWSE_PORT = 60606
DEVICE_ID = "4D454930-0100-1000-8001-0A1B2C3D4E5F"
DEVICE_NAME = "CameraWifiTest"
# The camera may list different files depending on which app version it thinks is asking.
CLIENTS = ("LumixLink4.0", "LumixLink2.0")
CONNECT_WAIT = 30
ACCESS_WAIT = 60
# Web, Lumix browse/download, UPnP, PTP/IP and Fujifilm ports, to see what a refusing camera does offer.
CLUE_PORTS = (80, 443, 8080, 15740, 49152, 50001, 55740, 60606)
# The GX8 returns at most 50 items per request, however many are asked for.
RECENT_ITEMS = 50

# The camera is on the local network, so a system proxy must never be used.
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


class TestFailed(Exception):
    """An expected failure, with a message meant for the person running the test."""


class Report:
    def __init__(self, folder):
        self.folder = folder
        folder.mkdir(parents=True, exist_ok=True)
        self.path = folder / "report.txt"

    def say(self, text=""):
        print(text, flush=True)
        self.log(text)

    def log(self, text):
        with self.path.open("a", encoding="utf-8") as file:
            file.write(text + "\n")

    def save(self, name, data):
        (self.folder / name).write_bytes(data)


def fetch(url, data=None, headers=None, timeout=15):
    request = urllib.request.Request(url, data=data, headers=headers or {})
    with opener.open(request, timeout=timeout) as response:
        return response.read()


def command(report, host, **params):
    query = urllib.parse.urlencode(params)
    reply = fetch(f"http://{host}:{API_PORT}/cam.cgi?{query}")
    text = reply.decode("utf-8", "replace").strip()
    report.log(f"  cam.cgi?{query}\n    -> {text}")
    return text


def result_code(reply):
    match = re.search(r"<result>\s*(\w+)", reply)
    return match.group(1) if match else reply.split(",")[0].strip()


def port_state(host, port):
    try:
        with socket.create_connection((host, port), timeout=3):
            return "open"
    except ConnectionRefusedError:
        return "refused"
    except OSError as error:
        return f"no answer ({error})"


def discover(host):
    """Ask UPnP devices on the camera's network to identify themselves."""
    message = (
        "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n"
        'MAN: "ssdp:discover"\r\nMX: 2\r\nST: ssdp:all\r\n\r\n'
    ).encode()
    replies = []
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as route:
        route.connect((host, 1900))
        local_ip = route.getsockname()[0]
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as finder:
        # Without this, Windows may search a virtual network adapter instead of the wifi.
        finder.bind((local_ip, 0))
        for address in (host, "239.255.255.250"):
            finder.sendto(message, (address, 1900))
        deadline = time.monotonic() + 4
        while (left := deadline - time.monotonic()) > 0:
            finder.settimeout(left)
            try:
                data, sender = finder.recvfrom(4096)
            except TimeoutError:
                break
            except ConnectionResetError:
                continue
            replies.append(f"{sender[0]}: {data.decode('utf-8', 'replace').strip()}")
    return local_ip, replies


def collect_clues(report, host):
    report.say("  Collecting clues, about 5 seconds...")
    with ThreadPoolExecutor() as pool:
        states = list(pool.map(lambda port: port_state(host, port), CLUE_PORTS))
    for port, state in zip(CLUE_PORTS, states):
        report.log(f"  port {port}: {state}")
    try:
        local_ip, replies = discover(host)
        report.log(f"  laptop address: {local_ip}; UPnP replies: {len(replies)}")
        for reply in replies:
            report.log(reply)
    except OSError as error:
        report.log(f"  UPnP search failed: {error!r}")
    if sys.platform == "win32":
        report.save("network.txt", subprocess.run(["ipconfig", "/all"], capture_output=True).stdout)


def check_function(report, reply):
    """The third field of "ok,<camera>,<function>,<security>" is the wifi function in use."""
    fields = reply.split(",")
    function = fields[2].strip() if len(fields) > 2 else "remote"
    if function != "remote":
        raise TestFailed(
            f"The camera is in '{function}' mode, not remote control. On the camera, end the "
            "wifi connection, then choose New Connection > Remote Shooting & View."
        )


def connect(report, host):
    deadline = time.monotonic() + CONNECT_WAIT
    waiting = False
    while True:
        try:
            command(report, host, mode="getstate")
            break
        except OSError as error:
            report.log(f"  getstate failed: {error!r}")
            if time.monotonic() > deadline:
                collect_clues(report, host)
                raise TestFailed(
                    f"The camera at {host} isn't accepting connections. Go back to your normal "
                    "wifi; the clues are saved."
                ) from error
        if not waiting:
            report.say(f"  No connection yet, retrying for {CONNECT_WAIT} seconds...")
            waiting = True
        time.sleep(2)

    deadline = time.monotonic() + ACCESS_WAIT
    told = False
    while True:
        reply = command(
            report, host, mode="accctrl", type="req_acc", value=DEVICE_ID, value2=DEVICE_NAME
        )
        code = result_code(reply)
        if code == "ok":
            check_function(report, reply)
            return
        if code not in ("ok_under_research", "err_reject", "err_busy"):
            report.say(f"  Unusual access reply ({code}); carrying on to see if it works anyway.")
            return
        if time.monotonic() > deadline:
            raise TestFailed(f"The camera didn't grant access (last reply: {code}).")
        if not told:
            report.say("  Waiting for the camera. If it asks to allow a connection, choose Yes.")
            told = True
        time.sleep(1)


def local_name(element):
    return element.tag.rsplit("}", 1)[-1]


def browse(report, host, client, object_id, start, count, save_as):
    body = f"""<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
<s:Body><u:Browse xmlns:u="urn:schemas-upnp-org:service:ContentDirectory:1" xmlns:pana="urn:schemas-panasonic-com:pana">
<ObjectID>{object_id}</ObjectID><BrowseFlag>BrowseDirectChildren</BrowseFlag><Filter>*</Filter>
<StartingIndex>{start}</StartingIndex><RequestedCount>{count}</RequestedCount><SortCriteria></SortCriteria>
<pana:X_FromCP>{client}</pana:X_FromCP></u:Browse></s:Body></s:Envelope>"""
    reply = fetch(
        f"http://{host}:{BROWSE_PORT}/Server0/CDS_control",
        data=body.encode(),
        headers={
            "Content-Type": 'text/xml; charset="utf-8"',
            "SOAPAction": '"urn:schemas-upnp-org:service:ContentDirectory:1#Browse"',
            "User-Agent": "Panasonic Android/1 DM-CP",
        },
        timeout=30,
    )
    report.save(save_as, reply)
    fields = {local_name(element): element.text or "" for element in ET.fromstring(reply).iter()}
    if "Result" not in fields:
        raise TestFailed(f"The camera's photo list had no result; see {save_as}.")
    listing = ET.fromstring(fields["Result"]) if fields["Result"].strip() else []
    return listing, int(fields.get("TotalMatches") or 0)


def file_kind(url, protocol):
    name = urllib.parse.urlsplit(url).path.rsplit("/", 1)[-1].upper()
    # The GX8 lists photos shot without a JPEG as .RAW instead of .RW2.
    if name.endswith(".RAW"):
        return "RAW-only"
    if name.endswith(".RW2") or re.search(r"CAM_RAW(;|$)", protocol):
        return "RAW"
    if name.startswith("DT") or "JPEG_TN" in protocol:
        return "thumbnail"
    if name.startswith("DL") or "JPEG_LRG" in protocol:
        return "preview"
    if name.endswith((".JPG", ".JPEG")):
        return "JPEG"
    return "other"


def list_files(report, host, client):
    """Return the files of the most recent items as (kind, url), newest first."""
    _, total = browse(report, host, client, "0", 0, 1, f"list-{client}-first.xml")
    start = max(0, total - RECENT_ITEMS)
    listing, _ = browse(report, host, client, "0", start, RECENT_ITEMS, f"list-{client}.xml")
    entries = list(listing)

    folders = [entry for entry in entries if local_name(entry) == "container"]
    if folders:
        folder_id = folders[-1].get("id")
        report.log(f"  {client}: found {len(folders)} folders, opening {folder_id}")
        _, total = browse(report, host, client, folder_id, 0, 1, f"list-{client}-folder-first.xml")
        start = max(0, total - RECENT_ITEMS)
        listing, _ = browse(
            report, host, client, folder_id, start, RECENT_ITEMS, f"list-{client}-folder.xml"
        )
        entries += list(listing)

    files = []
    for entry in reversed(entries):
        for resource in entry:
            url = (resource.text or "").strip()
            if local_name(resource) == "res" and url:
                files.append((file_kind(url, resource.get("protocolInfo", "")), url))
    counts = {}
    for kind, _ in files:
        counts[kind] = counts.get(kind, 0) + 1
    report.say(f"  As {client}: {total} items on the card; recent files: {counts or 'none'}")
    return files


def looks_right(kind, head):
    # RW2 files start with "IIU\0", a Panasonic variant of the TIFF header.
    return head.startswith(b"IIU\x00" if kind.startswith("RAW") else b"\xff\xd8\xff")


def download(report, host, kind, url):
    """Download one file and return True only if it is complete and the right type."""
    parts = urllib.parse.urlsplit(url)
    if parts.scheme != "http" or parts.hostname != host:
        report.say(f"  {kind}: skipped, the address isn't on the camera ({url})")
        return False
    name = re.sub(r"[^A-Za-z0-9._-]", "_", parts.path.rsplit("/", 1)[-1]) or "file"
    target = report.folder / f"{kind}-{name}"
    received, head = 0, b""
    started = time.monotonic()
    try:
        with opener.open(url, timeout=30) as response, target.open("wb") as file:
            expected = response.headers.get("Content-Length")
            while chunk := response.read(64 * 1024):
                head = head or chunk[:8]
                file.write(chunk)
                received += len(chunk)
    except OSError as error:
        report.say(f"  {kind}: FAILED after {received} bytes ({error})")
        return False
    seconds = max(time.monotonic() - started, 0.001)
    megabytes = received / 1_000_000
    summary = f"{megabytes:.1f} MB in {seconds:.1f} s ({megabytes / seconds:.1f} MB/s)"
    if expected and received != int(expected):
        report.say(f"  {kind}: INCOMPLETE, {received} of {expected} bytes")
        return False
    if not looks_right(kind, head):
        report.say(f"  {kind}: {summary}, but it isn't a {kind} file (starts with {head!r})")
        return False
    report.say(f"  {kind}: OK, {summary} -> {target.name}")
    return True


def check_date(report, url):
    """Ask for a file's details only; a GX80 is said to include the photo's date there."""
    request = urllib.request.Request(url, method="HEAD")
    try:
        with opener.open(request, timeout=15) as response:
            headers = response.headers
    except OSError as error:
        report.say(f"  Date: the camera refused to give file details ({error})")
        return
    report.log(f"  HEAD {url}\n{headers}")
    report.say(f"  Date: {headers.get('X-REC_DATE_TIME') or 'not in the file details'}")


def raw_guess(files):
    """Guess the RAW address of the newest JPEG, for cameras that serve RAW but don't list it."""
    for kind, url in files:
        if kind == "JPEG":
            return re.sub(r"\.JPE?G$", ".RW2", url, flags=re.IGNORECASE)
    return None


def run(report, host):
    report.say("1. Connecting")
    connect(report, host)
    report.say("  Connected")

    try:
        report.say("2. Listing photos")
        command(report, host, mode="camcmd", value="playmode")
        time.sleep(1)
        command(report, host, mode="get_content_info")
        files = []
        for client in CLIENTS:
            try:
                files += list_files(report, host, client)
            except (OSError, ET.ParseError, ValueError, TestFailed) as error:
                report.say(f"  As {client}: failed ({error})")
        if not files:
            raise TestFailed("Connected, but the camera listed no files.")

        report.say("3. Downloading one of each")
        results = {}
        for kind in ("thumbnail", "preview", "JPEG", "RAW", "RAW-only"):
            url = next((url for found, url in files if found == kind), None)
            if url is None and kind == "RAW" and (url := raw_guess(files)):
                report.say("  RAW: not listed, trying a likely address")
            if url is None:
                report.say(f"  {kind}: not offered by the camera")
            results[kind] = url is not None and download(report, host, kind, url)
            if results[kind] and kind in ("JPEG", "RAW-only"):
                check_date(report, url)
    finally:
        try:
            command(report, host, mode="camcmd", value="recmode")
        except OSError as error:
            report.log(f"  Could not return to recording mode: {error!r}")

    report.say()
    report.say("Summary")
    for kind, worked in results.items():
        report.say(f"  {kind:<10} {'works' if worked else 'did not work'}")
    return results["JPEG"]


def main(run, default_host, description):
    parser = argparse.ArgumentParser(description=description.splitlines()[0])
    parser.add_argument("--host", default=default_host, help="camera address (default: %(default)s)")
    host = parser.parse_args().host
    stamp = datetime.now().strftime("%Y-%m-%d_%H-%M-%S")
    report = Report(Path(__file__).resolve().parents[1] / "results" / stamp)
    try:
        worked = run(report, host)
    except TestFailed as error:
        report.say(f"\nSTOPPED: {error}")
        worked = False
    except Exception as error:
        report.say(f"\nSTOPPED: unexpected problem ({error!r})")
        report.log(traceback.format_exc())
        worked = False
    print(f"\nResults saved in {report.folder}")
    return 0 if worked else 1


if __name__ == "__main__":
    sys.exit(main(run, CAMERA_HOST, __doc__))
