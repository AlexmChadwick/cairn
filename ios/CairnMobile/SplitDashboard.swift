import SwiftUI

struct SplitDashboard: View {
    @Bindable var model: UsageCloudModel
    @Bindable var session: UsageSession
    var axis: Axis.Set
    var columns: Int
    var hingeOffset: CGFloat
    var usesArrangement: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var isTabletop: Bool { axis.contains(.vertical) }

    /// The split detail for the true waiting case. Tests bind to this view so a title
    /// regression cannot hide behind a constant or a mock. Signed-out, restricted, and
    /// unavailable use distinct titles from `DashboardReading`.
    static var emptyDetailReading: EmptyReading {
        let empty = DashboardReading.waiting.empty!
        return EmptyReading(title: empty.title, symbol: empty.symbol, message: empty.message)
    }

    var body: some View {
        if isTabletop {
            stacked(summaryPane, controlsPane)
        } else if usesArrangement {
            ArrangementView {
                sidebarPane
                    .splitArrangementLayoutRatio(0.38)
            } secondary: {
                detailPane
            }
            .arrangementViewStyle(.split.axes(axis))
        } else {
            HStack(spacing: 0) {
                sidebarPane
                    .frame(maxWidth: 320)
                    .frame(maxHeight: .infinity)
                Divider()
                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func stacked<Top: View, Bottom: View>(_ top: Top, _ bottom: Bottom) -> some View {
        if usesArrangement {
            ArrangementView {
                top
                    .splitArrangementLayoutRatio(0.42)
            } secondary: {
                bottom
            }
            .arrangementViewStyle(.split.axes(axis))
        } else {
            VStack(spacing: 0) {
                top.frame(maxHeight: .infinity)
                Divider()
                bottom.frame(maxHeight: .infinity)
            }
        }
    }

    /// Upper half of a tabletop fold. Totals and status only, so nothing tappable sits on the hinge.
    private var summaryPane: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    statusRow
                    if showsTotals {
                        AggregateHeader(combined: model.combined, columns: max(columns, 1), hingeOffset: hingeOffset)
                    }
                    if case .waiting = model.dashboardReading {
                        SidebarStatusRow(text: "Waiting for a Mac to publish usage.", symbol: "icloud")
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .refreshable { await model.refresh() }
            .navigationTitle("Cairn")
        }
    }

    /// Lower half. Mac picker, the view picker, meters, and refresh stay in reach.
    private var controlsPane: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !model.devices.isEmpty {
                    macStrip
                }
                detail
            }
            .navigationTitle(DashboardTitle.detail(deviceName: selected?.snapshot.deviceName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { detailRefresh }
        }
    }

    private var sidebarPane: some View {
        NavigationStack {
            sidebar
                .navigationTitle("Cairn")
        }
    }

    private var detailPane: some View {
        NavigationStack {
            detail
                .navigationTitle(DashboardTitle.detail(deviceName: selected?.snapshot.deviceName))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { detailRefresh }
        }
    }

    private var sidebar: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                statusRow
                if showsTotals {
                    AggregateHeader(combined: model.combined, columns: min(2, columns), hingeOffset: hingeOffset)
                }
                if case .waiting = model.dashboardReading {
                    SidebarStatusRow(text: "Waiting for a Mac to publish usage.", symbol: "icloud")
                }
                ForEach(model.devices) { device in
                    macButton(device, expands: true)
                }
            }
            .padding(16)
        }
        .refreshable { await model.refresh() }
    }

    private var macStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(model.devices) { device in
                    macButton(device, expands: false)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var statusRow: some View {
        if let error = model.lastError {
            SidebarStatusRow(
                text: error,
                symbol: model.isOffline ? "icloud.slash" : "exclamationmark.triangle.fill"
            )
        }
    }

    private var showsTotals: Bool {
        model.combined.hasData || !model.devices.isEmpty
    }

    private var detail: some View {
        VStack(spacing: 0) {
            viewPicker
            if let device = selected {
                detailScroll(device)
            } else if let empty = model.dashboardReading.empty {
                EmptyReading(title: empty.title, symbol: empty.symbol, message: empty.message)
            } else if model.dashboardReading == .initialLoad || model.isLoading {
                ProgressView("Loading Usage…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                EmptyReading(
                    title: "No Mac Selected",
                    symbol: "desktopcomputer",
                    message: "Choose a Mac to see its Priority list and All Usage meters."
                )
            }
        }
    }

    @ViewBuilder
    private var viewPicker: some View {
        if typeSize.isAccessibilitySize {
            modePicker
                .pickerStyle(.menu)
                .frame(minHeight: 44)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            modePicker
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 4)
        }
    }

    private var modePicker: some View {
        Picker("View", selection: $session.tab) {
            Text("Priority").tag(PhoneTab.priority)
            Text("All Usage").tag(PhoneTab.allUsage)
        }
    }

    @ViewBuilder
    private func detailScroll(_ device: DeviceUsage) -> some View {
        if session.tab == .priority {
            scrolling($session.priorityScrollID) {
                DevicePages(device: device, session: session, tab: .priority, showsHeader: false)
            }
        } else {
            scrolling($session.usageScrollID) {
                DevicePages(device: device, session: session, tab: .allUsage, showsHeader: false)
            }
        }
    }

    private func scrolling<Content: View>(_ position: Binding<String?>, @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            content()
                .scrollTargetLayout()
                .padding(16)
        }
        .scrollPosition(id: position)
        .refreshable { await model.refresh() }
    }

    private func macButton(_ device: DeviceUsage, expands: Bool) -> some View {
        let selectedID = selected?.id == device.id
        return Button {
            session.selectedDeviceID = device.id
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "desktopcomputer")
                    .foregroundStyle(selectedID ? Color.accentColor : .secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.snapshot.deviceName)
                        .font(.body.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        Text(device.snapshot.updatedAt, format: .relative(presentation: .named))
                            .font(.caption)
                            .foregroundStyle(CairnStyle.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if expands {
                    Spacer(minLength: 0)
                }
                if selectedID {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .padding(12)
            .frame(minWidth: expands ? nil : 160, minHeight: 44, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(selectedID ? Color.accentColor.opacity(0.12) : CairnTheme.unselectedFill)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selectedID ? .isSelected : [])
    }

    private var selected: DeviceUsage? {
        model.devices.first { $0.id == session.selectedDeviceID } ?? model.devices.first
    }

    @ToolbarContentBuilder
    private var detailRefresh: some ToolbarContent {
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
}

#if DEBUG
#Preview("Split Dashboard") {
    let model = UsageCloudModel(watchesAccount: false)
    model.applyDebugScene(.data)
    return SplitDashboard(
        model: model,
        session: UsageSession(),
        axis: .horizontal,
        columns: 2,
        hingeOffset: 0,
        usesArrangement: true
    )
}
#endif
