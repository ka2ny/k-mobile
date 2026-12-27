import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The Share Sheet's k-beam: whatever you share from another app (photos, videos, files, text, a link) is put in the
/// App Group's share-inbox, then k-hole opens on k-beam, which sends it to the computer as anything picked on the
/// phone (it asks first unless the phone is trusted, as k-beam always does). Nothing leaves the phone from here.
final class ShareViewController: UIViewController {
    private let label = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(white: 0.07, alpha: 1)
        label.text = String(localized: "sending to k-beam…")
        label.textColor = UIColor(Ink.text)
        label.font = .systemFont(ofSize: 17)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([label.centerXAnchor.constraint(equalTo: view.centerXAnchor), label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                                     label.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
                                     label.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24)])
        Task { await collect() }
    }

    private func collect() async {
        // k-beam needs a computer: unpaired, nothing is kept (it would go, unasked, with some later share)
        guard Shared.grouped else { return say(String(localized: "this copy of k-hole was signed without its app group, so sharing can't reach it.")) }
        guard Shared.computer != nil else { return say(String(localized: "pair k-hole with your computer first: open k-hole and scan the code it shows.")) }
        Shared.pruneInbox()
        let id = UUID().uuidString
        // gathered apart and moved in whole: the app never finds half a share
        let share = FileManager.default.temporaryDirectory.appendingPathComponent(id, isDirectory: true)
        guard let inbox = Shared.inbox, let kept = Shared.shareFolder(id),
              (try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)) != nil,
              (try? FileManager.default.createDirectory(at: share, withIntermediateDirectories: true)) != nil else { return cantKeep() }
        defer { try? FileManager.default.removeItem(at: share) }
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        var n = 0, saved = 0
        for item in items {
            for provider in item.attachments ?? [] {
                n += 1
                if await save(provider, to: share, prefix: "\(n)-") { saved += 1 }
            }
        }
        guard saved > 0 else { return say(String(localized: "nothing here k-beam can send.")) }
        guard (try? FileManager.default.moveItem(at: share, to: kept)) != nil else { return cantKeep() }
        done(open: URL(string: "khole://share?id=\(id)"))
    }

    private func cantKeep() { say(String(localized: "k-beam can't keep this here. try again.")) }

    /// One attachment into the share's folder; true only when something was written.
    private func save(_ p: NSItemProvider, to share: URL, prefix: String) async -> Bool {
        // a link stays a link (a file's URL is a file, below)
        if p.hasItemConformingToTypeIdentifier(UTType.url.identifier),
           let url = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL, !url.isFileURL {
            return write(Data(url.absoluteString.utf8), to: share.appendingPathComponent(prefix + "shared.txt"))
        }
        for type in [UTType.image, .movie, .pdf, .data] where p.hasItemConformingToTypeIdentifier(type.identifier) {
            if await copyFile(p, type: type, to: share, prefix: prefix) { return true }
            // an image held as an object or bytes (a screenshot from the markup view), not as a file
            if let data = await loadData(p, type: type) {
                let ext = type.preferredFilenameExtension ?? "bin"
                let name = (p.suggestedName.map { ($0 as NSString).pathExtension.isEmpty ? "\($0).\(ext)" : $0 }) ?? "shared.\(ext)"
                if write(data, to: share.appendingPathComponent(prefix + safe(name))) { return true }
            }
            if type == .image, let image = try? await p.loadItem(forTypeIdentifier: type.identifier) as? UIImage,
               let data = image.pngData(), write(data, to: share.appendingPathComponent(prefix + "shared.png")) { return true }
        }
        if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
           let text = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
            return write(Data(text.utf8), to: share.appendingPathComponent(prefix + "shared.txt"))
        }
        return false
    }

    /// The file representation is only there while its handler runs: it is copied there.
    private func copyFile(_ p: NSItemProvider, type: UTType, to share: URL, prefix: String) async -> Bool {
        await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            _ = p.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                guard let url else { return done.resume(returning: false) }
                let target = share.appendingPathComponent(prefix + self.safe(url.lastPathComponent))
                done.resume(returning: (try? FileManager.default.copyItem(at: url, to: target)) != nil)
            }
        }
    }

    private func loadData(_ p: NSItemProvider, type: UTType) async -> Data? {
        await withCheckedContinuation { (done: CheckedContinuation<Data?, Never>) in
            _ = p.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in done.resume(returning: data) }
        }
    }

    private func write(_ data: Data, to target: URL) -> Bool { (try? data.write(to: target)) != nil }

    nonisolated private func safe(_ name: String) -> String {
        let clean = name.replacingOccurrences(of: "/", with: "-")
        return clean.isEmpty || clean.hasPrefix(".") ? "shared" + clean : clean
    }

    /// Says why nothing was sent, then closes the sheet (the app isn't opened for nothing).
    private func say(_ words: String) {
        label.text = words
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            done(open: nil)
        }
    }

    /// An extension can't open its app directly; the responder chain's openURL does. That isn't a public API:
    /// try sharing on every new iOS (without it the share waits in the inbox and is pruned after a day).
    private func done(open url: URL?) {
        if let url {
            var r: UIResponder? = self
            while let next = r {
                if let app = next as? UIApplication { app.open(url); break }
                r = next.next
            }
        }
        extensionContext?.completeRequest(returningItems: nil)
    }
}
