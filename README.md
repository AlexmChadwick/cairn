# Cairn

Cairn is a macOS menu bar app that shows the usage limits of the AI accounts you add in the app. This repository also contains the source of an unreleased read-only iPhone app that shows the usage a Mac publishes to your private iCloud.

This snapshot is Cairn 0.8.0-beta.7, built from the Nov 29, 2026 code. The iPhone app has not been released and is not part of the macOS download.

The Mac app reads each provider's own limits and dollar values. It does not scan logs or price tokens. The one figure it computes is ChatGPT's credits, at 4¢ each.

Cairn is an independent fork of [OpenUsage](https://github.com/robinebers/openusage) by Robin Ebers, starting from OpenUsage v0.8.0-beta.6, and it keeps that project's MIT license. It is not affiliated with or endorsed by Robin Ebers or the OpenUsage project. See [NOTICE](NOTICE) and [TRADEMARK.md](TRADEMARK.md).

| | Light | Dark |
| --- | --- | --- |
| **Priority** | <img src="assets/priority-light.jpg" alt="Cairn Priority tab in light mode, with pinned limits, limits running out, and a used-up limit" width="400"> | <img src="assets/priority-dark.jpg" alt="Cairn Priority tab in dark mode, with pinned limits, limits running out, and a used-up limit" width="400"> |
| **All Usage** | <img src="assets/all-usage-light.jpg" alt="Cairn All Usage tab in light mode, with Claude, ChatGPT, and Cursor usage" width="400"> | <img src="assets/all-usage-dark.jpg" alt="Cairn All Usage tab in dark mode, with Claude, ChatGPT, and Cursor usage" width="400"> |

## Install

Cairn needs macOS 15 (Sequoia) or later, on Apple Silicon or Intel.

When a release is published, download the universal disk image from the [releases page](https://github.com/AlexmChadwick/cairn/releases), open it, and drag Cairn to Applications. Until then, build it from source below.

Automatic updates are off until Cairn has its own update feed. The app still includes Sparkle, but no build sets a feed URL, so it never contacts an update server. See [Updates](docs/updates.md).

## Menu bar

**Settings → Display → Appearance → Icon Style** has two styles. Text is the default.

- **Text.** The strip shows the limits closest to running out: the provider's mark, a short name, and the value. It shows up to **Max Items in Menu Bar** (3 by default). Further limits appear as a count, such as `+7`. **Always Show in Menu Bar** (off by default) lists everything Priority lists, in Priority's order.
- **Bars.** The strip is one icon of up to five stacked bars, one per limit, in the same order as the panel. Bars always lists every bounded limit Priority lists, so **Always Show in Menu Bar** is hidden and your saved choice comes back when you return to Text. A limit with no cap, such as a balance, is skipped and does not take a slot. A used-up limit is an empty bar. With nothing to draw, the strip shows the app icon.

**App Icon Only**, and [Privacy Mode](docs/privacy.md#privacy-mode) while the screen is shared or recorded, also show the app icon. See [Menu bar](docs/menu-bar.md).

## Providers

Add accounts from the Accounts screen. A metric with no data stays hidden. Time ranges still show, at 0 when the provider reports nothing for them. What you need for each sign-in is in the [provider setup guide](docs/provider-setup.md). How each card behaves is in [Providers](docs/providers.md).

**Settings → Display → Appearance → Compact Layout** (off by default) tightens the panel’s spacing so more accounts fit without scrolling. See [Dashboard](docs/dashboard.md#compact-layout).

Antigravity and Copilot diagnostics summarize the quota response using known fields and fixed categories. Argon skip warnings also use fixed window categories. Kiro usage refusal warnings report the HTTP status. CLIProxyAPI refusal logs report the status and refusal category. HTTP diagnostics redact the Claude organization ID in reset paths.

For Claude, ChatGPT, Copilot, and Grok, the Mac app matches the request identity configured by OpenUsage v0.8.0-beta.8.

| Provider | What the card can show |
| --- | --- |
| Claude | Session, Weekly, Sonnet, Fable, Extra Usage (Spend on an Enterprise plan), Limit Resets |
| ChatGPT | Session, Weekly, Spark, Spark Weekly, Extra Usage (credits at 4¢), Credit Limit, Limit Resets, Today, Yesterday, Last 30 Days |
| Cursor | Total Usage, Cursor Models, Other Models, Extra Usage (Team Spend when the cap is the team's), Grok Bot, Requests, Credits, Today, Yesterday, Last 30 Days |
| Antigravity | Gemini 5h, Gemini, Argon, Claude 5h, Claude |
| Copilot | Credits, Extra Usage, Chat, Completions. An organization account shows Org Credits and Org Spend. A personal seat can sign in on github.com or on a company's GitHub Enterprise Cloud domain (GHE.com). |
| Devin | Daily, Weekly, Extra Usage |
| Grok | Weekly, Extra Usage |
| Kagi | Searches, Assistant, AI Usage, Account Balance, and the plan name |
| Kiro | Credits, Bonus Credits, Extra Usage, and the plan name |
| Muse Code | Session, Weekly |
| Ollama | Session, Weekly, Monthly, Extra Usage, Today, Yesterday, Last 30 Days, Requests |
| OpenCode | Session, Weekly, Monthly |
| OpenRouter | Balance, Today, Yesterday, This Week, This Month, Prior 30 Days, Key Limit, Budget, Free Requests |
| Z.ai | Session, Weekly, Web Searches, Limit Resets |
| Mistral | Enterprise (the default): Monthly Spend and Rate Limit. Personal account (Beta): the plan name and Vibe Plan. |
| CLIProxyAPI | The Claude, ChatGPT, Antigravity, Devin, and Grok logins on a hub you connect. See [CLIProxyAPI hubs](docs/cliproxyapi.md). |

The command line calls ChatGPT `codex`.

## iPhone

**Settings → General → iPhone → Publish to iCloud** is off by default. While it is on, this Mac writes its dashboard and the providers' daily totals to your private iCloud database. Credentials stay on the Mac. The unreleased Cairn for iPhone reads that record and does not sign in to providers. See [iCloud Sync](docs/icloud-sync.md) and [Cairn for iPhone](docs/ios-app.md).

## Documentation

- [Provider setup](docs/provider-setup.md): the credential or sign-in each provider needs
- [Providers](docs/providers.md): what each card shows
- [Menu bar](docs/menu-bar.md), [Dashboard](docs/dashboard.md), [Settings](docs/settings.md)
- [Accounts](docs/accounts.md) and [Import from OpenUsage](docs/import-from-openusage.md)
- [Privacy and security](docs/privacy.md): what is read, where it is stored, and what leaves the Mac
- [Release checklist](docs/release-checklist.md)
- The rest of the docs are indexed in [docs/README.md](docs/README.md)

## Build from source

### Mac

```sh
swift build
script/test_quiet.sh
./script/build_and_run.sh verify
```

`script/test_quiet.sh` is the way to run tests on a Mac someone is using. It passes extra arguments through to `swift test`, including `--filter`. The development app uses the bundle id `com.alexmchadwick.cairn.dev`, so it keeps its own settings and Keychain items and can run beside an installed Cairn. See [Debugging](docs/debugging.md) and [Contributing](CONTRIBUTING.md).

### iPhone

The Xcode project is generated with XcodeGen and is not committed. From a Mac with Xcode 27.2:

```sh
cd ios
xcodegen generate
xcodebuild -project CairnMobile.xcodeproj -scheme CairnMobile \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

`ios/project.yml` sets the deployment target to iOS 27.1 and Swift 6.4. The command above is a compile check. A launch needs the iCloud entitlement, so run from Xcode, which signs the simulator and device builds. Details, including the CloudKit containers, are in [Cairn for iPhone](docs/ios-app.md).

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md). Report security issues privately, as [SECURITY.md](SECURITY.md) describes. Changes that belong in OpenUsage itself should go to [the upstream project](https://github.com/robinebers/openusage).

## License

[MIT](LICENSE). The copyright notice in that file is Robin Ebers's, and Cairn keeps it. See [NOTICE](NOTICE) and [TRADEMARK.md](TRADEMARK.md).
