# Contributing to Cairn

Cairn tracks AI subscription usage. Changes that add something else, or that make the app harder to use, are not a fit. If you are unsure, open an issue before you write the code.

Cairn is an independent fork of [OpenUsage](https://github.com/robinebers/openusage). Bugs and features that also apply to OpenUsage belong in the upstream project. This repository cannot speak for it.

## Branch flow

`main` is the GitHub default branch. Topic work is done on a branch cut from `main`, then merged back into `main`.

- Cut your branch from `main`.
- Open the pull request against `main`.
- Do not push directly to `main`.

## Build and test

On a Mac:

```sh
swift build
script/test_quiet.sh
./script/build_and_run.sh verify
```

`script/test_quiet.sh` is the way to run the tests on a Mac someone is using. The suite hosts real windows. The script runs the suite niced, keeps it from taking the keyboard or the screen, and fails the run if a test process comes to the front. Extra arguments go to `swift test`, including `--filter`.

The rename-focus tests and the Options menu test need a key window, so they skip unless `CAIRN_FOCUS_TESTS=1`. After a change to a header, to renaming, or to the Options menu, run them on a Mac nobody is typing on:

```sh
CAIRN_FOCUS_TESTS=1 swift test --filter 'InlineRenameFocusTests|UpdateControlsTests'
```

The development app uses the bundle id `com.alexmchadwick.cairn.dev`. It keeps its own settings and Keychain items. There is no hot reload. Restart the app after every code change. See [Debugging](docs/debugging.md).

The iPhone app is generated with XcodeGen. From `ios/` on a Mac with Xcode 27.2:

```sh
xcodegen generate
xcodebuild -project CairnMobile.xcodeproj -scheme CairnMobile \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
xcodebuild -project CairnMobile.xcodeproj -scheme CairnMobile \
  -configuration Debug -destination 'platform=iOS Simulator,name=iPhone Duo' \
  CODE_SIGNING_ALLOWED=NO test
```

See [Cairn for iPhone](docs/ios-app.md).

## Pull requests

Open an issue first and wait until a maintainer labels it `approved` and assigns it to you. Then:

1. Fork the repository if you do not have push access.
2. Create a branch from `main`.
3. Make only the approved change.
4. Run `swift build` and `script/test_quiet.sh`.
5. Open a pull request against `main`. Link the issue with `Fixes #<issue>`.

Use the pull request template: a short summary, what was happening, what this changes, and screenshots when the UI changes.

`.github/workflows/pr-policy.yml` is written to close an external pull request that does not link an open issue labeled `approved` and assigned to the author, and to comment when an approved pull request adds more than 1,000 lines. Deletions do not count. Maintainers, collaborators, Dependabot, and a pull request labeled `keep-open` are left alone. That file is not what runs today: its only trigger is `workflow_dispatch`, and the script reads a pull request payload that a hand-started run does not have. GitHub Actions in this fork are all `workflow_dispatch`. Do not add automatic triggers.

One pull request per concern. Match the existing design. [AGENTS.md](AGENTS.md) is the engineering contract. Add a regression test for a behavior change.

## What is in scope

- Bug fixes with a clear cause
- New providers that follow [Adding a provider](docs/adding-a-provider.md)
- Documentation
- Performance work with a measurement
- Accessibility fixes

You can [request a provider](https://github.com/AlexmChadwick/cairn/issues/new?template=new_provider.yml) without building it.

## License

By submitting a pull request, you agree that your contribution is licensed under the [MIT License](LICENSE) that covers this project. That license keeps Robin Ebers's copyright notice. See [NOTICE](NOTICE).

Release tags (`v*`) are created by the maintainer. Do not tag a release yourself. The steps are in the [release checklist](docs/release-checklist.md).

## Questions

Open a [bug report](https://github.com/AlexmChadwick/cairn/issues/new?template=bug_report.yml) or a [feature request](https://github.com/AlexmChadwick/cairn/issues/new?template=feature_request.yml).

Maintainer: [@AlexmChadwick](https://github.com/AlexmChadwick).
