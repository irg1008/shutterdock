"""Signs an upload with a certificate that only exists while it runs.

    certificate.py create   a key that never leaves this Mac, a certificate, a profile for the app and one for its widgets, and how to export with them
    certificate.py remove   takes the certificate and the profiles back. Apps that Apple already has stay valid.

Xcode can also sign with a certificate that Apple keeps, but App Store Connect refuses that when the
owner's name has an accent: the signature and the certificate write the letter in different ways.
https://developer.apple.com/forums/thread/843700
"""

import base64
import json
import os
import pathlib
import plistlib
import secrets
import subprocess
import sys
import time
import unicodedata
import urllib.error
import urllib.request

BUNDLES = ["com.sunpier.app", "com.sunpier.app.widgets"]
FOLDER = pathlib.Path(os.environ["RUNNER_TEMP"], "signing")
MADE = FOLDER / "made.json"


def run(*command, **options):
    """Errors say which program failed, never with which password."""
    result = subprocess.run(command, capture_output=True, **options)
    if result.returncode:
        sys.exit(f"::error::{pathlib.Path(command[0]).name} {command[1]} failed: {result.stderr.decode(errors='replace')[-300:]}")
    return result.stdout


def encoded(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def pass_for_apple():
    """A token for a few minutes. OpenSSL wraps the two numbers of a signature, and Apple wants them bare."""
    now = int(time.time())
    head = {"alg": "ES256", "kid": os.environ["KEY_ID"], "typ": "JWT"}
    body = {"iss": os.environ["ISSUER"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}
    text = b".".join(encoded(json.dumps(part).encode()) for part in (head, body))
    wrapped = run("/usr/bin/openssl", "dgst", "-sha256", "-sign", str(FOLDER / "apple.p8"), input=text)
    numbers, at = b"", 2
    for _ in range(2):
        size = wrapped[at + 1]
        numbers += wrapped[at + 2 : at + 2 + size].lstrip(b"\0").rjust(32, b"\0")
        at += 2 + size
    return (text + b"." + encoded(numbers)).decode()


def apple(method, path, body=None):
    request = urllib.request.Request("https://api.appstoreconnect.apple.com/v1" + path, method=method)
    request.add_header("Authorization", "Bearer " + pass_for_apple())
    request.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(request, body and json.dumps({"data": body}).encode(), timeout=60) as answer:
            return json.loads(answer.read() or b"{}").get("data")
    except urllib.error.HTTPError as error:
        reasons = json.loads(error.read() or b"{}").get("errors", [])
        said = "; ".join(f"{r.get('title')} {r.get('detail')}" for r in reasons)
        raise SystemExit(f"::error::Apple refused {method} {path.split('?')[0]} ({error.code}): {said}") from None


def create():
    FOLDER.mkdir(mode=0o700)
    (FOLDER / "apple.p8").write_text(os.environ["KEY"] + "\n")
    key, request, certificate, both = (str(FOLDER / name) for name in ("key.pem", "request.pem", "certificate.pem", "both.p12"))
    openssl = "/usr/bin/openssl"
    run(openssl, "req", "-new", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", request, "-subj", "/CN=Sunpier upload")

    # Apple also answers with names that only start the same.
    known = {item["attributes"]["identifier"]: item["id"] for item in apple("GET", f"/bundleIds?filter[identifier]={','.join(BUNDLES)}&limit=200")}
    for bundle in BUNDLES:
        if bundle not in known:
            sys.exit(f"::error::Create the identifier {bundle} at developer.apple.com, with the App Group group.com.sunpier.app")
    made = apple("POST", "/certificates", {
        "type": "certificates",
        "attributes": {"certificateType": "DISTRIBUTION", "csrContent": pathlib.Path(request).read_text()},
    })
    # Written down at once, so that it is taken back even if the next line fails.
    paths = [f"/certificates/{made['id']}"]
    MADE.write_text(json.dumps(paths))
    # The certificate carries the owner's name, and everyone can read the log of this run.
    for form in ("NFC", "NFD"):
        sys.stdout.write(f"::add-mask::{unicodedata.normalize(form, made['attributes']['displayName'])}\n")
    sys.stdout.flush()
    der = base64.b64decode(made["attributes"]["certificateContent"])
    names = {}
    for bundle in BUNDLES:
        profile = apple("POST", "/profiles", {
            "type": "profiles",
            "attributes": {"name": f"Upload {os.environ['GITHUB_RUN_ID']} {bundle}", "profileType": "IOS_APP_STORE"},
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": known[bundle]}},
                "certificates": {"data": [{"type": "certificates", "id": made["id"]}]},
            },
        })
        # The certificate goes last.
        paths.insert(0, f"/profiles/{profile['id']}")
        MADE.write_text(json.dumps(paths))
        content = base64.b64decode(profile["attributes"]["profileContent"])
        # Apple's own answer to an app without its group comes only after the upload.
        if b"group.com.sunpier.app" not in content:
            sys.exit(f"::error::Turn on App Groups for {bundle} at developer.apple.com, and choose group.com.sunpier.app")
        names[bundle] = profile["attributes"]["uuid"]
        for place in ("Library/MobileDevice", "Library/Developer/Xcode/UserData"):
            folder = pathlib.Path.home() / place / "Provisioning Profiles"
            folder.mkdir(parents=True, exist_ok=True)
            (folder / f"{names[bundle]}.mobileprovision").write_bytes(content)

    password, keychain = secrets.token_hex(16), str(FOLDER / "upload.keychain-db")
    run(openssl, "x509", "-inform", "der", "-out", certificate, input=der)
    run(openssl, "pkcs12", "-export", "-inkey", key, "-in", certificate, "-out", both, "-passout", f"pass:{password}")
    fingerprint = run(openssl, "x509", "-in", certificate, "-noout", "-fingerprint", "-sha1").decode().split("=")[1].strip().replace(":", "")
    run("security", "create-keychain", "-p", password, keychain)
    run("security", "set-keychain-settings", "-lut", "3600", keychain)
    run("security", "unlock-keychain", "-p", password, keychain)
    run("security", "import", both, "-k", keychain, "-P", password, "-T", "/usr/bin/codesign")
    run("security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", password, keychain)
    others = [line.strip().strip('"') for line in run("security", "list-keychains", "-d", "user").decode().splitlines()]
    run("security", "list-keychains", "-d", "user", "-s", keychain, *others)

    team = os.environ["TEAM"]
    (FOLDER / "export.plist").write_bytes(plistlib.dumps({
        "method": "app-store-connect", "destination": "export", "teamID": team, "manageAppVersionAndBuildNumber": False,
        "signingStyle": "manual", "signingCertificate": fingerprint, "provisioningProfiles": names,
    }))
    # Whose app it is, by the number of the team: the usual way is by name, which an accent breaks.
    (FOLDER / "owner.txt").write_text(
        f'designated => anchor apple generic and certificate leaf[subject.OU] = "{team}"'
        " and certificate 1[field.1.2.840.113635.100.6.2.1] /* exists */\n"
    )
    (FOLDER / "certificate.txt").write_text(fingerprint)


def remove():
    failed = False
    for path in json.loads(MADE.read_text()) if MADE.exists() else []:
        try:
            apple("DELETE", path)
        except SystemExit as error:
            sys.stdout.write(f"{error}\n")
            failed = True
    sys.exit("::error::Remove what is left at developer.apple.com, under Certificates and Profiles" if failed else 0)


{"create": create, "remove": remove}[sys.argv[1]]()
