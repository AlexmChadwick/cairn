import SwiftUI

@main
struct CairnMobileApp: App {
    @State private var model = UsageCloudModel()

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
    }
}
