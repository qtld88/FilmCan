import Foundation

/// Refuses to follow a redirect to a different host (or to a no-longer-allowed
/// URL). `URLSession` otherwise re-sends the request — including the
/// `Authorization: Bearer` header and any user-supplied auth headers — to the
/// redirect target, which an attacker-controlled 30x could use to exfiltrate the
/// token. Same-host redirects that remain https/localhost are allowed.
private final class WebhookRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if WebhookService.shouldFollowRedirect(
            originalHost: task.originalRequest?.url?.host, to: request.url?.absoluteString),
           // After a 301, 302 or 303 the message would be asked for (GET), not delivered.
           request.httpMethod == task.originalRequest?.httpMethod {
            completionHandler(request)
        } else {
            completionHandler(nil)   // stop here; never forward credentials cross-host
        }
    }
}

enum WebhookHTTP {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        return URLSession(configuration: config, delegate: WebhookRedirectGuard(), delegateQueue: nil)
    }()
}

/// Result of one ntfy publish attempt, in terms the user can act on.
enum NtfyOutcome: Equatable {
    case sent(status: Int)
    /// The whole message left, and nothing came back in time.
    case unanswered
    case rejectedURL
    case transportFailure(String)
    /// `tokenWasSent` separates "no credentials offered" from "credentials refused",
    /// which is the whole diagnosis for the two codes ntfy uses.
    case httpFailure(status: Int, tokenWasSent: Bool)

    var isSuccess: Bool {
        if case .sent = self { return true }
        return false
    }

    var userMessage: String {
        switch self {
        case .sent(let status):
            return LF("Push delivered (HTTP %@).", String(describing: status))
        case .unanswered:
            return Self.unansweredText
        case .httpFailure(300..<400, _):
            return redirectText
        case .rejectedURL:
            return L("Topic URL rejected. It must start with https:// (http:// only for localhost).")
        case .transportFailure(let reason):
            return LF("Could not reach the server: %@", String(describing: reason))
        case .httpFailure(401, _):
            return L("HTTP 401 — the server refused the token. Check that you pasted the access token itself (ntfy tokens start with tk_), not a label or URL.")
        case .httpFailure(403, let tokenWasSent):
            return tokenWasSent
                ? L("HTTP 403 — the token is valid but not allowed to publish to this topic. Grant it write access, or use a token that has it.")
                : L("HTTP 403 — this topic requires a token and none is set. Enter the bearer token.")
        case .httpFailure(404, _):
            return L("HTTP 404 — no such topic at that URL. Check the topic name.")
        case .httpFailure(429, _):
            return L("HTTP 429 — too many notifications were sent from this network. Wait a while and try again.")
        case .httpFailure(let status, _):
            return LF("HTTP %@ — the server rejected the push.", String(describing: status))
        }
    }

    private static let unansweredText = L("Sent, but the server did not answer in time.")

    private var redirectText: String {
        guard case .httpFailure(let status, _) = self else { return "" }
        return LF("HTTP %@: this address sends to another one, so the message was not delivered. Enter the final address.", String(describing: status))
    }

    /// The same results in the words of the webhook settings.
    var webhookMessage: String {
        switch self {
        case .sent(let status): return LF("Message delivered (HTTP %@).", String(describing: status))
        case .unanswered: return Self.unansweredText
        case .httpFailure(300..<400, _): return redirectText
        case .rejectedURL: return WebhookService.addressRule
        case .transportFailure(let reason): return LF("Could not reach the server: %@", String(describing: reason))
        case .httpFailure(let status, _) where status == 401 || status == 403:
            return LF("HTTP %@: the server refused the message. Check the custom headers.", String(describing: status))
        case .httpFailure(404, _): return L("HTTP 404: nothing answers at that address.")
        case .httpFailure(let status, _): return LF("HTTP %@: the server rejected the message.", String(describing: status))
        }
    }
}

struct WebhookService {
    static let addressRule = L("The address must start with https:// (http:// only for a server on this Mac). Nothing is sent to this one.")

    /// A well-formed ntfy access token: `tk_` plus alphanumerics, no whitespace.
    /// Used only to warn the user; it never blocks a send, because self-hosted setups
    /// may legitimately use another credential form.
    static func looksLikeNtfyToken(_ raw: String) -> Bool {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return true }   // empty is "unset", not "malformed"
        guard token.hasPrefix("tk_") else { return false }
        let body = token.dropFirst(3)
        return !body.isEmpty && body.allSatisfy { $0.isLetter || $0.isNumber }
    }

    static func isAllowedURL(_ urlString: String) -> Bool {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let host = url.host,
              let scheme = url.scheme?.lowercased() else { return false }
        if scheme == "https" { return true }
        if scheme == "http", host == "localhost" || host == "127.0.0.1" { return true }
        return false
    }

    /// Redirect policy for credentialed notification requests: follow only when the
    /// target stays on the same host AND remains an allowed (https / localhost) URL.
    /// Anything else could leak the bearer token / auth headers to another host.
    static func shouldFollowRedirect(originalHost: String?, to target: String?) -> Bool {
        guard let target, isAllowedURL(target),
              let originalHost = originalHost?.lowercased(),
              let newHost = URL(string: target.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased(),
              originalHost == newHost else { return false }
        return true
    }

    static func maskedField(path: String, includeFull: Bool) -> String {
        includeFull ? path : (path as NSString).lastPathComponent
    }

    static func parseHeaders(from text: String) -> [String: String] {
        var headers: [String: String] = [:]
        for case let (name, value)? in text.components(separatedBy: "\n").map(header) { headers[name] = value }
        return headers
    }

    private static func header(_ line: String) -> (name: String, value: String)? {
        let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard parts.count == 2, !parts[0].isEmpty else { return nil }
        return (parts[0], parts[1])
    }

    /// Lines (from 1) that hold text but no "Name: value": they are not sent.
    static func ignoredHeaderLines(in text: String) -> [Int] {
        text.components(separatedBy: "\n").enumerated().compactMap { index, line in
            line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || header(line) != nil ? nil : index + 1
        }
    }

    /// What a log line may say about a URL: scheme and host, never the path or query
    /// (an ntfy topic is the secret) nor any user:password part.
    static func logSafe(url: String) -> String {
        guard let parts = URLComponents(string: url), let scheme = parts.scheme else {
            return "(unparsable URL)"
        }
        return "\(scheme)://\(parts.host ?? "")"
    }

    /// HTTP header values are ASCII. ntfy decodes RFC 2047 encoded words in any header
    /// (`maybeDecodeHeader` on the server; docs.ntfy.sh "Message title"), so a title with
    /// an emoji or an accent is sent as `=?UTF-8?B?<base64>?=`. Plain ASCII is unchanged.
    static func ntfyHeaderValue(_ value: String) -> String {
        guard !value.allSatisfy({ $0.isASCII && !$0.isNewline }) else { return value }
        let oneLine = value.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        guard !oneLine.allSatisfy(\.isASCII) else { return oneLine }
        return "=?UTF-8?B?\(Data(oneLine.utf8).base64EncodedString())?="
    }

    /// `completion` is optional so the fire-and-forget notification paths are unchanged.
    /// It is called on a background queue; hop to the main actor before touching UI.
    static func sendNtfy(
        urlString: String, bearerToken: String?, title: String, message: String,
        fields: [String: String], retries: Bool = true, completion: ((NtfyOutcome) -> Void)? = nil
    ) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isAllowedURL(trimmed), let url = URL(string: trimmed) else {
            // The URL path is the phone-push topic, i.e. the secret: never log it.
            DebugLog.warn("ntfy URL rejected (must be https or localhost): \(logSafe(url: trimmed))")
            completion?(.rejectedURL)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = answerTimeout
        request.setValue(ntfyHeaderValue(title), forHTTPHeaderField: "Title")
        let token = bearerToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let tokenWasSent = !token.isEmpty
        if tokenWasSent {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let details = fields.map { "\($0.key): \($0.value)" }.joined(separator: "\n")
        let body = details.isEmpty ? message : "\(message)\n\n\(details)"
        request.httpBody = body.data(using: .utf8)
        deliver(request, retries: retries, resendsUnanswered: true) { completion?(outcome($0, tokenWasSent: tokenWasSent)) }
    }

    /// Waits before the second and third try. A drive bay's Wi-Fi drops for a few seconds
    /// more often than for good. A test makes them short.
    static var retryDelays: [TimeInterval] = [5, 15]

    enum Attempt: Equatable {
        case answered(status: Int)
        case failed(String)
        case unanswered

        /// A refused token or a wrong address will be refused again.
        var isWorthRetrying: Bool {
            switch self {
            case .failed: return true
            case .unanswered: return false
            case .answered(let status): return status == 429 || status >= 500
            }
        }
    }

    private static func outcome(_ attempt: Attempt, tokenWasSent: Bool) -> NtfyOutcome {
        switch attempt {
        case .failed(let reason): return .transportFailure(reason)
        case .unanswered: return .unanswered
        case .answered(let status):
            return (200..<300).contains(status) ? .sent(status: status) : .httpFailure(status: status, tokenWasSent: tokenWasSent)
        }
    }

    /// `resendsUnanswered`: false for a webhook, whose server may work on the message before it
    /// answers and would do that work again. ntfy answers at once, and a push told twice does no harm.
    private static func deliver(_ request: URLRequest, retries: Bool, resendsUnanswered: Bool,
                                completion: @escaping (Attempt) -> Void) {
        attempt(request, delays: retries ? retryDelays : [], resendsUnanswered: resendsUnanswered, completion: completion)
    }

    /// Seconds to wait for an answer. A test makes it short.
    static var answerTimeout: TimeInterval = 15

    private static func attempt(_ request: URLRequest, delays: [TimeInterval], resendsUnanswered: Bool,
                                completion: @escaping (Attempt) -> Void) {
        let bodySize = Int64(request.httpBody?.count ?? 0)
        var task: URLSessionDataTask?
        task = WebhookHTTP.session.dataTask(with: request) { _, response, error in
            defer { task = nil }
            let result: Attempt
            if let error {
                let left = (error as? URLError)?.code == .timedOut && (task?.countOfBytesSent ?? 0) >= bodySize
                result = left && !resendsUnanswered ? .unanswered : .failed(error.localizedDescription)
            }
            else { result = .answered(status: (response as? HTTPURLResponse)?.statusCode ?? 200) }
            if result.isWorthRetrying, let wait = delays.first {
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + wait) {
                    attempt(request, delays: Array(delays.dropFirst()), resendsUnanswered: resendsUnanswered, completion: completion)
                }
                return
            }
            completion(result)
        }
        task?.resume()
    }

    static func sendJSON(
        urlString: String, headers: [String: String], payload: [String: Any],
        retries: Bool = true, completion: ((NtfyOutcome) -> Void)? = nil
    ) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isAllowedURL(trimmed), let url = URL(string: trimmed) else {
            DebugLog.warn("webhook URL rejected (must be https or localhost): \(logSafe(url: trimmed))")
            completion?(.rejectedURL)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = answerTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        guard JSONSerialization.isValidJSONObject(payload),
              let body = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
            completion?(.transportFailure(L("the message could not be written as JSON.")))
            return
        }
        request.httpBody = body
        let tokenWasSent = headers.keys.contains { $0.caseInsensitiveCompare("Authorization") == .orderedSame }
        deliver(request, retries: retries, resendsUnanswered: false) { completion?(outcome($0, tokenWasSent: tokenWasSent)) }
    }
}

/// The last backup message that did not arrive, one per channel, shown under its switch
/// in Settings and in the main window. A message that arrives clears it.
enum DeliveryLog {
    enum Channel: String, CaseIterable { case ntfy, webhook }

    static func key(_ channel: Channel) -> String { "lastDeliveryFailure.\(channel.rawValue)" }
    /// Sent without an answer: said in Settings only, a slow server does it every time.
    static func unansweredKey(_ channel: Channel) -> String { "lastDeliveryUnanswered.\(channel.rawValue)" }

    static func record(_ outcome: NtfyOutcome, on channel: Channel, now: Date = Date(),
                       defaults: UserDefaults = .standard) {
        let when = DateFormatter.localizedString(from: now, dateStyle: .medium, timeStyle: .short)
        defaults.removeObject(forKey: unansweredKey(channel))
        if outcome == .unanswered {
            defaults.set(LF("The last backup message was sent (%@), but the server did not answer in time.", when),
                         forKey: unansweredKey(channel))
        }
        guard !outcome.isSuccess, outcome != .unanswered else { defaults.removeObject(forKey: key(channel)); return }
        let reason = channel == .webhook ? outcome.webhookMessage : outcome.userMessage
        DebugLog.warn("\(channel.rawValue) message not delivered: \(reason)")
        defaults.set(LF("The last backup message did not arrive (%@). %@", when, reason), forKey: key(channel))
    }

    /// FilmCan quits while the message is still on its way.
    static func recordLeftBehind(on channel: Channel, now: Date = Date(), defaults: UserDefaults = .standard) {
        record(.transportFailure(L("FilmCan was closed before the message left.")), on: channel, now: now, defaults: defaults)
    }

    /// A channel that is on but has nowhere to send to.
    static func missingAddress(ntfyEnabled: Bool, ntfyURL: String, webhookEnabled: Bool, webhookURL: String) -> [Channel: String] {
        func isBlank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var missing: [Channel: String] = [:]
        if ntfyEnabled, isBlank(ntfyURL) { missing[.ntfy] = L("Phone notifications are on, but there is no address: nothing is sent.") }
        if webhookEnabled, isBlank(webhookURL) { missing[.webhook] = L("The webhook is on, but there is no address: nothing is sent.") }
        return missing
    }

    /// What the main window says.
    static func problems(defaults: UserDefaults = .standard) -> [String] {
        let ntfy = defaults.bool(forKey: "ntfyEnabled")
        let webhook = defaults.bool(forKey: "webhookEnabled")
        let missing = missingAddress(ntfyEnabled: ntfy, ntfyURL: PhonePush.target(defaults: defaults)?.url ?? "",
                                     webhookEnabled: webhook, webhookURL: defaults.string(forKey: "webhookURL") ?? "")
        return Channel.allCases.compactMap { channel in
            guard channel == .ntfy ? ntfy : webhook else { return nil }
            return missing[channel] ?? defaults.string(forKey: key(channel)).flatMap { $0.isEmpty ? nil : $0 }
        }
    }
}
