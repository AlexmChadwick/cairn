# Privacy and security

What Cairn reads, where it keeps it, and what leaves the Mac. To report a vulnerability, use [SECURITY.md](../SECURITY.md). Do not open a public issue for that.

Cairn does not look through other apps' files, Keychain items, databases, or environment variables for credentials. You add each account from the Accounts screen. The one exception is [Import from OpenUsage](import-from-openusage.md), described below.

## What is read

For each account you add, a refresh calls that provider's usage API with the credential stored for the account. Sign-in also calls the provider's token endpoint, or opens a page in your browser. The hosts are listed in [Provider setup](provider-setup.md).

Cairn does not scan local logs, and it does not price usage from a model list. The one computed dollar figure is ChatGPT's credits, at 4¢ each, from the credit count the API returns.

A [CLIProxyAPI hub](cliproxyapi.md) is read with the management key you entered. Its accounts are then read through that hub.

The `cairn` command reads the last fetched usage from the app's preferences. It makes no network request and reads no Keychain item. Its output includes each account's name, which can be a sign-in email address.

## Where it is stored

| Data | Where |
| --- | --- |
| OAuth tokens and API keys, one item per account | Keychain service `com.alexmchadwick.cairn.accounts`. Removing the account deletes the item. |
| A CLIProxyAPI hub's management key | Keychain service `com.alexmchadwick.cairn.cliproxy-hubs`. Removing the hub deletes the item. Hub accounts hold no token. |
| Account names, order, layout, settings, and the last mapped usage snapshot | The app's preferences. The snapshot key is `cairn.providerSnapshots.v12`. macOS stores preferences on disk. |
| Raw provider response bodies | Not stored. Logs omit query strings, headers, and response bodies. |
| Proxy URL, including a password if you put one in it | `~/.cairn/config.json`, which you write. Cairn reads it at launch and does not write or log the password. |
| iCloud device id, only so this Mac keeps updating the same record | Application Support, in a file named `icloud-device-id` under the app's bundle id. It is a random UUID, not a credential. |
| A local install id and the dates of the last daily bookkeeping tick | A preferences suite named `<bundle id>.telemetry`. |

The release bundle id is `com.alexmchadwick.cairn`. The development app is `com.alexmchadwick.cairn.dev` and does not use the installed app's preferences or Keychain items.

## What leaves the Mac

Cairn sends no analytics and no crash reports. It links no analytics SDK and holds no analytics key. The shipping app passes every telemetry event to a sink that drops it, so the install id and the day stamps stay on the Mac.

The network requests it does make:

- The providers you add, their sign-in and token endpoints, and a CLIProxyAPI hub you add. If `~/.cairn/config.json` enables a proxy, those requests go through it. The browser page for a sign-in, and its `localhost` callback, use the browser's own proxy settings.
- Your private iCloud database, only while [Publish to iCloud](icloud-sync.md) is on. The record holds the dashboard (account names, which can be sign-in email addresses, plans, metrics, and display settings), this Mac's name, and the daily totals a provider reported. It does not hold a credential, a token, an API key, or a raw provider response. Turning it off deletes this Mac's record. The iPhone app only reads that database. It never writes to it and holds no provider credentials.

No build sets an update feed URL, so the bundled updater does not start and does not contact an update server. See [Updates](updates.md).

## Keychain

Cairn's own items are generic passwords in the two services above. The app can read and write those without a prompt, because it created them.

OpenUsage's items are in different services, `com.robinebers.openusage.accounts` and `com.robinebers.openusage.cliproxy-hubs`. Cairn does not touch them until you click **Import** on the preview. macOS then asks before each item. The import only copies what it needs into Cairn's own services. It never adds, updates, or deletes an OpenUsage item.

## Import from OpenUsage

Cairn can copy accounts and settings from OpenUsage 0.8 on this Mac. It never writes or deletes OpenUsage's preferences, files, or Keychain items.

**Detect.** To decide whether to offer the import, Cairn loads OpenUsage's preferences domain, `com.robinebers.openusage`, and checks whether the accounts, layout, or settings-schema keys are present. It also checks whether `~/.config/openusage` or `~/.openusage/config.json` exists. That check does not open those files and does not read the Keychain. The first-launch prompt stops there. **Not Now** and **Import…** both record, in Cairn's own preferences, that the prompt was answered. **Not Now** does nothing else.

**Preview.** **Import…** on the prompt, or **Import from OpenUsage…** in Settings, reads account names, hub addresses, layout, and settings from that preferences domain, and checks whether OpenUsage 0.7's OpenRouter and Z.ai key files exist. It still does not open those files and does not read the Keychain, so the preview cannot prompt.

**Import.** The **Import** button on the preview is the read. Cairn then reads the Keychain items, opens the key files that the preview only checked for, and, if you leave the proxy option on, reads `~/.openusage/config.json` and copies it to `~/.cairn/config.json` when Cairn has no proxy file of its own. A denied Keychain prompt stops the remaining Keychain reads. You can run the import again from Settings.

The development app never reads the real OpenUsage domain or Keychain. It offers the import only over a fixture folder. See [Import from OpenUsage](import-from-openusage.md).

## Privacy Mode

**Settings → Advanced → Privacy → Privacy Mode** hides usage and account names from screenshots and recordings. While the screen is shared or recorded, the menu bar shows the app icon and the panel blurs account names. While Privacy Mode is on, a copied usage picture blurs every account name. While it is off, copied pictures leave email addresses out. It is off by default. A single still screenshot (⌘⇧3, ⌘⇧4) cannot be detected, so use the copy button when you want a picture that follows this rule.
