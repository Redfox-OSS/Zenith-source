import AppKit
import IslandCore
import Observation
import QuickLookThumbnailing
import UniformTypeIdentifiers
import os

/// The file tray's contents, shared by every island and Settings (PLAN.md §3.3).
///
/// Files are kept as bookmarks in `~/Library/Application Support/Zenith/tray.json`, never copied.
/// Nothing runs in the background: bookmarks are re-resolved when the tray is shown, so a file
/// that was moved is followed and one that was deleted quietly leaves the tray.
@MainActor
@Observable
public final class FileShelf {
    public static let shared = FileShelf()

    public private(set) var files: [ShelfFile] = []
    /// Sends files to a phone; set while phone sharing is on.
    public var sendToPhone: (([URL]) -> Void)?
    /// Thumbnails, made once per file on demand (QuickLook for images/PDFs, else the Finder icon).
    @ObservationIgnored private var thumbnails: [UUID: NSImage] = [:]
    @ObservationIgnored private let storeURL: URL?
    @ObservationIgnored private let log = Logger(subsystem: "dev.debz.zenith", category: "tray")

    public init(storeURL: URL? = FileShelf.defaultStoreURL) {
        self.storeURL = storeURL
        load()
    }

    public nonisolated static var defaultStoreURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Zenith", isDirectory: true).appendingPathComponent("tray.json")
    }

    public var isEmpty: Bool { files.isEmpty }

    public var summary: String {
        let folders = files.filter { $0.url.hasDirectoryPath || Self.isDirectory($0.url) }.count
        return ShelfRules.summary(files: files.count - folders, folders: folders)
    }

    // MARK: - Editing

    public func add(_ urls: [URL]) {
        let before = files.count
        files = ShelfRules.adding(urls, to: files, bookmark: { try? $0.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) })
        log.info("tray: added \(urls.count) (now \(self.files.count), was \(before))")
        save()
    }

    public func remove(_ id: UUID) {
        files.removeAll { $0.id == id }
        thumbnails[id] = nil
        save()
    }

    /// Empties the tray and returns what was in it, so the caller can offer Undo.
    @discardableResult
    public func removeAll() -> [ShelfFile] {
        let old = files
        files.removeAll()
        thumbnails.removeAll()
        save()
        return old
    }

    /// Undo for Clear / Remove: puts files back in their previous order.
    public func restore(_ old: [ShelfFile]) {
        let ids = Set(files.map(\.id))
        files = Array((files + old.filter { !ids.contains($0.id) }).prefix(ShelfRules.capacity))
        save()
    }

    /// Follow moved files and drop deleted ones. Cheap (a stat per file); called when the tray shows.
    public func refresh() {
        var changed = false
        let resolved: [ShelfFile] = files.compactMap { file in
            var f = file
            if let data = file.bookmark {
                var stale = false
                if let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) {
                    if url != f.url { f.url = url; changed = true }
                    if stale { f.bookmark = try? url.bookmarkData(); changed = true }
                }
            }
            guard FileManager.default.fileExists(atPath: f.url.path) else { changed = true; thumbnails[f.id] = nil; return nil }
            return f
        }
        if changed { files = resolved; save() }
    }

    // MARK: - Actions

    public func open(_ file: ShelfFile) { NSWorkspace.shared.open(file.url) }

    public func reveal(_ files: [ShelfFile]) {
        NSWorkspace.shared.activateFileViewerSelecting(files.map(\.url))
    }

    public func copy(_ files: [ShelfFile]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(files.map { $0.url as NSURL })
    }

    /// The kind Finder shows ("PDF document", "Folder") for VoiceOver.
    public func kind(of file: ShelfFile) -> String? {
        try? file.url.resourceValues(forKeys: [.localizedTypeDescriptionKey]).localizedTypeDescription
    }

    /// The system share menu (AirDrop, Messages, Mail…) anchored to `view`.
    public func share(_ files: [ShelfFile], from view: NSView) {
        let picker = NSSharingServicePicker(items: files.map(\.url))
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    /// Send with AirDrop. Returns false when AirDrop isn't available (off, or no Wi-Fi/Bluetooth).
    @discardableResult
    public func airDrop(_ files: [ShelfFile]) -> Bool {
        let items = files.map(\.url)
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: items) else { return false }
        // AirDrop's picker is its own window; let it come forward over whatever app is in front.
        NSApp.activate()
        service.perform(withItems: items)
        return true
    }

    // MARK: - Thumbnails

    public func cachedThumbnail(for file: ShelfFile) -> NSImage? { thumbnails[file.id] }

    /// Images get a real thumbnail; documents and folders the Finder icon (kind badge and all), which
    /// reads far better at 44pt on black than a blank page preview.
    public func thumbnail(for file: ShelfFile, size: CGFloat, scale: CGFloat) async -> NSImage {
        if let t = thumbnails[file.id] { return t }
        var image = NSWorkspace.shared.icon(forFile: file.url.path)
        if isImage(file) {
            let request = QLThumbnailGenerator.Request(fileAt: file.url, size: CGSize(width: size, height: size), scale: scale,
                                                       representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { image = rep.nsImage }
        }
        thumbnails[file.id] = image
        return image
    }

    public func isImage(_ file: ShelfFile) -> Bool {
        (try? file.url.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .image) ?? false
    }

    // MARK: - Persistence

    private func load() {
        guard let storeURL, let data = try? Data(contentsOf: storeURL),
              let saved = try? JSONDecoder().decode([ShelfFile].self, from: data) else { return }
        // Not checked here: tray files may sit in Desktop/Documents/Downloads, and touching them at
        // launch would make macOS ask for folder access before the user has opened the tray.
        files = saved
    }

    private func save() {
        guard let storeURL else { return }
        do {
            try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(files).write(to: storeURL, options: .atomic)
        } catch {
            log.error("tray: save failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }
}
