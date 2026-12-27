import SwiftUI
import WebKit
import WidgetKit

/// The phone app itself, edge to edge: the pages the computer serves (Home, Remote, k-beam, Agents, Projects,
/// Assistant), in a web view that keeps its own storage (its pairing) and stays on the computer's address.
/// The page learns it runs in the app (`window.kholeNative`) and asks the app for what only it can do.
struct ShellView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var phase

    var body: some View {
        WebShell(model: model).ignoresSafeArea()
            .overlay { if let trouble = model.trouble { TroubleView(trouble: trouble) } }
            .onChange(of: model.pending) { _, next in
                guard let next, let web = model.web else { return }
                web.load(WebShell.request(next))
                model.pending = nil
            }
            // back from Tailscale or the settings: what was missing may be there now
            .onChange(of: phase) { _, now in if now == .active, model.trouble != nil { model.tryAgain() } }
    }
}

/// The computer's page can't be shown: why, and the two ways on.
struct TroubleView: View {
    @EnvironmentObject var model: AppModel
    let trouble: Trouble

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "wifi.exclamationmark").font(.system(size: 48, weight: .light)).foregroundStyle(Ink.warn).accessibilityHidden(true)
            Text("can't show your computer").font(.system(size: 24))
            Text(trouble.words(model.host)).font(.system(size: 16)).foregroundStyle(Ink.muted)
            Spacer()
            Button { model.tryAgain() } label: { Text("try again").frame(maxWidth: .infinity, minHeight: 54) }
                .buttonStyle(GlassButton(primary: true))
            Button("pair another computer") { model.pairing = true }
                .font(.system(size: 15)).foregroundStyle(Ink.muted).frame(minHeight: 44)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20).padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Ink.text)
        .background(Color.black.ignoresSafeArea())
    }
}

struct WebShell: UIViewRepresentable {
    let model: AppModel

    /// A computer that is off or out of reach says nothing at all: don't wait WebKit's whole minute for it.
    static func request(_ url: URL) -> URLRequest { URLRequest(url: url, timeoutInterval: 15) }

    func makeCoordinator() -> Bridge { Bridge(model: model) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true              // Remote's live picture
        config.mediaTypesRequiringUserActionForPlayback = []
        let ucc = config.userContentController
        ucc.add(context.coordinator, name: "khole")
        ucc.addScriptMessageHandler(context.coordinator.asks, contentWorld: .page, name: "kholeAsk")
        ucc.addUserScript(WKUserScript(source: Bridge.announce, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.scrollView.contentInsetAdjustmentBehavior = .never   // the page lays out its own safe areas (viewport-fit=cover)
        web.allowsBackForwardNavigationGestures = false           // the phone app has its own edge swipe
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        #if DEBUG
        web.isInspectable = true                                   // Safari's Web Inspector: never in a build people carry
        #endif
        model.web = web
        if let start = model.pending ?? model.computer { web.load(Self.request(start)) }
        Task { @MainActor in model.pending = nil }                 // published after this update, not during it
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    @MainActor
    final class Bridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        let model: AppModel
        let asks: Asks
        let downloads: Downloads
        /// When the widgets last read the readings: they are reloaded on a change, and at least this often while
        /// Home sends readings, so their "how long ago" follows the newest reading.
        private var widgetsRead = Date.distantPast
        init(model: AppModel) { self.model = model; asks = Asks(model: model); downloads = Downloads(model: model) }

        /// What the page sees: the app's features, so the phone app shows Set up a k-chain and the like only here.
        /// `post` tells the app something, `ask` also gets an answer (docs/PWA-HOOKS.md has the messages).
        static let announce = """
        window.kholeNative = Object.freeze({ version: 2, features: ["kchain", "pair", "computers", "widgets", "share", "haptics"],
          post: (m) => window.webkit.messageHandlers.khole.postMessage(m),
          ask: (m) => window.webkit.messageHandlers.kholeAsk.postMessage(m) });
        """

        func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
            // only the computer's own pages speak to the app
            guard message.frameInfo.isMainFrame, model.isComputer(Origin(message.frameInfo.securityOrigin)),
                  let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
            switch type {
            case "readings": readings(body)
            case "kchain": model.settingUpBoard = true
            case "haptic":
                switch body["style"] as? String {
                case "success": UINotificationFeedbackGenerator().notificationOccurred(.success)
                case "warning": UINotificationFeedbackGenerator().notificationOccurred(.warning)
                default: UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            case "unpaired": model.forget()
            case "pair": model.pairing = true
            case "computer":
                // another of your computers, with the one-use ticket this one fetched from it
                guard let link = PairingLink(scanned: body["url"] as? String ?? "") else { return }
                Task {
                    if let trouble = await model.connect(link) { model.notice = trouble.words(link.home.host ?? "") }
                }
            case "share-done":
                guard let id = body["id"] as? String else { return }
                asks.inbox.done(id)
                model.shareDone(id)
            default: break
            }
        }

        /// Home's readings (hub.js, from /app/widgets it already reads): kept for the widgets, which never ask the computer.
        private func readings(_ b: [String: Any]) {
            var r = Readings(at: Date())
            r.needs = b["needs"] as? Int
            r.working = b["working"] as? Int
            r.first = String((b["first"] as? String ?? "").prefix(60))
            r.assistant = String((b["assistant"] as? String ?? "").prefix(40))
            if let bat = b["battery"] as? [String: Any], let level = bat["level"] as? Int {
                r.battery = .init(level: max(0, min(100, level)), charging: bat["charging"] as? Bool ?? false)
            }
            r.storageFree = b["storageFree"] as? Double
            r.memoryPercent = b["memory"] as? Int
            let changed = r != Readings.load().map({ var o = $0; o.at = r.at; return o })
            r.save()
            if changed || r.at.timeIntervalSince(widgetsRead) > 5 * 60 {
                widgetsRead = r.at
                WidgetCenter.shared.reloadAllTimelines()
            }
        }

        // the computer's pages stay here; anything else opens in Safari
        // (the async forms: the closure ones are only called while their attributes match the SDK's to the letter)
        func webView(_ web: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .cancel }
            if action.shouldPerformDownload { return model.isComputer(Origin(url)) || url.scheme == "blob" ? .download : .cancel }
            let whole = action.targetFrame?.isMainFrame ?? true
            if model.isComputer(Origin(url)) {
                if whole { model.wanted = url }
                return .allow
            }
            // a page may put its own bytes in a frame (a preview), never in place of itself
            if !whole { return ["about", "blob", "data"].contains(url.scheme ?? "") ? .allow : .cancel }
            openOutside(url)
            return .cancel
        }
        func webView(_ web: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { downloads.began(download) }
        // window.open (k-beam's links): the same rule
        func webView(_ web: WKWebView, createWebViewWith c: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url {
                if model.isComputer(Origin(url)) { web.load(action.request) } else { openOutside(url) }
            }
            return nil
        }
        private func openOutside(_ url: URL) {
            if ["https", "http", "mailto", "tel"].contains(url.scheme?.lowercased() ?? "") { UIApplication.shared.open(url) }
        }
        // the camera and microphone the pages ask for (the Assistant's voice, k-beam's camera) go to the system's own prompt
        func webView(_ web: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
            model.isComputer(Origin(origin)) ? .prompt : .deny
        }

        // a page that can't be shown says why, instead of a black screen
        func webView(_ web: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            guard response.isForMainFrame, let status = (response.response as? HTTPURLResponse)?.statusCode, status >= 500 else { return .allow }
            model.trouble = .failing(status)
            return .cancel
        }
        func webView(_ web: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
        func webView(_ web: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
        private func failed(_ error: Error) { if !Self.isInterruption(error) { model.trouble = Trouble(error) } }
        /// A load replaced by the next one, or one this app stopped, isn't a failure.
        nonisolated static func isInterruption(_ error: Error) -> Bool {
            let e = error as NSError
            return (e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled) || (e.domain == "WebKitErrorDomain" && e.code == 102)
        }
        func webView(_ web: WKWebView, didCommit navigation: WKNavigation!) {
            model.trouble = nil
            asks.inbox.pageLoaded()
        }
        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) { Task { await model.shareOpened() } }

        /// iOS ends the page's process when memory is short: load it again, at once the first time, then ever later
        /// (2, 4, 8… 30 s) while it keeps ending, so a page that crashes on load doesn't spin.
        func webViewWebContentProcessDidTerminate(_ web: WKWebView) {
            let now = Date()
            ended = ended.filter { now.timeIntervalSince($0) < 120 } + [now]
            let wait = Self.reloadDelay(after: ended.count)
            Task { [weak web] in
                try? await Task.sleep(for: .seconds(wait))
                web?.reload()
            }
        }
        private var ended: [Date] = []
        nonisolated static func reloadDelay(after times: Int) -> TimeInterval { times < 2 ? 0 : min(30, pow(2, Double(times - 1))) }
    }
}

extension Origin {
    @MainActor init(_ origin: WKSecurityOrigin) { self.init(scheme: origin.protocol, host: origin.host, port: origin.port) }
}

/// What the page asks the app and waits for: k-beam reading what the Share Sheet left.
@MainActor
final class Asks: NSObject, WKScriptMessageHandlerWithReply {
    let model: AppModel
    let inbox = ShareInbox()
    init(model: AppModel) { self.model = model }

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard message.frameInfo.isMainFrame, model.isComputer(Origin(message.frameInfo.securityOrigin)),
              let body = message.body as? [String: Any] else { return (nil, "refused") }
        switch body["type"] as? String {
        case "share": return (inbox.next(model.takeShare()) ?? NSNull(), nil)
        case "share-read":
            guard let id = body["id"] as? String, let n = body["n"] as? Int, let offset = body["offset"] as? Int,
                  let length = body["length"] as? Int, let part = await inbox.read(id, file: n, at: offset, length: length) else { return (nil, "unreadable") }
            return (part, nil)
        default: return (nil, "unknown")
        }
    }
}
