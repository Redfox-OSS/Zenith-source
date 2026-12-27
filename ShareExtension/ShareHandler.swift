import AppKit
import UniformTypeIdentifiers

/// "Zenith" in the Share menu: passes the files to the app, which puts the code up in the island. macOS wants a view here, so there is an empty one that goes as soon as the files are handed over.
///
/// The files go over a named pasteboard and the link only says "look there", so a web page that opens the same link
/// can't choose what gets sent.
@objc(ShareHandler)
final class ShareHandler: NSViewController {
    override func loadView() { view = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1)) }

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let given = extensionContext else { return }
        // Handed to one task and used nowhere else.
        nonisolated(unsafe) let context = given
        nonisolated(unsafe) let providers = context.inputItems.compactMap { $0 as? NSExtensionItem }.flatMap { $0.attachments ?? [] }
            .filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        Task { @MainActor in
            var files: [URL] = []
            for p in providers { if let u = await Self.file(p) { files.append(u) } }
            // The app this extension came in, not whichever copy macOS would pick.
            let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            guard !files.isEmpty, let link = URL(string: "zenith://send") else {
                return context.cancelRequest(withError: CocoaError(.fileReadUnknown))
            }
            let pb = NSPasteboard(name: NSPasteboard.Name("dev.debz.zenith.share"))
            pb.clearContents()
            pb.writeObjects(files.map { $0 as NSURL })
            let how = NSWorkspace.OpenConfiguration()
            how.activates = false
            do {
                _ = try await NSWorkspace.shared.open([link], withApplicationAt: app, configuration: how)
                context.completeRequest(returningItems: nil)
            } catch { context.cancelRequest(withError: error) }
        }
    }

    @MainActor
    private static func file(_ p: NSItemProvider) async -> URL? {
        await withCheckedContinuation { c in
            p.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { item, _ in
                c.resume(returning: (item as? URL) ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) })
            }
        }
    }
}
