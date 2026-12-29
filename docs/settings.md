# Settings

Open Settings from the panel’s **⋯** menu or press **⌘,**. It has four tabs: General, Display,
Alerts, and Advanced. Changes apply at once. Hover the ⓘ beside a setting to see what it does.
VoiceOver reads that note as the setting’s hint.

Tab moves through the controls. When a tab has focus, Left and Right move between the four tabs.
Return leaves Settings. It stays with a text field that is editing, including the shortcut recorder.
Esc goes back.

## General

- **Launch at Login.** Starts Cairn when you sign in to your Mac.
- **Default Tab.** Priority or All Usage, the tab the panel opens to.
- **Global Shortcut.** Opens and closes the panel from any app. Click the field and press the keys.
- **Publish to iCloud.** Shares this Mac’s usage with [Cairn for iPhone](ios-app.md) through your
  private iCloud database, about every five minutes. Off by default. Turning it off asks for confirmation, then removes this Mac’s
  record. See [iCloud Sync](icloud-sync.md).
- **Import from OpenUsage…** Opens a preview of the accounts, Priority order, and settings Cairn can
  bring over from OpenUsage, then imports them. Shows only when OpenUsage’s data is on this Mac. See
  [Import from OpenUsage](import-from-openusage.md).

## Priority

- **Max Items in Menu Bar.** App Icon Only, or Up to 1 through Up to 5 limits, closest to running out
  first. Others show as a count, like `+7`. The default is Up to 3. See [Menu bar](menu-bar.md).
- **Always Show in Menu Bar.** The menu bar lists everything Priority does, in its order: Pinned,
  Running Out, Use It or Lose It, then Used Up. Off by default, showing only what’s running out.
  Hidden while Icon Style is Bars, which always does this; your choice comes back, as you left it,
  with Text.
- **Warning.** A limit with this much left or less turns orange and moves to Running Out. 20% to
  70% left, 30% by default.
- **Critical.** A limit with this much left or less turns red. 5% to 25% left, 10% by default.
- **Burning Fast.** Also lists a limit under Running Out, and in the menu bar, when it would run out
  before it resets at your current pace, however much it has left. On by default.
- **Use It or Lose It.** Lists a limit in its own Priority section when it resets within 24 hours
  with over 50% left, the same rule as the alert of that name. It shows in the menu bar only with
  Always Show in Menu Bar on. On by default, and separate from the alert.

Warning and Critical always count what’s left, even with Show Usage As set to Used, and they also
pick which limits the menu bar shows and when the Warning and Critical notifications fire. Critical
always stays under Warning: moving one onto the other pushes the other 5% along.

## Appearance

- **Icon Style.** Text shows each limit’s mark and value in the menu bar. Bars shows one icon of up
  to five stacked usage bars. Text by default. The preview under Priority shows the style you pick.
  See [Menu bar](menu-bar.md).
- **Theme.** System, Light, or Dark.
- **Background.** System gives the panel the translucent material of the system’s menu bar extras,
  such as Control Center. Solid keeps an opaque panel. System by default. While Reduce Transparency
  or Increase Contrast is on in System Settings > Accessibility > Display, System shows as Solid, and
  a note under the setting says why. Increase Contrast also darkens warning and critical text so it
  stays readable on the light panel. The bars keep their system colours.
- **Compact Layout.** Tightens the dashboard’s spacing so more accounts fit without scrolling. A
  provider with one account shows the account’s name and plan on the provider’s line. Text keeps
  its size. Off by default. See [Dashboard](dashboard.md#compact-layout).
- **Time Format.** Auto (your macOS locale), 12-hour, or 24-hour.

## Usage

- **Show Usage As.** `48% used` or `52% left`, on the dashboard and in the menu bar.
- **Reset Times.** `Resets 3h 25m` or `Resets Wed 4:00 PM`.
- **Pace Marks.** A tick on each bar and Priority ring where usage would be at an even pace through
  the window. Off by default.

Click a limit’s amount or reset on the dashboard to flip either one.

## Notifications

All off by default. Turning the first one on asks macOS for permission.
If notifications are off for Cairn, click **System Settings** in the notice to open
**Notifications → Cairn** and allow them.

- **Critical.** A limit drops to its Critical level or less left (10% by default).
- **Warning.** A limit drops to its Warning level or less left (30% by default).
- **Will Run Out.** A limit may run out before its reset. After it fires, it waits until the limit’s
  pace eases to 90% of the limit before it can fire again.
- **Use It or Lose It.** A limit resets within 24 hours with over 50% left. Only for windows longer
  than a day, such as weekly and monthly limits, never the 5-hour session or a dollar spending cap.

Each fires once per metric per reset window. Click one to open All Usage.

## Privacy

- **Privacy Mode.** Shows the app icon instead of your usage, and blurs account names in the panel,
  while your screen is shared or recorded. Copied pictures blur account names while it’s on. Off by
  default.

See [Privacy](privacy.md).

## Claude

- **Claude Reset Grants.** Reads and claims Claude’s rate-limit reset grants. Anthropic answers that
  request only for Claude Code, so Cairn sends it with Claude Code’s identity, which Anthropic may
  not allow. Off by default. Usage reads also use Claude Code’s User-Agent. Profile reads use the
  system’s default User-Agent.

## Command line

- **Terminal Helper.** **Install…** links `/usr/local/bin/cairn` to the app’s `cairn`
  command, after a macOS administrator prompt. **Uninstall** asks for confirmation, then removes the link. It reads
  **Unavailable** when something Cairn didn’t install sits at that path. See
  [Command line](cli.md).

## Debug

- **Log Level.** Error, Warning, Info (default), or Debug. Choose Debug while you reproduce a
  problem. See [Debugging](debugging.md).

## Updates

- **Check Automatically.** Checks about once an hour and shows **Update Available** on the
  dashboard.
- **Beta Updates.** Includes pre-release builds.
- **Check for Updates…** checks now.

Every build disables these until Cairn has its own update feed. See [Updates](updates.md).
