import SwiftUI
import WebKit

/// What a page saves as a download (k-beam's files too big for the page to hold): written to disk as it comes, then
/// offered in the system's sheet, where Save to Files and the other apps are. Files saved together share one sheet.
@MainActor
final class Downloads: NSObject, WKDownloadDelegate {
    private let model: AppModel
    private let folder: URL
    private var running: Set<WKDownload> = []
    private var places: [WKDownload: URL] = [:]
    private var ready: [URL] = []
    private var failed = false

    init(model: AppModel, folder: URL = FileManager.default.temporaryDirectory.appendingPathComponent("downloads")) {
        self.model = model
        self.folder = folder
        super.init()
        try? FileManager.default.removeItem(at: folder)          // what an ended app left
    }

    func began(_ download: WKDownload) {
        running.insert(download)
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let place = Self.accepts(response) ? place(for: suggestedFilename) : nil
        if let place { places[download] = place } else { ended(download, whole: false) }
        return place
    }
    func downloadDidFinish(_ download: WKDownload) { ended(download, whole: true) }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) { ended(download, whole: false) }

    /// The computer's "not found" isn't the file.
    nonisolated static func accepts(_ response: URLResponse) -> Bool { (response as? HTTPURLResponse).map { $0.statusCode < 400 } ?? true }

    /// A folder for each file: two may have one name, and WebKit doesn't write over a file.
    func place(for name: String) -> URL? {
        let own = folder.appendingPathComponent(UUID().uuidString)
        guard (try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)) != nil else { return nil }
        let last = (name as NSString).lastPathComponent
        return own.appendingPathComponent(["", ".", "..", "/"].contains(last) ? "file" : last)
    }

    private func ended(_ download: WKDownload, whole: Bool) {
        guard running.remove(download) != nil else { return }
        let place = places.removeValue(forKey: download)
        if whole, let place { ready.append(place) } else { failed = true; drop([place].compactMap { $0 }) }
        guard running.isEmpty else { return }
        let files = ready, missing = failed
        ready = []
        failed = false
        if files.isEmpty { report(missing) } else { offer(files) { self.report(missing) } }
    }

    private func report(_ missing: Bool) {
        if missing { model.notice = String(localized: "a file didn't arrive. keep k-hole open while it downloads, and save it again.") }
    }

    private func drop(_ files: [URL]) { for f in files { try? FileManager.default.removeItem(at: f.deletingLastPathComponent()) } }

    private func offer(_ files: [URL], then: @escaping () -> Void) {
        guard let web = model.web, var top = web.window?.rootViewController else { drop(files); return then() }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let sheet = UIActivityViewController(activityItems: files, applicationActivities: nil)
        sheet.completionWithItemsHandler = { [self] activity, completed, _, _ in
            guard activity == nil || completed else { return }   // an app was tried and left: the sheet is still there
            drop(files)
            then()
        }
        sheet.popoverPresentationController?.sourceView = web     // an iPad shows it as a popover, which needs a place
        sheet.popoverPresentationController?.sourceRect = CGRect(x: web.bounds.midX, y: web.bounds.midY, width: 0, height: 0)
        sheet.popoverPresentationController?.permittedArrowDirections = []
        top.present(sheet, animated: true)
    }
}
