import Foundation
import Observation

enum PhoneTab: String, Hashable, Sendable {
    case priority
    case allUsage
}

/// Selection, expansion, and scroll identity. Held above the layout switch so a fold keeps them.
@MainActor
@Observable
final class UsageSession {
    var tab: PhoneTab = .priority
    var selectedDeviceID: String?
    var expandedAccountIDs: Set<String> = []
    var priorityScrollID: String?
    var usageScrollID: String?
    var hingeDegrees: Double?

    init() {
        #if DEBUG
        applyLaunchArguments()
        #endif
    }

    func reconcile(deviceIDs: [String]) {
        selectedDeviceID = LayoutBreakpoint.resolvedSelection(selectedDeviceID, in: deviceIDs)
    }

    func isExpanded(_ id: String) -> Bool {
        expandedAccountIDs.contains(id)
    }

    func toggleExpanded(_ id: String) {
        if expandedAccountIDs.contains(id) {
            expandedAccountIDs.remove(id)
        } else {
            expandedAccountIDs.insert(id)
        }
    }

    func noteDevice(_ id: String) {
        selectedDeviceID = id
    }


    #if DEBUG
    private func applyLaunchArguments() {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: CairnDebugLaunch.sampleTabArgument), args.indices.contains(index + 1) else { return }
        switch args[index + 1] {
        case "allUsage", "all-usage", "usage":
            tab = .allUsage
        default:
            tab = .priority
        }
    }
    #endif

    /// Opens every account card once, so All Usage can be judged with meters visible.
    func expandAccounts(ifEmpty ids: [String]) {
        #if DEBUG
        guard SampleUsage.isEnabled, expandedAccountIDs.isEmpty, !ids.isEmpty else { return }
        expandedAccountIDs = Set(ids)
        #endif
    }
}
