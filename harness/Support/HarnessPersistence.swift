import Foundation
import SwiftData

enum HarnessPersistenceFailure {
    static let notification = Notification.Name("HarnessPersistenceFailure")
    static let messageKey = "message"
}

extension ModelContext {
    /// Saves or rolls the in-memory change back so the UI never presents unsaved data as durable.
    @MainActor
    @discardableResult
    func saveReportingFailure() -> Bool {
        do {
            try save()
            return true
        } catch {
            rollback()
            reportPersistenceFailure(error)
            return false
        }
    }

    @MainActor
    func fetchReportingFailure<T>(_ descriptor: FetchDescriptor<T>) -> [T] where T: PersistentModel {
        do {
            return try fetch(descriptor)
        } catch {
            reportPersistenceFailure(error)
            return []
        }
    }

    @MainActor
    private func reportPersistenceFailure(_ error: Error) {
        NotificationCenter.default.post(
            name: HarnessPersistenceFailure.notification,
            object: nil,
            userInfo: [HarnessPersistenceFailure.messageKey: error.localizedDescription]
        )
    }
}
