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

    private var hasBootstrapped = false

    func bootstrap() async {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true

        phase = .loading
        phase = .ready
    }

    static func previewReady() -> HarnessAppCoordinator {
        let coordinator = HarnessAppCoordinator()
        coordinator.phase = .ready
        coordinator.hasBootstrapped = true
        return coordinator
    }
}
