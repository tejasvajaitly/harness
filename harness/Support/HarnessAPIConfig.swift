import Foundation

@MainActor
enum HarnessAPIConfig {
    /// Vercel AI SDK `DefaultChatTransport` default path.
    static var chatAPIURL: URL {
        chatAPIBaseURL.appending(path: "api/chat")
    }

    static let chatID = "harness-coach"

    /// Override in Info.plist with `HarnessChatAPIBaseURL` (e.g. `http://192.168.1.10:3000`).
    static var chatAPIBaseURL: URL {
        if let override = Bundle.main.object(forInfoDictionaryKey: "HarnessChatAPIBaseURL") as? String {
            let trimmed = override.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: trimmed), url.scheme != nil {
                return url
            }
        }

        #if targetEnvironment(simulator)
        return URL(string: "http://127.0.0.1:3000")!
        #else
        return URL(string: HarnessAPIHost.developmentBaseURL)!
        #endif
    }

    static var connectionHint: String {
        #if targetEnvironment(simulator)
        "Start your backend on this Mac (e.g. npm run dev on port 3000)."
        #else
        "On a physical device, the app uses your Mac's LAN IP from the last Debug build. "
            + "Phone and Mac must be on the same Wi‑Fi, and the server must listen on 0.0.0.0. "
            + "Override with Info.plist key HarnessChatAPIBaseURL if needed."
        #endif
    }
}
