# Cairn iOS companion: iPhone Duo design spec

**Written:** Monday Nov 9, 2026, 3:15 PM ET  
**Audience:** coding agents building CairnMobile (read-only AI usage dashboard + Home/Lock Screen widgets), modeled on Runway’s RunwayMobile.  
**Device under test:** Apple iPhone Duo.  
**Rule:** adaptive layouts only. Do not lock pixel-perfect layouts to one posture until the maintainer confirms any edge-case preference. Prefer size classes, safe areas, and reserved regions.

---

## 1. Official identity and hardware (primary)

### Official name

**iPhone Duo.** Confirmed in Apple Newsroom (Sep 9, 2026) and Apple Support tech specs. Marketing and developer docs use this name; there is no separate "iPhone Fold" SKU.

Sources:

- https://www.apple.com/newsroom/2026/09/apple-unveils-iphone-duo/
- https://support.apple.com/en-us/148588
- https://www.apple.com/iphone-duo/

### Physical size and weight (Apple Support)

| Pose | Width | Height | Depth | Weight |
|------|-------|--------|-------|--------|
| Open | 6.48 in (164.6 mm) | 4.64 in (117.8 mm) | 0.21 in (5.2 mm) | 8.96 oz (254 g) |
| Closed | 3.31 in (84.1 mm) | 4.64 in (117.8 mm) | 0.44 in (11.3 mm) | same |

Source: https://support.apple.com/en-us/148588

### Displays (Apple Support tech specs)

| | Outer (cover / closed) | Inner (unfolded) |
|--|------------------------|------------------|
| Marketing size | 5.4-inch Super Retina XDR OLED | 7.6-inch Super Retina XDR OLED folding |
| Rectangular diagonal note | 5.36 in (viewable less) | 7.58 in (viewable less) |
| Native panel resolution | **1398 × 2034** px at **460 ppi** | **1878 × 2670** px at **430 ppi** |
| Shared features | Dynamic Island, Always-On, ProMotion up to 120 Hz, HDR, True Tone, P3, Haptic Touch, up to 3000 nits outdoor peak | same |
| Finish / camera notes | Ceramic Shield 2 front | Nano-texture finish; under-display FaceTime camera (hidden when unused) |

Apple states both displays share the same aspect ratio so content scales proportionally between open and closed.

Sources:

- https://support.apple.com/en-us/148588
- https://www.apple.com/newsroom/2026/09/apple-unveils-iphone-duo/

### Point sizes and scale (what Apple publishes vs what you must infer)

Apple Support publishes **pixel** resolutions and ppi, **not** UIKit point sizes.

**Verified from Apple App Store Connect screenshot specs** (these match outer native pixels; inner screenshot size differs from the panel pixel count):

| Display | App Store screenshot size | Implication if @3x UIKit scale |
|---------|---------------------------|--------------------------------|
| Outer | **1398 × 2034** (or 2034 × 1398 landscape) | **466 × 678 pt** |
| Inner | **2007 × 2853** (or 2853 × 2007 landscape) | **669 × 951 pt** |

Source: https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/

**Important discrepancy (do not paper over):**

- Panel (Apple Support): inner **1878 × 2670**
- App Store / typical Simulator capture size: inner **2007 × 2853**

A secondary write-up that claims to have checked the iOS 27.1 SDK and Duo simulator (https://heynavid.com/duo/developers/, last checked Oct 7, 2026) reports outer **466 × 678 pt @3x** and inner **669 × 951 pt @3x**, and infers the inner display may render at a higher density and downsample onto the 430 ppi panel (Plus-era pattern). **Apple does not state that downsample behavior in the Support tech specs or Newsroom.** Treat **466 × 678** and **669 × 951** as working UIKit sizes corroborated by App Store screenshot dimensions and simulator reports, and always read live size from the scene/view (`GeometryReader` / `onGeometryChange` / `view.bounds`), never hardcode.

**Scale factor:** use `traitCollection.displayScale` or `@Environment(\.displayScale)` at runtime. Do not assume a constant. (Prepare guidance: https://developer.apple.com/iphone-duo/prepare/)

### Safe areas and hinge / crease region

**Safe area inset point values are not published as a fixed table for iPhone Duo in the sources below.** Apple’s guidance:

- Place interactive controls inside the safe area.
- Safe areas are often **asymmetric** on Duo (vertical system bars on one edge). Handle each edge independently; never assume left == right or top == bottom.
- Navigation / tool / tab bars lay out outside the content safe area and avoid status bar / camera automatically when built with the 27.1 SDK.
- Layout margins are also asymmetric.

Sources:

- Tech Talk "Prepare your app for iPhone Duo": https://developer.apple.com/videos/play/tech-talks/111461/
- Prepare page: https://developer.apple.com/iphone-duo/prepare/

**Hinge / crease for layout:** Apple exposes this as a **reserved region** of kind `.division`, not as a published crease width in points.

- Active only when the device is **partially open**. Fully open / flat: division is inactive (zero width / not returned by default).
- Book fold: vertical division down the center (side-by-side halves).
- Laptop / tabletop fold: horizontal division across the center (stacked halves).
- Query with `GeometryProxy.reservedRegions(kind:options:)` (SwiftUI) or `UIView.reservedRegions` (UIKit). Pass `.includeInactive` only for decisions that must hold in every pose (e.g. prefer an even column count).

Sources:

- SwiftUI ReservedRegion docs: https://developer.apple.com/documentation/swiftui/reservedregion
- Tech Talk "Strike a pose with adaptive layouts on iPhone Duo": https://developer.apple.com/videos/play/tech-talks/111463/
- Preparing overview: https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo

**Occlusion regions:** outer front camera is always an occlusion; inner under-display FaceTime camera is an occlusion only while in use. Keep critical controls clear of active occlusions.

---

## 2. HIG / adaptive layout guidance (primary)

Canonical HIG page (exists; cited from Design What’s New Sep 9, 2026):

- https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo
- Design What’s New entry: https://developer.apple.com/design/whats-new/

Companion Tech Talks (design + engineering):

- Design for iPhone Duo: https://developer.apple.com/videos/play/tech-talks/111466/
- Strike a pose with adaptive layouts: https://developer.apple.com/videos/play/tech-talks/111463/
- Leverage multiple displays and scenes: https://developer.apple.com/videos/play/tech-talks/111464/
- Prepare your app: https://developer.apple.com/videos/play/tech-talks/111461/
- Prepare landing: https://developer.apple.com/iphone-duo/prepare/
- Preparing overview: https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo

### Size classes and postures

Apple’s design guidance (Tech Talk 111466): **do not design a custom screen per pose.** Target two size classes:

| Context | Horizontal size class | Notes |
|---------|----------------------|-------|
| Outer display (closed) | **compact** | Wider and shorter than a classic tall iPhone; system controls sit on the **side** (vertical bars) |
| Inner display (open, flat) | **regular** | Treat as a natural extension of an iPad-style layout, still phone idiom |
| Partially folded (book or tabletop) | still driven by size class + **division region** | Displace interactive UI off the fold; scrolling content may cross the fold |
| Split View half | can be compact or regular depending on slot | All apps participate in side-by-side Split View on Duo |

Also: **do not** use `userInterfaceIdiom`, `UIDevice.orientation`, or `statusBarOrientation` for layout. Compare available width/height from the view/scene instead.

### Continuity on fold / unfold

- One view hierarchy per size-class branch; posture changes spacing, pane placement, and displacement, not a different app.
- Preserve functionality and general hierarchy across outer and inner. Do not hide features only on one display.
- Prefer small displacement of existing elements over wholesale rearrangement.
- System components (sheets, alerts, menus, toolbar buttons) already nudge away from the fold; use them when possible.
- Continuous scrolling lists/feeds/documents: do **not** displace; let them scroll across the fold.

### Multi-column / arrangements

New in iOS 27.1:

- SwiftUI `ArrangementView` + `.arrangementViewStyle(.split | .overlay | .automatic)`
- UIKit `UIArrangementViewController`
- Split: main/detail side-by-side (or vertical when taller than wide); can restrict axes
- Overlay: foreground/background; can read `@Environment(\.overlayArrangementZIndex)`
- Do **not** nest NavigationSplitView inside ArrangementView, or put ArrangementView inside List/ScrollView

Also prefer system `NavigationSplitView`, `TabView`, `List`, `ScrollView` where they fit; they adapt for free.

### Hinge APIs (effects, not layout)

| Framework | API | Status values | Angle |
|-----------|-----|---------------|-------|
| SwiftUI | `.onHingeChange { old, context in … }` | `.closed`, `.partiallyOpen`, `.fullyOpen` | `hinge.angle` (`Angle`) |
| UIKit | `UIHingeInteraction` | same (+ `.unknown` per secondary SDK notes) | radians |

- `context.hinge == nil` on non-hinge devices.
- Use hinge for interactions/effects (parallax, pitch bend, etc.).
- Use reserved regions + arrangements for layout.
- Angle update rate/granularity is system policy; do not depend on a fixed frequency.

Source: https://developer.apple.com/videos/play/tech-talks/111464/  
Docs stub: https://developer.apple.com/documentation/swiftui/devicehinge

### Vertical bars / environment values (must follow for 27.1)

When built with **iOS 27.1 SDK**, apps go edge-to-edge; toolbars and tab bars appear **vertically** below the status bar on the outer display and on inner landscape. Inner portrait keeps horizontal bars (per Design Tech Talk).

Related APIs called out in secondary SDK notes and Tech Talks (verify symbols in Xcode 27.1):

- SwiftUI: `toolbarVerticalBehavior(.disabled)` to opt a screen out; `@Environment(\.toolbarVerticalEdge)`
- UIKit: `preferredVerticalBarBehavior` / `verticalBarEdge` trait
- Toolbar items need an **icon** to appear in a vertical bar; text-only / wide custom views stay horizontal

### Widget families / sizes specific to Duo

**Not verified from a primary Apple source that Duo adds new `WidgetFamily` cases.**

What is verified:

- Open Home Screen shows **two pages** with **Today View** (vertically scrolling widgets) on the left (Newsroom).
- StandBy works on outer or inner when propped, even without charging; widget-style faces (Newsroom).
- Dynamic Island is vertical on Duo and expands for Live Activities (Newsroom / Design Tech Talk).
- App Store screenshot sizes for Duo are listed above.

For Cairn widgets: ship standard WidgetKit families (at minimum small + medium Home Screen; Lock Screen circular / rectangular / inline as Runway does). Size from `widgetFamily` and container proposals; preview on the Duo simulator in both postures. Do **not** invent a Duo-only family without confirming in WidgetKit docs for the 27.1 SDK.

WidgetKit overview: https://developer.apple.com/documentation/widgetkit

### Multiple scenes / outer accessory (usually N/A for Cairn)

- Inner display can create additional windows of the same app; outer cannot.
- Simultaneous dual-display UI is currently for **camera capture accessories** (`CameraCaptureAccessory` / `UISceneAccessory.cameraCapture`). Cairn is a read-only usage dashboard: **do not** depend on dual-display accessory unless a future feature needs a camera preview.

Source: https://developer.apple.com/videos/play/tech-talks/111464/

---

## 3. OS, SDK, Xcode, Simulator

| Requirement | Value | Source |
|-------------|-------|--------|
| Device ships with | **iOS 27.1** | Newsroom pricing/availability notes |
| Full Duo optimization | Build with **iOS 27.1 SDK or later** | https://developer.apple.com/iphone-duo/prepare/ |
| Toolchain | **Xcode 27.1** (includes Duo simulator / Device Hub) | Prepare page; https://developer.apple.com/news/?id=kkphp5qo |
| Older SDKs | iOS 26 or earlier: letterboxed / avoids status bar & camera; iOS 27.0: better but not full vertical-bar layout | Prepare page |

### How to target Simulator

1. Install **Xcode 27.1**.
2. Open **Device Hub** (Xcode 27 moved simulators here; Prepare page and Tech Talk 111461).
3. Choose the **iPhone Duo** simulator.
4. Use on-screen controls to **open, close, rotate, and fold**.
5. Also test the **iOS resizable simulator** and **iPhone Mirroring** on macOS 27 for extreme resize cases.
6. Before shipping a 27.1 build, verify content still works when bars become vertical.

Cairn deployment target: **iOS 27.1** minimum if Duo-native layouts (ArrangementView, reserved regions, vertical bars) are required. If a lower deployment is needed for other iPhones, gate Duo APIs with availability checks and keep a compact-width fallback.

App Store: Duo screenshots optional until **April 2027**, then required for apps using iOS 27.1 SDK or later. Submitting Duo screenshots shows a Duo-optimized badge.

Sources:

- https://developer.apple.com/iphone-duo/prepare/
- https://developer.apple.com/news/?id=kkphp5qo
- https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/

---

## 4. Concise design spec for the coding agent (CairnMobile)

### Product shape (from RunwayMobile, adapted)

Read-only companion. No provider credentials on phone. Sync via iCloud/CloudKit from Mac. Dashboard:

- Aggregate "Across your Macs" tiles (Today / Yesterday / Last 30 Days + trend)
- Per-Mac sections with provider rows (plan, weekly quota %, expandable meters)
- Pull-to-refresh + foreground refresh
- Widgets: Home Screen small/medium; Lock Screen circular/rectangular/inline showing aggregate usage

Model: https://github.com/mstallone/runway/blob/main/docs/ios-app.md

### Layouts by posture (build these; do not hardcode device pixels)

#### A. Compact width (outer display, and narrow Split View)

- Single-column scroll: aggregate header, then Mac sections.
- Provider rows: leading icon + name, trailing percent or empty bar when weekly allowance is exhausted (match Mac Cairn empty-bar rule).
- Rely on **system vertical tab/tool bars**; keep custom chrome inside safe area.
- Offset content with horizontal safe-area / layout margins so it is not covered by the side status bar / Dynamic Island / vertical controls.
- One-handed glanceable: prioritize "Across your Macs" Today tile above the fold.

#### B. Regular width, flat open (inner display)

- Prefer **two-column** layout:
  - Leading: Mac list / "Across your Macs" summary
  - Trailing: selected Mac detail (providers, meters, charts)
- Or `NavigationSplitView` / `ArrangementView` `.split` with primary = Mac picker, secondary = detail.
- Inner portrait may keep horizontal bars; landscape expects vertical bars. Do not fight the system.
- Charts and multi-provider grids: use flexible grids; with `.includeInactive` division present, prefer **even** column counts so a future fold lands on a gutter.

#### C. Partially folded (division active)

- Keep the same hierarchy; **displace** interactive meters and buttons entirely to one side of the division (or use `ArrangementView` so panes sit on either side).
- Book (vertical fold): summary | detail side by side.
- Tabletop (horizontal fold): glanceable totals / charts on the upper half; tappable provider list / refresh on the lower half if you add a tabletop-aware arrangement. Optional; if implemented, same controls must exist in other poses.
- Lists may scroll across the fold; **buttons, gauges you tap, and segmented controls must not**.

#### D. Continuity rules

- Selection, expanded provider, and scroll position should survive fold/unfold where UIKit/SwiftUI scene lifecycle allows (`viewWillTransition`, scene phase). Prefer identity-stable views.
- No feature exclusive to outer or inner.
- Never size from `UIScreen.main`. Never branch on idiom == .phone vs .pad for Duo layouts.

### Breakpoints (logical, not pixel)

| Breakpoint | Signal | Layout |
|------------|--------|--------|
| Compact | `horizontalSizeClass == .compact` | Single column |
| Regular | `horizontalSizeClass == .regular` | Split / two column |
| Folded | active `.division` reserved region | Displace or ArrangementView panes |
| Tabletop hint | regular width + division where region width > height | Optional stacked arrangement |
| Split View | scene width narrow despite Duo hardware | Fall back to compact column |

Do **not** use magic numbers like `bounds.height == 844`.

### Must-follow rules (checklist)

1. Build with **Xcode 27.1 / iOS 27.1 SDK**; test in **iPhone Duo** Device Hub simulator across open, closed, rotate, fold.
2. Size from view/scene; scale from trait / environment.
3. Design for **compact** and **regular** only; posture adjusts numbers, not a second app.
4. Respect **asymmetric** safe areas and layout margins.
5. Interactive UI clear of active **division** and **occlusion** regions; use system sheets/alerts/menus for free fold avoidance.
6. Prefer `NavigationSplitView` / `ArrangementView` / `TabView` / `List` over hand-rolled geometry.
7. Use `onHingeChange` only for effects, not structural layout.
8. Widgets: standard families; reload on foreground fetch; cache last-good totals; show staleness honestly (Runway pattern).
9. App Store screenshots when ready: outer 1398×2034 and inner 2007×2853 (and landscapes).
10. High polish: SF Pro, system materials / Liquid Glass where appropriate for iOS 27, Dynamic Type, Reduce Motion, VoiceOver labels on every meter.

### Explicit unknowns (do not invent)

| Item | Status |
|------|--------|
| Exact published UIKit point size for inner panel vs screenshot size | Panel 1878×2670 vs screenshot 2007×2853; use live geometry |
| Numeric safe-area insets per edge | Not in Support tech specs; read at runtime |
| Exact hinge crease width in points | Not published; use `reservedRegions(.division).frame` |
| Duo-specific `WidgetFamily` | Not found in primary WidgetKit pages reviewed |
| Full HIG page prose | Page exists at designing-for-iphone-duo; fetch returned a stub; Tech Talks + Prepare docs used as primary substitutes |

---

## 5. Source index

Primary Apple:

1. Newsroom unveil: https://www.apple.com/newsroom/2026/09/apple-unveils-iphone-duo/
2. Tech specs: https://support.apple.com/en-us/148588
3. Product: https://www.apple.com/iphone-duo/
4. Prepare: https://developer.apple.com/iphone-duo/prepare/
5. Preparing overview: https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo
6. HIG Designing for iPhone Duo: https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo
7. Design What’s New: https://developer.apple.com/design/whats-new/
8. ReservedRegion: https://developer.apple.com/documentation/swiftui/reservedregion
9. DeviceHinge: https://developer.apple.com/documentation/swiftui/devicehinge
10. ArrangementView: https://developer.apple.com/documentation/swiftui/arrangementview
11. Screenshot specs: https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/
12. Submit news: https://developer.apple.com/news/?id=kkphp5qo
13. Tech Talks 111461, 111463, 111464, 111466 (URLs above)
14. WidgetKit: https://developer.apple.com/documentation/widgetkit

Corroboration (not primary; used only where marked):

- MacRumors roundup: https://www.macrumors.com/roundup/iphone-duo/
- heynavid Duo developer notes (SDK/simulator claims): https://heynavid.com/duo/developers/

Runway reference:

- https://github.com/mstallone/runway/blob/main/docs/ios-app.md
