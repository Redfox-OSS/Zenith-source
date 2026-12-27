import AppKit
import IslandCore
import SwiftUI

/// Which page the open panel shows. Tabs switch instantly (PLAN.md §4.1: frequent action, no animation).
/// The open island's pages. Each live activity (the one that owns the island first) and the
/// calendar are flipped with a sideways swipe or the dots; the file tray sits apart, behind the
/// button beside the time (a swipe would scroll its tiles, so it can't be a swipe stop).
public enum PanelPage: Hashable, Sendable {
    case activity(String)
    case calendar
    case tray
}

public enum PanelPages {
    /// The swipeable pages: live activities in the arbiter's order (the idle filler isn't a page),
    /// then the calendar. The tray isn't among them.
    public static func list(_ result: ArbiterResult) -> [PanelPage] {
        let live = ([result.livePrimary].compactMap { $0 } + result.bubbles + result.waiting).filter { $0.priority != .idle }
        return live.map { PanelPage.activity($0.id) } + [.calendar]
    }

    /// Where the island opens: on what owns it, else the calendar.
    public static func first(_ result: ArbiterResult) -> PanelPage {
        result.livePrimary.map { .activity($0.id) } ?? .calendar
    }

    /// The page beside `page` (nil at either end: the swipe rubber-bands instead of wrapping).
    public static func neighbour(of page: PanelPage, forward: Bool, in pages: [PanelPage]) -> PanelPage? {
        guard let i = pages.firstIndex(of: page) else { return pages.first }
        let j = forward ? i + 1 : i - 1
        return pages.indices.contains(j) ? pages[j] : nil
    }

    /// The activity a page shows, if it's still live.
    public static func activity(for page: PanelPage, in result: ArbiterResult) -> Activity? {
        guard case .activity(let id) = page else { return nil }
        return ([result.primary].compactMap { $0 } + result.bubbles + result.waiting).first { $0.id == id }
    }
}

/// Drag state for the tray, set by the island while a file drag is near the notch.
public enum TrayDrop: Equatable, Sendable {
    case none
    /// A file drag is near: show the drop zone.
    case approaching
    /// The pointer is over the panel: the drop will land.
    case targeted
}

enum TrayMetrics {
    static let tile: CGFloat = 64
    static let tileHeight: CGFloat = 70
    static let thumb: CGFloat = 44
    /// The tray page's height below the camera band: 8 top + 70 tiles + 4 + 28 footer + 16 bottom.
    static let height: CGFloat = 126
    static let ghostID = "tray.ghost"
}

/// The Tray page: files dropped on the notch, ready to drag out to any app (PLAN.md §3.3).
struct TrayView: View {
    let shelf: FileShelf
    let drop: TrayDrop

    var body: some View {
        Group {
            if shelf.isEmpty {
                DropZone(drop: drop)
            } else {
                // The row stays put during a drag: a ghost slot opens at its end and becomes the new
                // tile on release, so the landing happens exactly where the user is looking.
                VStack(spacing: IslandTokens.Space.xs) {
                    TileRow(shelf: shelf, drop: drop)
                    TrayFooter(shelf: shelf, drop: drop)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { shelf.refresh() }
    }
}

/// The empty tray. At rest a quiet card; the dashes appear only while a file drag is near, so their
/// arrival is the "wake" signal, and they turn solid as the file comes over the panel.
struct DropZone: View {
    let drop: TrayDrop
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var targeted: Bool { drop == .targeted }

    var body: some View {
        VStack(spacing: IslandTokens.Space.s) {
            Image(systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                .font(IslandTokens.Glyph.card)
                .foregroundStyle(targeted ? IslandTokens.Color.primary : IslandTokens.Color.secondary)
                .symbolEffect(.bounce.down, options: .nonRepeating, value: reduceMotion ? false : targeted)
                .contentTransition(.symbolEffect(.replace))
            VStack(spacing: 2) {
                Text(title)
                    .font(IslandTokens.Font.body.weight(.semibold))
                    .foregroundStyle(targeted ? IslandTokens.Color.primary : IslandTokens.Color.secondary)
                if drop == .none {
                    Text("Drop files here to keep them for later")
                        .font(IslandTokens.Font.caption)
                        .foregroundStyle(IslandTokens.Color.tertiaryText)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: IslandTokens.Radius.zone, style: .continuous)
                .fill(drop == .none ? IslandTokens.Color.card : Color.white.opacity(targeted ? 0.10 : 0.05))
        )
        .overlay {
            if drop != .none {
                RoundedRectangle(cornerRadius: IslandTokens.Radius.zone, style: .continuous)
                    .strokeBorder(Color.white.opacity(targeted ? 0.7 : 0.4),
                                  style: StrokeStyle(lineWidth: 1.5, dash: targeted ? [] : [6, 4]))
            }
        }
        .scaleEffect(targeted || reduceMotion ? 1.0 : 0.985)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.25, dampingFraction: 0.8), value: drop)
        .accessibilityElement(children: .combine)
        .onChange(of: drop) { _, new in
            if new == .targeted { announce("Release to add to the tray") }
        }
    }

    private var title: String {
        switch drop {
        case .targeted: return "Release to keep"
        case .approaching: return "Drop here to keep for later"
        case .none: return "The tray is empty"
        }
    }
}

/// The slot a file will land in, at the end of the row while a drag is near.
struct GhostTile: View {
    let targeted: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: IslandTokens.Radius.tile, style: .continuous)
            .fill(Color.white.opacity(targeted ? 0.10 : 0.04))
            .overlay(
                RoundedRectangle(cornerRadius: IslandTokens.Radius.tile, style: .continuous)
                    .strokeBorder(Color.white.opacity(targeted ? 0.7 : 0.4),
                                  style: StrokeStyle(lineWidth: 1.5, dash: targeted ? [] : [4, 3]))
            )
            .overlay(
                Image(systemName: "plus")
                    .font(IslandTokens.Glyph.peek)
                    .foregroundStyle(targeted ? IslandTokens.Color.primary : IslandTokens.Color.secondary)
            )
            .frame(width: TrayMetrics.tile, height: TrayMetrics.tileHeight)
            .accessibilityLabel(targeted ? "Release to add to the tray" : "Drop to add to the tray")
    }
}

struct TileRow: View {
    let shelf: FileShelf
    let drop: TrayDrop
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Five tiles fill the row; past that it scrolls, with faded edges so the overflow is visible.
    private var overflows: Bool { shelf.files.count + (drop == .none ? 0 : 1) > 5 }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: IslandTokens.Space.xs) {
                    ForEach(shelf.files) { file in
                        FileTile(file: file, shelf: shelf)
                            .transition(reduceMotion ? .opacity
                                        : .asymmetric(insertion: .scale(scale: 0.85).combined(with: .opacity), removal: .opacity))
                    }
                    if drop != .none {
                        GhostTile(targeted: drop == .targeted)
                            .id(TrayMetrics.ghostID)
                            .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.78), value: shelf.files.map(\.id))
                .animation(.easeOut(duration: 0.15), value: drop)
            }
            .onChange(of: drop) { _, new in
                if new != .none { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(TrayMetrics.ghostID, anchor: .trailing) } }
            }
            .onAppear { if drop != .none { proxy.scrollTo(TrayMetrics.ghostID, anchor: .trailing) } }
        }
        .mask {
            if overflows {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.04),
                                       .init(color: .black, location: 0.96), .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            } else {
                Rectangle()
            }
        }
        .frame(height: TrayMetrics.tileHeight)
    }
}

struct FileTile: View {
    let file: ShelfFile
    let shelf: FileShelf
    @State private var image: NSImage?
    @State private var isImage = false
    @State private var hovering = false
    @FocusState private var focused: Bool
    @Environment(\.displayScale) private var scale

    var body: some View {
        Button { shelf.open(file) } label: {
            VStack(spacing: 4) {
                ZStack {
                    if let image, isImage {
                        // Photos: rounded, with a hairline so a white image doesn't bleed into the panel.
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
                    } else if let image {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                    } else {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(IslandTokens.Color.card)
                    }
                }
                .frame(width: TrayMetrics.thumb, height: TrayMetrics.thumb)
                Text(file.name)
                    .font(IslandTokens.Font.tileLabel)
                    .foregroundStyle(hovering || focused ? IslandTokens.Color.primary : IslandTokens.Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: TrayMetrics.tile - 6)
            }
            .frame(width: TrayMetrics.tile, height: TrayMetrics.tileHeight)
            .background(
                RoundedRectangle(cornerRadius: IslandTokens.Radius.tile, style: .continuous)
                    .fill(Color.white.opacity(hovering ? 0.08 : 0))
            )
            .overlay(
                RoundedRectangle(cornerRadius: IslandTokens.Radius.tile, style: .continuous)
                    .strokeBorder(Color.white.opacity(focused ? 0.6 : 0), lineWidth: 1.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: IslandTokens.Radius.tile, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .focused($focused)
        .overlay(alignment: .topTrailing) {
            if hovering {
                RemoveButton(help: "Remove from the tray") { shelf.remove(file.id) }
                    .accessibilityHidden(true) // the tile's own actions cover it
                .offset(x: 8, y: -8)
                .transition(.opacity)
            }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .onDrag {
            NSItemProvider(contentsOf: file.url) ?? NSItemProvider()
        } preview: {
            Image(nsImage: image ?? NSWorkspace.shared.icon(forFile: file.url.path))
                .resizable()
                .frame(width: TrayMetrics.thumb, height: TrayMetrics.thumb)
        }
        .contextMenu {
            Button("Open") { shelf.open(file) }
            Button("Show in Finder") { shelf.reveal([file]) }
            Button("Copy") { shelf.copy([file]) }
            Button("AirDrop…") { shelf.airDrop([file]) }
            if let send = shelf.sendToPhone { Button("Send to Android Phone…") { send([file.url]) } }
            Divider()
            Button("Remove from Tray", role: .destructive) { shelf.remove(file.id) }
        }
        .help(file.url.path)
        .task(id: file.id) {
            isImage = shelf.isImage(file)
            image = await shelf.thumbnail(for: file, size: TrayMetrics.thumb, scale: scale)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([file.name, shelf.kind(of: file)].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Opens the file. Drag to move it into another app.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { shelf.open(file) }
        .accessibilityAction(named: "Show in Finder") { shelf.reveal([file]) }
        .accessibilityAction(named: "Copy") { shelf.copy([file]) }
        .accessibilityAction(named: "AirDrop") { shelf.airDrop([file]) }
        .accessibilityAction(named: "Remove from tray") { shelf.remove(file.id) }
    }
}

struct TrayFooter: View {
    let shelf: FileShelf
    let drop: TrayDrop
    /// A short confirmation ("Copied", "Cleared · Undo") that replaces the summary for a moment.
    @State private var note: Note?
    @State private var noteTask: Task<Void, Never>?

    struct Note: Equatable {
        var text: String
        var undo: [ShelfFile]? = nil
        var isError = false
    }

    private func show(_ n: Note, for duration: Duration = .milliseconds(1400)) {
        noteTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { note = n }
        noteTask = Task { @MainActor in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { note = nil }
        }
        announce(n.undo == nil ? n.text : "\(n.text). Undo is available.")
    }

    var body: some View {
        HStack(spacing: IslandTokens.Space.xs) {
            Group {
                if drop == .targeted {
                    Text("Release to add").foregroundStyle(IslandTokens.Color.primary)
                } else if let note {
                    HStack(spacing: 6) {
                        Text(note.text)
                            .foregroundStyle(note.isError ? IslandTokens.Color.secondary : IslandTokens.Color.primary)
                        if let undo = note.undo {
                            Button("Undo") {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) { shelf.restore(undo) }
                                noteTask?.cancel()
                                withAnimation(.easeOut(duration: 0.15)) { self.note = nil }
                            }
                            .buttonStyle(.plain)
                            .font(IslandTokens.Font.caption.weight(.semibold))
                            .foregroundStyle(IslandTokens.Color.primary)
                            .underline()
                        }
                    }
                } else {
                    Text(shelf.summary).foregroundStyle(IslandTokens.Color.tertiaryText)
                }
            }
            .font(IslandTokens.Font.caption.monospacedDigit())
            .contentTransition(.opacity)
            Spacer(minLength: IslandTokens.Space.s)
            ShareButton(shelf: shelf)
            FooterButton(symbol: "doc.on.doc", label: "Copy all") {
                shelf.copy(shelf.files)
                show(Note(text: "Copied"))
            }
            FooterButton(symbol: "folder", label: "Show all in Finder") { shelf.reveal(shelf.files) }
            FooterButton(symbol: "trash", label: "Clear the tray") {
                let old = withAnimation(.easeOut(duration: 0.15)) { shelf.removeAll() }
                show(Note(text: "Cleared", undo: old), for: .seconds(4))
            }
            .padding(.leading, 6) // the destructive action stands apart
        }
        .frame(height: IslandTokens.hitTarget)
    }
}

/// Share all (AirDrop, Messages, Mail…) through the system picker, anchored to the button.
struct ShareButton: View {
    let shelf: FileShelf
    @State private var anchor = AnchorBox()

    var body: some View {
        FooterButton(symbol: "square.and.arrow.up", label: "Share all") {
            if let view = anchor.view { shelf.share(shelf.files, from: view) }
        }
        .background(AnchorView(box: anchor))
    }
}

@MainActor
final class AnchorBox { weak var view: NSView? }

/// Exposes the NSView behind a SwiftUI control so AppKit menus can be anchored to it.
struct AnchorView: NSViewRepresentable {
    let box: AnchorBox
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        box.view = v
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) { box.view = nsView }
}

struct FooterButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(IslandTokens.Glyph.small)
                .frame(width: IslandTokens.hitTarget, height: IslandTokens.hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
        .foregroundStyle(IslandTokens.Color.secondary)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Home / Tray switch in the camera band's right ear. Only shown once the tray has something in it.
/// The tray tab carries the count, so it's glanceable from Home.
/// One button in the camera band that switches between Home and the file tray: the tray (with
/// its count) while on Home, a house while on the tray. Two tabs don't fit beside the camera.
struct PageToggle: View {
    let page: PanelPage
    let count: Int
    /// Where the house goes back to (the page the island opened on).
    let home: PanelPage
    let onSelect: (PanelPage) -> Void
    @State private var hovering = false

    var body: some View {
        let toTray = page != .tray
        Button { onSelect(toTray ? .tray : home) } label: {
            HStack(spacing: 3) {
                Image(systemName: toTray ? (count > 0 ? "tray.full.fill" : "tray.fill") : "house.fill")
                    .contentTransition(.symbolEffect(.replace))
                if toTray, count > 0 {
                    Text("\(count)").font(IslandTokens.Font.grid)
                }
            }
            .font(IslandTokens.Glyph.small)
            .foregroundStyle(hovering ? IslandTokens.Color.primary : IslandTokens.Color.secondary)
            .padding(.horizontal, 5)
            .frame(minWidth: IslandTokens.hitTarget, minHeight: IslandTokens.hitTarget - 4)
            .background(Capsule().fill(Color.white.opacity(hovering ? 0.14 : 0.08)))
            .contentShape(Capsule())
            .fixedSize()
        }
        .buttonStyle(PressScaleStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .help(toTray ? "File tray" : "Home")
        .accessibilityLabel(toTray ? (count > 0 ? "File tray, \(count) items" : "File tray") : "Back to Home")
    }
}

@MainActor
func announce(_ text: String) {
    NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                         userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
}
