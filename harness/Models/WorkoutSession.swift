import Foundation
import SwiftData

/// One gym visit — groups the exercises you do that day.
@Model
final class WorkoutSession {
    @Attribute(.unique) var id: UUID
    var startedAt: Date
    var endedAt: Date?
    var status: String
    var title: String?
    // Retained for compatibility with existing stores and backups created before chat was removed.
    var chatMessagesData: Data?
    var chatUIMessagesData: Data?

    @Relationship(deleteRule: .cascade, inverse: \SessionExercise.session)
    var sessionExercises: [SessionExercise] = []

    var displayTitle: String {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Workout" : trimmed
    }

    init(
        id: UUID = UUID(),
        startedAt: Date = .now,
        endedAt: Date? = nil,
        status: String = "inProgress",
        title: String? = nil,
        chatMessagesData: Data? = nil,
        chatUIMessagesData: Data? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.status = status
        self.title = title
        self.chatMessagesData = chatMessagesData
        self.chatUIMessagesData = chatUIMessagesData
    }
}
