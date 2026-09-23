import Foundation

@MainActor
enum HarnessAPIConfig {
    /// Vercel AI SDK `DefaultChatTransport` default path.
    static var chatAPIURL: URL {
        chatAPIBaseURL.appending(path: "api/chat")
    }

    static var chatAPIBaseURL: URL {
        if let override = Bundle.main.object(forInfoDictionaryKey: "HarnessChatAPIBaseURL") as? String {
            if let url = validatedHTTPURL(override) {
                return url
            }
        }
        return URL(string: "http://127.0.0.1:3000")!
    }

    static var connectionHint: String {
        "Set HarnessChatAPIBaseURL to a reachable HTTP or HTTPS API origin."
    }

    private static func validatedHTTPURL(_ value: String) -> URL? {
        guard let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else { return nil }
        return url
    }
}
