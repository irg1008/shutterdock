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
- **Order:** colors and crop come first, then lens effects, light leaks and grain, and then the look. So a black and white look also takes the color out of a flare. `Grade` holds both parts.
- **Color:** the light and color changes and the look also make one table (`Cube`), so an exported LUT gives the same colors as the app. Sharpness, effects, lens effects, crop and frame aren't part of a LUT.
- **Looks:** the ones of the app are `ColorEdit`s in `LookStore`, and the user's own are plain `.cube` files. Favorites in Looks and Lens share `FavoriteDrag`. Hidden looks are in `LookStore.Secret`.
- **Lens layers:** `Lens` holds up to ten `LensLayer`s. Drawn lights (`LensDrawing`) are kept as pictures, and strength, color and softness are applied afterwards, so those sliders are instant. Sun rays, streaks and the star filter read the photo instead. Kind names are saved with photos and can't change.
- **Speed at full size:** lens effects blur small copies of the photo. Lights are drawn apart from the blurs, because both in one Core Image graph took about 10 seconds on a large photo.
- **Lights lie on the photo:** `LensLayer.x` and `y` go across the whole photo after its quarter turns, so lights are cropped with it. `Anchor.swift` turns them into places on screen and back. Edits from before 0.5.0 placed them on the kept part and are converted when they open. Swirl, soft edges and color edges still follow the edges of what is kept.
- **Two fingers:** they move, scale and turn the chosen light, and zoom the photo when there is none (`ZoomStage`).
- **Crop:** the cut-off part shows blurred behind the frame (`CropStage`). A light leak and the vignette are hidden meanwhile, since they go around what is kept. So is the frame, which goes on last.

## Library and sharing

- **iPhone photos:** they are added with Apple's picker (`IPhonePhotos.swift`) and only listed in the app's album, never copied. Deleting one deletes the only copy, so the bin also offers "Remove from Sunpier".
- **Paging:** only a swipe picks another photo, since closing the editor can also move the pages. `PagedPhotos` checks which page is really on screen. SwiftUI can ignore a scroll position set at the start without a sign, which once made edited copies look unedited.
- **Sheets:** a sheet doesn't notice a change to state that only the sheet reads. Read it in the view's `body`.
- **Sharing:** shared photos have upright pixels (`PhotoFile.writeUpright`), since some apps ignore the orientation tag. Unchanged full-size JPEGs are copied without decoding (`PhotoLibrary.writeJPEG`).
- **Descriptions:** each photo can have one, with another version per network. No app takes a text along with a photo reliably, so `DescribedFile` in `ShareScreen.swift` copies the right version once an app is chosen in the share sheet.
- **Posts, descriptions and notes:** they live in the app (`PhotoLog.swift`, `photos.json`), so deleting the app deletes them. The Library's filter menu can save and restore a backup.

## Widgets

`ios/Widgets` holds the widget and the button for Control Center, and `ios/Shared` what they have in common with the app. A widget gets about 30 MB of memory, so the app writes small copies of the last three photos to the folder of the App Group `group.com.sunpier.app` (`WidgetUpdates.swift`). A photo that is deleted while the app is closed stays in the widget until the app opens again.

The archive for Apple is built unsigned, so `.github/scripts/entitle.sh` writes the App Group into it before it's exported. The install file on GitHub has no widgets, since it's signed again with another Apple Account, which has no such group.

## Languages

The app is in English and Spanish. `ios/Sources/Localizable.xcstrings` holds the texts, and `ios/Tests/translations.py` fails when one has no Spanish. For another language, add it to that file, to `InfoPlist.xcstrings` and to `CFBundleLocalizations` in `ios/project.yml`. Names from lists, such as the effects, need `.translated`.

## App icons

`design/icon.py` draws the icons and `design/logo.svg`, except Ocean, which comes from `design/ocean.py`. iOS shows its own message when the icon changes. The undocumented `_setAlternateIconName` call doesn't stop it on iOS 26.5.

## Tests and releases

- **Every push** that changes the app builds the install file and runs the quick tests.
- **Screen tests** are slow, so they run for `main`, for pull requests that are ready (not drafts), and by hand: `gh workflow run ios.yml --ref <branch>`, with `-f tests="testVideo"` for some of them.
- **Skipping:** screen tests that passed with exactly the same `ios` folder and workflow aren't run again, so a merge doesn't repeat what its pull request ran. Tests started by hand always run.
- **Releases:** the version is `MARKETING_VERSION` in `ios/project.yml`, and each one has a section in `CHANGELOG.md`. Pushing a tag such as `v0.5.0` on a tested commit of `main` publishes it with the install file of that run (`release.yml`).
- **Lite, normal and Pro:** Sunpier Lite is built without what is part of Pro and never mentions it. It's the install file on GitHub, and `testflight.yml` sends it to Apple unless you choose `normal`, the version that sells Pro. The last line of Settings says which one it is.
- **Compatible cameras:** add a model to [CAMERAS.md](../CAMERAS.md) only from a report of someone who tried the real one, with their name and the date.
