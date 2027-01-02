<div align="center">

<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/logo-dark.png">
    <img src="docs/images/logo-light.png" width="420" alt="Sunpier">
  </picture>
</h1>

### Tired of having 7 apps to transfer, edit and post your photos?

**One place for transfer, editing and tracking your posts.**

<a href="https://sunpier.app/beta"><img src="docs/images/join-the-beta.png" width="212" alt="Join the beta, soon on the App Store"></a>

[Install it yourself](#install) · [Is your camera compatible?](CAMERAS.md) · [What's new](CHANGELOG.md) · [Discussions](https://github.com/sunpier-app/sunpier/discussions)

<img src="docs/images/screens.png" width="800" alt="Four screens: the cameras, a camera's photos, a lens effect with a light to drag, and a photo in a white frame">

<p><br></p>

<a href="https://github.com/sunpier-app/sunpier/releases/latest"><img src="https://img.shields.io/github/v/release/sunpier-app/sunpier?label=version&color=75695c&labelColor=14100c" alt="Latest version"></a> <img src="https://img.shields.io/badge/iOS-26%2B-75695c?labelColor=14100c" alt="iOS 26 or later"> <a href="https://github.com/sunpier-app/sunpier/actions/workflows/ios.yml"><img src="https://img.shields.io/github/actions/workflow/status/sunpier-app/sunpier/ios.yml?branch=main&label=tests&labelColor=14100c" alt="Tests"></a> <a href="https://github.com/sunpier-app/sunpier/actions/workflows/github-code-scanning/codeql"><img src="https://img.shields.io/github/actions/workflow/status/sunpier-app/sunpier/github-code-scanning%2Fcodeql?label=security%20check&labelColor=14100c" alt="Security check"></a>

</div>

## Why

I own four cameras from three brands. Each brand has its own app, and most of them are slow, lose the connection or haven't been cared for in years. So I kept carrying an SD card reader.

Sunpier is the app I wanted instead. It talks to the camera directly over its wifi, and the photos go straight into Apple Photos.

## What it does

- <img src="docs/images/icons/transfer.svg" width="20" align="absmiddle" alt=""> **Transfer** full-size JPEG, RAW and video, or get all new photos with one tap.
- <img src="docs/images/icons/edit.svg" width="20" align="absmiddle" alt=""> **Edit** light, color, curves and crop, step by step. The original stays safe.
- <img src="docs/images/icons/copy.svg" width="20" align="absmiddle" alt=""> **Copy an edit** and paste it onto another photo. Changing many photos at once comes later, with Pro.
- <img src="docs/images/icons/light.svg" width="20" align="absmiddle" alt=""> **Add light** with 21 lens effects in layers: sun rays, flares, window light, fog and more.
- <img src="docs/images/icons/looks.svg" width="20" align="absmiddle" alt=""> **Use LUTs**: import them, make your own and export them.
- <img src="docs/images/icons/frame.svg" width="20" align="absmiddle" alt=""> **Frame** a photo with its camera and settings.
- <img src="docs/images/icons/posts.svg" width="20" align="absmiddle" alt=""> **Keep track** of where you posted each photo, with notes.
- <img src="docs/images/icons/import.svg" width="20" align="absmiddle" alt=""> **Import** from your iPhone, an SD card or Files.

<img src="docs/images/icons/private.svg" width="20" align="absmiddle" alt=""> In English and Spanish. No account, no ads and no cloud.

It replaces Fujifilm Camera Remote, Nikon Wireless Mobile Utility and Panasonic Image App for getting your photos. It doesn't control the camera, so keep the brand's app if you shoot from your phone.

## Is your camera compatible?

| Brand | Works on the real camera |
| --- | --- |
| Fujifilm | X30 |
| Nikon | D5300, 1 V3 |
| Panasonic | GX8 |

The [full list](CAMERAS.md) shows what was tested on each one. Yours isn't there? Other models with wifi from these brands may work too. [Try it and tell us](https://github.com/sunpier-app/sunpier/issues/new?template=camera.yml), it takes about 10 minutes.

Canon, Sony, OM System, Olympus, Leica, GoPro and DJI come later.

## Install

Sunpier is an early version and isn't on the App Store yet. It needs iOS 26 or later. From Windows, macOS or Linux:

1. Download `Sunpier.ipa` from the [latest release](https://github.com/sunpier-app/sunpier/releases).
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
- `design/` draws the logo and the app icons, and [design/brand](design/brand/README.md) is the brand guide. After a change there, `bun scripts/brand.ts` in `web/` brings it to the website.
- [docs/app.md](docs/app.md) explains what isn't obvious from the code.

The bundle identifier is `com.sunpier.app`. Don't change it, or iOS will treat the update as a different app.

## Get involved

- **Something broke?** [Report a bug](https://github.com/sunpier-app/sunpier/issues/new?template=bug.yml).
- **A question or an idea?** [Start a discussion](https://github.com/sunpier-app/sunpier/discussions).
- **Want to change the code?** Read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- **Want to follow along?** Sunpier is on [Instagram](https://www.instagram.com/sunpier.app/) and [TikTok](https://www.tiktok.com/@sunpier.app).

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md). You can use, change, fork and share the code for anything that doesn't make money. Selling it, or an app made from it, isn't allowed. The Sunpier name, logo, app icons and photos aren't part of the license, so give your version its own.

## Credits

The camera protocols build on work by [libfuji](https://github.com/petabyt/libfuji), [fujikit](https://github.com/maam00/fujikit), [ptpip-d5300](https://github.com/DethCount/ptpip-d5300), [airnef](https://github.com/horshack-dpreview/airnef) and [lumix-upnp-dump](https://github.com/klausweiss/lumix-upnp-dump). Brand logo shapes come from [Simple Icons](https://simpleicons.org).

Sunpier is an independent project. It isn't made or endorsed by any camera brand. Brand names and logos belong to their owners.
