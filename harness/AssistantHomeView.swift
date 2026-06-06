import SwiftData
import SwiftUI

struct AssistantHomeView: View {
    private static let scrollToBottomShowThreshold: CGFloat = 260
    private static let scrollToBottomHideThreshold: CGFloat = 120

    @Environment(\.modelContext) private var modelContext
    @State private var chatViewModel: CoachChatViewModel?
    @State private var messages: [AssistantMessage] = []
    @State private var composerText = ""
    @State private var isReplying = false
    @State private var streamingMessageID: UUID?
    @State private var speechInput = HarnessSpeechInput()
    @State private var processingApprovalID: String?
    @State private var isScrolledAwayFromBottom = false
    @State private var isComposerExpanded = false
    @FocusState private var composerFocused: Bool
    @FocusState private var expandedComposerFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 28) {
                        ForEach(messages) { message in
                            AssistantMessageRow(
                                message: message,
                                onApprove: { approvalID in
                                    Task { await handleApproval(approvalID: approvalID, approved: true, for: message.id) }
                                },
                                onDeny: { approvalID in
                                    Task { await handleApproval(approvalID: approvalID, approved: false, for: message.id) }
                                }
                            )
                            .id(message.id)
                        }

                        if showsTypingIndicator {
                            AssistantTypingIndicator()
                                .id("typing-indicator")
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 120)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        composerFocused = false
                    }
                }
                .scrollClipDisabled()
                .contentMargins(.top, 0, for: .scrollContent)
                .safeAreaPadding(.top, 0)
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    let visibleBottom = geometry.contentOffset.y
                        + geometry.containerSize.height
                        - geometry.contentInsets.bottom
                    return geometry.contentSize.height - visibleBottom
                } action: { _, distanceFromBottom in
                    let shouldShow = isScrolledAwayFromBottom
                        ? distanceFromBottom > Self.scrollToBottomHideThreshold
                        : distanceFromBottom > Self.scrollToBottomShowThreshold
                    guard shouldShow != isScrolledAwayFromBottom else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        isScrolledAwayFromBottom = shouldShow
                    }
                }
                .onChange(of: messages.count) {
                    guard !isScrolledAwayFromBottom else { return }
                    scrollToBottom(proxy: proxy)
                }
                .onChange(of: messages.last?.text) {
                    guard !isScrolledAwayFromBottom else { return }
                    scrollToBottom(proxy: proxy, animated: false)
                }
                .onChange(of: messages.last?.toolActions.count) {
                    guard !isScrolledAwayFromBottom else { return }
                    scrollToBottom(proxy: proxy)
                }
                .onChange(of: showsTypingIndicator) {
                    guard showsTypingIndicator, !isScrolledAwayFromBottom else { return }
                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo("typing-indicator", anchor: .bottom)
                    }
                }
                .overlay(alignment: .bottom) {
                    ChatBottomChrome(
                        showsScrollToBottom: isScrolledAwayFromBottom && !messages.isEmpty,
                        onScrollToBottom: {
                            scrollToBottom(proxy: proxy)
                        },
                        composerText: $composerText,
                        composerFocused: $composerFocused,
                        isRecording: speechInput.isRecording,
                        isComposerLocked: isReplying || hasPendingApprovals,
                        onStartRecording: { Task { await startRecording() } },
                        onStopRecording: { Task { await stopRecording() } },
                        onSend: { Task { await sendComposerMessage() } },
                        onExpand: presentExpandedComposer
                    )
                }
            }
            .harnessScreen()
            .overlay {
                if isComposerExpanded {
                    HarnessExpandedComposerTray(
                        text: $composerText,
                        isFocused: $expandedComposerFocused,
                        isRecording: speechInput.isRecording,
                        isComposerLocked: isReplying || hasPendingApprovals,
                        onStartRecording: { Task { await startRecording() } },
                        onStopRecording: { Task { await stopRecording() } },
                        onSend: { Task { await sendComposerMessage() } },
                        onCollapse: dismissExpandedComposer
                    )
                    .transition(.identity)
                    .zIndex(100)
                }
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.88), value: isComposerExpanded)
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .top) {
                ChatTopFadeOverlay()
            }
            .onChange(of: speechInput.displayText) { _, transcript in
                guard speechInput.isRecording else { return }
                composerText = transcript
            }
            .onChange(of: speechInput.isRecording) { wasRecording, isRecording in
                if wasRecording, !isRecording {
                    composerText = speechInput.displayText
                }
            }
            .alert(
                "Voice input",
                isPresented: Binding(
                    get: { speechInput.errorMessage != nil },
                    set: { if !$0 { speechInput.errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(speechInput.errorMessage ?? "")
            }
            .onAppear {
                ensureChatViewModel()
            }
        }
        .background(HarnessTheme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func ensureChatViewModel() {
        if chatViewModel == nil {
            chatViewModel = CoachChatViewModel(modelContainer: modelContext.container)
        }
    }

    private var showsTypingIndicator: Bool {
        guard isReplying, processingApprovalID == nil, let streamingMessageID,
              let message = messages.first(where: { $0.id == streamingMessageID }) else {
            return false
        }
        return CoachChatViewModel.trimmedReply(from: message.text ?? "").isEmpty
            && !message.hasOpenToolActions
    }

    private var hasPendingApprovals: Bool {
        messages.contains { $0.hasOpenToolActions }
    }

    private func startRecording() async {
        guard !speechInput.isRecording else { return }
        guard composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard !isReplying, !hasPendingApprovals else { return }

        composerFocused = false
        composerText = ""
        await speechInput.startRecording()
    }

    private func stopRecording() async {
        guard speechInput.isRecording else { return }
        await speechInput.stopRecording()
        composerText = speechInput.displayText
    }

    private func sendComposerMessage() async {
        if speechInput.isRecording {
            await speechInput.stopRecording()
            composerText = speechInput.displayText
        }

        let text = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isReplying, !hasPendingApprovals, let chatViewModel else { return }

        messages.append(AssistantMessage(role: .user, text: text))
        let assistantID = UUID()
        messages.append(AssistantMessage(id: assistantID, role: .assistant, text: ""))
        streamingMessageID = assistantID
        composerText = ""
        speechInput.clearTranscript()
        composerFocused = false
        isReplying = true

        do {
            let reply = try await chatViewModel.streamResponse(
                to: text
            ) { partial in
                guard let index = messages.firstIndex(where: { $0.id == assistantID }) else { return }
                messages[index].text = partial
            }
            guard let index = messages.firstIndex(where: { $0.id == assistantID }) else { return }
            messages[index].text = reply.isEmpty ? messages[index].text : reply
            messages[index].toolActions = .fromPending(chatViewModel.pendingApprovals)
            if !chatViewModel.isAwaitingApproval {
                isReplying = false
                streamingMessageID = nil
            }
        } catch {
            isReplying = false
            streamingMessageID = nil
            replaceStreamingMessage(id: assistantID, with: CoachChatViewModel.unavailableReply(for: error))
        }
    }

    private func handleApproval(approvalID: String, approved: Bool, for messageID: UUID) async {
        guard let chatViewModel, processingApprovalID == nil else { return }
        guard let index = messages.firstIndex(where: { $0.id == messageID }) else { return }

        withAnimation(.easeOut(duration: 0.2)) {
            messages[index].toolActions = messages[index].toolActions.updatingPhase(for: approvalID, to: .processing)
        }

        processingApprovalID = approvalID
        isReplying = true
        streamingMessageID = messageID

        defer {
            processingApprovalID = nil
            if !chatViewModel.isAwaitingApproval {
                isReplying = false
                streamingMessageID = nil
            } else if !chatViewModel.pendingApprovals.isEmpty {
                isReplying = false
            }
        }

        do {
            let response = try await chatViewModel.respondToApproval(
                approvalID: approvalID,
                approved: approved
            ) { partial in
                guard let streamIndex = messages.firstIndex(where: { $0.id == messageID }) else { return }
                messages[streamIndex].text = partial
            }
            guard let streamIndex = messages.firstIndex(where: { $0.id == messageID }) else { return }
            messages[streamIndex].text = response.text.isEmpty ? messages[streamIndex].text : response.text

            if let execution = response.execution {
                withAnimation(.easeOut(duration: 0.22)) {
                    messages[streamIndex].toolActions = messages[streamIndex].toolActions.updatingPhase(
                        for: approvalID,
                        to: .completed(execution.completion)
                    )
                }
            }

            messages[streamIndex].toolActions = messages[streamIndex].toolActions
                .mergingPending(response.pendingApprovals)
        } catch {
            guard let streamIndex = messages.firstIndex(where: { $0.id == messageID }) else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                messages[streamIndex].toolActions = messages[streamIndex].toolActions.updatingPhase(
                    for: approvalID,
                    to: .completed(.failed(error.localizedDescription))
                )
            }
        }
    }

    private func replaceStreamingMessage(id: UUID, with replacement: AssistantMessage) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else {
            messages.append(replacement)
            return
        }
        messages[index] = AssistantMessage(
            id: id,
            role: replacement.role,
            text: replacement.text,
            toolActions: replacement.toolActions,
            timestamp: messages[index].timestamp
        )
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool = true) {
        let targetID = scrollTargetID
        guard let targetID else { return }
        if animated {
            withAnimation(.easeOut(duration: 0.25)) {
                proxy.scrollTo(targetID, anchor: .bottom)
            }
        } else {
            proxy.scrollTo(targetID, anchor: .bottom)
        }
        isScrolledAwayFromBottom = false
    }

    private var scrollTargetID: AnyHashable? {
        if showsTypingIndicator {
            return "typing-indicator"
        }
        if let streamingMessageID {
            return streamingMessageID
        }
        return messages.last?.id
    }

    private func presentExpandedComposer() {
        composerFocused = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(90))
            isComposerExpanded = true
            try? await Task.sleep(for: .milliseconds(280))
            expandedComposerFocused = true
        }
    }

    private func dismissExpandedComposer() {
        expandedComposerFocused = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(40))
            withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) {
                isComposerExpanded = false
            }
            try? await Task.sleep(for: .milliseconds(320))
            composerFocused = true
        }
    }
}

// MARK: - Top fade overlay

private struct ChatTopFadeOverlay: View {
    static let height: CGFloat = 132

    private static let gradientStops: [Gradient.Stop] = [
        .init(color: .black, location: 0),
        .init(color: .black.opacity(0.96), location: 0.05),
        .init(color: .black.opacity(0.92), location: 0.12),
        .init(color: .black.opacity(0.82), location: 0.22),
        .init(color: .black.opacity(0.70), location: 0.35),
        .init(color: .black.opacity(0.55), location: 0.50),
        .init(color: .black.opacity(0.40), location: 0.65),
        .init(color: .black.opacity(0.28), location: 0.75),
        .init(color: .black.opacity(0.15), location: 0.85),
        .init(color: .black.opacity(0.06), location: 0.93),
        .init(color: .clear, location: 1.0)
    ]

    var body: some View {
        LinearGradient(
            stops: Self.gradientStops,
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
        .ignoresSafeArea(edges: .top)
    }
}

// MARK: - Typing indicator

private struct AssistantTypingIndicator: View {
    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
                .tint(HarnessTheme.accent)
            Text("Thinking…")
                .font(HarnessTheme.bodyFont(15))
                .foregroundStyle(HarnessTheme.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Message row

private struct AssistantMessageRow: View {
    let message: AssistantMessage
    let onApprove: (String) -> Void
    let onDeny: (String) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if message.role == .user {
                Spacer(minLength: 48)
            }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 12) {
                if let text = message.text, !text.isEmpty {
                    messageBubble(text: text)
                }

                if message.role == .assistant {
                    ForEach(message.toolActions) { action in
                        ToolActionCardView(
                            state: action,
                            onApprove: action.isInteractive ? { onApprove(action.item.approvalId) } : {},
                            onDeny: action.isInteractive ? { onDeny(action.item.approvalId) } : {}
                        )
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
            }
            .frame(maxWidth: message.role == .user ? 320 : .infinity, alignment: message.role == .user ? .trailing : .leading)

            if message.role == .assistant {
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func messageBubble(text: String) -> some View {
        switch message.role {
        case .assistant:
            Text(text)
                .font(HarnessTheme.bodyFont(16))
                .foregroundStyle(HarnessTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .user:
            Text(text)
                .font(HarnessTheme.bodyFont(16))
                .foregroundStyle(HarnessTheme.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .harnessSurfaceBackground()
        }
    }
}

#Preview {
    AssistantHomeView()
        .environment(HarnessAppCoordinator.previewReady())
        .modelContainer(try! HarnessModelContainer.make(inMemory: true))
}
