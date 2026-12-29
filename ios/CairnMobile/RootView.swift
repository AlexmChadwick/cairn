import SwiftUI

struct RootView: View {
    @Bindable var model: UsageCloudModel
    @State private var session = UsageSession()
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var sceneSize: CGSize = .zero
    @State private var division = DivisionReading()
    @State private var occlusion = EdgeInsets()

    var body: some View {
        @Bindable var session = session
        Group {
            switch layout {
            case .compact:
                CompactDashboard(model: model, session: session, columns: columns, hingeOffset: hingeOffset)
            case .regular, .book, .tabletop:
                SplitDashboard(
                    model: model,
                    session: session,
                    axis: LayoutBreakpoint.arrangementAxis(for: layout),
                    columns: columns,
                    hingeOffset: hingeOffset,
                    usesArrangement: layout == .tabletop ? signal.divisionPresent : true
                )
            }
        }
        .tint(Color.accentColor)
        // Padding sits inside the measurement. The probes and the scene size stay on the
        // full scene, so a camera inset cannot shrink the breakpoint or move the coordinate space.
        .safeAreaPadding(occlusion)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { sceneSize = $0 }
        .background {
            DivisionProbe()
            OcclusionProbe()
        }
        .onPreferenceChange(DivisionKey.self) { division = $0 }
        .onPreferenceChange(OcclusionKey.self) { occlusion = $0 }
        .onHingeChange { _, context in
            session.hingeDegrees = context.hinge?.angle.degrees
        }
        .onChange(of: model.devices.map(\.id)) { _, ids in
            session.reconcile(deviceIDs: ids)
            session.expandAccounts(ifEmpty: model.accountIDs)
        }
        .task {
            session.expandAccounts(ifEmpty: model.accountIDs)
            await model.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await model.refresh() }
            }
        }
    }

    private var signal: LayoutSignal {
        LayoutSignal(
            horizontalSizeClass: sizeClass == .compact ? .compact : .regular,
            width: sceneSize.width,
            height: sceneSize.height,
            activeDivisionWidth: division.activeWidth,
            activeDivisionHeight: division.activeHeight,
            divisionPresent: division.includesInactive
        )
    }

    private var layout: DuoLayout { LayoutBreakpoint.layout(signal) }

    private var columns: Int {
        LayoutBreakpoint.columnCount(width: max(sceneSize.width, 1), divisionPresent: signal.divisionPresent)
    }

    private var hingeOffset: CGFloat {
        HingeNudge.titleOffset(degrees: session.hingeDegrees, reduceMotion: reduceMotion)
    }
}

struct DivisionReading: Equatable, Sendable {
    var activeWidth: CGFloat?
    var activeHeight: CGFloat?
    var includesInactive = false
}

struct DivisionKey: PreferenceKey {
    static let defaultValue = DivisionReading()
    static func reduce(value: inout DivisionReading, nextValue: () -> DivisionReading) {
        value = nextValue()
    }
}

struct OcclusionKey: PreferenceKey {
    static let defaultValue = EdgeInsets()
    static func reduce(value: inout EdgeInsets, nextValue: () -> EdgeInsets) {
        value = nextValue()
    }
}

private struct DivisionProbe: View {
    var body: some View {
        GeometryReader { proxy in
            let active = proxy.reservedRegions(kind: .division)
            let any = proxy.reservedRegions(kind: .division, options: [.includeInactive])
            let frame = active.first?.frame
            Color.clear.preference(
                key: DivisionKey.self,
                value: DivisionReading(
                    activeWidth: frame?.width,
                    activeHeight: frame?.height,
                    includesInactive: !any.isEmpty
                )
            )
        }
        .allowsHitTesting(false)
    }
}

private struct OcclusionProbe: View {
    var body: some View {
        GeometryReader { proxy in
            let regions = proxy.reservedRegions(kind: .occlusion).map {
                OcclusionInsets.Region(frame: $0.frame, margins: $0.margins, isActive: $0.isActive)
            }
            Color.clear.preference(
                key: OcclusionKey.self,
                value: OcclusionInsets.extraPadding(viewSize: proxy.size, safeArea: proxy.safeAreaInsets, regions: regions)
            )
        }
        .allowsHitTesting(false)
    }
}

struct CompactDashboard: View {
    @Bindable var model: UsageCloudModel
    @Bindable var session: UsageSession
    var columns: Int
    var hingeOffset: CGFloat

    var body: some View {
        TabView(selection: $session.tab) {
            NavigationStack {
                page(.priority, position: $session.priorityScrollID)
                    .navigationTitle("Priority")
                    .toolbar { refresh }
            }
            .tabItem { Label("Priority", systemImage: "flag.fill") }
            .tag(PhoneTab.priority)

            NavigationStack {
                page(.allUsage, position: $session.usageScrollID)
                    .navigationTitle("All Usage")
                    .toolbar { refresh }
            }
            .tabItem { Label("All Usage", systemImage: "chart.bar.fill") }
            .tag(PhoneTab.allUsage)
        }
    }

    private func page(_ tab: PhoneTab, position: Binding<String?>) -> some View {
        Group {
            if let empty = emptyState {
                ScrollView {
                    EmptyReading(title: empty.title, symbol: empty.symbol, message: empty.message)
                        .frame(maxWidth: .infinity, minHeight: 280)
                }
                .refreshable { await model.refresh() }
            } else if model.dashboardReading == .initialLoad {
                ScrollView {
                    ProgressView("Loading Usage…")
                        .frame(maxWidth: .infinity, minHeight: 280)
                }
                .refreshable { await model.refresh() }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        banners
                        if model.combined.hasData || !model.devices.isEmpty {
                            AggregateHeader(combined: model.combined, columns: min(columns, 3), hingeOffset: hingeOffset)
                        }
                        ForEach(model.devices) { device in
                            DevicePages(device: device, session: session, tab: tab, showsHeader: true)
                                .id(device.id)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .scrollPosition(id: position)
                .refreshable { await model.refresh() }
            }
        }
    }

    @ToolbarContentBuilder
    private var refresh: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                Task { await model.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .accessibilityLabel("Refresh")
            .disabled(model.isLoading)
        }
    }

    @ViewBuilder
    private var banners: some View {
        if let error = model.lastError {
            StatusBanner(
                text: error,
                symbol: model.isOffline ? "icloud.slash" : "exclamationmark.triangle.fill",
                tone: model.isOffline ? .offline : .warning
            )
        }
    }

    private var emptyState: DashboardReading.EmptyContent? {
        model.dashboardReading.empty
    }
}

#if DEBUG
#Preview("Root") {
    let model = UsageCloudModel(watchesAccount: false)
    model.applyDebugScene(.data)
    return RootView(model: model)
}

#Preview("Compact Dashboard") {
    let model = UsageCloudModel(watchesAccount: false)
    model.applyDebugScene(.data)
    return CompactDashboard(model: model, session: UsageSession(), columns: 1, hingeOffset: 0)
}
#endif
