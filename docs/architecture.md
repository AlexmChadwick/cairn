# Architecture

Cairn is a SwiftPM package with three targets:

- `Cairn`: the library, where everything lives.
- `CairnApp`: a thin executable, built as the `CairnApp` product and staged as `Contents/MacOS/Cairn`.
  It is not named `Cairn` because SwiftPM puts it beside the `cairn` CLI, and macOS file systems
  usually ignore case.
- `CairnCLI`: the `cairn` command, shipped at `Contents/Helpers/cairn`.

It uses Swift 6 with strict concurrency, and SwiftUI inside an AppKit status item and panel.

## Composition root

`AppDelegate` (`App/CairnApp.swift`) builds `AppContainer`, starts the refresh loop, creates
`StatusItemController`, and starts Sparkle. It also runs the key import inherited from the upstream
0.7.x line (`Stores/APIKeyV1Files.swift`), which finds nothing in a Cairn install.

`AppContainer` (`App/AppContainer.swift`) owns the long-lived stores:

| Store | Owns |
|---|---|
| `AccountStore` | Accounts, CLIProxyAPI hubs, and the `CredentialVault`. |
| `CLIProxyHubSync` | The reads that keep each hub’s accounts in step with its logins. |
| `LayoutStore` | Provider order, metric order, and undo history. |
| `PopoverState` | The popover’s screen and sheets. |
| `WidgetDataStore` | The latest snapshot per account, refresh errors, and display settings. |
| `AccountRenameStore` | Which account name is being edited. |
| `TelemetryRecorder` | Builds the daily events for a `TelemetrySink`; Cairn’s sink drops them. |
| `HideFromScreenShareSetting` | The Privacy Mode switch. |
| `ICloudPublisher` | Publish to iCloud: writes this Mac’s record after each refresh pass. |

Accounts are the source of truth. Every `AccountStore` change runs `AppContainer.syncAccounts`,
which swaps the runtimes in place and refreshes new ones. The status item and panel are never rebuilt.

## Accounts and sign-in

- `ProviderKind` (`Models/Account.swift`) lists the providers with their names, icons, links, and
  auth methods.
- `ProviderLogin` (`Services/ProviderLogin.swift`) is the sign-in contract. It drives a browser,
  token-page, or device-code prompt and returns a label and a credential. `ProviderLoginCatalog`
  maps each kind to its login.
- Browser logins live in `Services/BrowserProviderLogins.swift`, device-code, Cursor, and API-key logins in
  `Services/DeviceProviderLogins.swift`, and Devin’s in `Providers/Devin/DevinLogin.swift`.
- `CredentialVault` (`Services/AccountCredentialVault.swift`) keeps one credential per account in
  the app’s Keychain service.

A CLIProxyAPI hub (`Models/CLIProxyHub.swift`) is not a provider. Each supported login on a hub is an
ordinary account of its provider. Its `HTTPClient` is a `HubTunnel`
(`Services/CLIProxyHubClient.swift`), which sends each request through the hub, so the provider’s
own code runs unchanged.

## Usage

`AccountProviderRuntime` (`Providers/AccountProviderRuntime.swift`) runs one account. It declares
the account’s metrics (`widgetDescriptors`), loads the credential, calls the usage client, maps the
response to `MetricLine` values, and returns a `ProviderSnapshot`.

Each `Providers/<Name>/` folder has a `<Name>UsageClient` for HTTP and a `<Name>UsageMapper` that
maps the response. Token refresh and reset claims live there too, as runtime extensions. The
short per-provider reads sit in `Providers/AccountProviderRuntime+ProviderReads.swift`.

`LayoutStore` keeps which metrics the user hid and their order. `WidgetDataStore` turns snapshots
into data for the views.

## Refresh loop

`AppContainer.startRefreshing` runs at launch and then every 5 minutes (`RefreshSetting.interval`).

- Each pass refreshes accounts, checks quota notifications, and ticks the (no-op) telemetry recorder.
- An account is skipped if its snapshot is younger than its provider's interval
  (`RefreshSetting.interval(for:)`) or it is in backoff (`RefreshBackoff`). Each account starts after
  a random delay of up to `RefreshSetting.accountJitter` and has a two-minute deadline.
- Halfway between passes, `refreshHourlyReads` runs reads a provider must not get in the same burst
  as usage, such as Claude’s plan and reset grants.
- ⌘R runs `refreshAll(force: true)`, a manual refresh: it skips the cache but not the hourly reads,
  sends at most one request a minute per account (`RefreshSetting.manualRefreshFloor`), joins a read
  in flight, and waits out a backoff after a refused sign-in. Refreshes Cairn starts itself, such as
  after a reset claim, pass `manual: false` and skip those limits.

## Command line

`CairnCLI` finds the app bundle it ships inside and hands off to `UsageReader`, which reads
the stored accounts and the snapshot cache. `LimitsEnvelope` writes the `cairn.limits.v2`
JSON. The command never refreshes and never opens the Keychain.

## Views

- `StatusItemController` (`App/StatusItemController.swift`) owns the `NSStatusItem` and the
  `MenuBarPanel` that hosts `DashboardView`.
- `PriorityBoard` (`Models/PriorityBoard.swift`) ranks accounts for both the Priority tab and the
  menu bar, so the two always agree.
- `DashboardView` switches between the dashboard (`DashboardContentView`), Accounts
  (`AccountsView`, `AccountListView`, `AccountDetailView`, `HubDetailView`), and
  `SettingsScreen`.

## iCloud and the iPhone app

`ICloudPublisher` (`Stores/ICloudPublisher.swift`) builds a `SyncRecord` with `SyncDocumentBuilder`
(`Models/SyncDocuments.swift`) after every refresh pass and hands it to `CloudKitSyncStore`, which writes
the one `DeviceUsage` record this Mac owns. Each provider’s daily totals ride along in
`ProviderSnapshot.dailyUsage`. The iPhone app in `ios/` decodes the same payloads; see
[Cairn for iPhone](ios-app.md).

## Updates, telemetry, and logging

- `UpdaterController` wraps Sparkle. No build writes `SUFeedURL` until Cairn has its own feed, so the
  updater stays dormant. See [Updates](updates.md).
- `TelemetryRecorder` hands its events to `NoopTelemetrySink`, which drops them. Cairn sends no
  telemetry. See [Privacy](privacy.md).
- `AppLog` writes to unified logging (subsystem `Cairn`). It drops lines below the level set in
  Settings and redacts every message with `LogRedaction`. See [Debugging](debugging.md).
