# Import from OpenUsage

Cairn can bring over what OpenUsage 0.8 saved on this Mac, so you can switch without signing in to
every account again. The import only reads OpenUsage’s data. It never changes or removes OpenUsage’s
settings, files, or Keychain items.

## Where to find it

- **First launch.** When Cairn finds OpenUsage on this Mac, a small prompt offers the import once.
  Choose **Import…** to see what would come over, or **Not Now** to dismiss it for good.
- **Settings.** General, then **Import from OpenUsage…**. This stays available after the prompt is
  answered. The section only shows when OpenUsage’s data is on this Mac.

Offering the import only checks whether OpenUsage’s preferences keys and config paths exist. It
opens no OpenUsage file and reads no Keychain item. The preview, opened from **Import…** or from
Settings, reads account names, hubs, layout, and settings from those preferences, and checks
whether the old key files exist. It still does not open the files or the Keychain. The **Import**
button on that preview is what reads the Keychain items and the key files, and copies them into
Cairn’s own store. See [Privacy and security](privacy.md#import-from-openusage).

## What comes over

The sheet lists everything before anything is copied:

- **Accounts.** Each account you signed in to, in the order you added them. A new account goes to
  the bottom of its provider’s accounts, as one you add by hand does. Claude, ChatGPT, Grok, and
  Kiro’s Google and GitHub sign-ins come over without their tokens: these providers replace the
  refresh token on every renewal, so two apps sharing one would log each other out. Those accounts
  ask you to **Sign In Again…** before Cairn reads them.
- **CLIProxyAPI hubs.** The hub and its management key. Its accounts appear after the hub’s first
  refresh in Cairn.
- **OpenRouter and Z.ai keys from OpenUsage 0.7**, when OpenUsage 0.8 never moved them into its
  account list. The preview only checks that the file exists. Cairn reads the key in it after you click **Import**.
  A file with no usable key is listed as not imported, with the reason.
- **Priority order.** Your order, pins, and hidden metrics, when Cairn has no arrangement of its own
  yet. An arrangement you already made in Cairn is kept.
- **Settings** with the same meaning in both apps, such as Theme, Time Format, Default Tab, Show Usage
  As, Reset Times, the Priority levels, Privacy Mode, and the four notification switches. A value
  Cairn doesn’t recognize is left out.
- **Proxy settings**, as an option, when Cairn has no proxy config of its own. It takes effect the
  next time Cairn opens.

## What doesn’t

- **Menu Bar Icon Style.** OpenUsage has no such setting, so Cairn keeps its own.
- **Refresh interval.** Cairn reads each provider on its own interval. It isn’t a saved setting.
- **Launch at Login.** macOS keeps it for each app. Turn it on in Cairn’s General settings.
- OpenUsage’s analytics, its early access update channel, and anything Cairn can’t read. The sheet
  names each account it can’t read, with the reason.

## Keychain prompts

Sign-ins and hub keys live in OpenUsage’s Keychain items. macOS asks before letting Cairn read each
one; choose **Allow** to bring it over. If you choose **Deny**, Cairn stops asking for the rest and
lists them as not imported. You can run the import again from Settings at any time.

## Duplicates and the result

An account Cairn already has, by organization or by the same sign-in, is skipped, not added twice.
At the end, Cairn shows what it imported, what was already in Cairn, what it couldn’t import, and
what it left behind, each with the reason.

## Trying it in a development build

The development build (`com.alexmchadwick.cairn.dev`) never reads OpenUsage’s real data, so it
offers the import only over a fixture folder of fake data. Launch it with
`--openusage-fixture <folder>`, or set `CAIRN_OPENUSAGE_FIXTURE`. The checked-in fixture is
`script/fixtures/openusage-import`; its README lists what it holds. Production release builds compile
none of this, and `script/verify_no_demo.sh` checks the binary for it.
