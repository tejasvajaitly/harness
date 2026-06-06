import Foundation

enum AssistantMessageRole: Equatable {
    case assistant
    case user
}

struct AssistantMessage: Identifiable, Equatable {
    let id: UUID
    let role: AssistantMessageRole
    var text: String?
    var toolActions: [ToolActionState]
    let timestamp: Date

    init(
        id: UUID = UUID(),
        role: AssistantMessageRole,
        text: String? = nil,
        toolActions: [ToolActionState] = [],
        timestamp: Date = .now
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.toolActions = toolActions
        self.timestamp = timestamp
    }

    var hasOpenToolActions: Bool {
        toolActions.hasOpenActions
    }
}
