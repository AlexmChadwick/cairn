import Foundation

/// The OpenUsage settings Cairn can copy. Each one has the same key in both apps and lives in a
/// different domain; a value copies only when it is one Cairn itself could have saved.
///
/// Left out on purpose: `betaUpdatesEnabled`, since OpenUsage's early access channel says nothing
/// about Cairn's releases, and Icon Style, Launch at Login, and the refresh interval, which the
/// preview lists with their reasons.
struct OpenUsageSetting: Sendable, Equatable {
    enum Value: Sendable, Equatable {
        /// One of an enum's raw values, each with the label Settings shows for it.
        case choice([String: String])
        case flag
        /// A Priority level, as a % left, on Settings' 5% steps within its range.
        case level(ClosedRange<Int>)
    }

    let key: String
    let label: String
    let value: Value

    /// The value Cairn would save, or nil when OpenUsage's isn't one Cairn knows.
    func validated(_ raw: Any?) -> Any? {
        switch value {
        case .choice(let labels):
            guard let raw = raw as? String, labels[raw] != nil else { return nil }
            return raw
        case .flag:
            return raw as? Bool
        case .level(let range):
            guard let raw = raw as? Int, range.contains(raw), raw % PriorityLimits.step == 0 else { return nil }
            return raw
        }
    }

    /// How the preview shows a validated value.
    func describe(_ validated: Any) -> String {
        switch value {
        case .choice(let labels): (validated as? String).flatMap { labels[$0] } ?? ""
        case .flag: (validated as? Bool) == true ? "On" : "Off"
        case .level: "\(validated as? Int ?? 0)% left"
        }
    }

    static let all: [OpenUsageSetting] = [
        choice("appearance", "Theme", AppearanceSetting.allCases.map { ($0.rawValue, $0.label) }),
        choice("timeFormat", "Time Format", TimeFormatSetting.allCases.map { ($0.rawValue, $0.label) }),
        choice(DashboardTab.defaultKey, "Default Tab", DashboardTab.allCases.map { ($0.rawValue, $0.label) }),
        choice("meterStyle", "Show Usage As", WidgetDisplayMode.allCases.map { ($0.rawValue, $0.label) }),
        choice("resetDisplayMode", "Reset Times", ResetDisplayMode.allCases.map { ($0.rawValue, $0.label) }),
        choice("menuBarLimit", "Max Items in Menu Bar", MenuBarLimit.allCases.map { ($0.rawValue, $0.label) }),
        .init(key: "menuBarAlwaysShows", label: "Always Show in Menu Bar", value: .flag),
        .init(key: "priorityWarning", label: "Warning", value: .level(PriorityLimits.warningRange)),
        .init(key: "priorityCritical", label: "Critical", value: .level(PriorityLimits.criticalRange)),
        .init(key: "priorityBurningFast", label: "Burning Fast", value: .flag),
        .init(key: "priorityUseItOrLoseIt", label: "Use It or Lose It", value: .flag),
        .init(key: "paceMarks", label: "Pace Marks", value: .flag),
        .init(key: "hideUsageWhileScreenSharing", label: "Privacy Mode", value: .flag),
        choice(LogLevelSetting.key, "Log Level", LogLevelSetting.allCases.map { ($0.rawValue, $0.label) }),
    ]

    /// The four notification switches, under OpenUsage's `openusage.` prefix and Cairn's `cairn.` one.
    static let notificationKeys: [(from: String, to: String)] = PaceMilestone.allCases.map {
        ("openusage.notifications.\($0.rawValue)", $0.settingKey)
    }
    static let notificationsLabel = "Notifications"

    /// The panel heights the user dragged, copied quietly when Cairn has none of its own.
    static let panelHeightPrefix = (from: "openusage.panel.height.", to: "cairn.panel.height.")
    /// The Claude rate-limit windows OpenUsage last read (`ClaudeSessions.storageKey` in Cairn), kept
    /// only when Cairn has none of its own.
    static let claudeRateLimitsKey = (from: "openusage.claudeRateLimits.v1", to: "cairn.claudeRateLimits.v1")

    private static func choice(_ key: String, _ label: String, _ pairs: [(String, String)]) -> OpenUsageSetting {
        OpenUsageSetting(key: key, label: label, value: .choice(Dictionary(pairs, uniquingKeysWith: { first, _ in first })))
    }
}

/// One setting the import will copy, as the preview lists it.
struct OpenUsageSettingRow: Equatable, Identifiable {
    var id: String { label }
    let label: String
    let value: String
}

extension OpenUsageDefaults {
    /// The settings OpenUsage saved that Cairn would copy, in Settings' order, with their values.
    var importableSettings: [OpenUsageSettingRow] {
        var rows = OpenUsageSetting.all.compactMap { setting -> OpenUsageSettingRow? in
            setting.validated(object(forKey: setting.key)).map { .init(label: setting.label, value: setting.describe($0)) }
        }
        let alerts = OpenUsageSetting.notificationKeys.compactMap { object(forKey: $0.from) as? Bool }
        if !alerts.isEmpty {
            let on = alerts.filter { $0 }.count
            rows.append(.init(label: OpenUsageSetting.notificationsLabel, value: on == 0 ? "Off" : "\(on) On"))
        }
        return rows
    }

    /// Copies the importable settings into Cairn's defaults and returns their labels.
    func copySettings(into cairn: UserDefaults) -> [String] {
        var copied: [String] = []
        for setting in OpenUsageSetting.all {
            guard let value = setting.validated(object(forKey: setting.key)) else { continue }
            cairn.set(value, forKey: setting.key)
            copied.append(setting.label)
        }
        var copiedAlerts = false
        for (from, to) in OpenUsageSetting.notificationKeys {
            guard let on = object(forKey: from) as? Bool else { continue }
            cairn.set(on, forKey: to)
            copiedAlerts = true
        }
        if copiedAlerts { copied.append(OpenUsageSetting.notificationsLabel) }
        let heights = OpenUsageSetting.panelHeightPrefix
        for key in keys where key.hasPrefix(heights.from) {
            let target = heights.to + key.dropFirst(heights.from.count)
            guard let height = (object(forKey: key) as? NSNumber)?.doubleValue, height > 0,
                  cairn.object(forKey: target) == nil else { continue }
            cairn.set(height, forKey: target)
        }
        let limits = OpenUsageSetting.claudeRateLimitsKey
        if let windows = data(forKey: limits.from), cairn.object(forKey: limits.to) == nil {
            cairn.set(windows, forKey: limits.to)
        }
        return copied
    }
}

extension AppContainer {
    /// Brings the live app in step with what an import wrote: the settings the stores read once at
    /// launch, the carried Priority layout, and the logins of any hub it connected.
    func adoptOpenUsageImport(from defaults: UserDefaults = .standard) {
        dataStore.meterStyle = defaults.enumValue(forKey: "meterStyle", default: dataStore.meterStyle)
        dataStore.resetDisplayMode = defaults.enumValue(forKey: "resetDisplayMode", default: dataStore.resetDisplayMode)
        dataStore.menuBarLimit = defaults.enumValue(forKey: "menuBarLimit", default: dataStore.menuBarLimit)
        dataStore.menuBarAlwaysShows = defaults.bool(forKey: "menuBarAlwaysShows", default: dataStore.menuBarAlwaysShows)
        dataStore.priorityLimits = PriorityLimits(
            warning: defaults.object(forKey: "priorityWarning") as? Int ?? dataStore.priorityLimits.warning,
            critical: defaults.object(forKey: "priorityCritical") as? Int ?? dataStore.priorityLimits.critical
        )
        dataStore.showsBurningFast = defaults.bool(forKey: "priorityBurningFast", default: dataStore.showsBurningFast)
        dataStore.showsUseItOrLoseIt = defaults.bool(forKey: "priorityUseItOrLoseIt", default: dataStore.showsUseItOrLoseIt)
        dataStore.showsPaceMarks = defaults.bool(forKey: "paceMarks", default: dataStore.showsPaceMarks)
        hideFromScreenShare.isEnabled = defaults.bool(forKey: HideFromScreenShareSetting.key, default: hideFromScreenShare.isEnabled)
        AppearanceSetting.applyCurrent()
        layout.apply(registry: layout.registry)
        Task { await hubs.syncDue(maxAge: 0) }
    }
}
