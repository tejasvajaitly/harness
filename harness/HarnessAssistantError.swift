import Foundation

enum HarnessAssistantError: LocalizedError {
    case assistantReplyFailed(String)
    case chatStreamFailed(String)
    case connectionFailed(url: URL, underlying: URLError, hint: String)
    case notAuthenticated

    var errorDescription: String? {
        switch self {
        case .assistantReplyFailed(let message):
            return message
        case .chatStreamFailed(let message):
            return message
        case .connectionFailed(let url, let underlying, let hint):
            return "Could not reach \(url.absoluteString). \(underlying.localizedDescription) \(hint)"
        case .notAuthenticated:
            return "Please sign in again to continue."
        }
    }
}
