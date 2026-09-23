import Combine
import SwiftData
import SwiftUI
import UIKit

struct AppRootView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var coordinator = HarnessAppCoordinator()
    @State private var unlockProgress: CGFloat = 0
    @State private var isShowingUnlockReveal = false
    @State private var persistenceError: String?
    @State private var modelContainer: ModelContainer?
    @State private var modelOwnerID: String?
    @State private var startupError: String?

    var body: some View {
        Group {
            if coordinator.phase == .loading {
                BootstrapView()
            } else {
                authenticatedContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HarnessTheme.background.ignoresSafeArea(.container, edges: .all))
        .preferredColorScheme(.dark)
        .environment(coordinator)
        .environment(coordinator.auth)
        .task {
            HarnessChromeAppearance.applyIfNeeded()
            await coordinator.bootstrap()
            loadModelContainerIfNeeded()
        }
        .onChange(of: coordinator.auth.state) { oldState, newState in
            handleAuthStateChange(from: oldState, to: newState)
            if newState == .signedIn {
                loadModelContainerIfNeeded()
            } else {
                modelContainer = nil
                modelOwnerID = nil
                startupError = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: HarnessPersistenceFailure.notification)) { notification in
            persistenceError = notification.userInfo?[HarnessPersistenceFailure.messageKey] as? String
                ?? "The change could not be saved."
        }
        .alert("Data wasn’t saved", isPresented: Binding(
            get: { persistenceError != nil },
            set: { if !$0 { persistenceError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your last change was rolled back. Your existing data is safe. \(persistenceError ?? "")")
        }
    }
}

private extension AppRootView {
    @ViewBuilder
    var authenticatedContent: some View {
        switch coordinator.auth.state {
        case .signedIn:
            if let modelContainer {
                ZStack {
                    RootView()
                        .modelContainer(modelContainer)
                        .opacity(isShowingUnlockReveal ? rootRevealOpacity : 1)
                        .allowsHitTesting(!isShowingUnlockReveal)

                    if isShowingUnlockReveal {
                        HarnessAuthenticationView(
                            auth: coordinator.auth,
                            unlockProgress: unlockProgress
                        )
                        .opacity(authenticationRevealOpacity)
                        .zIndex(1)
                    }
                }
            } else if let startupError {
                ContentUnavailableView(
                    "Harness couldn’t open your data",
                    systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("Your database was left untouched. \(startupError)")
                )
                .padding(24)
            } else {
                BootstrapView()
            }
        case .loading, .signedOut, .unconfigured:
            HarnessAuthenticationView(auth: coordinator.auth)
        }
    }

    var rootRevealOpacity: CGFloat {
        guard isShowingUnlockReveal else { return 1 }
        return min(1, max(0, (unlockProgress - 0.46) / 0.54))
    }

    var authenticationRevealOpacity: CGFloat {
        guard isShowingUnlockReveal, coordinator.auth.state == .signedIn else { return 1 }
        return 1 - min(1, max(0, (unlockProgress - 0.74) / 0.26))
    }

    func handleAuthStateChange(from oldState: HarnessAuthenticationState, to newState: HarnessAuthenticationState) {
        guard coordinator.phase == .ready else { return }

        if newState == .signedIn {
            if oldState == .loading || oldState == .signedIn {
                isShowingUnlockReveal = false
                unlockProgress = 0
            } else {
                playUnlockReveal()
            }
        } else {
            isShowingUnlockReveal = false
            unlockProgress = 0
        }
    }

    func loadModelContainerIfNeeded() {
        guard let ownerID = coordinator.auth.currentUserID else {
            startupError = "Your signed-in account could not be identified. Sign out and try again."
            return
        }
        guard modelOwnerID != ownerID else { return }

        do {
            modelContainer = try HarnessModelContainer.make(ownerID: ownerID)
            modelOwnerID = ownerID
            startupError = nil
        } catch {
            modelContainer = nil
            modelOwnerID = nil
            startupError = error.localizedDescription
        }
    }

    func playUnlockReveal() {
        guard !isShowingUnlockReveal else { return }
        isShowingUnlockReveal = true
        unlockProgress = 0

        Task { @MainActor in
            let revealDuration: TimeInterval = reduceMotion ? 0.12 : 0.82
            let rootDelay: Duration = reduceMotion ? .milliseconds(80) : .milliseconds(420)
            let cleanupDelay: Duration = reduceMotion ? .milliseconds(120) : .milliseconds(520)

            withAnimation(.easeInOut(duration: revealDuration)) {
                unlockProgress = 1
            }

            try? await Task.sleep(for: rootDelay)
            dismissKeyboard()

            try? await Task.sleep(for: cleanupDelay)
            guard coordinator.auth.state == .signedIn else { return }
            isShowingUnlockReveal = false
            unlockProgress = 0
        }
    }

    func dismissKeyboard() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }
}
