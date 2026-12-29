import AppKit
import KeyboardShortcuts
import SwiftUI

struct SettingsScreen: View {
    var openURL: (URL) -> Void = { _ = NSWorkspace.shared.open($0) }

    @Environment(AppContainer.self) private var container
    @Environment(PopoverState.self) private var popover
    @Environment(WidgetDataStore.self) private var dataStore
    @Environment(UpdaterController.self) private var updater
    @Environment(PopoverBackgroundStore.self) private var backgroundStore: PopoverBackgroundStore?
    @AppStorage(AppearanceSetting.key) private var appearance = AppearanceSetting.system
    @AppStorage(TimeFormatSetting.key) private var timeFormat = TimeFormatSetting.auto
    @AppStorage(DashboardTab.defaultKey) private var defaultTab = DashboardTab.priority
    @AppStorage(PaceMilestone.critical.settingKey) private var criticalAlert = false
    @AppStorage(PaceMilestone.warning.settingKey) private var warningAlert = false
    @AppStorage(PaceMilestone.closeToRunningOut.settingKey) private var closeToRunningOut = false
    @AppStorage(PaceMilestone.useItOrLoseIt.settingKey) private var useItOrLoseIt = false
    @AppStorage(LogLevelSetting.key) private var logLevel = LogLevelSetting.info
    @AppStorage(PopoverBackgroundStyle.key) private var popoverBackground = PopoverBackgroundStyle.system
    @AppStorage(ClaudeResetGrantsSetting.key) private var claudeResetGrants = false
    @AppStorage(CompactLayoutSetting.key) private var compactLayout = false
    @State private var launchAtLogin = LaunchAtLoginSetting()
    @State private var commandLineTool = CommandLineToolInstaller()
    @State private var notificationsDenied = false
    @State private var isConfirmingUninstall = false
    @State private var isConfirmingICloudStop = false
    @State private var scrollPosition = ScrollPosition(edge: .top)

    /// How far a grouped `Form` already sets its cards in from every edge.
    private static let formRowInset: CGFloat = 20

    var body: some View {
        Form {
            switch popover.settingsTab {
            case .general: generalTab
            case .display: displayTab
            case .alerts: alertsTab
            case .advanced: advancedTab
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.never)
        .contentMargins(.horizontal, PanelMetrics.margin - Self.formRowInset, for: .scrollContent)
        .contentMargins(.top, DashboardContentView.barGap - Self.formRowInset, for: .scrollContent)
        .contentMargins(.bottom, PanelMetrics.margin - Self.formRowInset, for: .scrollContent)
        .scrollPosition($scrollPosition)
        .onChange(of: popover.settingsTab) { scrollPosition.scrollTo(edge: .top) }
        .onChange(of: popover.screen, initial: true) { _, screen in
            if screen == .settings {
                scrollPosition.scrollTo(edge: .top)
                launchAtLogin.refreshStatus()
                commandLineTool.refreshStatus()
                if criticalAlert || warningAlert || closeToRunningOut || useItOrLoseIt { checkNotificationPermission() }
            }
        }
    }

    @ViewBuilder
    private var generalTab: some View {
        Section {
            Toggle("Launch at Login", isOn: Binding(
                get: { launchAtLogin.isEnabled },
                set: { launchAtLogin.update(to: $0) }
            ))
            picker("Default Tab", selection: $defaultTab, options: DashboardTab.allCases.map { ($0, $0.label) })
            LabeledContent("Global Shortcut") {
                KeyboardShortcuts.Recorder(for: .togglePopover)
                    .disabled(popover.screen != .settings)
            }
        } footer: {
            if let errorMessage = launchAtLogin.errorMessage {
                SettingsNote(errorMessage)
            }
        }
        .onChange(of: defaultTab) { _, newValue in popover.dashboardTab = newValue }
        iCloudSection
        updatesSection
        // IMPORT-FROM-OPENUSAGE: the "Import from OpenUsage…" section. It hides itself in the dev builds
        // and when OpenUsage's data isn't on this Mac.
        OpenUsageImportSettingsRow()
    }

    @ViewBuilder
    private var iCloudSection: some View {
        let publisher = container.cloudPublisher
        Section {
            Toggle(isOn: Binding(get: { publisher.isEnabled }, set: { on in
                if on { Task { await publisher.setEnabled(true) } } else { isConfirmingICloudStop = true }
            })) {
                titled("Publish to iCloud", info: "Shows this Mac’s usage in Cairn for iPhone through your private iCloud. Sign-ins never leave this Mac.")
            }
            .accessibilityHint("Shows this Mac’s usage in Cairn for iPhone through your private iCloud. Sign-ins never leave this Mac.")
            .confirmationDialog(
                DestructiveConfirmation.stopPublishingToICloud.title,
                isPresented: $isConfirmingICloudStop,
                titleVisibility: .visible
            ) {
                Button(DestructiveConfirmation.stopPublishingToICloud.confirmLabel, role: .destructive) {
                    Task { await publisher.setEnabled(false) }
                }
            } message: {
                Text(DestructiveConfirmation.stopPublishingToICloud.message)
            }
        } header: {
            Text("iPhone")
        } footer: {
            if let error = publisher.lastError {
                SettingsNote(error)
            } else if publisher.isEnabled, let published = publisher.lastPublishedAt {
                Text("Published \(published.formatted(.relative(presentation: .named))).")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else if publisher.isRemovalPending {
                SettingsNote("Cairn is still removing this Mac from iCloud. It will try again after the next refresh.")
            }
        }
    }

    @ViewBuilder
    private var updatesSection: some View {
        @Bindable var updater = updater
        Section("Updates") {
            Toggle("Check Automatically", isOn: $updater.automaticallyChecksForUpdates)
                .disabled(!updater.isActive)
            Toggle("Beta Updates", isOn: $updater.betaChannelEnabled)
                .disabled(!updater.isActive)
            HStack {
                Spacer(minLength: 0)
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            }
        }
    }

    @ViewBuilder
    private var displayTab: some View {
        @Bindable var dataStore = dataStore
        Section {
            PriorityIconsPreview()
            picker("Max Items in Menu Bar", selection: $dataStore.menuBarLimit, options: MenuBarLimit.allCases.map { ($0, $0.label) })
            if dataStore.menuBarStyle != .bars {
                Toggle(isOn: $dataStore.menuBarAlwaysShows) {
                    titled("Always Show in Menu Bar", info: "Show icons in the menu bar even when nothing needs your attention.")
                }
                .accessibilityHint("Show icons in the menu bar even when nothing needs your attention.")
                .disabled(dataStore.menuBarLimit == .iconOnly)
            }
        } header: {
            Text("Priority")
        }
        Section {
            levelPicker("Warning", info: "When a limit turns into a priority.", severity: .warning,
                        selection: $dataStore.priorityLimits.warning, options: PriorityLimits.warningOptions)
            levelPicker("Critical", info: "When a limit turns critically low.", severity: .critical,
                        selection: $dataStore.priorityLimits.critical, options: PriorityLimits.criticalOptions)
            Toggle(isOn: $dataStore.showsBurningFast) {
                limitLabel("Burning Fast", info: "Will run out before it resets.") {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.severityColor(.warning))
                }
            }
            .accessibilityHint("Will run out before it resets.")
            Toggle(isOn: $dataStore.showsUseItOrLoseIt) {
                limitLabel("Use It or Lose It", info: PaceMilestone.useItOrLoseIt.settingSubtitle) {
                    Image(systemName: "hourglass.tophalf.filled")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.severityColor(.normal))
                }
            }
            .accessibilityHint(PaceMilestone.useItOrLoseIt.settingSubtitle)
        }
        Section("Appearance") {
            picker("Icon Style", selection: $dataStore.menuBarStyle, options: MenuBarStyle.allCases.map { ($0, $0.label) })
            picker("Theme", selection: $appearance, options: AppearanceSetting.allCases.map { ($0, $0.label) })
                .onChange(of: appearance) { AppearanceSetting.applyCurrent() }
            Picker(selection: $popoverBackground) {
                ForEach(PopoverBackgroundStyle.allCases, id: \.self) { Text($0.label).tag($0) }
            } label: {
                Text("Background")
                if let note = backgroundStore?.fallbackNote {
                    Text(note)
                }
            }
            Toggle("Compact Layout", isOn: $compactLayout)
            picker("Time Format", selection: $timeFormat, options: TimeFormatSetting.allCases.map { ($0, $0.label) })
        }
        Section("Usage") {
            picker("Show Usage As", selection: $dataStore.meterStyle, options: WidgetDisplayMode.allCases.map { ($0, $0.label) })
            picker("Reset Times", selection: $dataStore.resetDisplayMode, options: ResetDisplayMode.allCases.map { ($0, $0.label) })
            Toggle(isOn: $dataStore.showsPaceMarks) {
                titled("Pace Marks", info: "Where usage would be at an even pace.")
            }
            .accessibilityHint("Where usage would be at an even pace.")
        }
    }

    private var alertsTab: some View {
        Section {
            notificationToggle(.critical, isOn: $criticalAlert)
            notificationToggle(.warning, isOn: $warningAlert)
            notificationToggle(.closeToRunningOut, isOn: $closeToRunningOut)
            notificationToggle(.useItOrLoseIt, isOn: $useItOrLoseIt)
        } header: {
            Text("Notifications")
        } footer: {
            if notificationsDenied {
                notificationSettingsButton
            }
        }
    }

    var notificationSettingsButton: some View {
        NotificationSettingsButton(openURL: openURL)
    }

    private var uninstallConfirmation: DestructiveConfirmation {
        .uninstallTerminalHelper(path: commandLineTool.destinationPath)
    }

    @ViewBuilder
    private var advancedTab: some View {
        @Bindable var hideFromScreenShare = container.hideFromScreenShare
        #if CAIRN_DEVELOPMENT
        DevelopmentDataSettings()
        #endif
        Section {
            Toggle(isOn: $hideFromScreenShare.isEnabled) {
                titled("Privacy Mode", info: "Hide usage and account names from screenshots and recordings.")
            }
            .accessibilityHint("Hide usage and account names from screenshots and recordings.")
        } header: {
            Text("Privacy")
        }
        Section {
            Toggle(isOn: $claudeResetGrants) {
                titled("Claude Reset Grants", info: ClaudeResetGrantsSetting.info)
            }
            .accessibilityHint(ClaudeResetGrantsSetting.info)
        } header: {
            Text("Claude")
        }
        Section {
            LabeledContent {
                switch commandLineTool.status {
                case .installed:
                    Button("Uninstall") { isConfirmingUninstall = true }
                        .confirmationDialog(
                            uninstallConfirmation.title,
                            isPresented: $isConfirmingUninstall,
                            titleVisibility: .visible
                        ) {
                            Button(uninstallConfirmation.confirmLabel, role: .destructive) { commandLineTool.uninstall() }
                        } message: {
                            Text(uninstallConfirmation.message)
                        }
                case .notInstalled, .linkedToAnotherCopy:
                    Button("Install…") { commandLineTool.install() }
                case .conflict:
                    Text("Unavailable")
                        .foregroundStyle(.secondary)
                }
            } label: {
                titled("Terminal Helper", info: "Adds a global cairn command that prints the usage the app last fetched.")
            }
            .accessibilityHint("Adds a global cairn command that prints the usage the app last fetched.")
        } header: {
            Text("Command Line")
        } footer: {
            if commandLineTool.status == .conflict {
                SettingsNote("\(commandLineTool.destinationPath) already exists and wasn’t installed by Cairn.")
            } else if let errorMessage = commandLineTool.errorMessage {
                SettingsNote(errorMessage)
            } else if case .linkedToAnotherCopy = commandLineTool.status {
                SettingsNote("\(commandLineTool.destinationPath) points at another copy of Cairn. Install points it at this one.")
            }
        }
        Section {
            Picker(selection: $logLevel) {
                ForEach(LogLevelSetting.allCases, id: \.self) { Text($0.label).tag($0) }
            } label: {
                titled("Log Level", info: "How much detail Cairn writes to the macOS log. Choose Debug while you reproduce a problem.")
            }
            .accessibilityHint("How much detail Cairn writes to the macOS log. Choose Debug while you reproduce a problem.")
        } header: {
            Text("Debug")
        }
    }

    private func picker<Value: Hashable>(_ label: String, selection: Binding<Value>, options: [(Value, String)]) -> some View {
        Picker(label, selection: selection) {
            ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
        }
    }

    private func levelPicker(
        _ title: String, info: String, severity: WidgetData.MeterSeverity, selection: Binding<Int>, options: [Int]
    ) -> some View {
        Picker(selection: selection) {
            ForEach(options, id: \.self) { Text("\($0)% left").tag($0) }
        } label: {
            limitLabel(title, info: info) {
                Circle().fill(Theme.severityColor(severity)).frame(width: 8, height: 8)
            }
        }
        .accessibilityHint(info)
    }

    /// A Priority limit row's label: its mark, then its title with what it does behind an info icon.
    private func limitLabel(_ title: String, info: String, @ViewBuilder mark: () -> some View) -> some View {
        HStack(spacing: 8) {
            mark()
                .frame(width: 12, alignment: .center)
                .accessibilityHidden(true)
            titled(title, info: info)
        }
    }

    /// A row's title followed by an info icon that shows what the row does on hover.
    private func titled(_ title: String, info: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(title)
            Image(systemName: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
                .hoverTooltip(info, exposesAccessibilityHint: false)
        }
    }

    private func notificationToggle(_ milestone: PaceMilestone, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            titled(milestone.notificationTitle, info: milestone.settingSubtitle)
        }
        .accessibilityHint(milestone.settingSubtitle)
        .onChange(of: isOn.wrappedValue) { _, enabled in
            if enabled { checkNotificationPermission() }
        }
    }

    private func checkNotificationPermission() {
        Task { notificationsDenied = await !AppNotifications.shared.requestAuthorization() }
    }
}

/// Sample icons at the number the setting picks, so every choice looks different whatever is running
/// out right now. Shrunk to sit in a row however many it holds.
struct PriorityIconsPreview: View {
    @Environment(WidgetDataStore.self) private var dataStore

    private static let height: CGFloat = 30
    private static let largestScale: CGFloat = 0.85
    private static let samples: [(kind: ProviderKind, badge: String?, label: String, value: String, bar: Double)] = [
        (.claude, "P", "Weekly", "38%", 0.38), (.claude, "A1", "Session", "26%", 0.26), (.codex, nil, "Weekly", "31%", 0.31),
        (.cursor, nil, "Extra", "$310", 0.62), (.antigravity, nil, "Gemini", "12%", 0.12), (.grok, nil, "Weekly", "9%", 0.09),
        (.copilot, nil, "Credits", "7%", 0.07),
    ]

    static func sample(limit: MenuBarLimit, style: MenuBarStyle = .text) -> MenuBarContent {
        guard limit != .iconOnly else { return MenuBarContent(items: [], style: style) }
        let shown = samples.prefix(limit.count).enumerated().map { index, sample in
            MenuBarContent.Item(
                id: "sample.\(index)",
                provider: Provider(id: "sample.\(index)", kind: sample.kind, badge: sample.badge),
                label: sample.label,
                shortLabel: sample.label,
                value: sample.value,
                barFraction: sample.bar,
                speaksReading: sample.value.contains("%"),
                speaksRemaining: false
            )
        }
        return MenuBarContent(items: shown, overflow: samples.count - shown.count, style: style)
    }

    static func fittedSize(of strip: NSSize, in width: CGFloat) -> NSSize {
        let scale = min(largestScale, width / strip.width)
        return NSSize(width: strip.width * scale, height: strip.height * scale)
    }

    var body: some View {
        let content = Self.sample(limit: dataStore.menuBarLimit, style: dataStore.menuBarStyle)
        let strip = MenuBarStripRenderer.image(for: content) ?? MenuBarStripRenderer.appIcon
        GeometryReader { proxy in
            let size = Self.fittedSize(of: strip.size, in: proxy.size.width)
            Image(nsImage: strip)
                .renderingMode(.template)
                .resizable()
                .frame(width: size.width, height: size.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: Self.height)
        .accessibilityLabel("Menu Bar Preview")
    }
}

private struct SettingsNote: View {
    @Environment(\.increasesContrast) private var increasesContrast

    let text: LocalizedStringKey

    init(_ text: String) {
        self.text = LocalizedStringKey(text)
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            // The notice colour marks icons; text takes the darkened warning colour so light-mode notes
            // stay readable at caption size.
            .foregroundStyle(Theme.severityTextColor(.warning, increasesContrast: increasesContrast))
            .fixedSize(horizontal: false, vertical: true)
    }
}
