"""Check whether photos can be listed and downloaded from a Nikon 1 V3 over wifi.

Read-only: it never deletes or changes a photo and never takes one. Needs only Python.
It starts from what works on the D5300. Nobody has confirmed that the V3 speaks the same
way, so everything it answers is saved for reading afterwards.
"""

import sys

import d5300_test
from gx8_test import main

# Where Nikon's older cameras are. The V3's own address is not confirmed: if this one doesn't
# answer, the saved network.txt shows the right one (the default gateway), to pass with --host.
CAMERA_HOST = "192.168.1.1"

if __name__ == "__main__":
    sys.exit(main(d5300_test.run, CAMERA_HOST, __doc__))
