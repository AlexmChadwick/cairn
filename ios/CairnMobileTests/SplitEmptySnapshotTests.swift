import SwiftUI
import XCTest
@testable import CairnMobile

#if DEBUG
/// ImageRenderer cannot flatten NavigationStack, so this preview uses the same
/// sidebar chrome as SplitDashboard and the production empty-detail reading.
private struct SplitEmptyPreview: View {
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Cairn")
                    .font(.largeTitle.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                SidebarStatusRow(
                    text: "Waiting for a Mac to publish usage.",
                    symbol: "icloud"
                )
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(width: 320)
            .frame(maxHeight: .infinity, alignment: .topLeading)

            Divider()

            VStack(spacing: 0) {
                // ImageRenderer cannot flatten UIKit’s segmented control, so this
                // preview uses a static stand-in with the same labels and placement.
                HStack(spacing: 0) {
                    Text("Priority")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(.background, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .shadow(color: .black.opacity(0.08), radius: 1, y: 0.5)
                    Text("All Usage")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                }
                .padding(3)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Dashboard, Priority")

                SplitDashboard.emptyDetailReading
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

@MainActor
final class SplitEmptySnapshotTests: XCTestCase {
    func testSplitEmptyDetailUsesProductionWaitingCopy() {
        let reading = SplitDashboard.emptyDetailReading
        let waiting = DashboardReading.waiting.empty!
        XCTAssertEqual(reading.title, "Waiting for Your Macs")
        XCTAssertEqual(reading.title, waiting.title)
        XCTAssertEqual(reading.message, waiting.message)
        XCTAssertEqual(reading.symbol, waiting.symbol)
        XCTAssertEqual(reading.message, DashboardCopy.publishFromMac)
    }

    func testSplitDetailEmptyStatesCoverSignedOutRestrictedAndUnavailable() {
        let signedOut = DashboardReading.signedOut("Sign in to iCloud on this iPhone to see your usage.").empty
        XCTAssertEqual(signedOut?.title, "Sign In to iCloud")
        XCTAssertEqual(signedOut?.symbol, "person.icloud")

        let restricted = DashboardReading.restricted("iCloud is restricted on this iPhone by Screen Time or a device profile. Allow iCloud in Settings, then tap Refresh.").empty
        XCTAssertEqual(restricted?.title, "iCloud Restricted")
        XCTAssertEqual(restricted?.symbol, "lock.icloud")

        let unavailable = DashboardReading.unavailable("iCloud is temporarily unavailable. Cairn will try again when you reopen it, or tap Refresh.").empty
        XCTAssertEqual(unavailable?.title, "iCloud Unavailable")
        XCTAssertEqual(unavailable?.symbol, "icloud.slash")
    }

    func testUsageSessionReconcilesMultiMacDevicesAndPreservesTab() {
        let session = UsageSession()
        session.tab = .allUsage
        session.reconcile(deviceIDs: ["studio", "laptop"])
        XCTAssertEqual(session.selectedDeviceID, "studio")
        XCTAssertEqual(session.tab, .allUsage)

        session.noteDevice("laptop")
        XCTAssertEqual(session.selectedDeviceID, "laptop")

        session.reconcile(deviceIDs: ["studio", "laptop"])
        XCTAssertEqual(session.selectedDeviceID, "laptop")

        // Removing the selected Mac falls back to the first available Mac
        session.reconcile(deviceIDs: ["studio"])
        XCTAssertEqual(session.selectedDeviceID, "studio")
        XCTAssertEqual(session.tab, .allUsage)
    }

    func testRenderSplitEmptyDetailWhenAShotsDirectoryIsSet() throws {
        let root = ProcessInfo.processInfo.environment["CAIRN_SHOTS_DIR"].flatMap { $0.isEmpty ? nil : $0 }
        let directory = URL(
            fileURLWithPath: root ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cairn-split-shots").path,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let tag = scheme == .light ? "light" : "dark"
            let image = try render(SplitEmptyPreview(), size: CGSize(width: 820, height: 500), scheme: scheme)
            let url = directory.appendingPathComponent("split-empty-\(tag).png")
            guard let data = image.pngData() else { XCTFail("no PNG for split-empty-\(tag)"); continue }
            try data.write(to: url)
            XCTAssertGreaterThan(data.count, 2_000, "split-empty-\(tag)")
        }
    }

    private func render(_ view: some View, size: CGSize, scheme: ColorScheme) throws -> UIImage {
        let backdrop = scheme == .dark
            ? Color(red: 0.11, green: 0.11, blue: 0.12)
            : Color(red: 0.95, green: 0.95, blue: 0.97)
        let content = view
            .environment(\.colorScheme, scheme)
            .preferredColorScheme(scheme)
            .frame(width: size.width, height: size.height)
            .background(backdrop)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        renderer.proposedSize = ProposedViewSize(size)
        guard let image = renderer.uiImage else { throw SnapshotError.noImage }
        return image
    }

    private enum SnapshotError: Error { case noImage }
}
#endif
