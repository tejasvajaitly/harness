import SwiftUI

struct AppRootView: View {
    @State private var coordinator = HarnessAppCoordinator()

    var body: some View {
        Group {
            if coordinator.phase == .loading {
                BootstrapView()
            } else {
                RootView()
            }
        }
        .background(HarnessTheme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .environment(coordinator)
        .task {
            HarnessChromeAppearance.applyIfNeeded()
            await coordinator.bootstrap()
        }
    }
}
