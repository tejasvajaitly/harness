import AISDKProvider
import Foundation

enum ToolActionPhase: Equatable {
    case pending
    case processing
    case completed(ToolActionCompletion)
}

enum ToolActionCompletion: Equatable {
    case approved(ToolActionRecord)
    case denied
    case failed(String)
}

struct ToolActionRecord: Equatable {
    let entity: String
    let recordID: String?
    let title: String
    let subtitle: String?
}

struct ToolActionState: Identifiable, Equatable {
    var id: String { item.approvalId }

    let item: ToolApprovalItem
    var phase: ToolActionPhase

    init(item: ToolApprovalItem, phase: ToolActionPhase) {
        self.item = item
        self.phase = phase
    }

    var isInteractive: Bool {
        if case .pending = phase { return true }
        return false
    }
}

struct ToolExecutionResult: Equatable, Sendable {
    let approvalID: String
    let summary: ToolApprovalSummary
    let success: Bool
    let entity: String?
    let recordID: String?
    let error: String?
    let wasDenied: Bool

    var completion: ToolActionCompletion {
        if wasDenied { return .denied }
        if success { return .approved(record) }
        return .failed(error ?? "Something went wrong.")
    }

    var record: ToolActionRecord {
        ToolActionRecord(
            entity: entity ?? "record",
            recordID: recordID,
            title: summary.display.title,
            subtitle: summary.display.detail
        )
    }

    private var entityLabel: String {
        guard let entity else { return "Saved" }
        switch entity {
        case "exercise": return "Exercise"
        case "workoutPlan": return "Workout plan"
        case "workoutSession": return "Workout session"
        case "set": return "Set logged"
        default: return entity
        }
    }

    static func denied(approvalID: String, summary: ToolApprovalSummary) -> ToolExecutionResult {
        ToolExecutionResult(
            approvalID: approvalID,
            summary: summary,
            success: false,
            entity: nil,
            recordID: nil,
            error: nil,
            wasDenied: true
        )
    }

    static func parse(
        approvalID: String,
        toolName: String,
        input: AISDKProvider.JSONValue,
        outputJSON: String
    ) -> ToolExecutionResult {
        let summary = ToolApprovalSummary.parse(toolName: toolName, input: input)
        guard let data = outputJSON.data(using: .utf8),
              let json = try? JSONDecoder().decode(ToolOutputPayload.self, from: data) else {
            return ToolExecutionResult(
                approvalID: approvalID,
                summary: summary,
                success: false,
                entity: nil,
                recordID: nil,
                error: "Could not read tool response.",
                wasDenied: false
            )
        }
        return ToolExecutionResult(
            approvalID: approvalID,
            summary: summary,
            success: json.success,
            entity: json.entity,
            recordID: json.id,
            error: json.error,
            wasDenied: false
        )
    }
}

private struct ToolOutputPayload: Decodable {
    let success: Bool
    let error: String?
    let entity: String?
    let id: String?
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

private extension Array where Element == String {
    var nilIfEmpty: [String]? {
        isEmpty ? nil : self
    }
}

extension Array where Element == ToolActionState {
    func updatingPhase(for approvalID: String, to phase: ToolActionPhase) -> [ToolActionState] {
        map { action in
            guard action.item.approvalId == approvalID else { return action }
            return ToolActionState(item: action.item, phase: phase)
        }
    }

    func mergingPending(_ pending: [ToolApprovalItem]) -> [ToolActionState] {
        var merged = self
        for item in pending where !merged.contains(where: { $0.id == item.approvalId }) {
            merged.append(ToolActionState(item: item, phase: .pending))
        }
        return merged
    }

    static func fromPending(_ pending: [ToolApprovalItem]) -> [ToolActionState] {
        pending.map { ToolActionState(item: $0, phase: .pending) }
    }

    var hasOpenActions: Bool {
        contains { action in
            switch action.phase {
            case .pending, .processing:
                return true
            case .completed:
                return false
            }
        }
    }
}
