# Camera wifi

Getting photos off a Nikon D5300, a Fujifilm X30 and a Panasonic GX8 over wifi. The goal is an iPhone app; this first step only tests the GX8 from a laptop.

## GX8 test

1. Take one photo with the quality set to RAW + JPEG.
2. On the GX8, start a new wifi connection for Remote Shooting & View.
3. Turn off any VPN on the laptop and join the camera's wifi. Windows will say there is no internet; stay connected.
4. Run `python gx8_test.py` from this folder. If the camera asks to allow the connection, accept.
5. Go back to the normal wifi. The report and downloaded photos are in `results/`.

The script only reads from the card. `results/` holds real photos, so Git ignores it.

Check the script against a simulated camera with `python -m unittest`.

## What the GX8 does (tested 2026-12-28)

- The camera must be in Remote Shooting & View. Its access reply is then `ok,<name>,remote,encrypted`; in the wrong function it says `upload` and photo requests return 404.
- It refuses or drops connections for a while after wifi starts, so the first request needs retries.
- `getstate` answers `err_unsuitable_app` until access is granted with `accctrl`.
- The photo list is flat, oldest first, with at most 50 items per request. It has no dates or file sizes.
- Photos shot as RAW + JPEG list both `DO*.JPG` and `DO*.RW2`. RAW-only photos list `DO*.RAW` instead; downloading one of those is still untested.
- Every photo has a 160x120 thumbnail (`DT*.JPG`) and a preview (`DL*.JPG`, 1440x1080 in the sample).
- Speed in one run: 1.2 MB/s for a 6.4 MB JPEG (5 s), 0.6 MB/s for a 23.9 MB RAW (41 s).
