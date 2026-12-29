# Handoff

Written 2026-12-28, for a Claude session continuing on another computer. Read [README.md](README.md) for the app and [docs/cameras.md](docs/cameras.md) for how to run the camera tests and everything learned about each protocol.

## Goal

One personal iPhone app to browse and download photos over wifi from four cameras: Panasonic GX8, Nikon D5300, Nikon 1 V3 and Fujifilm X30. Their official apps are a pain, and carrying an SD card reader is what the owner wants to avoid.

The app should offer JPEG, RAW or both, showing only what each photo has. The final goal is bigger: one app for photos from any camera, with albums, edits and versions of the same photo, first outside the stores and later on the App Store and Google Play. That is the future. The work now is only these four cameras.

## Decisions

- Personal use only, and no paid Apple developer account. That means a free Apple ID, with the app expiring every 7 days.
- The owner joins the camera's wifi by hand in iPhone Settings, since a free account most likely can't do it from the app.
- The X30 is the camera the owner uses most, so it now goes ahead of the D5300. Each camera gets a laptop test before any app work.
- The owner has the latest iOS. The exact version and iPhone model are not known yet.
- The plan was to build on GitHub's Mac machines because the first computer runs Windows.

The living checklist is a Claude Doc: https://claude.ai/artifact/2FK2GXGEqqzsEDk7fHDMqV. Tick items off there as they are done.

## Where it stands

- **GX8 laptop test: works on the real camera.** It listed the card and downloaded a complete full-size JPEG and RAW.
- **X30 laptop test: works on the real camera.** It listed photos with dates, newest first, and downloaded a thumbnail and a complete full-size JPEG. It offered no RAW, so plan for JPEG only on this camera unless a photo known to be RAW + JPEG shows otherwise.
- **X30 with the iPhone: joining the wifi works.** Fujifilm says the X30 can freeze when its app connects from newer iPhones, but the owner's iPhone joined and the camera kept working.
- **D5300 laptop test: works on the real camera.** It listed the card with dates and downloaded a thumbnail, a preview, and a complete full-size JPEG and RAW.
- **iPhone app: ShutterDock.** It has the camera list, photo grid, viewer, downloads and a Library with albums, for all four cameras. GitHub builds it and tests it against simulated cameras. The owner installed it with iloader and connected it to a real camera on 2026-12-28. Thumbnails of photos taken on their side were shown sideways, now fixed but not checked again on the camera.
- **Name:** ShutterDock, for now. No app had that exact name on the App Store or Google Play on 2026-12-28. That is not a trademark check.
- **Brands:** the Cameras screen lists brands, not models, because cameras of one brand connect the same way so far. Under each brand it shows the cameras found in the downloaded photos. When models of a brand start to differ, or Bluetooth arrives, `Brand.makeSession` is the place that picks the connection.
- **Home screen:** it shows only the brands the owner added. With none added, it shows small cards of known brands, and the ones the app can't talk to yet say "Soon" (`Offers.swift`). A brand with earlier downloads counts as added.
- **Brand logos:** the owner asked for them on the home screen. The shapes come from Simple Icons, like the social network logos, and Canon, OM System and GoPro show their name instead. They are trademarks, so check each brand's rules before any store release.
- **Lens layers:** `Lens` holds up to ten `LensLayer`s. Drawn lights (`LensDrawing`) are kept as pictures, and strength, color and softness are applied afterwards, so those sliders are instant. Sun rays, streaks and the star filter read the photo instead. Kind names are saved with photos and can't change. Edits from before layers become layers when opened.
- **Photo pager:** `PagedPhotos` checks which page is really on screen. A SwiftUI scroll position set at the start can be ignored without a sign, which once made edited copies look unedited.
- **Editor:** all color changes and the look become one table (`Cube`), so an exported LUT gives the same colors as the app. Sharpness, effects, lens effects, crop and frame are not part of a LUT. Lens effects blur small copies of the photo, so they stay fast at full size, and the light of Sun rays and Flare is dragged on the photo. The frame (white or black, a shape, and the camera with its settings) goes on last and is hidden while cropping. Edits are saved in Apple Photos with their settings, so they can be changed again or undone.
- **iPhone photos:** they are added with Apple's picker (`IPhonePhotos.swift`) and only listed in the app's album, never copied. Deleting one would delete the only copy, so for these the bin asks between "Remove from ShutterDock" and "Delete from iPhone". A photo chosen alone opens right away, since an old one lands far down in the Library.
- **Share:** the owner approved this design from a mockup. It has a preview, a size and a location switch, and no shapes or borders, which belong in the editor. Full JPEGs are copied without decoding, so nothing is lost (`PhotoLibrary.writeJPEG`).
- **Posts and notes:** a photo can link to where it was posted and hold a text such as a poem. They replaced "Mark as shared". They live in the app (`PhotoLog.swift`, `photos.json`), so deleting the app deletes them. The Library's filter menu can save and restore a backup. In a photo's details they come after the exposure, which has to show without scrolling.
- **Albums:** their options open from a three dots button or with a long press on the album. A long press on a Library photo shows its options, and shows the photo larger while selecting, as with a camera.
- **Edited copies:** a copy saved from the editor keeps the original and its settings, so it can be changed again or reset. Copies saved by build 40 or older are finished JPEGs and can't.
- **Moving photos in the editor:** as in Apple Photos, at the owner's request. A zoomed photo fills the screen behind the tools (`ZoomStage`), and Crop shows the cut-off part blurred behind the frame (`CropStage`). While cropping, a light leak and the vignette are hidden, since they go around what is kept.
- **Sharing:** shared photos have upright pixels (`PhotoFile.writeUpright`). Some apps ignore the orientation tag and showed portraits sideways.
- **Turning one change off:** a double tap on an adjustment's button or slider in the editor turns it off, and another one brings it back. Saving keeps what is shown.
- **Staying connected:** going back from the gallery keeps the camera connected, and the brand's card then says "Open gallery". Disconnect is in its menu.
- **Downloads:** they go on in the background with iOS's own progress on the lock screen (`BackgroundDownload.swift`). Swiping the app closed still ends them. When the camera drops the connection, the app connects again up to three times and repeats the cut-off file from its start (`GalleryModel.run`).
- **Speed report:** a brand's menu can share how long each request took (`Timings.swift`). It was added because JPEGs from the V3's RAW files were far too slow on the iPhone. The likely causes are fixed, but the V3 hasn't confirmed it.
- **Photo view:** the owner wants no exposure line over photos. The details open from a button or with a swipe up. The buttons below a Library photo sit where Apple Photos has them, at the owner's request.
- **Not wanted:** the owner turned down picking the best photos, stars and comparing. A "to edit" list isn't needed either, since an album does that.
- **App icons:** the owner chose a boat at sunset, where the sun and the sail share one curve and the gap to the hull is parallel. Orange is flat and all in cream, light and dark look like glass, and Ocean is a painted sea for fun. The app lets them switch, and orange is the default. `design/icon.py` draws them and `design/logo.svg`, except Ocean, which comes from `design/ocean.py`. The owner wanted no message when it changes, but iOS shows one itself. The undocumented `_setAlternateIconName` call was tried on iOS 26.5 and didn't stop it.
- **App design:** the owner wants Apple's Liquid Glass look and a very usable, professional interface.
- **Nikon 1 V3 laptop test: works on the real camera** with the D5300's code. It listed the card and downloaded a RAW. The card had no JPEG to try. The app has it too, not yet tried on the real camera.
- **Compatible cameras:** `CAMERAS.md` lists them. Add a camera only from a report of someone who tried the real one, with their name and the date. Reports come in through the issue form `camera.yml`.
- **Releases:** the version is `MARKETING_VERSION` in `ios/project.yml`, and each one has a section in `CHANGELOG.md`. A release carries the install file of a build whose screen tests passed: download it from that run, then `gh release create v0.3.0 ShutterDock.ipa --target <commit> --prerelease --title "ShutterDock 0.3.0" --notes-file <its section>`.
- **Tests on GitHub:** every push builds the install file and runs the quick tests, in about 3 minutes. The screen tests are slow, so they run for `main`, for pull requests, and when started by hand: `gh workflow run ios.yml --ref camera-tests-and-app`, with `-f tests="testVideo"` for some of them. The owner asked for this on 2026-12-29.
- **Git:** the X30, D5300 and app work is on the branch `camera-tests-and-app`. `main` is pushed to https://github.com/irg1008/shutterdock, which is public by the owner's choice.

Still open on the GX8:

The script now covers both of these, but has not run on the camera since:

- Download a photo shot as RAW only. The camera lists those as `DO*.RAW` instead of `DO*.RW2`, and most of the photos seen on the card are like that. Take a RAW + JPEG photo and then a RAW-only one before running it.
- Find photo dates. The list has none. A GX80 write-up says a HEAD request on the file returns an `X-REC_DATE_TIME` header; not tried on the GX8.

## Installing on the iPhone

SideStore was the plan, but it is on hold. As of 2026-12-28 many people can't sign in to it with an Apple ID: https://github.com/SideStore/SideStore/issues/1861. Check whether that is fixed before suggesting it.

The fallback is iloader, a PC tool that installs an IPA over a cable, repeated every 7 days: https://github.com/nab138/iloader. Version 2.4.8 fixed a sign-in error, though one Windows user still reported it afterwards. It needs iTunes on Windows. Neither was installed on the first computer. Suggest a separate Apple ID, because these are third-party tools.

## Next step

Try ShutterDock with the real cameras, the X30 first, and fix what differs from the simulated ones. Not known until then:

- Whether Apple Photos accepts the NEF and RW2 files, alone and paired with their JPEG.
- Whether the X30 has setting `0xD226`, which libfuji says makes it send 400 to 800 KB copies for viewing. The app asks for it and otherwise loads the original, about 3 seconds each.
- Whether the GX8's pictures are upright now. The owner still saw sideways photos in build 12, most likely on the GX8, so the app now reads the direction from the original on every camera.
- How fast the grid loads. Each X30 and D5300 photo needs its own request.
- Whether the X30 and GX8 send just the start of a file, which the app reads for the shutter speed, ISO and so on. The D5300 does.
- Videos on all four cameras: whether they list them, send a still image, and send the file. The GX8 part follows what https://github.com/klausweiss/lumix-upnp-dump found on a GX800. The app hides AVCHD (MTS), which Apple Photos can't open, and refuses files over 4 GB on the X30 and the Nikons.
- Whether a JPEG made from a RAW looks right for each camera. Real D5300 and V3 files do hold a full-size JPEG. The GX8's were never checked, so the app may have to convert those.
- Everything on the GX8, since the simulated one is the least detailed.

Later ideas from the owner: a marketplace where people sell LUTs, more brands, and Bluetooth. Each new camera needs a script in `camera-tests/` and a real camera first.

The project folders were tidied on 2026-12-28 at the owner's request: the Python scripts and their tests are in `camera-tests/`, and `ios/Sources` is split by screen.

Two alternatives were suggested, and the owner has not reported trying either:

- Importing by cable with the iPhone's Photos app.
- Retro LUMIX Sync, an App Store app for older Lumix cameras: https://github.com/seichris/lumix-panasonic-2010-era-image-sync-iphone-app. The GX8 isn't mentioned on its page. If it works, building our own GX8 support may not be worth it.

## Practical notes

- The laptop has no internet while on the camera's wifi, so Claude is offline too. The owner runs the script, goes back to normal wifi, and then Claude reads the newest folder in `results/`.
- Commits must use the owner's personal identity, never a company one. It is set for this repository only and does not travel with a clone, so check `git config user.email` before committing on a new computer.
- Turn VPNs off before connecting to the camera.
- `results/` holds real photos and network details. Git ignores it, and it must never be published.
