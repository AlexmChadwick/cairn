import CloudKit
import Foundation
import Observation
import WidgetKit
import os

@MainActor
@Observable
final class UsageCloudModel {
    private(set) var devices: [DeviceUsage] = []
    private(set) var combined = CombinedUsage(today: nil, yesterday: nil, last30Spend: nil, last30Tokens: 0, trend: [])
    private(set) var isLoading = false
    private(set) var lastError: String?
    private(set) var lastRefreshAt: Date?
    /// A failed refresh left the previous reading on screen.
    private(set) var isOffline = false

    var accountIDs: [String] {
        devices.flatMap { $0.snapshot.families.flatMap(\.accounts).map(\.id) }
    }

    var dashboardReading: DashboardReading {
        DashboardReading.resolve(
            hasContent: !devices.isEmpty || combined.hasData,
            isLoading: isLoading,
            isOffline: isOffline,
            lastError: lastError,
            didRefresh: lastRefreshAt != nil
        )
    }

    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var accountWatch: Task<Void, Never>?
    @ObservationIgnored private let reader: UsageSyncReader
    @ObservationIgnored private let log = Logger(subsystem: "com.alexmchadwick.cairn.mobile", category: "sync")

    init(reader: UsageSyncReader = UsageSyncReader(), watchesAccount: Bool = true) {
        self.reader = reader
        #if DEBUG
        if SampleUsage.isEnabled {
            applyDebugScene(SampleUsage.scene)
            return
        }
        #endif
        guard watchesAccount else { return }
        accountWatch = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .CKAccountChanged) {
                await self?.handleAccountChange()
            }
        }
    }

    deinit {
        accountWatch?.cancel()
    }

    func refresh() async {
        #if DEBUG
        if SampleUsage.isEnabled {
            applyDebugScene(SampleUsage.scene)
            WidgetCenter.shared.reloadAllTimelines()
            return
        }
        #endif
        guard !isLoading else { return }
        isLoading = true
        let start = generation
        await performRefresh(start)
        isLoading = false
        if start != generation {
            await refresh()
            return
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    func apply(_ result: UsageSyncReader.FetchResult, at date: Date) {
        devices = result.devices
        combined = result.combined
        lastError = result.unreadableNotice
        lastRefreshAt = date
        isOffline = false
    }

    #if DEBUG
    func applyDebugScene(_ scene: SampleUsage.Scene, now: Date = Date()) {
        let snapshot = SampleUsage.debugSnapshot(scene: scene, now: now)
        if let result = snapshot.result {
            apply(result, at: snapshot.lastRefreshAt ?? now)
        } else {
            clear()
            lastRefreshAt = snapshot.lastRefreshAt
        }
        lastError = snapshot.lastError
        isOffline = snapshot.isOffline
        isLoading = snapshot.isLoading
        if snapshot.lastRefreshAt == nil { lastRefreshAt = nil }
    }
    #endif

    private func handleAccountChange() async {
        generation += 1
        clear()
        lastError = nil
        isOffline = false
        await refresh()
    }

    private func clear() {
        devices = []
        combined = CombinedUsage(today: nil, yesterday: nil, last30Spend: nil, last30Tokens: 0, trend: [])
    }

    private func performRefresh(_ start: Int) async {
        do {
            let status = try await reader.accountStatus()
            guard start == generation else { return }
            if let message = UsageSyncReader.accountMessage(for: status) {
                clear()
                isOffline = false
                lastError = message
                return
            }
            let result = try await reader.fetchUsage()
            guard start == generation else { return }
            apply(result, at: Date())
        } catch let error as UsageSyncError {
            guard start == generation else { return }
            isOffline = false
            lastError = error.localizedDescription
        } catch {
            log.error("CloudKit refresh failed: \(error.localizedDescription, privacy: .private)")
            guard start == generation else { return }
            let hadReading = !devices.isEmpty || combined.hasData
            isOffline = hadReading
            lastError = hadReading
                ? "Cairn is offline. Showing the last reading from iCloud."
                : "Cairn couldn’t reach iCloud. Check your connection, then tap Refresh."
        }
    }
}
