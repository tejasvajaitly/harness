import SwiftUI

enum HarnessComposerMetrics {
    static let compactMaxLines = 9
    static let controlSize: CGFloat = 44
    static let barPadding: CGFloat = 4
    static let singleLineTextHeight: CGFloat = 24
    static let textVerticalPadding: CGFloat = 20
    static let pillCornerRadius: CGFloat = 26
    static let boxyCornerRadius: CGFloat = 14

    static func cornerRadius(textHeight: CGFloat) -> CGFloat {
        let isMultiLine = textHeight > singleLineTextHeight + 2
        guard isMultiLine else { return pillCornerRadius }
        let lines = min(
            Double(compactMaxLines),
            max(2, Double(textHeight / singleLineTextHeight))
        )
        let progress = min(1, (lines - 1) / Double(compactMaxLines - 1))
        return pillCornerRadius - ((pillCornerRadius - boxyCornerRadius) * progress)
    }

    static func showsExpandControl(textHeight: CGFloat, text: String, isRecording: Bool) -> Bool {
        guard !isRecording else { return false }
        return textHeight > singleLineTextHeight + 2
            || text.contains("\n")
            || text.count > 48
    }
}

private struct ComposerTextHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = HarnessComposerMetrics.singleLineTextHeight

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: - Bottom chrome

struct ChatBottomChrome: View {
    let showsScrollToBottom: Bool
    let onScrollToBottom: () -> Void
    @Binding var composerText: String
    @FocusState.Binding var composerFocused: Bool
    let isRecording: Bool
    let isComposerLocked: Bool
    let onStartRecording: () -> Void
    let onStopRecording: () -> Void
    let onSend: () -> Void
    let onExpand: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            if showsScrollToBottom {
                ChatScrollToBottomButton(action: onScrollToBottom)
                    .transition(.scale(scale: 0.88).combined(with: .opacity))
            }

            ChatComposerBar(
                text: $composerText,
                isFocused: $composerFocused,
                isRecording: isRecording,
                isComposerLocked: isComposerLocked,
                onStartRecording: onStartRecording,
                onStopRecording: onStopRecording,
                onSend: onSend,
                onExpand: onExpand
            )
        }
        .animation(.easeOut(duration: 0.2), value: showsScrollToBottom)
    }
}

private struct ChatScrollToBottomButton: View {
    let action: () -> Void

    private let controlSize: CGFloat = 44

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.down")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(HarnessTheme.textPrimary)
                .frame(width: controlSize, height: controlSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
        .accessibilityLabel("Scroll to latest messages")
    }
}

// MARK: - Compact composer

struct ChatComposerBar: View {
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    let isRecording: Bool
    let isComposerLocked: Bool
    let onStartRecording: () -> Void
    let onStopRecording: () -> Void
    let onSend: () -> Void
    let onExpand: () -> Void

    @State private var measuredTextHeight = HarnessComposerMetrics.singleLineTextHeight

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasText: Bool {
        !trimmedText.isEmpty
    }

    private var showsSend: Bool {
        hasText && !isComposerLocked
    }

    private var showsRecord: Bool {
        !hasText && !isRecording && !isComposerLocked
    }

    private var showsExpand: Bool {
        HarnessComposerMetrics.showsExpandControl(
            textHeight: measuredTextHeight,
            text: text,
            isRecording: isRecording
        )
    }

    private var cornerRadius: CGFloat {
        HarnessComposerMetrics.cornerRadius(textHeight: measuredTextHeight)
    }

    var body: some View {
        GlassEffectContainer {
            ZStack(alignment: .topTrailing) {
                composerBody
                    .harnessComposerShape(cornerRadius: cornerRadius)
                    .animation(.easeOut(duration: 0.18), value: cornerRadius)

                if showsExpand {
                    expandButton
                        .padding(.top, 6)
                        .padding(.trailing, 6)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
        }
        .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .onPreferenceChange(ComposerTextHeightKey.self) { measuredTextHeight = $0 }
        .animation(.easeOut(duration: 0.18), value: showsExpand)
    }

    private var composerBody: some View {
        HStack(alignment: .bottom, spacing: 4) {
            if isRecording {
                stopControl
                    .transition(.scale(scale: 0.88).combined(with: .opacity))
            }

            textField
            trailingControl
        }
        .padding(.horizontal, HarnessComposerMetrics.barPadding)
        .padding(.vertical, HarnessComposerMetrics.barPadding)
        .frame(minHeight: HarnessComposerMetrics.controlSize + HarnessComposerMetrics.barPadding * 2)
    }

    private var expandButton: some View {
        Button(action: onExpand) {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(HarnessTheme.textSecondary)
                .frame(width: 28, height: 28)
                .background(Color.white.opacity(0.08), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Expand message editor")
    }

    @ViewBuilder
    private var trailingControl: some View {
        if showsSend {
            sendControl
                .transition(.scale(scale: 0.88).combined(with: .opacity))
        } else if showsRecord {
            recordControl
                .transition(.scale(scale: 0.88).combined(with: .opacity))
        } else {
            Color.clear
                .frame(width: HarnessComposerMetrics.controlSize, height: HarnessComposerMetrics.controlSize)
        }
    }

    private var stopControl: some View {
        Button(action: onStopRecording) {
            Image(systemName: "stop.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(HarnessTheme.accent)
                .frame(width: HarnessComposerMetrics.controlSize, height: HarnessComposerMetrics.controlSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Stop recording")
    }

    private var recordControl: some View {
        Button(action: onStartRecording) {
            Image(systemName: "waveform")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(HarnessTheme.textSecondary)
                .frame(width: HarnessComposerMetrics.controlSize, height: HarnessComposerMetrics.controlSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Start voice input")
    }

    private var textField: some View {
        ZStack(alignment: .topLeading) {
            ComposerTextHeightMeasurer(text: text)
            TextField(isRecording ? "Listening…" : "Message…", text: $text, axis: .vertical)
                .font(HarnessTheme.bodyFont(16))
                .foregroundStyle(HarnessTheme.textPrimary)
                .tint(HarnessTheme.textPrimary)
                .textFieldStyle(.plain)
                .lineLimit(1 ... HarnessComposerMetrics.compactMaxLines)
                .focused($isFocused)
                .submitLabel(.send)
                .onSubmit {
                    guard showsSend else { return }
                    onSend()
                }
                .disabled(isRecording || isComposerLocked)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .padding(.trailing, showsExpand ? 24 : 0)
                .frame(maxWidth: .infinity, minHeight: HarnessComposerMetrics.controlSize, alignment: .topLeading)
                .opacity(isRecording ? 0.92 : 1)
        }
    }

    private var sendControl: some View {
        Button(action: onSend) {
            Image(systemName: "arrow.up")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(HarnessTheme.background)
                .frame(width: HarnessComposerMetrics.controlSize, height: HarnessComposerMetrics.controlSize)
                .background(HarnessTheme.textPrimary, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRecording ? "Send dictated message" : "Send message")
    }
}

private struct ComposerTextHeightMeasurer: View {
    let text: String

    var body: some View {
        Text(text.isEmpty ? " " : text)
            .font(HarnessTheme.bodyFont(16))
            .lineLimit(1 ... HarnessComposerMetrics.compactMaxLines)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .background {
                GeometryReader { geometry in
                    Color.clear
                        .preference(key: ComposerTextHeightKey.self, value: geometry.size.height)
                }
            }
            .hidden()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct HarnessExpandedComposerTray: View {
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    let isRecording: Bool
    let isComposerLocked: Bool
    let onStartRecording: () -> Void
    let onStopRecording: () -> Void
    let onSend: () -> Void
    let onCollapse: () -> Void

    @State private var dragOffset: CGFloat = 0
    @State private var isTrayVisible = false

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var showsSend: Bool {
        !trimmedText.isEmpty && !isComposerLocked
    }

    private var showsRecord: Bool {
        trimmedText.isEmpty && !isRecording && !isComposerLocked
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                Spacer(minLength: 0)

                VStack(spacing: 0) {
                    trayHeader
                    editor
                    trayFooter
                }
                .frame(height: min(geometry.size.height * 0.92, geometry.size.height - 12))
                .background {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(HarnessTheme.background)
                        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                }
                .offset(y: (isTrayVisible ? 0 : geometry.size.height) + dragOffset)
                .gesture(dismissDrag)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                Color.black
                    .opacity(isTrayVisible ? 0.35 : 0)
                    .ignoresSafeArea()
                    .onTapGesture {
                        collapseAnimated()
                    }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) {
                isTrayVisible = true
            }
        }
    }

    private var trayHeader: some View {
        VStack(spacing: 10) {
            Capsule()
                .fill(Color.white.opacity(0.22))
                .frame(width: 36, height: 4)
                .padding(.top, 10)

            HStack {
                Spacer()
                Button(action: collapseAnimated) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .frame(width: 32, height: 32)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Collapse message editor")
            }
            .padding(.horizontal, 16)
        }
    }

    private var editor: some View {
        TextEditor(text: $text)
            .font(HarnessTheme.bodyFont(16))
            .foregroundStyle(HarnessTheme.textPrimary)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .focused($isFocused)
            .disabled(isRecording || isComposerLocked)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var trayFooter: some View {
        HStack(spacing: 4) {
            if isRecording {
                Button(action: onStopRecording) {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(HarnessTheme.accent)
                        .frame(width: HarnessComposerMetrics.controlSize, height: HarnessComposerMetrics.controlSize)
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 0)

            if showsSend {
                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(HarnessTheme.background)
                        .frame(width: HarnessComposerMetrics.controlSize, height: HarnessComposerMetrics.controlSize)
                        .background(HarnessTheme.textPrimary, in: Circle())
                }
                .buttonStyle(.plain)
            } else if showsRecord {
                Button(action: onStartRecording) {
                    Image(systemName: "waveform")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .frame(width: HarnessComposerMetrics.controlSize, height: HarnessComposerMetrics.controlSize)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var dismissDrag: some Gesture {
        DragGesture()
            .onChanged { value in
                dragOffset = max(0, value.translation.height)
            }
            .onEnded { value in
                if value.translation.height > 100 || value.predictedEndTranslation.height > 180 {
                    collapseAnimated()
                } else {
                    withAnimation(.easeOut(duration: 0.2)) {
                        dragOffset = 0
                    }
                }
            }
    }

    private func collapseAnimated() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) {
            isTrayVisible = false
            dragOffset = 0
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            onCollapse()
        }
    }
}
