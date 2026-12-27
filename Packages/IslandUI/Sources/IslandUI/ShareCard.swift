import AppKit
import IslandCore
import SwiftUI

/// A file on its way to or from a phone (ADR 0019). One grid of squares does all the work: it is the QR code
/// to scan, and its squares turn into the file's picture as it sends.
struct ShareCard: View {
    let share: ShareState
    let onAction: (ShareAction) -> Void

    /// Below the camera band: 8 top, the grid, 14 bottom.
    static let height: CGFloat = 8 + PixelGrid.size(side: 45) + 14
    static let offerHeight: CGFloat = 8 + 48 + 14 + 34 + 16

    static let chooseHeight: CGFloat = 8 + 18 + 10 + TargetTile.height + 12 + 28 + 16

    var body: some View {
        switch share.phase {
        case .offer: offer
        case .choose: choose
        default: transfer
        }
    }

    /// Phones that announce their name, one click each, for as long as it takes them to turn up. The code is a
    /// button here and never takes over by itself.
    private var choose: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: IslandTokens.Space.s) {
                Text("Send to").font(IslandTokens.Font.peekTitle)
                Spacer(minLength: IslandTokens.Space.s)
                Text("\(share.title), \(share.size)").font(IslandTokens.Font.body).foregroundStyle(IslandTokens.Color.secondary).lineLimit(1).truncationMode(.middle)
            }
            .frame(height: 18)
            .padding(.bottom, 10)
            Group {
                if share.targets.isEmpty { nobody } else { found }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: TargetTile.height)
            .padding(.bottom, 12)
            HStack(spacing: IslandTokens.Space.s) {
                CardActionButton(title: "QR code", symbol: "qrcode") { onAction(.showCode) }
                CardActionButton(title: "Refresh", symbol: "arrow.clockwise") { onAction(.refresh) }
                Spacer(minLength: 0)
                CardActionButton(title: "Cancel") { onAction(.cancel) }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .onChange(of: share.targets) { old, new in if new.count > old.count, let t = new.first(where: { !old.contains($0) }) { announce("Found \(t.name)") } }
    }

    private var nobody: some View {
        HStack(spacing: 14) {
            SearchTile(searching: share.searching)
            VStack(alignment: .leading, spacing: 3) {
                Text(share.searching ? "Looking for phones" : "No phones found").font(IslandTokens.Font.body.weight(.semibold))
                Text(share.searching ? "Open Quick Share on your phone and make it visible to everyone." : "Some phones hide their name. Those can scan the QR code.")
                    .font(IslandTokens.Font.body)
                    .foregroundStyle(IslandTokens.Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .contentTransition(.opacity)
        }
        .accessibilityElement(children: .combine)
    }

    private var found: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: IslandTokens.Space.s) {
                ForEach(share.targets) { t in TargetTile(target: t) { onAction(.send(to: t.id)) }.transition(.scale(scale: 0.85).combined(with: .opacity)) }
                if share.searching { SearchTile(searching: true).frame(width: TargetTile.width).transition(.opacity).accessibilityLabel("Still looking") }
            }
            .padding(.leading, (48 - TargetTile.width) / 2) // the first tile's square lines up with the text
            .animation(.spring(response: 0.3, dampingFraction: 0.78), value: share.targets)
            .animation(.easeOut(duration: 0.2), value: share.searching)
        }
        .scrollClipDisabled()
    }

    private var transfer: some View {
        HStack(alignment: .top, spacing: 20) {
            PixelGrid(share: share)
                .frame(width: PixelGrid.size(side: share.grid.side), height: PixelGrid.size(side: share.grid.side))
                .modifier(DragOut(file: share.phase == .received ? share.files.first : nil))
                .accessibilityElement()
                .accessibilityLabel(share.phase == .scan ? "QR code. Point the phone's camera at this screen." : share.title)
            VStack(alignment: .leading, spacing: 3) {
                Text(headline)
                    .font(IslandTokens.Font.peekTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(3)
                if let detail {
                    Text(detail)
                        .font(IslandTokens.Font.body)
                        .foregroundStyle(IslandTokens.Color.secondary)
                        .lineLimit(4)
                        .truncationMode(.middle)
                }
                if share.phase == .waiting {
                    // The PIN comes with the phone's first answer.
                    big(caption: share.pin.isEmpty ? "Connecting" : "PIN on both", share.pin.isEmpty ? "····" : share.pin).padding(.top, 14)
                }
                if share.phase == .sending || share.phase == .receiving {
                    big(caption: nil, "\(Int(share.progress * 100))%").padding(.top, 14)
                    Text(share.timeLeft ?? "Starting")
                        .font(IslandTokens.Font.body.monospacedDigit())
                        .foregroundStyle(IslandTokens.Color.secondary)
                }
                Spacer(minLength: 0)
                if share.phase == .scan {
                    Text("\(share.title)\n\(share.size)")
                        .font(IslandTokens.Font.body)
                        .foregroundStyle(IslandTokens.Color.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .padding(.bottom, IslandTokens.Space.s)
                    // A phone that turned up while the code was open.
                    if let first = share.targets.first {
                        CardActionButton(title: share.targets.count == 1 ? "Send to \(first.name)" : "\(share.targets.count) phones nearby", prominent: true) {
                            onAction(share.targets.count == 1 ? .send(to: first.id) : .showTargets)
                        }
                        .padding(.bottom, IslandTokens.Space.xs)
                    }
                }
                HStack(spacing: IslandTokens.Space.s) { buttons }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
    }

    private func big(caption: String?, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let caption { Text(caption).font(IslandTokens.Font.caption).foregroundStyle(IslandTokens.Color.secondary) }
            Text(value).font(.system(size: 38, weight: .semibold, design: .rounded).monospacedDigit()).contentTransition(.numericText())
        }
        .accessibilityElement(children: .combine)
    }

    private var phone: String { share.device ?? "your phone" }
    private var headline: String {
        switch share.phase {
        case .choose: ""
        case .scan: "Scan with your phone’s camera, then tap the link"
        case .waiting: phone
        case .sending: "Sending to \(phone)"
        case .sent: "\(phone) has it"
        case .receiving: "Receiving from \(phone)"
        case .received: share.headline ?? share.title
        case .failed: share.headline ?? "Something went wrong"
        case .offer: ""
        }
    }
    private var detail: String? {
        switch share.phase {
        case .waiting: "Accept on the phone if it asks"
        case .sending, .receiving, .sent: share.title
        case .received, .failed: share.detail
        case .choose, .scan, .offer: nil
        }
    }

    @ViewBuilder private var buttons: some View {
        switch share.phase {
        case .choose: EmptyView()
        case .scan:
            CardActionButton(title: "Phones", symbol: "chevron.left") { onAction(.showTargets) }
            CardActionButton(title: "Cancel") { onAction(.cancel) }
        case .waiting: CardActionButton(title: "Cancel") { onAction(.cancel) }
        case .sending, .receiving: CardActionButton(title: "Stop") { onAction(.cancel) }
        case .sent: CardActionButton(title: "Close") { onAction(.close) }
        case .received:
            if share.files.isEmpty { CardActionButton(title: "Close") { onAction(.close) } } else { CardActionButton(title: "Show in Finder") { onAction(.reveal) } }
        case .failed:
            CardActionButton(title: "Close") { onAction(.close) }
            if share.needsNetworkAccess { CardActionButton(title: "Open Settings", prominent: true) { onAction(.openNetworkSettings) } }
            else if share.canRetry { CardActionButton(title: "Send again", prominent: true) { onAction(.again) } }
        case .offer: EmptyView()
        }
    }

    /// A phone wants to send: who, what and the PIN. There is no picture to show before accepting.
    private var offer: some View {
        VStack(spacing: 14) {
            HStack(spacing: IslandTokens.Space.m) {
                Image(systemName: "smartphone")
                    .font(.system(size: 24, weight: .medium))
                    .frame(width: 48, height: 48)
                    .background(IslandTokens.Color.card, in: RoundedRectangle(cornerRadius: IslandTokens.Radius.tile, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(share.device ?? "A phone") wants to send").font(IslandTokens.Font.peekTitle).lineLimit(1)
                    Text("\(share.title), \(share.size)").font(IslandTokens.Font.body).foregroundStyle(IslandTokens.Color.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: IslandTokens.Space.s)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("PIN on both").font(IslandTokens.Font.caption).foregroundStyle(IslandTokens.Color.secondary)
                    Text(share.pin).font(IslandTokens.Font.hero)
                }
                .fixedSize()
                .accessibilityElement(children: .combine)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: IslandTokens.Space.s) {
                CardActionButton(title: "Decline", fills: true) { onAction(.decline) }
                CardActionButton(title: "Accept", prominent: true, fills: true) { onAction(.accept) }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Waves going out from a phone while the search runs; still once it's over.
private struct SearchTile: View {
    let searching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PhoneWaves(moving: searching && !reduceMotion)
            .opacity(searching ? 1 : 0.6)
            .frame(width: 48, height: 48)
            .overlay {
                RoundedRectangle(cornerRadius: IslandTokens.Radius.tile, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
    }
}

/// Five shapes whose opacity Core Animation loops in the render server, so the app does nothing while it moves. (The
/// same picture as an SF Symbol effect took 19% CPU: measured, macOS 27.)
private struct PhoneWaves: NSViewRepresentable {
    let moving: Bool
    func makeNSView(context: Context) -> WavesView { WavesView() }
    func updateNSView(_ v: WavesView, context: Context) { v.setMoving(moving) }

    final class WavesView: NSView {
        private var waves: [(layer: CAShapeLayer, ring: Int)] = []
        private var moving = false

        init() {
            super.init(frame: NSRect(x: 0, y: 0, width: 48, height: 48))
            wantsLayer = true
            func shape(_ p: CGPath) -> CAShapeLayer {
                let l = CAShapeLayer()
                l.frame = bounds; l.path = p; l.fillColor = nil; l.strokeColor = .white; l.lineWidth = 2; l.lineCap = .round
                layer?.addSublayer(l)
                return l
            }
            _ = shape(CGPath(roundedRect: CGRect(x: 18, y: 14, width: 12, height: 20), cornerWidth: 3, cornerHeight: 3, transform: nil))
            for ring in 0..<2 {
                for side in [CGFloat(0), .pi] {
                    let p = CGMutablePath(), r = 10.5 + CGFloat(ring) * 5
                    p.addArc(center: CGPoint(x: 24, y: 24), radius: r, startAngle: side - 0.52, endAngle: side + 0.52, clockwise: false)
                    let l = shape(p)
                    l.opacity = 0.35
                    waves.append((l, ring))
                }
            }
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        func setMoving(_ on: Bool) { guard on != moving else { return }; moving = on; apply() }
        // Core Animation drops animations from layers that leave the window.
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); apply() }

        private func apply() {
            for (l, ring) in waves {
                l.removeAnimation(forKey: "wave")
                guard moving, window != nil else { continue }
                let a = CAKeyframeAnimation(keyPath: "opacity")
                a.values = ring == 0 ? [0.25, 1, 0.5, 0.25, 0.25] : [0.25, 0.25, 1, 0.5, 0.25]
                a.keyTimes = [0, 0.2, 0.45, 0.7, 1]
                a.duration = 1.4
                a.repeatCount = .infinity
                l.add(a, forKey: "wave")
            }
        }
    }
}

/// A phone to send to, drawn like a file in the tray: a tile with its name under it.
private struct TargetTile: View {
    static let width: CGFloat = 92, height: CGFloat = 86
    let target: ShareState.Target
    let action: () -> Void
    @State private var hovering = false

    private var symbol: String { switch target.kind { case .phone: "smartphone"; case .tablet: "ipad.landscape"; case .computer: "laptopcomputer" } }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .medium))
                    .frame(width: 48, height: 48)
                    .background(Color.white.opacity(hovering ? 0.24 : 0.11), in: RoundedRectangle(cornerRadius: IslandTokens.Radius.tile, style: .continuous))
                Text(target.name).font(IslandTokens.Font.tileLabel).lineLimit(2).multilineTextAlignment(.center)
            }
            .frame(width: Self.width, height: Self.height, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .accessibilityLabel("Send to \(target.name)")
    }
}

/// A received picture can be dragged straight out of the card.
private struct DragOut: ViewModifier {
    let file: URL?
    func body(content: Content) -> some View {
        if let file { content.onDrag { NSItemProvider(contentsOf: file) ?? NSItemProvider() } } else { content }
    }
}

/// While a file is dragged to the notch with phone sharing on: keep it, or send it.
struct ShareDropZones: View {
    let drop: TrayDrop
    let sends: Bool
    let keeps: Bool

    var body: some View {
        HStack(spacing: 10) {
            if keeps { zone("tray.and.arrow.down", "Keep for later", "Release to keep", hot: drop == .targeted && !sends) }
            zone("smartphone", "Send to a phone", "Release to send to a phone", hot: drop == .targeted && sends)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func zone(_ symbol: String, _ title: String, _ hotTitle: String, hot: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: IslandTokens.Radius.zone, style: .continuous)
        return VStack(spacing: IslandTokens.Space.s) {
            Image(systemName: symbol).font(IslandTokens.Glyph.card)
            Text(hot ? hotTitle : title).font(IslandTokens.Font.body.weight(.semibold))
        }
        .foregroundStyle(hot ? IslandTokens.Color.primary : IslandTokens.Color.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(hot ? 0.10 : 0.05), in: shape)
        .overlay { shape.strokeBorder(Color.white.opacity(hot ? 0.7 : 0.4), style: StrokeStyle(lineWidth: 1.5, dash: hot ? [] : [6, 4])) }
        .animation(.easeOut(duration: 0.12), value: hot)
        .accessibilityElement(children: .combine)
        .onChange(of: hot) { _, now in if now { announce(hotTitle) } }
    }
}

/// The grid as three layers: the code, the picture, and a mask of the squares that have turned. An update
/// makes one 45-pixel mask, so progress costs next to nothing.
struct PixelGrid: NSViewRepresentable {
    let share: ShareState
    /// Whole pixels per square at 2x, so every square of the code is the same size.
    static func size(side: Int) -> CGFloat { CGFloat(side) * 4.5 }

    func makeNSView(context: Context) -> GridView { GridView() }
    func updateNSView(_ v: GridView, context: Context) { v.show(share) }

    final class GridView: NSView {
        private let code = CALayer(), picture = CALayer(), turned = CALayer()
        private var shown: ShareState?

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.cornerRadius = IslandTokens.Radius.zone
            layer?.cornerCurve = .continuous
            layer?.masksToBounds = true
            for l in [code, picture, turned] {
                l.magnificationFilter = .nearest
                l.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
            }
            picture.contentsGravity = .resizeAspectFill
            picture.masksToBounds = true
            layer?.addSublayer(code)
            layer?.addSublayer(picture)
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            for l in [code, picture, turned] { l.frame = bounds }
        }

        func show(_ s: ShareState) {
            let old = shown
            shown = s
            let base: ShareArt.Base = switch s.phase {
            case .choose, .scan: .code
            case .waiting, .sending: .connected
            case .failed: .stopped
            case .offer, .receiving, .received, .sent: .blank
            }
            if old?.grid != s.grid || old?.phase != s.phase { code.contents = ShareArt.base(s.grid, base) }
            // An incoming file has no picture until it is here; plain squares stand in for it.
            let whole = s.phase == .received || s.phase == .sent
            if old?.picture != s.picture || old?.phase != s.phase {
                if whole, old?.phase == .receiving, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    let fade = CATransition()
                    fade.type = .fade
                    fade.duration = 0.35
                    picture.add(fade, forKey: "arrive")
                }
                let known = s.picture != nil && s.phase != .receiving
                picture.contents = known ? s.picture?.image : ShareArt.static_(s.grid)
                picture.magnificationFilter = known ? .linear : .nearest
            }
            if whole { picture.mask = nil } else {
                if picture.mask == nil { picture.mask = turned }
                if old?.progress != s.progress || old?.grid != s.grid || turned.contents == nil || old?.phase != s.phase { turned.contents = ShareArt.mask(s.grid, progress: s.progress) }
            }
        }
    }
}
