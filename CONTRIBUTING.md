# Contributing

## The most useful thing: test your camera

Each new camera needs someone who owns it. The [camera report](https://github.com/sunpier-app/sunpier/issues/new?template=camera.yml) takes about 10 minutes, and you don't need to write code.

## Bugs, questions and ideas

- [Report a bug](https://github.com/sunpier-app/sunpier/issues/new?template=bug.yml) when something doesn't work.
- [Ask a question](https://github.com/sunpier-app/sunpier/discussions/categories/q-a) or [suggest an idea](https://github.com/sunpier-app/sunpier/discussions/categories/ideas) in the discussions.

## Code

Open an issue before you start, so we can agree on the change.

Sunpier may be sold on the App Store later, while its [license](LICENSE.md) doesn't let others make money from the code. So by sending a change, you confirm that you wrote it, and you allow it to be used in every version of Sunpier, including paid ones.

- [design/brand](design/brand/README.md) says which colors, fonts, icons and words to use. Follow it for anything people see.
- [docs/app.md](docs/app.md) explains how the app works, and [docs/cameras.md](docs/cameras.md) how the cameras do.
- You need a Mac with Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Run `xcodegen` in `ios/` to make the project.
- Run the tests in `ios/CameraKit` with `swift test`. GitHub runs them for each pull request, together with the screen tests against simulated cameras.
- The tests of a pull request from outside start once the maintainer approves them. Only the maintainer merges, after reading the change.

## Branches and releases

`main` is the only branch that stays, and it always works.

1. Each feature or bug that people notice has an issue: why, what we build, what is left out and when it's done. Its milestone is the version it comes with.
2. Start a short branch from `main` for one change: `feat/...`, `fix/...` or `docs/...`.
3. Open a draft pull request that says `Closes #` and the number of the issue. The quick tests run on every push. Mark it as ready when the work is done, which starts the screen tests.
4. Merge it once the tests pass. The branch is deleted, and `main` skips the screen tests when they passed with exactly the same app.
5. For a release, change the version in `ios/project.yml` and write what's new in `CHANGELOG.md`, each line with a link to its issue, in a pull request like any other.
6. Once the tests of `main` pass, tag that commit, for example `v0.5.0`. GitHub publishes it as a pre-release, with the install file that was tested. Once the App Store has that version, take the mark off and make it the latest.

A release that needs an urgent fix while `main` already has new work gets a branch from its tag, such as `release/0.5`. The fix goes to `main` too.
