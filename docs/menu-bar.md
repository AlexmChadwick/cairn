# Menu bar

The strip shows the limits closest to running out, or with Always Show in Menu Bar everything
Priority lists.

- Left-click the icon to open the panel. Right-click (or control-click) it for **Settings** and
  **Quit Cairn**.
- The strip shows the top limits of the dashboard’s [Running Out](dashboard.md#priority) list, up to
  **Settings → Display → Priority → Max Items in Menu Bar** (3 by default).
- With **Always Show in Menu Bar** on (off by default), it lists everything Priority does, in its
  order: Pinned, Running Out, Use It or Lose It, then Used Up. A pinned limit shows once, where
  Priority lists it.
- Each limit shows the provider’s mark, a short name, and its value. An account can appear more than once.
- VoiceOver reads each limit as the provider, the limit name, and the value. A percentage or amount
  says whether it is used or left. The icon itself stays the short form, such as `96%`.
- With **Settings → Display → Appearance → Icon Style** set to Bars (Text by default), the strip is
  one icon of up to five stacked bars, one per limit shown. Amounts with no cap are skipped and never
  use up one of the Max Items slots. Bars fill
  the way **Show Usage As** reads, and a used-up limit is an empty bar. With nothing to draw as a
  bar, it shows the app icon. Bars draw in the same order as the providers and metrics in the
  panel, and the icon always lists everything Priority does, as if Always Show in Menu Bar were on.
  That setting is hidden while Bars is chosen and applies again in Text.
- Limits past that number show as a count, like `+7`. Used Up limits never count. With Always Show
  in Menu Bar off, only limits running out show or count.
- With nothing to show, or with **App Icon Only**, the strip shows the app icon.
- With [Privacy Mode](privacy.md#privacy-mode) on, it shows the app icon while your screen
  is shared or recorded.
- When an [update](updates.md) is available, the app icon shows at the end of the strip until the
  update banner goes away.
- When a provider has more than one account, its mark carries the account name’s initials: "Personal"
  reads P and "Attention Machine 1" reads A1. Rename one of two accounts with the same initials to tell
  them apart.
