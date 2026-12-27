import Foundation

/// What the app and its extensions share, through the App Group: the computer's address, Home's last readings
/// (the widgets draw them; nothing in an extension asks the computer itself), and what the Share Sheet left for k-beam.
enum Shared {
    static let group = "group.os.khole"
    /// Whether this copy carries the App Group. An unsigned build re-signed without it keeps an app's readings and
    /// shares where the extensions can't see them: they say so instead of looking empty.
    static var grouped: Bool { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil }
    static var defaults: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    /// The phone app's address on the computer (https://<name>:<port>/), set when the app pairs.
    static var computer: URL? {
        get { defaults.string(forKey: "computer").flatMap(URL.init(string:)) }
        set { defaults.set(newValue?.absoluteString, forKey: "computer") }
    }

    /// The folder the Share Sheet puts files in for the app to hand k-beam: one folder per share, named by a UUID,
    /// so a share is delivered alone (never with one left from before).
    static var inbox: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("share-inbox", isDirectory: true)
    }

    /// One share's folder in the inbox; nil for anything that isn't a share's id.
    static func shareFolder(_ id: String?, in inbox: URL? = Shared.inbox) -> URL? {
        guard let id, let uuid = UUID(uuidString: id), let inbox else { return nil }
        return inbox.appendingPathComponent(uuid.uuidString, isDirectory: true)
    }

    /// Drops what the inbox kept longer than a day (a share the app never delivered) and loose files from before
    /// shares had their own folders.
    static func pruneInbox(_ inbox: URL? = Shared.inbox, now: Date = Date()) {
        guard let inbox, let names = try? FileManager.default.contentsOfDirectory(atPath: inbox.path) else { return }
        for name in names {
            let item = inbox.appendingPathComponent(name)
            let made = (try? FileManager.default.attributesOfItem(atPath: item.path)[.modificationDate] as? Date) ?? .distantPast
            if UUID(uuidString: name) == nil || now.timeIntervalSince(made) > 24 * 60 * 60 {
                try? FileManager.default.removeItem(at: item)
            }
        }
    }
}

/// Home's readings as the phone app last had them (remote/app/hub.js posts them to the app; /app/widgets).
struct Readings: Codable, Equatable {
    struct Battery: Codable, Equatable { var level: Int; var charging: Bool }
    var at: Date
    var needs: Int?               // agents that need your yes; nil when the computer didn't say
    var working: Int?
    var first: String = ""        // the first one's name
    var assistant: String = ""    // the Assistant's state, in the phone app's words
    var battery: Battery?
    var storageFree: Double?      // bytes
    var memoryPercent: Int?

    static let key = "readings"
    /// Readings change only while the app is open on Home: past this they are shown as old, not as now.
    static let staleAfter: TimeInterval = 15 * 60
    func isStale(at now: Date) -> Bool { now.timeIntervalSince(at) > Readings.staleAfter }
    static func clear() { Shared.defaults.removeObject(forKey: key) }

    static func load() -> Readings? {
        guard let data = Shared.defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Readings.self, from: data)
    }
    func save() {
        if let data = try? JSONEncoder().encode(self) { Shared.defaults.set(data, forKey: Readings.key) }
    }
}
