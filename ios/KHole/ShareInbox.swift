import Foundation

/// What the Share Sheet left for k-beam (KHoleShare: one folder per share in the App Group's inbox). k-beam's page asks
/// for a share, reads its files in parts and says when the computer has them; only then does the share go. One that
/// didn't get there stays, and k-beam offers it again the next time it opens (Shared.pruneInbox: for a day).
@MainActor
final class ShareInbox {
    /// The most one read hands over: a long video passes through the app in parts, never whole.
    nonisolated static let partMax = 4 << 20
    private let inbox: URL?
    /// Shares the page now showing has already been given.
    private var given: Set<String> = []

    init(_ inbox: URL? = Shared.inbox) { self.inbox = inbox }

    /// A page that loads again has forgotten what it was given.
    func pageLoaded() { given = [] }

    /// The next share for the page: the one just shared (`fresh`: it goes at once), else one left from before (k-beam
    /// asks first).
    func next(_ asked: String?) -> [String: Any]? {
        Shared.pruneInbox(inbox)
        let waiting = ((try? inbox.map { try FileManager.default.contentsOfDirectory(atPath: $0.path) }) ?? [])
            .filter { UUID(uuidString: $0) != nil && !given.contains($0) }.sorted()
        let asked = asked.flatMap(UUID.init(uuidString:))?.uuidString
        guard let id = waiting.first(where: { $0 == asked }) ?? waiting.first else { return nil }
        given.insert(id)
        let files = files(of: id)
        guard !files.isEmpty else { done(id); return next(asked) }
        return ["id": id, "fresh": id == asked, "files": files.map { file -> [String: Any] in
            let name = Self.shownName(file.lastPathComponent)
            return ["name": name, "type": Self.mime(for: name), "size": (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0]
        }]
    }

    /// Part of one file, as base64 (what a script message can carry); nil when it can't be read.
    func read(_ id: String, file n: Int, at offset: Int, length: Int) async -> String? {
        let files = files(of: id)
        guard files.indices.contains(n), offset >= 0, length > 0 else { return nil }
        return await Task.detached {
            guard let handle = try? FileHandle(forReadingFrom: files[n]) else { return nil }
            defer { try? handle.close() }
            guard (try? handle.seek(toOffset: UInt64(offset))) != nil,
                  let part = try? handle.read(upToCount: min(length, Self.partMax)), !part.isEmpty else { return nil }
            return part.base64EncodedString()
        }.value
    }

    /// The computer has it, or you said no: the share goes.
    func done(_ id: String) {
        guard let folder = Shared.shareFolder(id, in: inbox) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    private func files(of id: String) -> [URL] {
        guard let folder = Shared.shareFolder(id, in: inbox),
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names.filter { !$0.hasPrefix(".") }.sorted { $0.compare($1, options: .numeric) == .orderedAscending }
            .map(folder.appendingPathComponent)
    }

    /// The Share Sheet keeps a file as "<n>-<its name>": the order, and no two alike.
    nonisolated static func shownName(_ kept: String) -> String {
        let name = String(kept.drop { $0 != "-" }.dropFirst())
        return name.isEmpty ? kept : name
    }

    nonisolated static func mime(for name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "heic": return "image/heic"
        case "gif": return "image/gif"
        case "mov": return "video/quicktime"
        case "mp4": return "video/mp4"
        case "pdf": return "application/pdf"
        case "txt": return "text/plain"
        default: return "application/octet-stream"
        }
    }
}
