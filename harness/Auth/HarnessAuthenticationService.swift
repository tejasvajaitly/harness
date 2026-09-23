import Combine
import Foundation
import Observation
import StytchCore

enum HarnessAuthenticationState: Equatable {
    case loading
    case signedOut
    case signedIn
    case unconfigured(String)
}

private enum HarnessAuthenticationError: LocalizedError {
    case invalidPhoneNumber
    case invalidSMSCode

    var errorDescription: String? {
        switch self {
        case .invalidPhoneNumber:
            "enter a valid phone number."
        case .invalidSMSCode:
            "enter the 6-digit code."
        }
    }
}

@Observable
@MainActor
final class HarnessAuthenticationService {
    var state: HarnessAuthenticationState = .loading
    var isAuthenticating = false
    var errorMessage: String?
    var pendingPhoneNumber = ""
    var pendingSMSCode = ""
    var smsCodeSent = false

    private var didConfigure = false
    private var didAttemptStartupBiometrics = false
    private var cancellables = Set<AnyCancellable>()
    private var smsMethodID: String?
    private var biometricIdentifier = "Harness"

    var currentUserID: String? {
        StytchClient.sessions.session?.userId.rawValue
    }

    func configure() async {
        guard !didConfigure else { return }
        didConfigure = true

        guard let publicToken = HarnessAuthConfiguration.stytchPublicToken else {
            state = .unconfigured("Add STYTCH_PUBLIC_TOKEN to harness/Config/StytchAuth.local.xcconfig.")
            return
        }

        StytchClient.configure(
            configuration: .init(
                publicToken: publicToken,
                defaultSessionDuration: HarnessAuthConfiguration.sessionDurationMinutes
            )
        )

        StytchClient.sessions.onSessionChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] sessionInfo in
                Task { @MainActor in
                    self?.apply(sessionInfo: sessionInfo)
                }
            }
            .store(in: &cancellables)

        StytchClient.isInitialized
            .receive(on: DispatchQueue.main)
            .sink { [weak self] initialized in
                guard initialized else { return }
                Task { @MainActor in
                    await self?.finishStartupAuthCheck()
                }
            }
            .store(in: &cancellables)

        state = hasUsableSession ? .signedIn : .signedOut
    }

    func sendSMSCode(onCodeSent: @escaping () -> Void = {}) async {
        await runAuthTask {
            let phoneNumber = try self.normalizedPhoneNumber()
            self.biometricIdentifier = phoneNumber
            let response = try await StytchClient.otps.loginOrCreate(
                parameters: .init(deliveryMethod: .sms(phoneNumber: phoneNumber, enableAutofill: true))
            )
            self.smsMethodID = response.methodId
            self.pendingSMSCode = ""
            onCodeSent()
            self.smsCodeSent = true
        }
    }

    func verifySMSCode() async {
        await runAuthTask {
            guard let smsMethodID = self.smsMethodID else { return }
            let code = try self.normalizedSMSCode()
            _ = try await StytchClient.otps.authenticate(
                parameters: .init(
                    code: code,
                    methodId: smsMethodID,
                    sessionDurationMinutes: HarnessAuthConfiguration.sessionDurationMinutes
                )
            )
            await self.registerBiometricsIfAvailable()
            self.state = .signedIn
        }
    }

    func authenticateWithBiometrics() async {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        errorMessage = nil
        defer { isAuthenticating = false }

        do {
            _ = try await StytchClient.biometrics.authenticate(
                parameters: .init(sessionDurationMinutes: HarnessAuthConfiguration.sessionDurationMinutes)
            )
            state = .signedIn
        } catch {
            errorMessage = nil
            state = .signedOut
        }
    }

    @discardableResult
    func signOut() async -> Bool {
        isAuthenticating = true
        errorMessage = nil
        defer { isAuthenticating = false }

        do {
            _ = try await StytchClient.sessions.revoke()
        } catch {
            errorMessage = displayMessage(for: error)
            return false
        }

        smsMethodID = nil
        smsCodeSent = false
        pendingPhoneNumber = ""
        pendingSMSCode = ""
        state = .signedOut
        return true
    }

    private func finishStartupAuthCheck() async {
        errorMessage = nil

        if hasUsableSession {
            state = .signedIn
            return
        }

        state = .signedOut

        guard !didAttemptStartupBiometrics else { return }
        didAttemptStartupBiometrics = true
        guard StytchClient.biometrics.availability.isAvailableRegistered else { return }

        await authenticateWithBiometrics()
        if state != .signedIn {
            errorMessage = nil
            state = .signedOut
        }
    }

    private func apply(sessionInfo: StytchObjectInfo<Session>) {
        switch sessionInfo {
        case .available:
            state = hasUsableSession ? .signedIn : .signedOut
        case .unavailable:
            if state != .unconfigured("Add STYTCH_PUBLIC_TOKEN to harness/Config/StytchAuth.local.xcconfig.") {
                state = .signedOut
            }
        }
    }

    private var hasUsableSession: Bool {
        StytchClient.sessions.session != nil
            && !(StytchClient.sessions.sessionToken?.value.isEmpty ?? true)
    }

    private func registerBiometricsIfAvailable() async {
        guard StytchClient.biometrics.availability.isAvailableNoRegistration else { return }
        do {
            _ = try await StytchClient.biometrics.register(
                parameters: .init(
                    identifier: biometricIdentifier,
                    sessionDurationMinutes: HarnessAuthConfiguration.sessionDurationMinutes
                )
            )
        } catch {
            // Biometric enrollment is additive; a valid Stytch session should not fail because enrollment was skipped.
        }
    }

    private func runAuthTask(_ operation: @MainActor @escaping () async throws -> Void) async {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        errorMessage = nil
        defer { isAuthenticating = false }

        do {
            try await operation()
        } catch {
            errorMessage = displayMessage(for: error)
            if case .signedIn = state {
                return
            }
            if case .unconfigured = state {
                return
            }
        }
    }

    private func displayMessage(for error: Error) -> String {
        if let stytchAPIError = error as? StytchAPIError {
            return stytchAPIError.errorMessage
        }
        if let stytchError = error as? StytchError {
            return stytchError.message
        }
        if let localizedError = error as? LocalizedError,
           let errorDescription = localizedError.errorDescription {
            return errorDescription
        }
        return error.localizedDescription
    }

    private func normalizedPhoneNumber() throws -> String {
        let trimmed = pendingPhoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.filter(\.isNumber)

        if trimmed.hasPrefix("+") {
            guard (8...15).contains(digits.count) else {
                throw HarnessAuthenticationError.invalidPhoneNumber
            }
            return "+\(digits)"
        }

        guard digits.count == 10 || (digits.count == 11 && digits.hasPrefix("1")) else {
            throw HarnessAuthenticationError.invalidPhoneNumber
        }
        return digits.hasPrefix("1") ? "+\(digits)" : "+1\(digits)"
    }

    private func normalizedSMSCode() throws -> String {
        let code = pendingSMSCode.filter(\.isNumber)
        guard code.count == 6 else {
            throw HarnessAuthenticationError.invalidSMSCode
        }
        return code
    }
}
