import SwiftUI
import WebKit
import WidgetKit

/// k-hole for iPhone. Its screens are the phone app's own (the computer serves them; one design for both), drawn
/// edge to edge in a web view; the app adds what a web page can't do on an iPhone.
@main
struct KHoleApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .onOpenURL { model.open($0) }
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    /// The phone app's address on the computer; nil until paired.
    @Published private(set) var computer: URL? = Shared.computer
    /// A page to open in the shell next (a pairing link, a k-beam step); the shell takes it and clears it.
    @Published var pending: URL?
    /// Why the computer's page can't be shown; nil while it can.
    @Published var trouble: Trouble?
    /// The page the shell last went for: what "try again" loads.
    var wanted: URL?
    /// The shell's web view.
    weak var web: WKWebView?
    /// Pairing with another computer; the one paired now stays until the new one answers.
    @Published var pairing = false
    /// The k-chain setup sheet.
    @Published var settingUpBoard = false
    /// Something to say over whatever is shown.
    @Published var notice: String?
    /// The share just made (khole://share?id=…), and whether k-beam has come for it.
    private(set) var share: String?
    private var shareTaken = false

    var host: String { computer?.host ?? "" }

    /// Whether a page or an address is the paired computer's k-hole: scheme, host and port.
    func isComputer(_ origin: Origin?) -> Bool { origin != nil && origin == Origin(computer) }

    /// Pairs with a computer once its k-hole answers there; what is paired now stays if it doesn't.
    func connect(_ link: PairingLink, trouble: (URL) async -> Trouble? = { await Reach.trouble(at: $0) }) async -> Trouble? {
        if let why = await trouble(link.home) { return why }
        if link.home != computer { clearReadings() }
        Shared.computer = link.home
        computer = link.home
        pairing = false
        pending = link.start
        return nil
    }

    func forget() {
        Shared.computer = nil
        computer = nil
        trouble = nil
        clearReadings()
    }

    /// A widget never shows a computer this phone isn't paired with.
    private func clearReadings() {
        Readings.clear()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func tryAgain() { pending = wanted ?? computer }

    /// k-beam asks for the share just made.
    func takeShare() -> String? {
        shareTaken = true
        return share
    }

    func shareDone(_ id: String) { if share == id { share = nil } }

    /// The page for a share has loaded: k-beam asks within moments, or this phone can't use it there.
    func shareOpened(wait: Duration = .seconds(20)) async {
        guard let id = share, !shareTaken else { return }
        try? await Task.sleep(for: wait)
        guard share == id, !shareTaken, trouble == nil else { return }
        notice = String(localized: "k-beam didn't take what you shared. check that this phone is still paired and that k-hole on the computer is up to date, then open k-beam.")
    }

    /// khole://share?id=<folder> (the Share Sheet left files for k-beam), khole://kchain (set up a board), khole://open?path=/agents/
    func open(_ url: URL) {
        guard url.scheme == "khole" else { return }
        func value(_ name: String) -> String? {
            URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
        }
        switch url.host {
        case "share":
            // only a share's own id (a UUID) is taken; its folder is looked up when k-beam asks
            guard let base = computer, let id = value("id").flatMap(UUID.init(uuidString:))?.uuidString else { return }
            share = id
            shareTaken = false
            pending = base.appendingPathComponent("beam/").appending(queryItems: [URLQueryItem(name: "native-share", value: "1")])
        case "kchain": settingUpBoard = true
        case "open":
            let path = value("path") ?? "/"
            if let base = computer, path.hasPrefix("/"), !path.hasPrefix("//") { pending = URL(string: path, relativeTo: base)?.absoluteURL }
        default: break
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            if model.computer != nil {
                ShellView().fullScreenCover(isPresented: $model.pairing) { ConnectView().background(Color.black.ignoresSafeArea()) }
            } else {
                ConnectView()
            }
        }
        .background(Color.black.ignoresSafeArea())
        .sheet(isPresented: $model.settingUpBoard) { KChainSetupView() }
        .alert(model.notice ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("close", role: .cancel) {}
        }
    }
}
