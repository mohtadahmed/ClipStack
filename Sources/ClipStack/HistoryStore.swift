import AppKit
import CryptoKit

struct ClipItem: Identifiable, Codable, Equatable {
    enum Kind: String, Codable { case text, image }

    var id = UUID()
    var kind: Kind
    var text: String?
    var imageFile: String?
    var date: Date
    var pinned = false
    var sourceApp: String?

    var searchText: String { (text ?? "image") + " " + (sourceApp ?? "") }

    var menuTitle: String {
        switch kind {
        case .image: return "🖼 Image" + (sourceApp.map { " from \($0)" } ?? "")
        case .text:
            let oneLine = (text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ⏎ ")
            return oneLine.count > 50 ? String(oneLine.prefix(50)) + "…" : oneLine
        }
    }
}

/// Keeps the history in memory and persists it to
/// ~/Library/Application Support/ClipStack (history.json + images/).
@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var items: [ClipItem] = []

    var maxItems: Int {
        didSet {
            UserDefaults.standard.set(maxItems, forKey: Self.maxItemsKey)
            trim()
            save()
        }
    }

    let folder: URL
    private var imagesFolder: URL { folder.appendingPathComponent("images", isDirectory: true) }
    private var historyFile: URL { folder.appendingPathComponent("history.json") }
    private let thumbnails = NSCache<NSString, NSImage>()
    private static let maxItemsKey = "maxItems"

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = support.appendingPathComponent("ClipStack", isDirectory: true)
        let stored = UserDefaults.standard.integer(forKey: Self.maxItemsKey)
        maxItems = stored > 0 ? stored : 200
        try? FileManager.default.createDirectory(at: imagesFolder, withIntermediateDirectories: true)
        load()
    }

    // MARK: Adding

    func addText(_ text: String, from app: String?) {
        if let i = items.firstIndex(where: { $0.kind == .text && $0.text == text }) {
            moveToTop(at: i, app: app)
        } else {
            items.insert(ClipItem(kind: .text, text: text, date: Date(), sourceApp: app), at: 0)
        }
        trim()
        save()
    }

    func addImage(png: Data, from app: String?) {
        let name = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined() + ".png"
        if let i = items.firstIndex(where: { $0.imageFile == name }) {
            moveToTop(at: i, app: app)
        } else {
            do {
                try png.write(to: imagesFolder.appendingPathComponent(name), options: .atomic)
            } catch {
                NSLog("ClipStack: failed to save image: \(error)")
                return
            }
            items.insert(ClipItem(kind: .image, imageFile: name, date: Date(), sourceApp: app), at: 0)
        }
        trim()
        save()
    }

    /// Moves an existing item to the top (used after it is pasted again).
    func bump(_ item: ClipItem) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        moveToTop(at: i, app: nil)
        save()
    }

    private func moveToTop(at index: Int, app: String?) {
        var item = items.remove(at: index)
        item.date = Date()
        if let app { item.sourceApp = app }
        items.insert(item, at: 0)
    }

    // MARK: Editing

    func togglePin(_ item: ClipItem) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i].pinned.toggle()
        save()
    }

    func delete(_ item: ClipItem) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        removeFiles(of: items.remove(at: i))
        save()
    }

    func clearUnpinned() {
        items.filter { !$0.pinned }.forEach(removeFiles(of:))
        items.removeAll { !$0.pinned }
        save()
    }

    private func trim() {
        var unpinnedCount = 0
        items = items.filter { item in
            if item.pinned { return true }
            unpinnedCount += 1
            if unpinnedCount <= maxItems { return true }
            removeFiles(of: item)
            return false
        }
    }

    // MARK: Images

    func imageURL(for item: ClipItem) -> URL? {
        item.imageFile.map { imagesFolder.appendingPathComponent($0) }
    }

    func image(for item: ClipItem) -> NSImage? {
        guard let file = item.imageFile else { return nil }
        if let cached = thumbnails.object(forKey: file as NSString) { return cached }
        guard let url = imageURL(for: item), let image = NSImage(contentsOf: url) else { return nil }
        thumbnails.setObject(image, forKey: file as NSString)
        return image
    }

    private func removeFiles(of item: ClipItem) {
        guard let url = imageURL(for: item) else { return }
        try? FileManager.default.removeItem(at: url)
        if let file = item.imageFile { thumbnails.removeObject(forKey: file as NSString) }
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: historyFile) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        items = (try? decoder.decode([ClipItem].self, from: data)) ?? []
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            let data = try encoder.encode(items)
            try data.write(to: historyFile, options: [.atomic])
            // History may contain sensitive text: keep it readable by this user only.
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: historyFile.path)
        } catch {
            NSLog("ClipStack: failed to save history: \(error)")
        }
    }
}
