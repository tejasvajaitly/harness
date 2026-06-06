import SwiftUI

/// Post-bootstrap shell: the assistant chat is the only primary surface.
struct RootView: View {
    var body: some View {
        AssistantHomeView()
    }
}

#Preview {
    RootView()
        .environment(HarnessAppCoordinator.previewReady())
}
