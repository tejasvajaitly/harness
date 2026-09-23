import Foundation
import SwiftData

@Model
final class OnboardingState {
    @Attribute(.unique) var id: UUID
    var isCompleted: Bool
    var completedAt: Date?
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        isCompleted: Bool = false,
        completedAt: Date? = nil,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.isCompleted = isCompleted
        self.completedAt = completedAt
        self.updatedAt = updatedAt
    }
}
