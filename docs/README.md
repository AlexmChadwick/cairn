# Cairn documentation

How the app behaves. If the app and a page here disagree, that is a bug.

## The app

- [Dashboard](dashboard.md): the Priority and All Usage tabs, right-click menus, reordering, shortcuts
- [Accounts](accounts.md): adding, renaming, and removing accounts, and how sign-in works
- [CLIProxyAPI hubs](cliproxyapi.md): the Claude, ChatGPT, Antigravity, Devin, and Grok logins of a
  CLIProxyAPI server
- [Menu bar](menu-bar.md): what the strip shows
- [Settings](settings.md): every option
- [Import from OpenUsage](import-from-openusage.md): bringing accounts and settings over from OpenUsage
- [Command line](cli.md): the `cairn` command and its JSON output
- [Refreshing](refreshing.md): when data updates and what happens when a fetch fails
- [Provider setup](provider-setup.md): the credential or sign-in each provider needs, and where Cairn reads it
- [Providers](providers.md): how each provider signs in and what it shows
- [Updates](updates.md): why auto-update is off for now, and how to update by hand
- [Proxy](proxy.md): sending provider requests through a proxy
- [Privacy and security](privacy.md): what is read, where it is stored, and what leaves the Mac
- [iCloud Sync](icloud-sync.md): publishing usage to your private iCloud for the iPhone app
- [Cairn for iPhone](ios-app.md): the read-only iPhone app and its widgets

## For developers

- [Architecture](architecture.md): the composition root, the stores, the account runtime, the AppKit bridge
- [Adding a provider](adding-a-provider.md): the sign-in and usage contract, and the steps to add one
- [Debugging](debugging.md): running a local build and reading its logs
- [Release checklist](release-checklist.md): build, sign, notarize, and check a release
