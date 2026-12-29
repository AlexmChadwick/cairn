#if DEBUG
import Foundation

enum CairnDebugLaunch {
    static let layoutArgument = "-CairnLayout"
    static let sampleTabArgument = "-CairnSampleTab"
    static let sampleStateArgument = "-CairnSampleState"

    static var argumentValue: (String) -> String? {
        { name in
            let args = ProcessInfo.processInfo.arguments
            guard let index = args.firstIndex(of: name), args.indices.contains(index + 1) else { return nil }
            return args[index + 1]
        }
    }

    static var layout: DuoLayout? {
        switch argumentValue(layoutArgument) {
        case "compact": .compact
        case "regular": .regular
        case "book": .book
        case "tabletop": .tabletop
        default: nil
        }
    }
}
#endif
