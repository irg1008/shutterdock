#!/bin/bash
# Writes what an unsigned app may use into it, with a signature that belongs to nobody. Exporting for Apple keeps that,
# and without it the app and its widgets would come out without the folder they share.
#
#    entitle.sh path/to/Sunpier.app
set -euo pipefail
may="$(cd "$(dirname "$0")/../../ios" && pwd)/Sunpier.entitlements"
# From the inside out, since the app's signature covers its widgets.
codesign --force --sign - --entitlements "$may" "$1/PlugIns/SunpierWidgets.appex"
codesign --force --sign - --entitlements "$may" "$1"
