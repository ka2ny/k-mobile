import XCTest
import AVFoundation
@testable import KHole

/// The app's pure parts: what a pairing code stores, where a khole:// link goes, the share inbox, the readings.
final class PairingTests: XCTestCase {
    @MainActor func testPairingKeepsOnlyTheComputersHome() throws {
        let model = AppModel()
        defer { model.forget() }
        XCTAssertTrue(model.paired(with: URL(string: "https://pc.tailnet.ts.net:8443/#ticket=abc")!))
        XCTAssertEqual(model.computer?.absoluteString, "https://pc.tailnet.ts.net:8443/")
        XCTAssertEqual(model.pending?.fragment, "ticket=abc")
    }

    @MainActor func testPairingRefusesPlainHttp() {
        let model = AppModel()
        defer { model.forget() }
        model.forget()
        XCTAssertFalse(model.paired(with: URL(string: "http://pc.local:8443/")!))
        XCTAssertNil(model.computer)
    }

    @MainActor func testAnAddressWithCapitalsStillMatchesWebKitsHost() {
        let model = AppModel()
        defer { model.forget() }
        XCTAssertTrue(model.paired(with: URL(string: "https://MyPC.Tailnet.ts.net:8443/#ticket=abc")!))
        XCTAssertEqual(model.computer?.host, "mypc.tailnet.ts.net")
        XCTAssertTrue(model.isComputer(host: "mypc.tailnet.ts.net"))     // as WebKit reports it
        XCTAssertTrue(model.isComputer(host: "MYPC.tailnet.ts.net"))
        XCTAssertFalse(model.isComputer(host: "other.tailnet.ts.net"))
        XCTAssertFalse(model.isComputer(host: nil))
    }

    @MainActor func testOpenKeepsPathsOnTheComputer() throws {
        let model = AppModel()
        defer { model.forget() }
        XCTAssertTrue(model.paired(with: URL(string: "https://pc.local:8443/")!))
        model.pending = nil
        model.open(URL(string: "khole://open?path=/agents/")!)
        XCTAssertEqual(model.pending?.absoluteString, "https://pc.local:8443/agents/")
        model.pending = nil
        model.open(URL(string: "khole://open?path=//elsewhere.example/")!)
        XCTAssertNil(model.pending)
    }
}

final class ShellTests: XCTestCase {
    func testAPageThatKeepsCrashingIsLoadedEverLater() {
        XCTAssertEqual([1, 2, 3, 4, 9].map(WebShell.Bridge.reloadDelay), [0, 2, 4, 8, 30])
    }
}

final class KChainSetupTests: XCTestCase {
    @MainActor func testTheLinkEndingAfterSuccessKeepsTheDoneScreen() {
        let setup = KChainSetup()
        setup.step = .done("k-chain-F3B8")
        setup.linkEnded()
        XCTAssertEqual(setup.step, .done("k-chain-F3B8"))
    }

    @MainActor func testTheLinkEndingAfterCloseSaysNothing() {
        let setup = KChainSetup()
        setup.step = .working("listening for wi-fi…")
        setup.stop()
        setup.linkEnded()
        XCTAssertEqual(setup.step, .working("listening for wi-fi…"))
    }

    @MainActor func testTheLinkEndingMidwaySaysItDropped() {
        let setup = KChainSetup()
        setup.step = .working("listening for wi-fi…")
        setup.linkEnded()
        guard case .failed = setup.step else { return XCTFail("\(setup.step)") }
    }
}

final class ShareInboxTests: XCTestCase {
    func testMimeFollowsTheExtension() {
        XCTAssertEqual(ShareInbox.mime(for: "IMG_0001.HEIC"), "image/heic")
        XCTAssertEqual(ShareInbox.mime(for: "clip.mov"), "video/quicktime")
        XCTAssertEqual(ShareInbox.mime(for: "notes"), "application/octet-stream")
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

    @MainActor func testShareLinkNamesItsFolder() {
        let model = AppModel()
        defer { model.forget() }
        XCTAssertTrue(model.paired(with: URL(string: "https://pc.local:8443/")!))
        model.pending = nil
        let id = UUID().uuidString
        model.open(URL(string: "khole://share?id=\(id)")!)
        XCTAssertEqual(model.pendingShare, id)
        XCTAssertNotNil(model.pending)
        model.pendingShare = nil; model.pending = nil
        model.open(URL(string: "khole://share")!)
        XCTAssertNil(model.pendingShare)
        XCTAssertNil(model.pending)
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
