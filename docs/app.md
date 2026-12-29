# How the app works

What isn't obvious from the code. For the cameras and their protocols, see [cameras.md](cameras.md).

## Cameras and downloads

- **Brands:** the Cameras screen lists brands, because cameras of one brand connect the same way so far. When models start to differ, or Bluetooth arrives, `Brand.makeSession` is the place that picks the connection. `Offers.swift` decides which brands show, and which say "Soon".
- **Staying connected:** going back from the gallery keeps the camera connected. Disconnect is in the brand's menu.
- **Downloads:** they go on in the background with iOS's own progress on the lock screen (`BackgroundDownload.swift`). Swiping the app closed ends them. When the camera drops the connection, the app connects again up to three times and repeats the cut-off file from its start (`GalleryModel.run`).
- **Speed report:** a brand's menu can share how long each request took (`Timings.swift`).
- **Videos:** AVCHD (MTS) is hidden, since Apple Photos can't open it. Files over 4 GB are refused on Fujifilm and Nikon.

## Editor

- **Saving:** edits are saved in Apple Photos with their settings, so they can be changed again or undone. A copy keeps the original too. Copies from build 40 or older are finished JPEGs and can't be changed.
- **Color:** all color changes and the look become one table (`Cube`), so an exported LUT gives the same colors as the app. Sharpness, effects, lens effects, crop and frame aren't part of a LUT.
- **Lens layers:** `Lens` holds up to ten `LensLayer`s. Drawn lights (`LensDrawing`) are kept as pictures, and strength, color and softness are applied afterwards, so those sliders are instant. Sun rays, streaks and the star filter read the photo instead. Kind names are saved with photos and can't change.
- **Speed at full size:** lens effects blur small copies of the photo. Lights are drawn apart from the blurs, because both in one Core Image graph took about 10 seconds on a large photo.
- **Two fingers:** they move, scale and turn the chosen light, and zoom the photo when there is none (`ZoomStage`).
- **Crop:** the cut-off part shows blurred behind the frame (`CropStage`). A light leak and the vignette are hidden meanwhile, since they go around what is kept. So is the frame, which goes on last.

## Library and sharing

- **iPhone photos:** they are added with Apple's picker (`IPhonePhotos.swift`) and only listed in the app's album, never copied. Deleting one deletes the only copy, so the bin also offers "Remove from ShutterDock".
- **Paging:** `PagedPhotos` checks which page is really on screen. SwiftUI can ignore a scroll position set at the start without a sign, which once made edited copies look unedited.
- **Sheets:** a sheet doesn't notice a change to state that only the sheet reads. Read it in the view's `body`.
- **Sharing:** shared photos have upright pixels (`PhotoFile.writeUpright`), since some apps ignore the orientation tag. Unchanged full-size JPEGs are copied without decoding (`PhotoLibrary.writeJPEG`).
- **Posts and notes:** they live in the app (`PhotoLog.swift`, `photos.json`), so deleting the app deletes them. The Library's filter menu can save and restore a backup.

## App icons

`design/icon.py` draws the icons and `design/logo.svg`, except Ocean, which comes from `design/ocean.py`. iOS shows its own message when the icon changes. The undocumented `_setAlternateIconName` call doesn't stop it on iOS 26.5.

## Tests and releases

- **Every push** that changes the app builds the install file and runs the quick tests.
- **Screen tests** are slow, so they run for `main`, for pull requests, and by hand: `gh workflow run ios.yml --ref <branch>`, with `-f tests="testVideo"` for some of them.
- **Releases:** the version is `MARKETING_VERSION` in `ios/project.yml`, and each one has a section in `CHANGELOG.md`. A release carries the install file of a build whose screen tests passed: download it from that run, then `gh release create v0.4.0 ShutterDock.ipa --target <commit> --prerelease --title "ShutterDock 0.4.0" --notes-file <its section>`.
- **Compatible cameras:** add a model to [CAMERAS.md](../CAMERAS.md) only from a report of someone who tried the real one, with their name and the date.
