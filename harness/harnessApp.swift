import SwiftData
import SwiftUI

@main
struct HarnessApp: App {
    private let modelContainer: ModelContainer

    init() {
        do {
            modelContainer = try HarnessModelContainer.make()
        } catch {
            fatalError("Failed to create ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
        }
        .modelContainer(modelContainer)
    }
}
