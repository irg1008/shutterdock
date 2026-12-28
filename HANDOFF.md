# Handoff

Written 2026-12-28, for a Claude session continuing on another computer. Read [README.md](README.md) too: it has how to run the GX8 test and everything learned about the camera's protocol.

## Goal

One personal iPhone app to browse and download photos over wifi from three cameras: Panasonic GX8, Nikon D5300 and Fujifilm X30. Their official apps are a pain, and carrying an SD card reader is what the owner wants to avoid.

The app should offer JPEG, RAW or both, showing only what each photo has. A simple Lightroom alternative is a "maybe later" idea, not part of this work.

## Decisions

- Personal use only, and no paid Apple developer account. That means a free Apple ID, with the app expiring every 7 days.
- The owner joins the camera's wifi by hand in iPhone Settings, since a free account most likely can't do it from the app.
- Order: GX8, then D5300, then X30. Each camera gets a laptop test before any app work.
- The owner has the latest iOS. The exact version and iPhone model are not known yet.
- The plan was to build on GitHub's Mac machines because the first computer runs Windows.

The living checklist is a Claude Doc: https://claude.ai/artifact/2FK2GXGEqqzsEDk7fHDMqV. Tick items off there as they are done.

## Where it stands

- **GX8 laptop test: works on the real camera.** It listed the card and downloaded a complete full-size JPEG and RAW.
- **D5300 and X30: nothing tested.** From general knowledge, not checked: the D5300 speaks PTP/IP, and the X30 speaks Fuji's own variant and probably sends JPEG only.
- **iPhone app: not started.**
- **Git:** the code is committed on `main`. Its intended home is a private GitHub repository under `irg1008`; `git remote -v` shows the address.

Still open on the GX8:

- Download a photo shot as RAW only. The camera lists those as `DO*.RAW` instead of `DO*.RW2`, and most of the photos seen on the card are like that. The current script downloads the newest RAW, so take a RAW-only photo last before running it.
- Find photo dates. The list has none. A GX80 write-up says a HEAD request on the file returns an `X-REC_DATE_TIME` header; not tried on the GX8.

## Installing on the iPhone

SideStore was the plan, but it is on hold. As of 2026-12-28 many people can't sign in to it with an Apple ID: https://github.com/SideStore/SideStore/issues/1861. Check whether that is fixed before suggesting it.

The fallback is iloader, a PC tool that installs an IPA over a cable, repeated every 7 days: https://github.com/nab138/iloader. Version 2.4.8 fixed a sign-in error, though one Windows user still reported it afterwards. It needs iTunes on Windows. Neither was installed on the first computer. Suggest a separate Apple ID, because these are third-party tools.

## Next step

Build an empty test app and get it onto the iPhone, before writing any camera code. The owner has been asked about this but has not said yes yet. To settle first:

1. **What does the new computer run?** On a Mac, Xcode can build and install the app directly with a free Apple ID, so GitHub builds, iloader and SideStore may all be unnecessary. The 7-day limit still applies.
2. **If it isn't a Mac:** should the GitHub repository become public? Public ones get free Mac builds but show the code to everyone. Private ones use up a monthly allowance quickly.

Two alternatives were suggested, and the owner has not reported trying either:

- Importing by cable with the iPhone's Photos app.
- Retro LUMIX Sync, an App Store app for older Lumix cameras: https://github.com/seichris/lumix-panasonic-2010-era-image-sync-iphone-app. The GX8 isn't mentioned on its page. If it works, building our own GX8 support may not be worth it.

## Practical notes

- The laptop has no internet while on the camera's wifi, so Claude is offline too. The owner runs the script, goes back to normal wifi, and then Claude reads the newest folder in `results/`.
- Commits must use the owner's personal identity, never a company one. It is set for this repository only and does not travel with a clone, so check `git config user.email` before committing on a new computer.
- Turn VPNs off before connecting to the camera.
- `results/` holds real photos and network details. Git ignores it, and it must never be published.
