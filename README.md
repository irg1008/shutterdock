<div align="center">

<img src="docs/images/icon.png" width="128" alt="ShutterDock's logo: a boat at sunset">

# ShutterDock

**Get photos off your camera over wifi, then sort, edit and share them.<br>One iPhone app for every brand.**

[Install](#install) · [Cameras](#cameras) · [What's new](CHANGELOG.md)

<img src="docs/images/screens.png" width="800" alt="Four screens: the cameras, a camera's photos, a lens effect with a light to drag, and a photo in a white frame">

</div>

Every camera brand has its own app, and most do one thing. ShutterDock talks to the camera directly, with no account, no ads and no cloud.

## What it does

- **Download** full-size JPEG, RAW and video. "Get all new" fetches everything since the last time.
- **JPEG from RAW.** If the camera only shot RAW, you still get a JPEG with its date and settings.
- **Edit** light, color, crop and tilt. Add looks, grain, haze, light leaks, or lens effects such as sun rays and flare from a light you drag. The original is always kept.
- **LUTs.** Import `.cube` files, save your own colors as one, and export them for other programs.
- **Share** in the size you choose, with a white or black frame and the camera settings if you like. The place it was taken stays out unless you add it.
- **Keep track.** Link each photo to its posts, write a note on it, and see every detail of how it was taken.
- **Import** from an SD card or Files, for any other camera.

Photos go to Apple Photos, so they stay yours if you delete the app. ShutterDock only reads from the camera and never changes what is on it.

## Cameras

| Brand | Wifi | Bluetooth |
| --- | --- | --- |
| Fujifilm | X30 | Soon |
| Nikon | D5300, 1 V3 | Soon |
| Panasonic | GX8 | Soon |
| Canon, Sony, OM System, Leica, GoPro, DJI | Soon | Soon |

The four models above were tested with the real camera. New features are tested on simulated cameras first. Other models of the same brands may work too: if you try one, please [open an issue](https://github.com/irg1008/shutterdock/issues) and say what happened.

[How each camera works](docs/cameras.md) has the measured speeds, the protocols and their quirks.

## Install

ShutterDock is an early version and isn't on the App Store yet. It needs iOS 26 or later. From Windows, macOS or Linux:

1. Download `ShutterDock.ipa` from the [latest release](https://github.com/irg1008/shutterdock/releases).
2. Install [iloader](https://github.com/nab138/iloader/releases). On Windows, it also needs [iTunes](https://apple.co/ms).
3. Connect the iPhone by cable, open iloader, sign in and import the file. A separate Apple ID is safer, since iloader is a third-party tool.
4. If iOS asks, trust the certificate and turn on Developer Mode in Settings.

With a free Apple ID, the app stops opening after 7 days. That is Apple's limit. Install it again the same way, and your photos stay.

## Pick your icon

<img src="docs/images/icons.png" width="440" alt="Four app icons: Orange, Light, Dark and Ocean, a painted sea">

## How it's built

- `ios/CameraKit` is a Swift package: `CameraKit` talks to the cameras, `EditKit` edits photos, and `PostKit` keeps track of posts.
- `ios/Sources` holds the SwiftUI screens.
- `ios/Tests/fake_cameras.py` simulates all four cameras, so the whole app can be tested without one.
- `camera-tests/` has one Python script per camera model, to learn how a real one behaves.
- `design/` draws the logo and the app icons.

The bundle identifier still says `wificam`. Don't change it, or iOS will treat the update as a different app.

## What's next

More brands, Bluetooth, more lens effects, editing photos from the iPhone's own library, then the App Store and Google Play.

## Credits

The camera protocols build on work by [libfuji](https://github.com/petabyt/libfuji), [fujikit](https://github.com/maam00/fujikit), [ptpip-d5300](https://github.com/DethCount/ptpip-d5300), [airnef](https://github.com/horshack-dpreview/airnef) and [lumix-upnp-dump](https://github.com/klausweiss/lumix-upnp-dump). Brand logo shapes come from [Simple Icons](https://simpleicons.org).

ShutterDock is an independent project. It isn't made or endorsed by any camera brand. Brand names and logos belong to their owners.
