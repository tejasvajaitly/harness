import Foundation
import Observation

enum HarnessBootstrapPhase: Equatable {
    case loading
    case ready
}

@Observable
@MainActor
final class HarnessAppCoordinator {
    var phase: HarnessBootstrapPhase = .loading
    let auth = HarnessAuthenticationService()

    private var hasBootstrapped = false

    func bootstrap() async {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true

        phase = .loading
        await auth.configure()
        phase = .ready
    }

    static func previewReady() -> HarnessAppCoordinator {
        let coordinator = HarnessAppCoordinator()
        coordinator.phase = .ready
        coordinator.hasBootstrapped = true
        return coordinator
    }
}
