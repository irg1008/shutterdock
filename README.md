<a href="https://sunpier.app"><img src="docs/images/mascot/made-it.jpg" width="100%" alt="He made it. A photo with eyes and red shoes cheers in front of an open orange door, while the others still stand in line for a meat grinder."></a>

<h1 align="center">Sunpier</h1>

<p align="center"><b>He was photo 3 of 412, stuck in a camera.<br>Now he's on an iPhone, edited and posted. It took one app.</b></p>

<p align="center"><a href="#get-it">Get it</a> · <a href="CAMERAS.md">Is your camera compatible?</a> · <a href="CHANGELOG.md">What's new</a> · <a href="https://sunpier.app">sunpier.app</a></p>

<p align="center"><img src="docs/images/screens.png" width="800" alt="Four screens: the cameras, a camera's photos, a lens effect with a light to drag, and a photo in a white frame"></p>

## Why

I own four cameras from three brands. Each brand has its own app, and most of them are slow, lose the connection or haven't been cared for in years. So I kept carrying an SD card reader.

Sunpier is the app I wanted instead. It talks to the camera directly over its wifi, and the photos go straight into Apple Photos.

## What it does

<img align="right" src="docs/images/mascot/superhero.png" width="190" alt="The photo as a superhero, with a mask and a red cape">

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

<img align="right" src="docs/images/mascot/detective.png" width="130" alt="The photo as a detective, with a magnifying glass">

| Brand | Works on the real camera |
| --- | --- |
| Fujifilm | X30 |
| Nikon | D5300, 1 V3 |
| Panasonic | GX8 |

The [full list](CAMERAS.md) shows what was tested on each one. Yours isn't there? Other models with wifi from these brands may work too. [Try it and tell us](https://github.com/sunpier-app/sunpier/issues/new?template=camera.yml), it takes about 10 minutes.

Canon, Sony, OM System, Olympus, Leica, GoPro and DJI come later.

## Get it

<img align="right" src="docs/images/mascot/astronaut.png" width="170" alt="The photo as an astronaut, floating in a big glass helmet">

Sunpier is on its way to the App Store. Until then, [join the beta](https://sunpier.app/beta) or install it by hand. It needs iOS 26 or later.

<details>
<summary>Install it by hand, from Windows, macOS or Linux</summary>

1. Download `Sunpier.ipa` from the [latest release](https://github.com/sunpier-app/sunpier/releases).
2. Install [iloader](https://github.com/nab138/iloader/releases). On Windows, it also needs [iTunes](https://apple.co/ms).
3. Connect the iPhone by cable, open iloader, sign in and import the file. A separate Apple ID is safer, since iloader is a third-party tool.
4. If iOS asks, trust the certificate and turn on Developer Mode in Settings.

With a free Apple ID, the app stops opening after 7 days. That is Apple's limit. Install it again the same way, and your photos stay.

</details>

## Pick your icon

<img src="docs/images/icons.png" width="440" alt="Four app icons: Orange, Light, Dark and Ocean, a painted sea">

## How it's built

<img align="right" src="docs/images/mascot/wizard.png" width="130" alt="The photo as a wizard, with a tall hat, a white beard and a staff">

- `ios/CameraKit` is a Swift package: `CameraKit` talks to the cameras, `EditKit` edits photos, and `PostKit` keeps track of posts.
- `ios/Sources` holds the SwiftUI screens.
- `ios/Tests/fake_cameras.py` simulates all four cameras, so the whole app can be tested without one.
- `camera-tests/` has one Python script per camera model, to learn how a real one behaves.
- `design/` draws the logo and the app icons, and [design/brand](design/brand/README.md) is the brand guide. After a change there, `bun scripts/brand.ts` in `web/` brings it to the website.
- [docs/app.md](docs/app.md) explains what isn't obvious from the code.

The bundle identifier is `com.sunpier.app`. Don't change it, or iOS will treat the update as a different app.

## Get involved

<img align="right" src="docs/images/mascot/fainted.png" width="150" alt="The photo lies on the floor">

- **Something broke?** [Report a bug](https://github.com/sunpier-app/sunpier/issues/new?template=bug.yml).
- **A question or an idea?** [Start a discussion](https://github.com/sunpier-app/sunpier/discussions).
- **Want to change the code?** Read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- **Want to follow along?** Sunpier is on [Instagram](https://www.instagram.com/sunpier.app/) and [TikTok](https://www.tiktok.com/@sunpier.app).

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md). You can use, change, fork and share the code for anything that doesn't make money. Selling it, or an app made from it, isn't allowed. The Sunpier name, logo, app icons and photos aren't part of the license, so give your version its own.

## Credits

The camera protocols build on work by [libfuji](https://github.com/petabyt/libfuji), [fujikit](https://github.com/maam00/fujikit), [ptpip-d5300](https://github.com/DethCount/ptpip-d5300), [airnef](https://github.com/horshack-dpreview/airnef) and [lumix-upnp-dump](https://github.com/klausweiss/lumix-upnp-dump). Brand logo shapes come from [Simple Icons](https://simpleicons.org).

Sunpier is an independent project. It isn't made or endorsed by any camera brand. Brand names and logos belong to their owners.
