import Foundation

/// Where a page comes from: scheme, host and port together. Another server on the same computer (its own port) is
/// another origin, so it is never taken for k-hole.
struct Origin: Equatable {
    let scheme: String
    let host: String
    let port: Int

    /// WebKit reports port 0 for the scheme's own port; host names compare case-blind.
    init(scheme: String, host: String, port: Int) {
        self.scheme = scheme.lowercased()
        self.host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        self.port = port > 0 ? port : self.scheme == "https" ? 443 : self.scheme == "http" ? 80 : 0
    }

    init?(_ url: URL?) {
        guard let url, let scheme = url.scheme, let host = url.host, !host.isEmpty else { return nil }
        self.init(scheme: scheme, host: host, port: url.port ?? 0)
    }
}

/// A computer to pair with: the code Settings > Remote > Pair a phone shows (`https://<name>:<port>/#ticket=…`), or
/// its address typed by hand. Only the fragment carries the ticket (never a request line), as the phone app expects.
struct PairingLink: Equatable {
    /// The phone app's address on the computer, without the ticket: what the app keeps.
    let home: URL
    /// What the shell opens first: the phone app redeems the ticket there.
    let start: URL

    /// A scanned code must hold a ticket: any other https link (a menu, a poster) isn't a computer.
    init?(scanned text: String) {
        self.init(text)
        guard start.fragment?.wholeMatch(of: #/ticket=[A-Za-z0-9_-]{43}/#) != nil else { return nil }
    }

    /// A typed address pairs with the PIN on the phone app's own page.
    init?(typed text: String) { self.init(text) }

    private init?(_ text: String) {
        guard let link = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), link.scheme?.lowercased() == "https",
              let host = link.host?.lowercased(), !host.isEmpty, link.user == nil else { return nil }
        var c = URLComponents()
        c.scheme = "https"; c.host = host; c.port = link.port; c.path = "/"
        guard let home = c.url else { return nil }
        self.home = home
        c.fragment = link.fragment
        start = c.url ?? home
    }
}

/// Why the computer can't be shown, in words a person can act on.
enum Trouble: Equatable {
    case offline, silent, untrusted, notKHole, failing(Int)

    init(_ error: Error) {
        switch (error as? URLError)?.code {
        case .notConnectedToInternet: self = .offline
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid: self = .untrusted
        default: self = .silent
        }
    }

    func words(_ host: String) -> String {
        switch self {
        case .offline: return String(localized: "this phone is offline. it needs a network to reach \(host).")
        case .silent: return String(localized: "\(host) doesn't answer. check that the computer is on, and that tailscale is connected on it and on this phone.")
        case .untrusted: return String(localized: "\(host) has no certificate this phone trusts. use the address your computer shows in settings, remote.")
        case .notKHole: return String(localized: "\(host) answers, but not as k-hole. check the address.")
        case .failing(let status): return String(localized: "\(host) answers with an error (\(String(status))). try again in a moment.")
        }
    }
}

/// Asks an address whether k-hole's phone app is there, before the app keeps it.
enum Reach {
    static func trouble(at home: URL, fetch: (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }) async -> Trouble? {
        let request = URLRequest(url: home.appendingPathComponent("app/status"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        do {
            let (data, response) = try await fetch(request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status >= 500 { return .failing(status) }
            // an address that sends the phone on to another one isn't the computer's own
            guard status == 200, Origin(response.url) == Origin(home), isStatus(data) else { return .notKHole }
            return nil
        } catch { return Trouble(error) }
    }

    /// khole-web's `/app/status`: which parts are on, and whether this phone is paired.
    static func isStatus(_ data: Data) -> Bool {
        guard let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return ["remote", "beam", "paired", "stopped"].allSatisfy { answer[$0] is Bool }
    }
}
