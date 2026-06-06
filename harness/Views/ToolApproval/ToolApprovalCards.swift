import AISDKProvider
import SwiftData
import SwiftUI

struct ToolActionCardView: View {
    let state: ToolActionState
    let onApprove: () -> Void
    let onDeny: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var modelContext

    private var display: ToolApprovalDisplayParser.Labels {
        ToolApprovalRecordResolver.labels(for: state.item, context: modelContext)
    }

    var body: some View {
        Group {
            switch state.phase {
            case .pending:
                pendingContent
            case .processing:
                processingContent
            case .completed(let completion):
                completedContent(completion)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .harnessToolCard()
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: state.phase)
    }

    private var pendingContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToolApprovalDisplayView(labels: display)

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button(action: onDeny) {
                    Text("Decline")
                        .font(HarnessTheme.bodyFont(14, weight: .medium))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Decline action")

                Button(action: onApprove) {
                    Text("Allow")
                        .font(HarnessTheme.bodyFont(14, weight: .semibold))
                        .foregroundStyle(HarnessTheme.background)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(HarnessTheme.textPrimary, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Allow action")
            }
        }
    }

    private var processingContent: some View {
        HStack(alignment: .center, spacing: 12) {
            ToolApprovalDisplayView(labels: display)
                .opacity(0.65)

            Spacer(minLength: 0)

            ProgressView()
                .controlSize(.small)
                .tint(HarnessTheme.textSecondary)
        }
    }

    @ViewBuilder
    private func completedContent(_ completion: ToolActionCompletion) -> some View {
        switch completion {
        case .approved:
            ToolApprovalDisplayView(labels: display)
                .accessibilityElement(children: AccessibilityChildBehavior.combine)
                .accessibilityLabel("Saved \(display.title)")

        case .denied:
            ToolApprovalDisplayView(
                labels: ToolApprovalDisplayParser.Labels(
                    kind: display.kind,
                    title: "Declined",
                    detail: nil
                )
            )

        case .failed(let message):
            ToolApprovalDisplayView(
                labels: ToolApprovalDisplayParser.Labels(
                    kind: display.kind,
                    title: "Couldn’t save",
                    detail: message
                )
            )
        }
    }
}

// MARK: - Shared display (pending, processing, completed)

private struct ToolApprovalDisplayView: View {
    let labels: ToolApprovalDisplayParser.Labels

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(labels.kind)
                .font(HarnessTheme.captionFont(11, weight: .medium))
                .foregroundStyle(HarnessTheme.textSecondary)
                .textCase(.uppercase)
                .tracking(0.3)

            Text(labels.title)
                .font(HarnessTheme.bodyFont(16, weight: .semibold))
                .foregroundStyle(HarnessTheme.textPrimary)

            if let detail = labels.detail {
                Text(detail)
                    .font(HarnessTheme.captionFont(12))
                    .foregroundStyle(HarnessTheme.textSecondary)
            }
        }
    }
}

// Legacy name used by message row — forwards to the new card.
struct ToolApprovalCard: View {
    let item: ToolApprovalItem
    let isProcessing: Bool
    let onApprove: () -> Void
    let onDeny: () -> Void

    var body: some View {
        ToolActionCardView(
            state: ToolActionState(
                item: item,
                phase: isProcessing ? .processing : .pending
            ),
            onApprove: onApprove,
            onDeny: onDeny
        )
    }
}

#Preview("Pending") {
    ToolActionCardView(
        state: ToolActionState(
            item: ToolApprovalItem(
                approvalId: "1",
                toolCallId: "c1",
                toolName: HarnessClientTools.dataOperationName,
                input: .object([
                    "entity": .string("exercise"),
                    "operation": .string("create"),
                    "data": .string("{\"name\":\"Reverse Curl\",\"category\":\"Strength\",\"equipment\":\"Cable\"}"),
                ])
            ),
            phase: .pending
        ),
        onApprove: {},
        onDeny: {}
    )
    .padding()
    .background(Color.black)
}

#Preview("Completed") {
    ToolActionCardView(
        state: ToolActionState(
            item: ToolApprovalItem(
                approvalId: "1",
                toolCallId: "c1",
                toolName: HarnessClientTools.dataOperationName,
                input: .object([
                    "entity": .string("exercise"),
                    "operation": .string("create"),
                    "data": .object(["name": .string("Reverse Curl")]),
                ])
            ),
            phase: .completed(.approved(ToolActionRecord(
                entity: "exercise",
                recordID: "abc",
                title: "ignored",
                subtitle: nil
            )))
        ),
        onApprove: {},
        onDeny: {}
    )
    .padding()
    .background(Color.black)
}
