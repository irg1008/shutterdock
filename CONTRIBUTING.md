# Contributing

## The most useful thing: test your camera

Each new camera needs someone who owns it. The [camera report](https://github.com/irg1008/shutterdock/issues/new?template=camera.yml) takes about 10 minutes, and you don't need to write code.

## Bugs, questions and ideas

- [Report a bug](https://github.com/irg1008/shutterdock/issues/new?template=bug.yml) when something doesn't work.
- [Ask a question](https://github.com/irg1008/shutterdock/discussions/categories/q-a) or [suggest an idea](https://github.com/irg1008/shutterdock/discussions/categories/ideas) in the discussions.

## Code

Open an issue before you start, so we can agree on the change.

ShutterDock may be sold on the App Store later, while its [license](LICENSE.md) doesn't let others make money from the code. So by sending a change, you confirm that you wrote it, and you allow it to be used in every version of ShutterDock, including paid ones.

- [docs/app.md](docs/app.md) explains how the app works, and [docs/cameras.md](docs/cameras.md) how the cameras do.
- You need a Mac with Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Run `xcodegen` in `ios/` to make the project.
- Run the tests in `ios/CameraKit` with `swift test`. GitHub runs them for each pull request, together with the screen tests against simulated cameras.
