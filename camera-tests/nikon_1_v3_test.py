"""Check whether photos can be listed and downloaded from a Nikon 1 V3 over wifi.

Read-only: it never deletes or changes a photo and never takes one. Needs only Python.
It works the same way as the D5300, so this runs the D5300's test.
"""

import sys

import d5300_test
from gx8_test import main

if __name__ == "__main__":
    sys.exit(main(d5300_test.run, d5300_test.CAMERA_HOST, __doc__))
