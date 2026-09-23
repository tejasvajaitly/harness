import AISDKProvider
import Foundation
import SwiftAISDK
import StytchCore

/// Client-side mirror of Vercel AI SDK `DefaultChatTransport` + `parseJsonEventStream`.
///
/// - Request body: `{ id, messages, trigger, messageId }` with UI `parts` (same as `useChat`).
/// - Response: SSE UI message stream from `result.toUIMessageStreamResponse()` on the server.
/// See [swift-ai-sdk docs](https://swift-ai-sdk-docs.vercel.app/getting-started/ios-macos-quickstart)
/// and `harness-api` `POST /api/chat`.
@MainActor
struct HarnessHTTPChatTransport {
    let apiURL: URL
    let session: URLSession

    init(session: URLSession = .shared) {
        self.apiURL = HarnessAPIConfig.chatAPIURL
        self.session = session
    }

    init(apiURL: URL, session: URLSession = .shared) {
        self.apiURL = apiURL
        self.session = session
    }

    func streamChunks(requestBody: Data) async throws -> AsyncThrowingStream<AnyUIMessageChunk, Error> {
        guard let sessionToken = StytchClient.sessions.sessionToken?.value else {
            throw HarnessAssistantError.notAuthenticated
        }

        var request = URLRequest(url: apiURL)
        request.httpMethod = "POST"
        request.setValue("Bearer \(sessionToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = requestBody

        let (bytes, response): (URLSession.AsyncBytes, URLResponse)
        do {
            (bytes, response) = try await session.bytes(for: request)
        } catch let error as URLError {
            throw HarnessAssistantError.connectionFailed(
                url: apiURL,
                underlying: error,
                hint: HarnessAPIConfig.connectionHint
            )
        }

        guard let http = response as? HTTPURLResponse else {
            throw HarnessAssistantError.chatStreamFailed("Invalid HTTP response.")
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            var errorBody = ""
            for try await line in bytes.lines {
                errorBody += line
                if errorBody.utf8.count >= 16_000 { break }
            }
            throw HarnessAssistantError.chatStreamFailed(
                Self.serverErrorMessage(from: errorBody)
                    ?? "Chat API returned status \(http.statusCode)."
            )
        }

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { continue }
                        guard !payload.isEmpty else { continue }

                        let json = try JSONDecoder().decode(AISDKProvider.JSONValue.self, from: Data(payload.utf8))
                        let chunk = try HarnessUIMessageChunkDecoder.decode(json)
                        continuation.yield(chunk)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private static func serverErrorMessage(from body: String) -> String? {
        struct ErrorPayload: Decodable { let error: String }

        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let data = trimmed.data(using: .utf8),
           let payload = try? JSONDecoder().decode(ErrorPayload.self, from: data) {
            return payload.error
        }
        return String(trimmed.prefix(500))
    }
}
