import SwiftUI

struct DevicePages: View {
    var device: DeviceUsage
    var session: UsageSession
    var tab: PhoneTab
    var showsHeader: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 16) {
                if showsHeader {
                    deviceHeader
                }
                switch tab {
                case .priority:
                    PriorityList(board: PhoneModels.board(device.snapshot, now: context.date))
                case .allUsage:
                    AllUsageList(
                        cards: PhoneModels.cards(device.snapshot, now: context.date),
                        session: session,
                        deviceID: device.id
                    )
                }
            }
        }
    }

    private var deviceHeader: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                deviceName
                    .lineLimit(1)
                Spacer(minLength: 8)
                deviceUpdated
                    .lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 2) {
                deviceName
                deviceUpdated
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var deviceName: some View {
        Label(device.snapshot.deviceName, systemImage: "desktopcomputer")
            .font(.subheadline.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var deviceUpdated: some View {
        Text(device.snapshot.updatedAt, format: .relative(presentation: .named))
            .font(.caption)
            .foregroundStyle(CairnStyle.caption)
    }

}

enum StatusTone: Equatable, Sendable {
    case warning
    case offline

    func color(dark: Bool) -> Color {
        switch self {
        case .warning:
            SeverityPalette.warning(dark: dark).color
        case .offline:
            CairnStyle.caption
        }
    }
}

struct StatusBanner: View {
    var text: String
    var symbol: String
    var tone: StatusTone
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = tone.color(dark: scheme == .dark)
        return Label {
            Text(text)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct EmptyReading: View {
    var title: String
    var symbol: String
    var message: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}


struct SidebarStatusRow: View {
    var text: String
    var symbol: String

    var body: some View {
        Label {
            Text(text)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(CairnStyle.caption)
                .accessibilityHidden(true)
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Device - Priority") {
    let result = SampleUsage.fetchResult(now: Date(), timeZone: .current)
    return DevicePages(device: result.devices[0], session: UsageSession(), tab: .priority, showsHeader: true)
        .padding()
}

#Preview("Device - All Usage") {
    let result = SampleUsage.fetchResult(now: Date(), timeZone: .current)
    return DevicePages(device: result.devices[0], session: UsageSession(), tab: .allUsage, showsHeader: true)
        .padding()
}
#endif
