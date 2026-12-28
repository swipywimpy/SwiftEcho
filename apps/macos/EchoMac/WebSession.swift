import CryptoKit
import EchoKit
import WebKit

/// The web pages extensions have open. A page someone has to use gets a window; the rest stay out of sight.
@MainActor
final class WebSessions {
    private static let profilesKey = "webProfiles"
    private var sessions: [Int64: WebSession] = [:]

    /// Answering a request takes it off the engine's list, which is what closes its page.
    func update(_ requests: [EchoWebRequest]) {
        let open = Set(requests.map(\.id))
        for (id, session) in sessions where !open.contains(id) {
            sessions[id] = nil
            session.close()
        }
        for request in requests where sessions[request.id] == nil {
            if let profile = request.profileName { remember(profile, for: request.extensionId) }
            let session = WebSession(request)
            sessions[request.id] = session
            session.start()
        }
    }

    /// Deletes the cookies and site data an extension left behind.
    func forget(_ extensionId: String) {
        var profiles = saved
        for name in profiles.removeValue(forKey: extensionId) ?? [] {
            WKWebsiteDataStore.remove(forIdentifier: Self.identifier(for: name)) { _ in }
        }
        UserDefaults.standard.set(profiles, forKey: Self.profilesKey)
    }

    private var saved: [String: [String]] {
        UserDefaults.standard.dictionary(forKey: Self.profilesKey) as? [String: [String]] ?? [:]
    }

    private func remember(_ profile: String, for extensionId: String) {
        var profiles = saved
        guard profiles[extensionId]?.contains(profile) != true else { return }
        profiles[extensionId, default: []].append(profile)
        UserDefaults.standard.set(profiles, forKey: Self.profilesKey)
    }

    /// The same name always leads to the same cookies.
    static func identifier(for profile: String) -> UUID {
        SHA256.hash(data: Data(profile.utf8)).withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}

@MainActor
private final class WebSession: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    private static let messageName = "webviewKmp"
    private static let webSchemes: Set = ["http", "https", "about", "data", "javascript", "blob"]

    private let request: EchoWebRequest
    private let webView: WKWebView
    private let window: NSWindow
    private var urlObservation: NSKeyValueObservation?
    private var messages: [String] = []
    private var hasLoaded = false
    private var isFinishing = false
    private var isClosed = false

    init(_ request: EchoWebRequest) {
        self.request = request
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = request.profileName
            .map { WKWebsiteDataStore(forIdentifier: WebSessions.identifier(for: $0)) } ?? .nonPersistent()
        let scripts = configuration.userContentController
        // The name extensions expect, whatever browser engine the app uses.
        scripts.addUserScript(WKUserScript(
            source: """
            window.\(Self.messageName) = { postMessage: (data) =>
              window.webkit.messageHandlers.\(Self.messageName).postMessage(String(data)) };
            """,
            injectionTime: .atDocumentStart, forMainFrameOnly: true
        ))
        for script in request.userScripts {
            scripts.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        let size = request.isInteractive ? CGSize(width: 960, height: 720) : CGSize(width: 1280, height: 800)
        webView = WKWebView(frame: CGRect(origin: .zero, size: size), configuration: configuration)
        webView.customUserAgent = request.userAgent
        // Pages only run fully inside a window, shown or not.
        window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: true
        )
        super.init()
        scripts.add(MessageHandler { [weak self] in self?.received($0) }, name: Self.messageName)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.title = request.extensionName
        window.delegate = self
    }

    func start() {
        urlObservation = webView.observe(\.url) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.urlChanged() }
        }
        guard let url = URL(string: request.url) else { return request.fail(message: "The address is not valid.") }
        var load = URLRequest(url: url)
        for (name, value) in request.headers { load.setValue(value, forHTTPHeaderField: name) }
        webView.load(load)
        if request.isInteractive {
            window.center()
            window.makeKeyAndOrderFront(nil)
        }
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        urlObservation = nil
        webView.stopLoading()
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        window.close()
    }

    /// Only someone closing the window gets here with the request still open.
    func windowWillClose(_ notification: Notification) {
        guard !isClosed else { return }
        isClosed = true
        request.cancel()
    }

    private func urlChanged() {
        // Who is asking matters when signing in.
        window.subtitle = webView.url?.host() ?? ""
        if request.waitsForUrl, let url = webView.url?.absoluteString, request.isStopUrl(url: url) { finish(at: url) }
    }

    private func received(_ message: String) {
        messages.append(message)
        if request.waitsForMessage { finish(at: webView.url?.absoluteString ?? request.url) }
    }

    private func finish(at url: String) {
        guard !isFinishing, !isClosed else { return }
        isFinishing = true
        Task {
            // The page may still be setting what the extension is after.
            for _ in 0..<30 where webView.isLoading { try? await Task.sleep(for: .milliseconds(100)) }
            guard !isClosed else { return }
            var result: String?
            if let script = request.finalScript {
                do {
                    result = try await evaluate(script)
                } catch {
                    return request.fail(message: "The page's script failed: \(error.localizedDescription)")
                }
            }
            var cookies = await cookies(at: url)
            if cookies.isEmpty {
                try? await Task.sleep(for: .milliseconds(250))
                cookies = await self.cookies(at: url)
            }
            guard !isClosed else { return }
            request.complete(finalUrl: url, cookies: cookies, scriptResult: result, messages: messages)
        }
    }

    /// The result as JSON, like the other platforms return it.
    private func evaluate(_ script: String) async throws -> String? {
        try await withCheckedThrowingContinuation { continuation in
            webView.evaluateJavaScript(script) { value, error in
                if let error { return continuation.resume(throwing: error) }
                let data = value.flatMap { value in
                    JSONSerialization.isValidJSONObject([value])
                        ? try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed) : nil
                }
                continuation.resume(returning: data.map { String(decoding: $0, as: UTF8.self) })
            }
        }
    }

    private func cookies(at finalUrl: String) async -> [String: [EchoWebCookie]] {
        let all = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        var found: [String: [EchoWebCookie]] = [:]
        for address in request.cookieUrls(finalUrl: finalUrl) {
            guard let url = URL(string: address), let host = url.host()?.lowercased() else { continue }
            let path = url.path().isEmpty ? "/" : url.path()
            let matching = all.filter { cookie in
                let domain = cookie.domain.lowercased()
                let isSameSite = domain.hasPrefix(".")
                    ? host == domain.dropFirst() || host.hasSuffix(domain) : host == domain
                let folder = cookie.path.hasSuffix("/") ? cookie.path : cookie.path + "/"
                return isSameSite && (path == cookie.path || path.hasPrefix(folder))
                    && (!cookie.isSecure || url.scheme == "https")
            }
            if !matching.isEmpty {
                found[address] = matching.map {
                    EchoWebCookie(
                        name: $0.name, value: $0.value, domain: $0.domain, path: $0.path,
                        isSecure: $0.isSecure, isHttpOnly: $0.isHTTPOnly,
                        expiresAtSeconds: $0.expiresDate.map { Int64($0.timeIntervalSince1970) } ?? -1
                    )
                }
            }
        }
        return found
    }

    // MARK: Navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if Self.webSchemes.contains(url.scheme?.lowercased() ?? "") { return .allow }
        // Sign-ins often end on an address only an app would understand.
        if request.isStopUrl(url: url.absoluteString) { finish(at: url.absoluteString) }
        return .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hasLoaded = true
        if !request.waitsForUrl, !request.waitsForMessage { finish(at: webView.url?.absoluteString ?? request.url) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        // A redirect or a cancelled load also lands here.
        let isInterruption = (error as? URLError)?.code == .cancelled || (error as NSError).domain == "WebKitErrorDomain"
        if !hasLoaded, !isFinishing, !isClosed, !isInterruption { request.fail(message: error.localizedDescription) }
    }

    /// Pop-ups open in the same window.
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        webView.load(action.request)
        return nil
    }
}

/// WebKit keeps its handlers alive, so this keeps them from holding on to the session.
private final class MessageHandler: NSObject, WKScriptMessageHandler {
    private let onMessage: @MainActor (String) -> Void

    init(onMessage: @escaping @MainActor (String) -> Void) { self.onMessage = onMessage }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let text = message.body as? String { onMessage(text) }
    }
}
