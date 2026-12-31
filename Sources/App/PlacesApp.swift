import SwiftUI

@main
struct PlacesApp: App {
    @StateObject private var settings = Settings.shared
    @StateObject private var engine = LaunchEngine.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(engine)
        }
    }
}