<div align="center">

<img src="docs/images/icon.png" width="128" alt="ShutterDock's logo: a boat at sunset">

# ShutterDock

### Tired of having 7 apps to transfer, edit and post your photos?

**One place for transfer, editing and tracking your posts.**

[Install](#install) · [Is your camera compatible?](CAMERAS.md) · [What's new](CHANGELOG.md)

<img src="docs/images/screens.png" width="800" alt="Four screens: the cameras, a camera's photos, a lens effect with a light to drag, and a photo in a white frame">

</div>

## What it does

- 📥 **Transfer** full-size JPEG, RAW and video
- ⚡ **Get all new** photos with one tap
- 🎨 **Edit** light, color and crop. The original stays safe
- ☀️ **21 lens effects** in layers, in the style of Lens Distortions
- 🧪 **LUTs**: import, make and export your own
- 🖼️ **Frames** with your camera and settings
- 📲 **Track your posts** on Instagram, TikTok and more
- 📝 **Notes** on any photo
- 💾 **Import** from your iPhone, an SD card or Files

🔒 No account. No ads. No cloud. Your photos stay in Apple Photos.

## Apps you can stop juggling

| For | Instead of | Now |
| --- | --- | --- |
| 📷 Fujifilm transfers | Camera Remote | ⛵ ShutterDock |
| 📷 Nikon transfers | Wireless Mobile Utility | ⛵ ShutterDock |
| 📷 Panasonic transfers | Image App | ⛵ ShutterDock |
| 🎨 Editing | A photo editor | ⛵ ShutterDock |
| 🧪 Looks | A LUT app | ⛵ ShutterDock |
| 🖼️ Borders | A frame app | ⛵ ShutterDock |
| 📲 Posts | A spreadsheet | ⛵ ShutterDock |

Still need to shoot from your phone? Keep the camera's own app for that. ShutterDock doesn't do remote control.

## Is your camera compatible?

| Brand | ✅ Confirmed |
| --- | --- |
| Fujifilm | X30 |
| Nikon | D5300, 1 V3 |
| Panasonic | GX8 |
| Canon, Sony, OM System, Leica, GoPro, DJI | 🔜 |

### 👉 [See the full list, by series and model](CAMERAS.md)

📷 Yours isn't there? It may still work. [Try it and tell us](https://github.com/irg1008/shutterdock/issues/new?template=camera.yml).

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
- [docs/app.md](docs/app.md) explains what isn't obvious from the code.

The bundle identifier still says `wificam`. Don't change it, or iOS will treat the update as a different app.

## What's next

More brands, Bluetooth, more lens effects, then the App Store and Google Play.

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md). You can use, change, fork and share the code for anything that doesn't make money. Selling it, or an app made from it, isn't allowed. The ShutterDock name, logo and app icons aren't part of the license, so give your version its own.

Before sending a change, open an issue first, since ShutterDock itself may be sold later.

## Credits

The camera protocols build on work by [libfuji](https://github.com/petabyt/libfuji), [fujikit](https://github.com/maam00/fujikit), [ptpip-d5300](https://github.com/DethCount/ptpip-d5300), [airnef](https://github.com/horshack-dpreview/airnef) and [lumix-upnp-dump](https://github.com/klausweiss/lumix-upnp-dump). Brand logo shapes come from [Simple Icons](https://simpleicons.org).

ShutterDock is an independent project. It isn't made or endorsed by any camera brand. Brand names and logos belong to their owners.
