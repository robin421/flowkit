import SwiftUI

@main
struct FlowkitIOSApp: App {
    @StateObject private var model = IOSModel()

    var body: some Scene {
        WindowGroup {
            IOSRootView()
                .environmentObject(model)
                .onOpenURL { url in
                    model.handlePairURL(url)
                }
        }
    }
}
