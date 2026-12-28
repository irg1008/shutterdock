# ShutterDock

One place to get photos off a camera over wifi, then organize and edit them.

## Goal

The final goal is a universal photo app: retrieve photos from any camera, sort them into albums, edit them, and keep several versions of the same photo, all in one place. It is for people who take a lot of photos and don't want them spread over a different app for each camera.

It will start as an app installed outside the stores, and later become an official App Store and Google Play app.

For now the scope is four cameras: Panasonic GX8, Fujifilm X30, Nikon D5300 and Nikon 1 V3. This first step tests each one from a laptop, before any app work. All four work from the laptop, and the iPhone app now supports them, tested only on simulated cameras so far.

## GX8 test

1. Take one photo with the quality set to RAW + JPEG.
2. On the GX8, start a new wifi connection for Remote Shooting & View.
3. Turn off any VPN on the laptop and join the camera's wifi. Windows will say there is no internet; stay connected.
4. Run `uv run camera-tests/gx8_test.py` (or `python camera-tests/gx8_test.py`) from this folder. If the camera asks to allow the connection, accept.
5. Go back to the normal wifi. The report and downloaded photos are in `results/`.

The script only reads from the card. `results/` holds real photos, so Git ignores it.

To finish the open GX8 checks, take a RAW + JPEG photo and then a RAW-only photo before running it. It downloads both kinds of RAW and tries to read the photo dates.

## X30 test

**About iPhones.** Fujifilm says the X30 is one of the cameras that can freeze when its app connects from newer phones (iPhone 15 Pro and 16 are on its list), and that it [won't release a fix](https://www.fujifilm-x.com/en-us/news/countermeasure-for-fujifilm-camera-remote-connection-failure/). It doesn't say whether joining the wifi is enough to cause it. The owner's iPhone joined without trouble. If a camera freezes, take the battery out.

On the laptop:

1. Take one photo with the quality set to RAW + JPEG.
2. On the X30, turn off RESIZE IMAGE FOR SMARTPHONE in the wireless settings, or photos arrive reduced to 3 MP.
3. Start WIRELESS COMMUNICATION on the X30.
4. Turn off any VPN on the laptop and join the camera's wifi.
5. Run `uv run camera-tests/x30_test.py` (or `python camera-tests/x30_test.py`) from this folder. If the camera asks to allow the connection, press OK.
6. Go back to the normal wifi. The report and photos are in `results/`.

The protocol comes from [libfuji](https://github.com/petabyt/libfuji) and [fujikit's notes](https://github.com/maam00/fujikit/blob/main/docs/FUJIFILM-PROTOCOL.md). The camera speaks PTP over TCP port 55740 at 192.168.0.1.

### What the X30 does (tested 2026-12-28)

- It keeps working when an iPhone joins its wifi, despite Fujifilm's warning.
- It answers "busy" (`0x2019`) at first, then accepts the connection.
- It reports state 6 (remote control available), version `0x20002`, and the number of photos.
- It ignores a request that arrives in the same packet as its data. Send them as two packets, with `TCP_NODELAY` on.
- Photos are numbered from 1, **newest first**. Each one's description has its name, date and dimensions, so dates need no extra download. The size is a 100 KB placeholder until property `0xD227` is set to 1.
- Only JPEGs were listed in the 30 photos checked. No RAW was offered.
- Thumbnails are 320x240, about 22 KB.
- Speed in one run: 1.9 MB/s for a 5.8 MB full-size JPEG (3.1 s), downloaded in 1 MiB pieces.

## D5300 test

1. Charge the battery and take one photo with the quality set to NEF (RAW) + JPEG.
2. On the D5300, open the setup menu and enable the wifi connection. Keep phones off its wifi.
3. Turn off any VPN on the laptop and join the camera's wifi.
4. Run `uv run camera-tests/d5300_test.py` (or `python camera-tests/d5300_test.py`) from this folder.
5. Go back to the normal wifi. The report and photos are in `results/`.

The camera speaks standard PTP/IP on port 15740 at 192.168.1.1. The starting point was a D5300 report in [ptpip-d5300](https://github.com/DethCount/ptpip-d5300). The quirks of Nikon wifi come from [airnef](https://github.com/horshack-dpreview/airnef), which is GPL: its documentation was used, not its code.

### What the D5300 does (tested 2026-12-28)

- It sends full-size JPEGs and RAW (NEF) files, although Nikon's own app is documented as JPEG only.
- Speed in one run: 1.9 MB/s for a 10.6 MB JPEG (5.6 s), 2.0 MB/s for a 23.9 MB RAW (12 s), downloaded in 1 MiB pieces.
- The list is one flat array of numbers (handles), folders included, oldest first. Each item's description has its name, date, real size and dimensions.
- A RAW + JPEG pair has the same handle except for one bit: `0x091a0308` is the NEF and `0x291a0308` the JPEG. Seen on one pair.
- The low 14 bits of a handle are the file number, which starts again in each folder, so sort by date and not by number.
- Thumbnails are 160x120 (about 9 KB). Larger previews are 640x424 (about 156 KB), with Nikon's request `0x90C4`.
- It introduces itself with its wifi module's name, not "D5300".
- If nothing answers, check the report's `laptop address`: it should start with 192.168.1. The first run failed because the laptop was still on another network.

## Nikon 1 V3 test

1. Charge the battery and take one photo with the quality set to NEF (RAW) + JPEG.
2. On the V3, turn on the wifi connection. Keep phones off its wifi.
3. Turn off any VPN on the laptop and join the camera's wifi.
4. Run `uv run camera-tests/nikon_1_v3_test.py` (or `python camera-tests/nikon_1_v3_test.py`) from this folder.
5. Go back to the normal wifi. The report and photos are in `results/`.

If the camera doesn't answer, run it again with `--host` and the default gateway shown in the report's `network.txt`.

### What the V3 does (tested 2026-12-28)

- It works like the D5300: same address, port and requests.
- A RAW of 17.5 MB took 7.5 seconds, about 2.3 MB/s.
- The preview is 1620x1080, larger than the D5300's 640x424.
- The card held only RAW photos, so a JPEG download has not been seen yet.
- It introduces itself as "WU-1", not "V3".

## iPhone app

ShutterDock, in `ios/`, connects to a camera, shows its photos newest first, and downloads JPEG, RAW or both. It also downloads videos (MOV and MP4), which play in its Library afterwards. "Get all new" downloads everything taken since the last time. Each photo shows its shutter speed, aperture, ISO, focal length, camera and lens, and the Library can group by day, month or camera. It needs iOS 26 or later.

A JPEG is always on offer. When a photo is only RAW, the app takes the full-size JPEG that Nikon keeps inside its RAW files, or converts the RAW on the iPhone.

| Brand | Wifi | Bluetooth |
| --- | --- | --- |
| Fujifilm | Works (X30) | Soon |
| Nikon | Works (D5300, 1 V3) | Soon |
| Panasonic | Works (GX8) | Soon |
| Canon, Sony, OM System, Leica, GoPro, DJI | Soon | Soon |

Photos from any other camera can be imported from an SD card or Files. The originals on the card stay where they are.

In the Library:

- **Edit** changes light, color and crop, and applies looks. It saves to the same photo, with the original kept by Apple Photos, or as a copy.
- **Looks** are LUTs in `.cube` files. The app imports them, saves your own colors as one, and exports them for other programs.
- **Share** makes a copy in a ready size (4:5, square, 9:16 or original) without the place it was taken, and remembers which photos were shared, when and with which app. Videos are shared as they are.

Downloads go to Apple Photos, into a folder named ShutterDock with one album for all downloads and the albums made in the app. They stay there if the app expires or is deleted. The app only reads from the camera.

- `ios/CameraKit` is a package with two parts: `CameraKit` talks to the cameras, and `EditKit` changes photos and reads LUTs.
- `ios/Sources` holds the screens, in five folders: `App`, `Cameras` (connecting, browsing, downloading and importing), `Library`, `Editor` and `Sharing`.
- `ios/Tests/fake_cameras.py` simulates all four cameras, with generated pictures. GitHub runs the camera tests and a walk through every screen against it, and keeps the screenshots as artifacts.
- `design/` makes the three app icons in Blender. The app lets you pick one.
- The bundle identifier still says `wificam`. Don't change it, or iOS will treat the update as a different app.

GitHub builds it on a Mac whenever `ios/` or `camera-tests/` changes on any pushed branch. To install it from Windows:

1. Open the latest "iPhone app" run in the repository's Actions tab and download the `ShutterDock` artifact. Unzip it to get `ShutterDock.ipa`.
2. Install [iTunes](https://apple.co/ms) and [iloader](https://github.com/nab138/iloader/releases).
3. Connect the iPhone by cable, open iloader, sign in and import the IPA. A separate Apple ID is safer, since iloader is a third-party tool.
4. If iOS asks, trust the certificate and turn on Developer Mode in Settings.

The app stops opening after 7 days; install it again the same way.

## Automated tests

`camera-tests/` holds one script for each camera model, and the tests of those scripts. A new camera starts with a script there, before any app work. `python -m unittest discover camera-tests` checks the scripts against simulated cameras, which the iPhone app's tests use too. That catches mistakes in the scripts, not differences in the real cameras.

## What the GX8 does (tested 2026-12-28)

- The camera must be in Remote Shooting & View. Its access reply is then `ok,<name>,remote,encrypted`; in the wrong function it says `upload` and photo requests return 404.
- It refuses or drops connections for a while after wifi starts, so the first request needs retries.
- `getstate` answers `err_unsuitable_app` until access is granted with `accctrl`.
- The photo list is flat, oldest first, with at most 50 items per request. It has no dates or file sizes.
- Photos shot as RAW + JPEG list both `DO*.JPG` and `DO*.RW2`. RAW-only photos list `DO*.RAW` instead; downloading one of those is still untested.
- Every photo has a 160x120 thumbnail (`DT*.JPG`) and a preview (`DL*.JPG`, 1440x1080 in the sample).
- Speed in one run: 1.2 MB/s for a 6.4 MB JPEG (5 s), 0.6 MB/s for a 23.9 MB RAW (41 s).
