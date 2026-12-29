# Updates

Auto-update is disabled in this fork until Cairn has its own update feed.

- The app still bundles [Sparkle](https://sparkle-project.org), but no build declares a feed
  (`SUFeedURL`), so the updater never starts and never contacts a server.
- **Check for Updates…** in the dashboard’s **⋯** menu and the **Settings → Updates** controls stay
  visible but inactive.
- To update, download a newer DMG from
  [Cairn’s GitHub releases](https://github.com/AlexmChadwick/cairn/releases) and drag it over the
  installed copy, or rebuild from source.

## Turning it back on

Once Cairn publishes its own signed appcast, add `SUFeedURL` and `SUPublicEDKey` back to the Info.plist
that `script/release.sh` writes, and generate the appcast in `release.yml`. Cairn must never point at
OpenUsage’s feed or key.
