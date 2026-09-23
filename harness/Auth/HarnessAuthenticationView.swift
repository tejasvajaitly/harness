import SwiftUI
import UIKit

struct HarnessAuthenticationView: View {
    @Bindable var auth: HarnessAuthenticationService
    var unlockProgress: CGFloat = 0

    @FocusState private var focusedField: Field?
    @State private var actionFeedbackTrigger = 0
    @State private var keyboardHeight: CGFloat = 0
    @State private var submittedSMSCode: String?

    private static let smsCodeLength = 6

    private enum Field {
        case phone
        case code
    }

    var body: some View {
        ZStack {
            AuthBackgroundImage(unlockProgress: unlockProgress)
                .ignoresSafeArea(.container, edges: .all)
                .ignoresSafeArea(.keyboard, edges: .all)

            VStack {
                Spacer(minLength: 0)

                authPanel
                    .frame(maxWidth: 340, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.bottom, keyboardHeight + 12)
                    .opacity(1 - unlockProgress)
                    .blur(radius: unlockProgress * 8)
                    .scaleEffect(1 - (unlockProgress * 0.035), anchor: .bottom)
                    .allowsHitTesting(unlockProgress < 0.01)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .defaultFocus($focusedField, .phone)
        .task(id: auth.smsCodeSent) {
            await focusCurrentAuthField()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { notification in
            updateKeyboardHeight(from: notification)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardHeight = 0
        }
        .onChange(of: auth.smsCodeSent) {
            Task {
                await focusCurrentAuthField()
            }
        }
        .onChange(of: auth.pendingSMSCode) {
            autoSubmitSMSCodeIfReady()
        }
        .sensoryFeedback(.selection, trigger: auth.pendingPhoneNumber) { oldValue, newValue in
            focusedField == .phone && !auth.smsCodeSent && oldValue != newValue
        }
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.85), trigger: actionFeedbackTrigger)
    }
}

private extension HarnessAuthenticationView {
    var authPanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(auth.smsCodeSent ? "enter code" : "enter phone number")
                .font(HarnessTheme.editorialHeadingFont(40))
                .foregroundStyle(HarnessTheme.textPrimary)

            if let statusMessage {
                Text(statusMessage)
                    .font(HarnessTheme.captionFont(12, weight: .semibold))
                    .foregroundStyle(.red.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .bottom, spacing: 14) {
                ZStack(alignment: .leading) {
                    TextField("", text: $auth.pendingPhoneNumber)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .phone)
                        .submitLabel(.continue)
                        .onSubmit {
                            continueFromPhoneNumber()
                        }
                        .authTextFieldStyle()
                        .opacity(auth.smsCodeSent ? 0 : 1)
                        .allowsHitTesting(!auth.smsCodeSent)
                        .accessibilityLabel("Phone number")
                        .accessibilityHidden(auth.smsCodeSent)

                    OTPCodeEntry(
                        code: smsCodeBinding,
                        focusedField: $focusedField,
                        field: .code,
                        isActive: auth.smsCodeSent
                    )
                    .opacity(auth.smsCodeSent ? 1 : 0)
                    .allowsHitTesting(auth.smsCodeSent)
                    .accessibilityHidden(!auth.smsCodeSent)
                }
                .frame(maxWidth: .infinity, minHeight: 54, maxHeight: 54)

                Button {
                    if auth.smsCodeSent {
                        verifySMSCode()
                    } else {
                        continueFromPhoneNumber()
                    }
                } label: {
                    ZStack {
                        Image(systemName: auth.smsCodeSent ? "checkmark" : "arrow.right")
                            .font(.system(size: 18, weight: .bold))
                            .opacity(auth.isAuthenticating ? 0 : 1)

                        ProgressView()
                            .controlSize(.small)
                            .tint(HarnessTheme.background)
                            .opacity(auth.isAuthenticating ? 1 : 0)
                    }
                    .frame(width: 48, height: 48)
                }
                .buttonStyle(HarnessAuthActionButtonStyle())
                .disabled(primaryActionUnavailable)
                .allowsHitTesting(!auth.isAuthenticating)
                .accessibilityLabel(auth.smsCodeSent ? "Verify code" : "Continue")
            }

            if auth.smsCodeSent {
                Button {
                    auth.smsCodeSent = false
                    auth.pendingSMSCode = ""
                    focusedField = .phone
                } label: {
                    Text("change phone number")
                        .font(HarnessTheme.captionFont(13, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(HarnessTheme.textSecondary)
            }
        }
    }

    func updateKeyboardHeight(from notification: Notification) {
        guard let endFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
            return
        }
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow })
            .first else { return }
        let frame = window.convert(endFrame, from: window.screen.coordinateSpace)
        keyboardHeight = max(0, window.bounds.maxY - frame.minY)
    }

    @MainActor
    func focusCurrentAuthField() async {
        for delay in [0, 80, 220, 520] {
            if delay > 0 {
                try? await Task.sleep(for: .milliseconds(delay))
            } else {
                await Task.yield()
            }
            guard auth.state != .signedIn else { return }
            focusedField = auth.smsCodeSent ? .code : .phone
        }
    }

    func continueFromPhoneNumber() {
        guard !primaryActionDisabled else { return }
        actionFeedbackTrigger += 1
        Task {
            await auth.sendSMSCode {
                focusedField = .code
            }
            if auth.smsCodeSent {
                focusedField = .code
            } else {
                focusedField = .phone
            }
        }
    }

    func verifySMSCode() {
        guard !primaryActionDisabled else { return }
        actionFeedbackTrigger += 1
        Task {
            await auth.verifySMSCode()
        }
    }

    func autoSubmitSMSCodeIfReady() {
        guard auth.smsCodeSent, !auth.isAuthenticating else { return }
        let code = auth.pendingSMSCode.filter(\.isNumber)

        guard code.count == Self.smsCodeLength else {
            submittedSMSCode = nil
            return
        }

        guard submittedSMSCode != code else { return }
        submittedSMSCode = code
        focusedField = .code
        actionFeedbackTrigger += 1

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard auth.pendingSMSCode.filter(\.isNumber) == code else { return }
            await auth.verifySMSCode()
        }
    }

    var statusMessage: String? {
        if case let .unconfigured(message) = auth.state {
            return message
        }
        return auth.errorMessage
    }

    var smsCodeBinding: Binding<String> {
        Binding {
            auth.pendingSMSCode
        } set: { newValue in
            let sanitized = String(newValue.filter(\.isNumber).prefix(Self.smsCodeLength))
            if sanitized.count < Self.smsCodeLength {
                submittedSMSCode = nil
            }
            auth.pendingSMSCode = sanitized
        }
    }

    var primaryActionDisabled: Bool {
        auth.isAuthenticating || primaryActionUnavailable
    }

    var primaryActionUnavailable: Bool {
        if auth.pendingPhoneNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return auth.smsCodeSent && auth.pendingSMSCode.filter(\.isNumber).count < Self.smsCodeLength
    }
}

private struct OTPCodeEntry<Field: Hashable>: View {
    @Binding var code: String
    @FocusState.Binding var focusedField: Field?
    let field: Field
    let isActive: Bool

    private let length = 6

    var body: some View {
        ZStack(alignment: .leading) {
            HStack(spacing: 8) {
                ForEach(0..<length, id: \.self) { index in
                    OTPDigitBox(
                        digit: digit(at: index),
                        isActive: focusedField == field && activeIndex == index
                    )
                }
            }
            .allowsHitTesting(false)

            OneTimeCodeTextField(
                code: $code,
                focusedField: $focusedField,
                field: field,
                length: length,
                isActive: isActive
            )
                .frame(maxWidth: .infinity, minHeight: 54, maxHeight: 54)
                .contentShape(.rect)
                .accessibilityLabel("Verification code")
                .accessibilityValue(accessibilityValue)
        }
        .frame(maxWidth: .infinity, minHeight: 54, maxHeight: 54)
        .contentShape(.rect)
        .onTapGesture {
            guard isActive else { return }
            focusedField = field
        }
    }

    private var activeIndex: Int {
        min(code.count, length - 1)
    }

    private var accessibilityValue: String {
        code.isEmpty ? "Empty" : "\(code.count) of \(length) digits entered"
    }

    private func digit(at index: Int) -> String? {
        guard index < code.count else { return nil }
        let stringIndex = code.index(code.startIndex, offsetBy: index)
        return String(code[stringIndex])
    }
}

private struct OneTimeCodeTextField<Field: Hashable>: UIViewRepresentable {
    @Binding var code: String
    @FocusState.Binding var focusedField: Field?
    let field: Field
    let length: Int
    let isActive: Bool

    func makeUIView(context: Context) -> UITextField {
        let textField = UITextField(frame: .zero)
        textField.delegate = context.coordinator
        textField.keyboardType = .numberPad
        textField.textContentType = .oneTimeCode
        textField.autocorrectionType = .no
        textField.spellCheckingType = .no
        textField.textColor = .clear
        textField.tintColor = .clear
        textField.backgroundColor = .clear
        textField.accessibilityLabel = "Verification code"
        textField.addTarget(
            context.coordinator,
            action: #selector(Coordinator.editingChanged(_:)),
            for: .editingChanged
        )
        return textField
    }

    func updateUIView(_ textField: UITextField, context: Context) {
        context.coordinator.parent = self

        if (textField.text ?? "") != code {
            textField.text = code
        }

        if isActive, !textField.isFirstResponder {
            textField.becomeFirstResponder()
        } else if !isActive, textField.isFirstResponder {
            textField.resignFirstResponder()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: OneTimeCodeTextField

        init(parent: OneTimeCodeTextField) {
            self.parent = parent
        }

        @objc func editingChanged(_ textField: UITextField) {
            apply(textField.text ?? "", to: textField)
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            parent.focusedField = parent.field
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            if parent.isActive {
                parent.focusedField = parent.field
            }
        }

        func textField(
            _ textField: UITextField,
            shouldChangeCharactersIn range: NSRange,
            replacementString string: String
        ) -> Bool {
            let current = textField.text ?? ""
            guard let textRange = Range(range, in: current) else { return false }
            let updated = current.replacingCharacters(in: textRange, with: string)
            apply(updated, to: textField)
            return false
        }

        private func apply(_ value: String, to textField: UITextField) {
            let sanitized = String(value.filter(\.isNumber).prefix(parent.length))
            textField.text = sanitized
            if parent.code != sanitized {
                parent.code = sanitized
            }
        }
    }
}

private struct OTPDigitBox: View {
    let digit: String?
    let isActive: Bool

    var body: some View {
        Text(digit ?? "")
            .font(HarnessTheme.displayFont(26, weight: .semibold))
            .foregroundStyle(HarnessTheme.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 54, maxHeight: 54)
            .background(.black.opacity(isActive ? 0.20 : 0.08), in: .rect(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(
                        HarnessTheme.textPrimary.opacity(isActive ? 0.72 : 0.22),
                        lineWidth: isActive ? 1.5 : 1
                    )
            }
            .animation(.snappy(duration: 0.16), value: digit)
            .animation(.snappy(duration: 0.16), value: isActive)
    }
}

private struct AuthBackgroundImage: View {
    let unlockProgress: CGFloat

    var body: some View {
        GeometryReader { proxy in
            Image("HomeStartBackground")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
                .scaleEffect(1.08 - (unlockProgress * 0.08))
                .blur(radius: 16 - (unlockProgress * 16))
                .clipped()
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.18 - (unlockProgress * 0.08)), location: 0.0),
                            .init(color: .black.opacity(0.40 - (unlockProgress * 0.34)), location: 0.48),
                            .init(color: .black.opacity(0.90 - (unlockProgress * 0.18)), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
        }
        .accessibilityHidden(true)
    }
}

private struct HarnessAuthActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(HarnessTheme.background)
            .background(HarnessTheme.textPrimary.opacity(configuration.isPressed ? 0.72 : 0.94), in: Circle())
            .opacity(isEnabled ? 1 : 0.28)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.14), value: configuration.isPressed)
    }
}

private extension View {
    func authTextFieldStyle() -> some View {
        font(HarnessTheme.displayFont(30, weight: .semibold))
            .foregroundStyle(HarnessTheme.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(HarnessTheme.divider)
                    .frame(height: 1)
            }
    }
}

#Preview {
    let auth = HarnessAuthenticationService()
    auth.state = .signedOut
    return HarnessAuthenticationView(auth: auth)
        .preferredColorScheme(.dark)
}
