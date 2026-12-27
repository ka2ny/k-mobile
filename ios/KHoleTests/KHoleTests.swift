import XCTest
import AVFoundation
@testable import KHole

private let ticket = String(repeating: "a", count: 43)
private let pc = PairingLink(typed: "https://pc.local:8443/")!

/// The app's pure parts: what a pairing code stores, where a khole:// link goes, the share inbox, the readings.
@MainActor
final class PairingTests: XCTestCase {
    private var before: URL?
    private let model = AppModel()
    override func setUp() async throws { before = Shared.computer }
    override func tearDown() async throws { model.forget(); Shared.computer = before }

    private func pair(_ link: PairingLink = pc) async { let why = await model.connect(link) { _ in nil }; XCTAssertNil(why) }

    func testACodeIsHttpsWithATicket() {
        let link = PairingLink(scanned: "https://MyPC.Tailnet.ts.net:8443/#ticket=\(ticket)")
        XCTAssertEqual(link?.home.absoluteString, "https://mypc.tailnet.ts.net:8443/")
        XCTAssertEqual(link?.start.fragment, "ticket=\(ticket)")
        for other in ["https://example.com/menu", "https://pc.local:8443/#ticket=abc", "http://pc.local/#ticket=\(ticket)",
                      "https://pc.local/#x=1&ticket=\(ticket)", "https://me@pc.local/#ticket=\(ticket)", "k-hole", ""] {
            XCTAssertNil(PairingLink(scanned: other), other)
        }
    }

    func testATypedAddressNeedsNoTicket() {
        XCTAssertEqual(PairingLink(typed: " https://pc.local:8443/agents/ ")?.start.absoluteString, "https://pc.local:8443/")
        XCTAssertNil(PairingLink(typed: "http://pc.local:8443/"))
        XCTAssertNil(PairingLink(typed: "pc.local"))
    }

    func testPairingWaitsForTheComputersAnswer() async {
        await pair()
        model.pending = nil
        model.pairing = true
        let other = PairingLink(typed: "https://other.local:8443/")!
        let why = await model.connect(other) { _ in .silent }
        XCTAssertEqual(why, .silent)
        XCTAssertEqual(model.computer, pc.home)          // the one paired before stays
        XCTAssertNil(model.pending)
        XCTAssertTrue(model.pairing)
        await pair(other)
        XCTAssertEqual(model.computer, other.home)
        XCTAssertEqual(Shared.computer, other.home)
        XCTAssertEqual(model.pending, other.start)
        XCTAssertFalse(model.pairing)
    }

    func testAnotherComputerDoesNotInheritTheReadings() async {
        let kept = Readings.load()
        defer { if let kept { kept.save() } else { Readings.clear() } }
        await pair()
        Readings(at: .now).save()
        await pair()
        XCTAssertNotNil(Readings.load())                 // the same computer again
        await pair(PairingLink(typed: "https://other.local:8443/")!)
        XCTAssertNil(Readings.load())
    }

    func testOnlyTheWholeOriginIsTheComputer() async {
        await pair()
        XCTAssertTrue(model.isComputer(Origin(URL(string: "https://PC.local:8443/agents/"))))
        XCTAssertTrue(model.isComputer(Origin(scheme: "https", host: "pc.local", port: 8443)))
        for other in ["https://pc.local/", "https://pc.local:3000/", "http://pc.local:8443/", "https://other.local:8443/", "about:blank"] {
            XCTAssertFalse(model.isComputer(Origin(URL(string: other))), other)
        }
        XCTAssertFalse(model.isComputer(nil))
        model.forget()
        XCTAssertFalse(model.isComputer(nil))
    }

    func testWebKitsPortZeroIsTheSchemesOwn() {
        XCTAssertEqual(Origin(scheme: "https", host: "pc.local", port: 0), Origin(URL(string: "https://pc.local/")))
        XCTAssertEqual(Origin(scheme: "https", host: "fd7a::1", port: 443), Origin(URL(string: "https://[fd7a::1]/")))
    }

    func testOpenKeepsPathsOnTheComputer() async {
        await pair()
        model.pending = nil
        model.open(URL(string: "khole://open?path=/agents/")!)
        XCTAssertEqual(model.pending?.absoluteString, "https://pc.local:8443/agents/")
        model.pending = nil
        model.open(URL(string: "khole://open?path=//elsewhere.example/")!)
        XCTAssertNil(model.pending)
    }

    func testAShareLinkOpensKBeamForItsFolder() async {
        await pair()
        model.pending = nil
        model.open(URL(string: "khole://share")!)
        XCTAssertNil(model.share)
        XCTAssertNil(model.pending)
        let id = UUID().uuidString
        model.open(URL(string: "khole://share?id=\(id)")!)
        XCTAssertEqual(model.share, id)
        XCTAssertEqual(model.pending?.absoluteString, "https://pc.local:8443/beam/?native-share=1")
    }

    func testAShareNobodyComesForIsSaid() async {
        await pair()
        model.open(URL(string: "khole://share?id=\(UUID().uuidString)")!)
        XCTAssertNotNil(model.takeShare())
        await model.shareOpened(wait: .zero)
        XCTAssertNil(model.notice)
        model.open(URL(string: "khole://share?id=\(UUID().uuidString)")!)
        await model.shareOpened(wait: .zero)
        XCTAssertNotNil(model.notice)
    }
}

final class ReachTests: XCTestCase {
    private let status = #"{"remote":true,"beam":false,"paired":false,"stopped":false,"control":false}"#
    private func trouble(_ code: Int, _ body: String, from url: String = "https://pc.local:8443/app/status") async -> Trouble? {
        await Reach.trouble(at: pc.home) { request in
            XCTAssertEqual(request.url?.absoluteString, "https://pc.local:8443/app/status")
            return (Data(body.utf8), HTTPURLResponse(url: URL(string: url)!, statusCode: code, httpVersion: nil, headerFields: nil)!)
        }
    }

    func testOnlyKHoleIsKHole() async {
        let khole = await trouble(200, status), page = await trouble(200, "<html>"), missing = await trouble(404, "{}")
        XCTAssertNil(khole)
        XCTAssertEqual(page, .notKHole)
        XCTAssertEqual(missing, .notKHole)
        let broken = await trouble(502, ""), moved = await trouble(200, status, from: "https://elsewhere.example/app/status")
        XCTAssertEqual(broken, .failing(502))
        XCTAssertEqual(moved, .notKHole)
    }

    func testEachFailureHasItsWords() {
        XCTAssertEqual(Trouble(URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(Trouble(URLError(.serverCertificateUntrusted)), .untrusted)
        XCTAssertEqual(Trouble(URLError(.timedOut)), .silent)
        XCTAssertTrue(Trouble.silent.words("pc.local").contains("pc.local"))
    }
}

final class ShellTests: XCTestCase {
    func testAPageThatKeepsCrashingIsLoadedEverLater() {
        XCTAssertEqual([1, 2, 3, 4, 9].map(WebShell.Bridge.reloadDelay), [0, 2, 4, 8, 30])
    }

    func testAReplacedLoadIsNotAFailure() {
        XCTAssertTrue(WebShell.Bridge.isInterruption(URLError(.cancelled)))
        XCTAssertTrue(WebShell.Bridge.isInterruption(NSError(domain: "WebKitErrorDomain", code: 102)))
        XCTAssertFalse(WebShell.Bridge.isInterruption(URLError(.timedOut)))
    }

    /// WebKit asks for these by name, and a method whose Swift signature is a little off is never called: silently.
    @MainActor func testWebKitFindsEveryDelegateMethod() {
        let bridge = WebShell.Bridge(model: AppModel())
        for name in ["webView:decidePolicyForNavigationAction:decisionHandler:", "webView:decidePolicyForNavigationResponse:decisionHandler:",
                     "webView:didFailProvisionalNavigation:withError:", "webView:didFailNavigation:withError:", "webView:didCommitNavigation:",
                     "webView:didFinishNavigation:", "webView:navigationAction:didBecomeDownload:", "webViewWebContentProcessDidTerminate:",
                     "webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:",
                     "webView:requestMediaCapturePermissionForOrigin:initiatedByFrame:type:decisionHandler:"] {
            XCTAssertTrue(bridge.responds(to: NSSelectorFromString(name)), name)
        }
        for name in ["download:decideDestinationUsingResponse:suggestedFilename:completionHandler:", "downloadDidFinish:", "download:didFailWithError:resumeData:"] {
            XCTAssertTrue(bridge.downloads.responds(to: NSSelectorFromString(name)), name)
        }
    }
}

@MainActor
final class DownloadsTests: XCTestCase {
    func testFilesOfOneNameKeepApartAndStayInTheirFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let downloads = Downloads(model: AppModel(), folder: folder)
        let one = try XCTUnwrap(downloads.place(for: "film.mp4")), two = try XCTUnwrap(downloads.place(for: "film.mp4"))
        XCTAssertNotEqual(one, two)
        for name in ["../../film.mp4", "/film.mp4"] { XCTAssertEqual(downloads.place(for: name)?.lastPathComponent, "film.mp4") }
        for name in ["..", "", "/"] { XCTAssertEqual(downloads.place(for: name)?.lastPathComponent, "file") }
        try Data([1]).write(to: one)
        _ = Downloads(model: AppModel(), folder: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path), "a new start clears what was left")
    }

    func testTheComputersErrorIsNotTheFile() throws {
        let url = try XCTUnwrap(URL(string: "https://box.example/share/file"))
        for (status, good) in [(200, true), (206, true), (404, false), (502, false)] {
            XCTAssertEqual(Downloads.accepts(try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))), good)
        }
    }
}

@MainActor
final class KChainSetupTests: XCTestCase {
    func testOneBoardIsNotAQuestion() {
        let setup = KChainSetup()
        setup.found(["k-chain-F3B8", "k-chain-F3B8"])
        XCTAssertEqual(setup.step, .code("k-chain-F3B8"))
        setup.found(["k-chain-F3B8", "k-chain-01AA"])
        XCTAssertEqual(setup.step, .boards(["k-chain-01AA", "k-chain-F3B8"]))
        setup.found([])
        guard case .failed = setup.step else { return XCTFail("\(setup.step)") }
    }

    func testAnOpenNetworkAsksForNoPassword() {
        let setup = KChainSetup()
        setup.pick(Network(ssid: "home", rssi: -40, locked: true))
        XCTAssertEqual(setup.step, .password("home"))
    }

    func testNetworksAreShownOnceStrongestFirst() {
        let heard = [("far", -80), ("home", -70), ("", -30), ("home", -50)].map { Network(ssid: $0.0, rssi: $0.1, locked: true) }
        XCTAssertEqual(Network.shown(heard).map(\.ssid), ["home", "far"])
        XCTAssertEqual(Network.shown(heard).first?.rssi, -50)
    }

    func testAWrongPasswordAndAMissingNetworkAreToldApart() {
        let password = KChainSetup.why(.wifiStatusAuthenticationError, "home"), missing = KChainSetup.why(.wifiStatusNetworkNotFound, "home")
        XCTAssertNotEqual(password, missing)
        XCTAssertNotEqual(KChainSetup.why(.unknownError, "home"), password)
    }
}

final class ShareInboxTests: XCTestCase {
    private let fm = FileManager.default
    private let inbox = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("inbox-\(UUID().uuidString)")
    override func tearDown() { try? fm.removeItem(at: inbox) }

    private func share(_ files: [String: Data]) throws -> String {
        let id = UUID().uuidString, folder = inbox.appendingPathComponent(id)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, data) in files { try data.write(to: folder.appendingPathComponent(name)) }
        return id
    }

    func testMimeFollowsTheExtension() {
        XCTAssertEqual(ShareInbox.mime(for: "IMG_0001.HEIC"), "image/heic")
        XCTAssertEqual(ShareInbox.mime(for: "clip.mov"), "video/quicktime")
        XCTAssertEqual(ShareInbox.mime(for: "notes"), "application/octet-stream")
    }

    @MainActor func testTheShareJustMadeComesFirstAndOldOnesAfter() throws {
        let old = try share(["1-a.txt": Data("a".utf8)]), empty = try share([:])
        let new = try share(["10-c.mov": Data("ccc".utf8), "2-b-c.txt": Data("bb".utf8)])
        let shares = ShareInbox(inbox)
        let first = shares.next(new)
        XCTAssertEqual(first?["id"] as? String, new)
        XCTAssertEqual(first?["fresh"] as? Bool, true)
        let files = first?["files"] as? [[String: Any]]
        XCTAssertEqual(files?.map { $0["name"] as? String }, ["b-c.txt", "c.mov"])     // in the order they were picked
        XCTAssertEqual(files?.map { $0["size"] as? Int }, [2, 3])
        let second = shares.next(new)
        XCTAssertEqual(second?["id"] as? String, old)
        XCTAssertEqual(second?["fresh"] as? Bool, false)
        XCTAssertNil(shares.next(new))
        XCTAssertFalse(fm.fileExists(atPath: inbox.appendingPathComponent(empty).path))
        shares.pageLoaded()
        XCTAssertEqual(shares.next(new)?["id"] as? String, new)
    }

    @MainActor func testAShareGoesOnlyWhenTheComputerHasIt() async throws {
        let id = try share(["1-clip.mov": Data((0..<100).map { UInt8($0) })])
        let shares = ShareInbox(inbox)
        let start = await shares.read(id, file: 0, at: 0, length: 60), rest = await shares.read(id, file: 0, at: 60, length: 60)
        XCTAssertEqual([start, rest].compactMap { $0 }.compactMap { Data(base64Encoded: $0) }.reduce(Data(), +), Data((0..<100).map { UInt8($0) }))
        let past = await shares.read(id, file: 0, at: 100, length: 60), other = await shares.read(id, file: 1, at: 0, length: 60),
            outside = await shares.read("../elsewhere", file: 0, at: 0, length: 60)
        XCTAssertNil(past)
        XCTAssertNil(other)
        XCTAssertNil(outside)
        XCTAssertTrue(fm.fileExists(atPath: inbox.appendingPathComponent(id).path))
        shares.done(id)
        XCTAssertFalse(fm.fileExists(atPath: inbox.appendingPathComponent(id).path))
    }
}

final class ShareFolderTests: XCTestCase {
    func testOnlyAShareIdNamesAFolder() {
        let inbox = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("inbox")
        let id = UUID().uuidString
        XCTAssertEqual(Shared.shareFolder(id, in: inbox)?.lastPathComponent, id)
        XCTAssertNil(Shared.shareFolder("../elsewhere", in: inbox))
        XCTAssertNil(Shared.shareFolder(nil, in: inbox))
    }

    func testPruneDropsOldSharesAndLooseFiles() throws {
        let fm = FileManager.default
        let inbox = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("inbox-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: inbox) }
        let fresh = inbox.appendingPathComponent(UUID().uuidString), old = inbox.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: fresh, withIntermediateDirectories: true)
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-2 * 24 * 60 * 60)], ofItemAtPath: old.path)
        try Data("x".utf8).write(to: inbox.appendingPathComponent("1-shared.txt"))      // the layout before folders
        Shared.pruneInbox(inbox)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: inbox.path), [fresh.lastPathComponent])
    }
}

final class ScannerTests: XCTestCase {
    @MainActor func testARefusedCameraIsExplainedNotBlack() {
        typealias C = QRScannerView.ScannerController
        XCTAssertEqual(C.plan(.authorized, hasCamera: true), .scan)
        XCTAssertEqual(C.plan(.notDetermined, hasCamera: true), .ask)
        XCTAssertEqual(C.plan(.denied, hasCamera: true), .refused)
        XCTAssertEqual(C.plan(.restricted, hasCamera: true), .refused)
        XCTAssertEqual(C.plan(.authorized, hasCamera: false), .noCamera)
    }
}

final class ReadingsTests: XCTestCase {
    func testReadingsRoundTrip() throws {
        let before = Readings.load()
        defer { if let before { before.save() } else { Shared.defaults.removeObject(forKey: Readings.key) } }
        var r = Readings(at: Date(timeIntervalSince1970: 1_800_000_000))
        r.needs = 2; r.first = "fix the build"
        r.save()
        XCTAssertEqual(Readings.load(), r)
    }

    func testAReadingTurnsOldAfterAQuarterHour() {
        let r = Readings(at: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertFalse(r.isStale(at: r.at.addingTimeInterval(60)))
        XCTAssertTrue(r.isStale(at: r.at.addingTimeInterval(Readings.staleAfter + 1)))
    }

    @MainActor func testForgettingTheComputerClearsItsReadings() {
        let before = Readings.load()
        defer { if let before { before.save() } }
        Readings(at: .now).save()
        AppModel().forget()
        XCTAssertNil(Readings.load())
    }
}
