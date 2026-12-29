import AppIntents
import Foundation
import WidgetKit

struct WidgetUsage: Codable, Equatable, Sendable {
    struct Day: Codable, Equatable, Sendable {
        var date: String
        var tokens: Double
        var spend: Double?
    }

    var today: Day?
    var yesterday: Day?
    var last30Spend: Double?
    var last30Tokens: Double
    var trend: [Day]
    var partial: Bool
    var fetchedAt: Date

    init(
        today: Day?, yesterday: Day?, last30Spend: Double?, last30Tokens: Double,
        trend: [Day], partial: Bool, fetchedAt: Date
    ) {
        self.today = today
        self.yesterday = yesterday
        self.last30Spend = last30Spend
        self.last30Tokens = last30Tokens
        self.trend = trend
        self.partial = partial
        self.fetchedAt = fetchedAt
    }

    init(combined: CombinedUsage, partial: Bool, fetchedAt: Date) {
        today = combined.today.map(Day.init)
        yesterday = combined.yesterday.map(Day.init)
        last30Spend = combined.last30Spend
        last30Tokens = combined.last30Tokens
        trend = combined.trend.map(Day.init)
        self.partial = partial
        self.fetchedAt = fetchedAt
    }

    func reanchored(to now: Date, timeZone: TimeZone = .current) -> WidgetUsage {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = UsageSyncReader.dayFormatter(timeZone)
        let todayKey = formatter.string(from: now)
        let yesterdayKey = calendar.date(byAdding: .day, value: -1, to: now).map { formatter.string(from: $0) }
        let originalToday = today
        var usage = self
        if usage.today?.date != todayKey { usage.today = nil }
        if usage.yesterday?.date != yesterdayKey {
            usage.yesterday = originalToday?.date == yesterdayKey ? originalToday : nil
        }
        return usage
    }
}

extension WidgetUsage.Day {
    init(_ day: CombinedUsage.Day) {
        self.init(date: day.date, tokens: day.tokens, spend: day.spend)
    }
}

struct WidgetBar: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var title: String
    var providerName: String
    var fraction: Double
    var isEmptyTrack: Bool
    /// Optional so a cache written before this field existed still decodes.
    var showsUsed: Bool? = nil

    var accessibility: String {
        SpokenUsage.bar(
            providerName: providerName, title: title, fraction: fraction,
            isEmptyTrack: isEmptyTrack, showsUsed: showsUsed
        )
    }
}

struct WidgetCacheEnvelope: Codable, Sendable {
    var usage: WidgetUsage
    var bars: [WidgetBar]
    var deviceName: String?
    var accountToken: Data
}

enum WidgetCache {
    private static let key = "cairn.widgetCache.v1"

    static func save(usage: WidgetUsage, bars: [WidgetBar], deviceName: String?, accountToken: Data?) {
        guard let accountToken else {
            clear()
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let envelope = WidgetCacheEnvelope(usage: usage, bars: bars, deviceName: deviceName, accountToken: accountToken)
        if let data = try? encoder.encode(envelope) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func load() -> WidgetCacheEnvelope? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let envelope = try? SyncWire.decoder().decode(WidgetCacheEnvelope.self, from: data),
              envelope.accountToken == currentAccountToken()
        else {
            if UserDefaults.standard.data(forKey: key) != nil { clear() }
            return nil
        }
        return envelope
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    static func currentAccountToken() -> Data? {
        guard let token = FileManager.default.ubiquityIdentityToken else { return nil }
        return try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
    }
}

enum WidgetNotice: Equatable, CaseIterable, Sendable {
    case signedOut
    case restricted
    case accountChanged
    case waitingForMacs
    case noRecentUsage
    case updateApp
    case unavailable
    case unreachable
    case allClear

    var text: String {
        switch self {
        case .signedOut: "Sign In to iCloud"
        case .restricted: "iCloud Restricted"
        case .accountChanged: "iCloud Account Changed"
        case .waitingForMacs: "Waiting for Your Macs"
        case .noRecentUsage: "No Recent Usage"
        case .updateApp: "Update This App"
        case .unavailable: "iCloud Unavailable"
        case .unreachable: "Can’t Reach iCloud"
        case .allClear: "All Clear"
        }
    }

    var symbol: String {
        switch self {
        case .signedOut, .accountChanged: "person.icloud"
        case .restricted: "lock.icloud"
        case .waitingForMacs, .noRecentUsage, .allClear: "icloud"
        case .updateApp: "exclamationmark.icloud"
        case .unavailable, .unreachable: "icloud.slash"
        }
    }

    var shortLabel: String {
        switch self {
        case .signedOut: "Sign In"
        case .restricted: "Restricted"
        case .accountChanged: "Account"
        case .waitingForMacs: "Waiting"
        case .noRecentUsage: "No Usage"
        case .updateApp: "Update"
        case .unavailable, .unreachable: "Offline"
        case .allClear: "All Clear"
        }
    }
}

/// Copy the widget gallery shows under each widget’s configuration name. The bars blurb
/// counts the same cap `BarGeometry` enforces, so the copy cannot drift from the drawing.
enum WidgetGalleryCopy {
    static let acrossYourMacs = "Today, yesterday, and the last 30 days, summed from the Macs you publish."
    static let priorityBars = "Up to five usage bars, including an empty track when a weekly allowance is used up."
}

enum UsageDisplayMode: String, AppEnum, Sendable {
    case cost
    case tokens

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Display")
    static let caseDisplayRepresentations: [UsageDisplayMode: DisplayRepresentation] = [
        .cost: "Cost",
        .tokens: "Tokens",
    ]
}

struct UsageConfigurationIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Usage Display"
    static let description = IntentDescription("Choose whether the widget shows cost or token counts.")

    @Parameter(title: "Show", default: .cost)
    var display: UsageDisplayMode
}

struct UsageEntry: TimelineEntry, Sendable {
    var date: Date
    var usage: WidgetUsage?
    var notice: WidgetNotice?
    var mode: UsageDisplayMode
    var stale: Bool

    static func sample(now: Date = Date(), mode: UsageDisplayMode = .cost) -> UsageEntry {
        let trend = (0...30).map { WidgetUsage.Day(date: "sample-\($0)", tokens: Double(20_000 + ($0 * 7) % 13 * 11_000), spend: nil) }
        let usage = WidgetUsage(
            today: WidgetUsage.Day(date: "sample-today", tokens: 58_342, spend: 12.84),
            yesterday: WidgetUsage.Day(date: "sample-yesterday", tokens: 112_951, spend: 24.10),
            last30Spend: 412.06,
            last30Tokens: 2_310_884,
            trend: trend,
            partial: false,
            fetchedAt: now
        )
        return UsageEntry(date: now, usage: usage, notice: nil, mode: mode, stale: false)
    }

    func accessibility(for family: WidgetFamily = .systemSmall, isRedacted: Bool = false, staleAge: String? = nil) -> String {
        if isRedacted, usage != nil { return WidgetPrivacy.hiddenLabel }
        guard let usage else {
            let noticeText = notice?.text ?? "No Recent Usage"
            return "Cairn, \(noticeText)"
        }
        let staleText = stale ? (staleAge.map { ", updated \($0)" } ?? "") : ""
        let partialText = usage.partial ? ", totals incomplete" : ""
        let today = WidgetFormat.spoken(WidgetFormat.dayValue(usage.today, mode: mode), mode: mode)
        switch family {
        case .accessoryInline:
            return "Cairn, Today \(today)\(partialText)\(staleText)"
        case .accessoryCircular:
            return "Cairn, Today \(today)\(staleText)"
        case .systemMedium:
            let yesterday = WidgetFormat.spoken(WidgetFormat.dayValue(usage.yesterday, mode: mode), mode: mode)
            let last30 = WidgetFormat.spoken(WidgetFormat.last30Value(usage, mode: mode), mode: mode)
            return "Cairn, Today \(today), Yesterday \(yesterday), \(WidgetFormat.last30) \(last30)\(partialText)\(staleText)"
        default:
            let last30 = WidgetFormat.spoken(WidgetFormat.last30Value(usage, mode: mode), mode: mode)
            return "Cairn, Today \(today), \(WidgetFormat.last30) \(last30)\(partialText)\(staleText)"
        }
    }
}

struct BarsEntry: TimelineEntry, Sendable {
    var date: Date
    var deviceName: String?
    var bars: [WidgetBar]
    var notice: WidgetNotice?
    var stale: Bool
    /// When the cached reading was taken. A stale entry is built at refresh time, so
    /// `date` alone would make old bars read as just updated.
    var fetchedAt: Date? = nil

    var dataDate: Date { fetchedAt ?? date }

    static func sample(now: Date = Date()) -> BarsEntry {
        BarsEntry(
            date: now,
            deviceName: "Studio",
            bars: [
                WidgetBar(id: "a", title: "Weekly", providerName: "Claude", fraction: 0.92, isEmptyTrack: false),
                WidgetBar(id: "b", title: "Session", providerName: "ChatGPT", fraction: 0.64, isEmptyTrack: false),
                WidgetBar(id: "c", title: "Weekly", providerName: "Grok", fraction: 0, isEmptyTrack: true),
                WidgetBar(id: "d", title: "Weekly", providerName: "Cursor", fraction: 0.28, isEmptyTrack: false),
            ],
            notice: nil,
            stale: false
        )
    }

    var accessibility: String {
        if bars.isEmpty { return "Cairn, " + (notice?.text ?? "All Clear") }
        let name = deviceName.map { "\($0). " } ?? ""
        return name + bars.map(\.accessibility).joined(separator: ". ")
    }

    func accessibility(includingAge age: String?) -> String {
        guard stale, let age, !age.isEmpty else { return accessibility }
        return accessibility + ", updated " + age
    }
}

enum WidgetFormat {
    static let noData = "No Data"
    static let last30 = "Last 30 Days"

    static func dayValue(_ day: WidgetUsage.Day?, mode: UsageDisplayMode) -> String {
        guard let day else { return noData }
        switch mode {
        case .cost:
            if let spend = day.spend { return UsageFormat.dollars(spend) }
            return UsageFormat.tokens(day.tokens) + " tok"
        case .tokens:
            return UsageFormat.tokens(day.tokens)
        }
    }

    /// A displayed value as VoiceOver should read it: "tok" is spelled out, and Tokens mode names its unit.
    static func spoken(_ value: String, mode: UsageDisplayMode) -> String {
        if value.hasSuffix(" tok") { return String(value.dropLast(3)) + "tokens" }
        if mode == .tokens, value != noData { return value + " tokens" }
        return value
    }

    static func last30Value(_ usage: WidgetUsage, mode: UsageDisplayMode) -> String {
        switch mode {
        case .cost:
            if let spend = usage.last30Spend { return UsageFormat.dollars(spend) }
            if usage.last30Tokens > 0 { return UsageFormat.tokens(usage.last30Tokens) + " tok" }
            return noData
        case .tokens:
            return UsageFormat.tokens(usage.last30Tokens)
        }
    }
}
