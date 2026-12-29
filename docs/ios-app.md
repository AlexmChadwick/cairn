# Cairn for iPhone

CairnMobile (in `ios/`) is a read-only iPhone viewer for the usage a Mac publishes through
[iCloud Sync](icloud-sync.md). It holds no provider credentials and never writes to iCloud. It
reads every `DeviceUsage` record in the private `CairnUsage` zone and renders it.

The phone follows the Mac’s saved order and the Display settings in the snapshot: Show Usage As,
Reset Times, Warning, Critical, Pace Marks, Burning Fast, and Use It or Lose It.

## What it shows

- **Across Your Macs.** Today, Yesterday, and Last 30 Days, summed from each account’s reported
  days. Each day is read in the provider’s time zone: it counts once that local day has started, and
  a day that has not started is left out, including when a Mac’s clock has written tomorrow’s key.
  Dollars appear only when a provider reported spend. Token counts are the provider’s own
  `tokens` measure. Nothing on the phone is priced or estimated.
- **Priority.** The same sections as the Mac: Pinned, Running Out, Use It or Lose It, Needs
  Attention, and Used Up. A used-up limit is an empty ring at full strength.
- **All Usage.** One card per account, with the provider mark, the plan, and the weekly allowance.
  A spent weekly allowance is an empty track. Expanding the card shows each meter’s bar, pace tick,
  amount, and reset countdown. A figure with no limit shows its text, such as `$12.40 left`.

Data refreshes on launch, when the app returns to the foreground, and with pull to refresh. The Mac
publishes about every five minutes, so the phone is no fresher than that.

The layout follows [the iPhone Duo spec](iphone-duo-spec.md): one column on a compact width, two
columns when the scene is regular and wide enough for two panes, a side-by-side split on a book
fold, and totals on the upper half of a tabletop fold. The Mac picker, view picker, meters, and
refresh stay on the lower half, clear of the hinge. Selection, the open tab, expanded accounts, and
scroll position stay put across a fold. The Across Your Macs title rests in the same place when the
device is closed and when it is flat. It shifts a few points only while the hinge is partly open.

Signed out, restricted, and unavailable iCloud each have their own empty title. A refresh keeps
that empty page on screen instead of replacing it with a blank one. Loading Usage shows only before
the first result. Warning and critical numbers use colors that hold 4.5:1 on the card, and provider
marks hold 3:1 on their wash in both appearances. Accessibility text sizes use one aggregate column,
wrap meter labels, and turn the view picker into a menu. Rings and provider marks grow with text
size but stop at a cap, so a row keeps room for its words.

VoiceOver reads each meter as one sentence, such as “Session, 66 percent used, resets in 2 hours
and 5 minutes”. It says used or left to match the Show Usage As setting. Rings and bars are not read
on their own. Expanding a card is the only animation, and it is skipped under Reduce Motion. Across
Your Macs stays glass unless Reduce Transparency or Increase Contrast is on, when it uses a solid card.

## Widgets

- **Across Your Macs.** Home Screen small and medium, and Lock Screen inline, circular, and
  rectangular. Long-press and choose Edit Widget to show cost or token counts.
- **Priority Bars.** Up to five stacked bars on Home Screen small and medium, matching the Mac’s Bars
  menu icon geometry (including the 3% gap). A used-up allowance keeps its slot as an empty track.
  Lock Screen rectangular shows the stack plus the first two names. Circular shows one name.
  Inline shows two names when they fit on its single line, and otherwise the one that needs
  attention. A stale reading shows a compact age, such as 3h ago, on every family.

The widget extension reads CloudKit on WidgetKit’s schedule, about every half hour, and the app
asks the widgets to reload after a foreground fetch. The last good reading is cached for the signed-in
iCloud account. A failed refresh shows that reading and the time it was taken. Cached day tiles are re-anchored to
the current date, so a cached Today never labels an older day. A day with no reading says No Data.
Spend, token counts, and usage bars are marked privacy sensitive on every family, so the Lock Screen
and StandBy redact them. VoiceOver then says Usage hidden. Signed out, restricted, waiting for
a first publish, and unreachable states each say so, in title case. Those notices hold no usage, so
they are never redacted. Widget text stops growing at a large text size so the rows still fit.

## Wire contract

The app decodes `cairn.snapshot.v1` and `cairn.history.v1` in `ios/Shared/SyncWire.swift`, shared
with the widget extension. The reader is `ios/Shared/UsageSyncReader.swift`. Unknown JSON keys are
ignored. A schema bump, or a payload that fails the day and number checks, shows an update notice
instead of dropping a Mac silently. A record that omits one of the two fields still uses the field
it has. Only a field that is present and unreadable counts toward that notice. When the Mac payloads
change shape, update `SyncWire.swift` to match.

## Building

The Xcode project is generated. From the repository root, on a Mac with Xcode 27.2:

```sh
cd ios
xcodegen generate
xcodebuild -project CairnMobile.xcodeproj -scheme CairnMobile \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
xcodebuild -project CairnMobile.xcodeproj -scheme CairnMobile \
  -configuration Debug -destination 'platform=iOS Simulator,name=iPhone Duo' \
  CODE_SIGNING_ALLOWED=NO test
```

`xcodegen` writes `ios/CairnMobile.xcodeproj` from `ios/project.yml`. That project is not committed.
The unsigned simulator build is a compile check. A launch needs the iCloud entitlement, so run from
Xcode, which signs simulator and device builds.

Debug reads `iCloud.com.alexmchadwick.cairn.dev` in the Development environment, the same container
a dev Mac build writes. Release reads `iCloud.com.alexmchadwick.cairn` in Production. The app id is
`com.alexmchadwick.cairn.mobile` and the widget id is `com.alexmchadwick.cairn.mobile.widgets`. Both
need the CloudKit capability for the container they ship with. The team id is 832J6JB4V7. On device,
the iPhone must be signed into the same iCloud account as the Mac.

The deployment target is iOS 27.1, built with the iOS 27.1 SDK and Swift 6.4. Test on the iPhone Duo
simulator in Device Hub: open, closed, rotated, and folded. Also try a narrow Split View. Do not
size the layout from a hardcoded screen.
