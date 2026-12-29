import CloudKit
import Foundation
import os
import WidgetKit

enum WidgetLoader {
    private static let log = Logger(subsystem: "com.alexmchadwick.cairn.mobile", category: "widget")

    struct Loaded: Sendable {
        var usage: WidgetUsage?
        var bars: [WidgetBar]
        var deviceName: String?
        var notice: WidgetNotice?
        var stale: Bool
        var fetchedAt: Date? = nil
    }

    static func load(now: Date = Date()) async -> Loaded {
        #if DEBUG
        if SampleUsage.isEnabled {
            return sample(now: now)
        }
        #endif
        let reader = UsageSyncReader(logCategory: "widget")
        let accountToken = WidgetCache.currentAccountToken()
        do {
            let status = try await reader.accountStatus()
            switch status {
            case .available:
                break
            case .noAccount, .restricted:
                WidgetCache.clear()
                return Loaded(usage: nil, bars: [], deviceName: nil, notice: status == .noAccount ? .signedOut : .restricted, stale: false)
            default:
                return cached(now: now, notice: .unavailable)
            }
            let result = try await reader.fetchUsage(now: now)
            guard accountToken == WidgetCache.currentAccountToken() else {
                WidgetCache.clear()
                return Loaded(usage: nil, bars: [], deviceName: nil, notice: .accountChanged, stale: false)
            }
            let newest = result.devices.first
            let bars = newest.map { slots(in: $0.snapshot, now: now) } ?? []
            let usage = WidgetUsage(combined: result.combined, partial: result.unreadableHistories > 0, fetchedAt: now)
            if result.combined.hasData || !bars.isEmpty {
                WidgetCache.save(usage: usage, bars: bars, deviceName: newest?.snapshot.deviceName, accountToken: accountToken)
                return Loaded(usage: result.combined.hasData ? usage : nil, bars: bars, deviceName: newest?.snapshot.deviceName, notice: bars.isEmpty && result.combined.hasData ? .allClear : nil, stale: false)
            }
            WidgetCache.clear()
            let notice: WidgetNotice = result.unreadableHistories > 0 ? .updateApp
                : result.devices.isEmpty && result.historyCount == 0 ? .waitingForMacs : .noRecentUsage
            return Loaded(usage: nil, bars: [], deviceName: nil, notice: notice, stale: false)
        } catch {
            log.error("widget refresh failed: \(error.localizedDescription, privacy: .private)")
            return cached(now: now, notice: .unreachable)
        }
    }

    private static func slots(in snapshot: SnapshotDocument, now: Date) -> [WidgetBar] {
        PhoneModels.menuBarSlots(snapshot, now: now).map {
            WidgetBar(id: $0.id, title: $0.title, providerName: $0.providerName, fraction: $0.fraction, isEmptyTrack: $0.isEmptyTrack, showsUsed: $0.showsUsed)
        }
    }

    #if DEBUG
    private static func sample(now: Date) -> Loaded {
        let result = SampleUsage.fetchResult(now: now)
        let snapshot = result.devices[0].snapshot
        let bars = slots(in: snapshot, now: now)
        let usage = WidgetUsage(combined: result.combined, partial: false, fetchedAt: now)
        return Loaded(usage: usage, bars: bars, deviceName: snapshot.deviceName, notice: nil, stale: false)
    }
    #endif

    private static func cached(now: Date, notice: WidgetNotice) -> Loaded {
        guard let envelope = WidgetCache.load() else {
            return Loaded(usage: nil, bars: [], deviceName: nil, notice: notice, stale: false)
        }
        return Loaded(
            usage: envelope.usage.reanchored(to: now),
            bars: envelope.bars,
            deviceName: envelope.deviceName,
            notice: nil,
            stale: true,
            fetchedAt: envelope.usage.fetchedAt
        )
    }
}

struct UsageTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> UsageEntry { .sample() }

    func snapshot(for configuration: UsageConfigurationIntent, in context: Context) async -> UsageEntry {
        if context.isPreview { return .sample(mode: configuration.display) }
        let loaded = await WidgetLoader.load()
        return UsageEntry(date: Date(), usage: loaded.usage, notice: loaded.notice, mode: configuration.display, stale: loaded.stale)
    }

    func timeline(for configuration: UsageConfigurationIntent, in context: Context) async -> Timeline<UsageEntry> {
        let loaded = await WidgetLoader.load()
        let entry = UsageEntry(date: Date(), usage: loaded.usage, notice: loaded.notice, mode: configuration.display, stale: loaded.stale)
        return Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(30 * 60)))
    }
}

struct BarsTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> BarsEntry { .sample() }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (BarsEntry) -> Void) {
        if context.isPreview {
            completion(.sample())
            return
        }
        Task {
            let loaded = await WidgetLoader.load()
            completion(Self.entry(from: loaded))
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<BarsEntry>) -> Void) {
        Task {
            let loaded = await WidgetLoader.load()
            let entry = Self.entry(from: loaded)
            completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(30 * 60))))
        }
    }

    private static func entry(from loaded: WidgetLoader.Loaded) -> BarsEntry {
        let notice = loaded.bars.isEmpty ? (loaded.notice ?? .allClear) : nil
        return BarsEntry(date: Date(), deviceName: loaded.deviceName, bars: loaded.bars, notice: notice, stale: loaded.stale, fetchedAt: loaded.fetchedAt)
    }
}
