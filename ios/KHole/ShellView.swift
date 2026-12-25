import SwiftUI
import WebKit
import WidgetKit

/// The phone app itself, edge to edge: the pages the computer serves (Home, Remote, k-beam, Agents, Projects,
/// Assistant), in a web view that keeps its own storage (its pairing) and stays on the computer's address.
/// The page learns it runs in the app (`window.kholeNative`) and asks the app for what only it can do.
struct ShellView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        WebShell(model: model).ignoresSafeArea()
            .onChange(of: model.pending) { _, next in
                guard let next, let web = model.web else { return }
                web.load(URLRequest(url: next))
                model.pending = nil
            }
    }
}

struct WebShell: UIViewRepresentable {
    let model: AppModel

    func makeCoordinator() -> Bridge { Bridge(model: model) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true              // Remote's live picture
        config.mediaTypesRequiringUserActionForPlayback = []
        let ucc = config.userContentController
        ucc.add(context.coordinator, name: "khole")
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
        context.coordinator.web = web
        model.web = web
        if let start = model.pending ?? model.computer { web.load(URLRequest(url: start)) }
        Task { @MainActor in model.pending = nil }                 // published after this update, not during it
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    @MainActor
    final class Bridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        let model: AppModel
        weak var web: WKWebView?
        /// When the widgets last read the readings: they are reloaded on a change, and at least this often while
        /// Home sends readings, so their "how long ago" follows the newest reading.
        private var widgetsRead = Date.distantPast
        init(model: AppModel) { self.model = model }

        /// What the page sees: the app's features, so switch.js shows Set up a k-chain and the like only here.
        static let announce = """
        window.kholeNative = Object.freeze({ version: 1, features: ["kchain", "widgets", "share", "haptics"],
          post: (m) => window.webkit.messageHandlers.khole.postMessage(m) });
        """

        func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
            // only the computer's own pages speak to the app
            guard message.frameInfo.isMainFrame, model.isComputer(host: message.frameInfo.securityOrigin.host),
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
            case "share-ready": ShareInbox.deliver(to: web, share: model.pendingShare); model.pendingShare = nil
            default: break
            }
        }

        /// Home's readings (hub.js, from /app/widgets it already reads): kept for the widgets, which never ask the computer.
        private func readings(_ b: [String: Any]) {
            var r = Readings(at: Date())
            r.needs = b["needs"] as? Int ?? 0
            r.working = b["working"] as? Int ?? 0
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
        func webView(_ web: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { return decisionHandler(.cancel) }
            let whole = action.targetFrame?.isMainFrame ?? true
            // a page may put its own bytes in a frame (a preview), never in place of itself
            if model.isComputer(host: url.host) || (!whole && ["about", "blob", "data"].contains(url.scheme ?? "")) { return decisionHandler(.allow) }
            if whole, ["https", "http", "mailto", "tel"].contains(url.scheme ?? "") {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }
        // window.open (k-beam's links): the same rule
        func webView(_ web: WKWebView, createWebViewWith c: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url {
                if model.isComputer(host: url.host) { web.load(action.request) } else { UIApplication.shared.open(url) }
            }
            return nil
        }
        // the camera and microphone the pages ask for (the Assistant's voice, k-beam's camera) go to the system's own prompt
        func webView(_ web: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            decisionHandler(model.isComputer(host: origin.host) ? .prompt : .deny)
        }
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
