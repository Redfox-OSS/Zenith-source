import AppKit
import IslandCore
import SwiftUI

extension Color {
    init(_ tint: ActivityTint) { self.init(.sRGB, red: tint.red, green: tint.green, blue: tint.blue) }
}

// MARK: - Level HUD (volume, brightness, keyboard)

enum LevelHUDView {
    static func percent(_ v: Double) -> Int { Int((min(1, max(0, v)) * 100).rounded()) }
}

/// The level HUD: the island widens at notch height. Left ear: glyph and an
/// optional label (name or device); right ear: the bar and an optional value. Styled per HUD kind
/// (Settings › HUDs). Ear width is measured from the content (`HUDMetrics`), never squeezed.
struct LevelEarsView: View {
    let level: LevelState
    let style: HUDStyle
    /// Album-art colour while music plays (volume, Accent style).
    var tint: ActivityTint?
    /// Width of the camera housing between the ears (0 on a notchless pill).
    let cameraWidth: CGFloat

    var body: some View {
        let fill = HUDPalette.fill(style.color, kind: level.kind, tint: tint)
        HStack(spacing: 0) {
            HStack(spacing: HUDMetrics.glyphGap) {
                Image(systemName: level.symbol)
                    .font(IslandTokens.Glyph.hud)
                    .foregroundStyle(level.muted ? IslandTokens.Color.secondary : HUDPalette.glyph(style.color, fill: fill))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: HUDMetrics.glyphWidth, alignment: .leading)
                if let label = style.labelText(for: level) {
                    Text(label)
                        .font(HUDMetrics.labelFont)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, HUDMetrics.inset)

            Color.clear.frame(width: cameraWidth)

            HStack(spacing: HUDMetrics.valueGap) {
                HUDBar(level: level, style: style, fill: fill)
                    .frame(height: 5)
                if let text = style.valueText(for: level) {
                    Text(text)
                        .font(IslandTokens.Font.compact)
                        .foregroundStyle(level.muted ? IslandTokens.Color.tertiaryText : IslandTokens.Color.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: HUDMetrics.valueWidth(style: style, level: level), alignment: .trailing)
                }
            }
            .padding(.horizontal, HUDMetrics.inset)
            .frame(maxWidth: .infinity)
        }
        .animation(.linear(duration: 0.08), value: level.value)
        .animation(.easeOut(duration: 0.12), value: level.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level.deviceName.map { "\(level.title), \($0)" } ?? level.title)
        .accessibilityValue(level.muted ? "Muted" : "\(LevelHUDView.percent(level.value)) percent")
    }
}

/// Ear sizing for the level HUD, measured from the actual text so a long device name widens the
/// island instead of shrinking the type, and "no label" doesn't leave an empty ear.
public enum HUDMetrics {
    static let inset: CGFloat = 16
    static let glyphWidth: CGFloat = 20
    static let glyphGap: CGFloat = 6
    static let valueGap: CGFloat = 10
    static let minBar: CGFloat = 72
    static let labelFont = Font.system(size: 13, weight: .semibold)
    nonisolated(unsafe) private static let nsLabelFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    nonisolated(unsafe) private static let nsValueFont: NSFont = {
        let base = NSFont.systemFont(ofSize: 13, weight: .semibold)
        return NSFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: 13) ?? base
    }()

    private static func width(_ s: String, _ f: NSFont) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: f]).width)
    }

    /// Fixed slot for the value, sized for its widest form so the bar never changes length.
    static func valueWidth(style: HUDStyle, level: LevelState) -> CGFloat {
        let template = style.value == .decibels && level.kind == .volume ? "\u{2212}00 dB" : "100%"
        return width(template, nsValueFont)
    }

    /// One ear's width (both ears match, so the island stays symmetric about the camera).
    public static func earWidth(style: HUDStyle, level: LevelState) -> CGFloat {
        var left = inset + glyphWidth + inset
        if let label = style.labelText(for: level) { left += glyphGap + width(label, nsLabelFont) }
        var right = inset + minBar + inset
        if style.valueText(for: level) != nil { right += valueGap + valueWidth(style: style, level: level) }
        return min(200, max(64, left, right))
    }
}

/// Alert peeks (Focus, devices, charging, track changes…) in the ears at notch height, like the
/// level HUDs: glyph and name to the left of the camera, the value to the right. Nothing drops
/// below the menu bar.
public enum AlertMetrics {
    static let maxEar: CGFloat = 184
    /// Device art is drawn larger than a glyph.
    static let deviceGlyphWidth: CGFloat = 24
    nonisolated(unsafe) private static let nsTitleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    nonisolated(unsafe) private static let nsValueFont: NSFont = {
        let base = NSFont.systemFont(ofSize: 13, weight: .semibold)
        return NSFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: 13) ?? base
    }()

    private static func width(_ s: String, _ f: NSFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: f]).width) }

    /// What the right ear says: the activity's short value, else its subtitle.
    public static func value(for a: Activity) -> String? { a.trailingText ?? a.subtitle }


    /// One ear's width; both ears match so the island stays centred on the camera.
    public static func earWidth(for a: Activity) -> CGFloat {
        let i = HUDMetrics.inset
        let glyph = a.id.hasPrefix(DeviceArt.idPrefix) ? deviceGlyphWidth : HUDMetrics.glyphWidth
        let left = i + glyph + HUDMetrics.glyphGap + width(a.title, nsTitleFont) + i
        var right = i + i
        if a.media != nil { right += 19 }
        if let v = value(for: a) { right += width(v, nsValueFont) }
        return min(maxEar, max(64, left, right))
    }
}

/// Headphones, earbuds and speakers drawn as objects rather than icons: a larger glyph lit from
/// above (white to brushed grey), hopping in once as it connects. The status colour stays in
/// the right ear, so the device keeps its own look.
struct DeviceGlyph: View {
    let symbol: String
    /// Hop in on connect only; a disconnect just appears.
    var connected = true
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .regular))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(LinearGradient(colors: [.white, Color(white: 0.66)], startPoint: .top, endPoint: .bottom))
            .shadow(color: .white.opacity(0.18), radius: 3)
            .symbolEffect(.bounce.up, options: .nonRepeating, value: arrived)
            .task {
                guard connected, !reduceMotion else { return }
                try? await Task.sleep(for: .milliseconds(220)) // once the ears have opened
                arrived = true
            }
            .accessibilityHidden(true)
    }
}

struct AlertEarsView: View {
    let activity: Activity
    let cameraWidth: CGFloat

    /// Both ears take the activity's colour; without one (Off, Ended, Disconnected) they're grey.
    private var tint: Color { activity.tint.map(Color.init) ?? IslandTokens.Color.secondary }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: HUDMetrics.glyphGap) {
                Group {
                    if activity.media != nil {
                        ArtworkView(artwork: activity.artwork, symbol: activity.symbol, size: 18, radius: 5, tint: activity.tint)
                    } else if activity.id.hasPrefix(DeviceArt.idPrefix) {
                        DeviceGlyph(symbol: activity.symbol, connected: activity.tint != nil)
                    } else {
                        Image(systemName: activity.symbol)
                            .font(IslandTokens.Glyph.hud)
                            .foregroundStyle(tint)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: activity.id.hasPrefix(DeviceArt.idPrefix) ? AlertMetrics.deviceGlyphWidth : HUDMetrics.glyphWidth, alignment: .leading)
                Text(activity.title)
                    .font(HUDMetrics.labelFont)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, HUDMetrics.inset)

            Color.clear.frame(width: cameraWidth)

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                if let v = AlertMetrics.value(for: activity) {
                    Text(v)
                        .font(IslandTokens.Font.compact)
                        .foregroundStyle(tint)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                if activity.media != nil {
                    NowPlayingBars(playing: activity.media?.isPlaying ?? false, color: activity.tint.map(NSColor.init) ?? NSColor(white: 1, alpha: 0.6))
                        .frame(width: 19, height: 16)
                }
            }
            .padding(.trailing, HUDMetrics.inset)
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([activity.title, AlertMetrics.value(for: activity)].compactMap { $0 }.joined(separator: ", "))
    }
}

/// HUD colours: white (default), the accent (the album's colour while music plays, else the
/// system accent), or one colour per HUD kind. All ≥ 4.5:1 on black.
@MainActor
enum HUDPalette {
    static func fill(_ c: HUDStyle.Color, kind: LevelState.Kind, tint: ActivityTint? = nil) -> Color {
        switch c {
        case .white: IslandTokens.Color.primary
        case .accent:
            if let tint { Color(tint) } else { IslandTokens.Color.accent }
        case .colored:
            switch kind {
            case .volume: Color(.sRGB, red: 0.25, green: 0.62, blue: 1.0)    // blue, lifted for 4.5:1 on black
            case .brightness: Color(.sRGB, red: 1.0, green: 0.84, blue: 0.04) // sun yellow
            case .keyboard: Color(.sRGB, red: 0.80, green: 0.55, blue: 1.0)   // violet
            }
        }
    }

    /// The glyph takes the bar's colour except in White, where it stays white. Same rule everywhere.
    static func glyph(_ c: HUDStyle.Color, fill: Color) -> Color { c == .white ? IslandTokens.Color.primary : fill }
}

/// The HUD's bar. The fill is a full-width capsule slid left inside a capsule clip, so its round
/// cap survives at low levels and the glow isn't squashed (transform-only, render-server friendly).
/// Overshoot: a one-off ~300 ms stretch-and-settle when you press past either end (also on the
/// first press, when the view is new). Off under Reduce Motion; glow and gradient off under
/// Increase Contrast.
struct HUDBar: View {
    let level: LevelState
    let style: HUDStyle
    let fill: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var bounces = 0

    var body: some View {
        let dim = level.muted
        let plain = contrast == .increased
        let glow = style.glow && !dim && !plain
        GeometryReader { geo in
            let w = geo.size.width
            let offset = -(1 - max(0, min(1, level.value))) * w
            ZStack(alignment: .leading) {
                Capsule().fill(IslandTokens.Color.tertiary)
                Group {
                    if style.gradient, !dim, !plain {
                        Capsule().fill(LinearGradient(colors: [fill.opacity(0.7), fill], startPoint: .leading, endPoint: .trailing))
                    } else {
                        Capsule().fill(dim ? IslandTokens.Color.secondary : fill)
                    }
                }
                .offset(x: offset)
                .clipShape(Capsule())
                // Glow from the visible fill only (a shadow of the clipped shape, drawn once per change).
                .shadow(color: glow ? fill.opacity(style.color == .white ? 0.35 : 0.8) : .clear, radius: 4)
            }
        }
        .keyframeAnimator(initialValue: 1.0, trigger: bounces) { content, stretch in
            content.scaleEffect(x: stretch, y: 2 - stretch, anchor: level.bump < 0 ? .trailing : .leading)
        } keyframes: { _ in
            KeyframeTrack {
                SpringKeyframe(1.05, duration: 0.10, spring: .snappy)
                SpringKeyframe(1.0, duration: 0.22, spring: .smooth)
            }
        }
        .onAppear { bounceIfNeeded() }
        .onChange(of: level.bumpCount) { bounceIfNeeded() }
    }

    private func bounceIfNeeded() {
        guard style.overshoot, !reduceMotion, level.bump != 0 else { return }
        bounces += 1
    }
}

/// Track and fill. The fill is a scaled capsule (not a re-laid-out frame), so catch-up animations
/// are a transform the render server interpolates.
struct LevelBar: View {
    let value: Double
    var dimmed: Bool = false
    var tint: ActivityTint?
    /// Untinted bars use the system accent instead of white (progress, not a level).
    var fallbackAccent: Bool = false

    var body: some View {
        Capsule()
            .fill(IslandTokens.Color.tertiary)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(fill)
                    .scaleEffect(x: max(0.0001, min(1, value)), y: 1, anchor: .leading)
            }
            .clipShape(Capsule())
    }

    private var fill: Color {
        if dimmed { return IslandTokens.Color.secondary }
        if let tint { return Color(tint) }
        return fallbackAccent ? IslandTokens.Color.accent : IslandTokens.Color.primary
    }
}

/// The same HUD, compact enough to live in the open panel's camera row.
struct InlineLevelView: View {
    let level: LevelState
    let tint: ActivityTint?
    var style: HUDStyle = .default

    private var fill: Color { HUDPalette.fill(style.color, kind: level.kind, tint: tint) }

    var body: some View {
        HStack(spacing: IslandTokens.Space.s) {
            Image(systemName: level.symbol)
                .font(IslandTokens.Glyph.small)
                .foregroundStyle(level.muted ? IslandTokens.Color.secondary : HUDPalette.glyph(style.color, fill: fill))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 18, alignment: .leading)
            HUDBar(level: level, style: style, fill: fill)
                .frame(height: 4)
        }
        .animation(.linear(duration: 0.08), value: level.value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level.title)
        .accessibilityValue(level.muted ? "Muted" : "\(LevelHUDView.percent(level.value)) percent")
    }
}

// MARK: - Now Playing

struct ArtworkView: View {
    let artwork: ActivityImage?
    let symbol: String
    let size: CGFloat
    let radius: CGFloat
    var tint: ActivityTint?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(IslandTokens.Color.card)
            if let artwork {
                Image(decorative: artwork.image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .id(artwork.id) // new identity per track, so the crossfade runs between tracks
                    .transition(.opacity)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(tint.map(Color.init) ?? IslandTokens.Color.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(IslandTokens.Color.separator, lineWidth: 0.5))
        .animation(.easeOut(duration: 0.2), value: artwork?.id)
        .accessibilityHidden(true)
    }
}

/// Track change: art, title, artist, under the camera.
struct TrackPeekView: View {
    let activity: Activity

    var body: some View {
        HStack(spacing: IslandTokens.Space.s) {
            ArtworkView(artwork: activity.artwork, symbol: activity.symbol, size: 18, radius: 5, tint: activity.tint)
            Text(activity.title)
                .font(IslandTokens.Font.peekTitle)
                .lineLimit(1)
                .layoutPriority(1)
            if let artist = activity.subtitle {
                Text(artist)
                    .font(IslandTokens.Font.body)
                    .foregroundStyle(IslandTokens.Color.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: IslandTokens.Space.s)
            NowPlayingBars(playing: activity.media?.isPlaying ?? false, color: activity.tint.map(NSColor.init) ?? NSColor(white: 1, alpha: 0.6))
                .frame(width: 19, height: 16)
        }
        .padding(.horizontal, IslandTokens.Space.l)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Now playing: \(activity.title)\(activity.subtitle.map { ", \($0)" } ?? "")")
    }
}

/// Expanded Now Playing (layout in design.md):
/// art · title over artist · live bars, then the scrubber, then five controls across the width.
struct MediaCard: View {
    let activity: Activity
    var volume: OutputVolume?
    var upNext: [UpNextTrack] = []
    /// Nil when the lyrics setting is off.
    var lyrics: LyricsState?
    let onAction: (MediaAction) -> Void
    static let artSize: CGFloat = 56
    /// The three lyric lines under the song (added to the panel's height when the setting is on).
    static let lyricsHeight: CGFloat = 54
    /// The volume row under the transport (added to the panel's height when shown).
    static let volumeRowHeight: CGFloat = 26
    @State private var hovering = false
    /// Show Up next in place of the scrubber and transport (the panel keeps its size).
    @State private var queueShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let media = activity.media ?? MediaState(isPlaying: false)
        let showsQueue = queueShown && !upNext.isEmpty
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: IslandTokens.Space.m) {
                ArtworkView(artwork: activity.artwork, symbol: activity.symbol, size: Self.artSize, radius: 12, tint: activity.tint)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(activity.title)
                            .font(IslandTokens.Font.peekTitle)
                            .lineLimit(1)
                        if media.isExplicit { ExplicitBadge() }
                    }
                    if let subtitle = activity.subtitle {
                        Text(subtitle)
                            .font(IslandTokens.Font.body)
                            .foregroundStyle(IslandTokens.Color.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: IslandTokens.Space.s)
                ModeGlyphs(media: media, revealed: hovering, queueAvailable: !upNext.isEmpty, queueShown: showsQueue,
                           onToggleQueue: {
                               withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .snappy(duration: 0.22)) { queueShown.toggle() }
                           }, onAction: onAction)
                    .frame(maxHeight: Self.artSize, alignment: .top)
                // Grey: the art is the colour in this panel. Static colour, not a dynamic
                // NSColor, so it can't resolve against a Light-mode appearance.
                NowPlayingBars(playing: media.isPlaying, color: NSColor(white: 1, alpha: 0.6))
                    .frame(width: 19, height: 16)
                    .padding(.top, 6)
                    .frame(maxHeight: Self.artSize, alignment: .top)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: IslandTokens.Space.s)
            if showsQueue {
                UpNextList(tracks: Array(upNext.prefix(volume == nil && lyrics == nil ? 2 : 3)), canControl: media.canControl) { onAction(.playUpNext($0)) }
                    .transition(.opacity)
            } else {
                if let lyrics {
                    LyricsLines(state: lyrics, media: media)
                        .frame(height: Self.lyricsHeight)
                }
                Scrubber(media: media, onSeek: { onAction(.seek($0)) })
                Transport(media: media, tint: activity.tint, onAction: onAction)
                if let volume {
                    VolumeSlider(volume: volume, onChange: { onAction(.setVolume($0)) })
                        .frame(height: Self.volumeRowHeight)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .onHover { hovering = $0 }
    }
}

/// Timed lyrics under the song. The lines glide up as the song moves on, and the line being sung
/// fills word by word. Redraws every frame, but only while the song is playing and the player is
/// open; paused, it draws once.
struct LyricsLines: View {
    let state: LyricsState
    let media: MediaState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let rowHeight: CGFloat = 18

    var body: some View {
        switch state {
        case .synced(let lines):
            TimelineView(.animation(paused: !(media.isPlaying && media.rate > 0))) { ctx in
                let t = media.position(at: ctx.date) ?? 0
                let pos = reduceMotion ? Double(LyricsRules.lineIndex(lines, at: t) - 1) : LyricsRules.scrollPosition(lines, at: t)
                let first = max(0, Int(floor(pos)) - 1), last = min(lines.count - 1, Int(ceil(pos)) + 3)
                ZStack {
                    if first <= last {
                        ForEach(first...last, id: \.self) { i in
                            row(lines, i, pos: pos, t: t)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.18),
                                             .init(color: .black, location: 0.82), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Lyrics")
                .accessibilityValue(LyricsRules.window(lines, at: t).current ?? "")
            }
        case .unavailable:
            Text("No synced lyrics")
                .font(IslandTokens.Font.caption)
                .foregroundStyle(IslandTokens.Color.tertiaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loading:
            Color.clear
        }
    }

    private func row(_ lines: [LyricLine], _ i: Int, pos: Double, t: TimeInterval) -> some View {
        let d = Double(i) - pos
        let active = max(0, 1 - abs(d))
        let text = lines[i].text.isEmpty ? "\u{266A}" : lines[i].text
        let fill = Double(i) <= pos + 1.0001 && i <= LyricsRules.lineIndex(lines, at: t)
            ? LyricsRules.wordEdge(text, fill: LyricsRules.lineFill(lines, index: i, at: t)) : 0
        let base = Text(text)
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1).truncationMode(.tail)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, IslandTokens.Space.l)
        return base
            .foregroundStyle(IslandTokens.Color.tertiaryText)
            .overlay {
                base.foregroundStyle(IslandTokens.Color.primary)
                    .opacity(active)
                    .mask(alignment: .leading) {
                        GeometryReader { g in
                            LinearGradient(stops: [.init(color: .black, location: max(0, fill - 0.04)),
                                                   .init(color: .black.opacity(0.35), location: fill),
                                                   .init(color: .clear, location: min(1, fill + 0.05))],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: g.size.width)
                        }
                    }
            }
            .scaleEffect(0.96 + 0.04 * active)
            .opacity(0.55 + 0.45 * active)
            .offset(y: CGFloat(d) * Self.rowHeight)
    }
}

/// The next songs in the queue (Spotify). Tap one to skip ahead to it.
struct UpNextList: View {
    let tracks: [UpNextTrack]
    let canControl: Bool
    let onPlay: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Up next")
                .font(IslandTokens.Font.caption)
                .foregroundStyle(IslandTokens.Color.tertiaryText)
                .padding(.leading, 6)
                .padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(tracks.enumerated()), id: \.element.id) { i, track in
                Button { onPlay(i) } label: {
                    HStack(spacing: 6) {
                        Text("\(i + 1)")
                            .font(IslandTokens.Font.grid)
                            .foregroundStyle(IslandTokens.Color.tertiaryText)
                            .frame(width: 14, alignment: .trailing)
                        (Text(track.title).foregroundStyle(IslandTokens.Color.primary)
                         + Text(track.artist.isEmpty ? "" : "  \(track.artist)").foregroundStyle(IslandTokens.Color.secondary))
                            .font(IslandTokens.Font.body)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 24)
                    .padding(.horizontal, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowButtonStyle())
                .disabled(!canControl)
                .accessibilityLabel(track.artist.isEmpty ? track.title : "\(track.title), \(track.artist)")
                .accessibilityHint("Skips to this song")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension NSColor {
    convenience init(_ tint: ActivityTint) { self.init(srgbRed: tint.red, green: tint.green, blue: tint.blue, alpha: 1) }
}

/// "E" after explicit titles, like Music.
struct ExplicitBadge: View {
    var body: some View {
        Image(systemName: "e.square.fill")
            .font(.system(size: 12))
            .foregroundStyle(IslandTokens.Color.secondary)
            .accessibilityLabel("Explicit")
    }
}

/// Shuffle / repeat: shown while on, and (dimmed) while the pointer is over the panel, so they
/// can be found and clicked; the idle panel stays clean.
struct ModeGlyphs: View {
    let media: MediaState
    let revealed: Bool
    var queueAvailable = false
    var queueShown = false
    var onToggleQueue: () -> Void = {}
    let onAction: (MediaAction) -> Void

    var body: some View {
        let caps = media.capabilities
        HStack(spacing: 0) {
            if queueAvailable {
                glyph("list.bullet", on: queueShown, label: "Up next", value: queueShown ? "Shown" : "Hidden", action: onToggleQueue)
                    .help(queueShown ? "Back to the player" : "Up next")
            }
            if caps.contains(.shuffle), media.shuffleOn == true || revealed {
                glyph("shuffle", on: media.shuffleOn == true, label: "Shuffle") { onAction(.shuffle) }
            }
            if caps.contains(.repeat), (media.repeatMode ?? .off) != .off || revealed {
                let mode = media.repeatMode ?? .off
                glyph(mode == .one ? "repeat.1" : "repeat", on: mode != .off, label: "Repeat",
                      value: mode == .off ? "Off" : (mode == .one ? "One" : "All")) { onAction(.cycleRepeat) }
            }
        }
    }

    private func glyph(_ symbol: String, on: Bool, label: String, value: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(on ? IslandTokens.Color.primary : IslandTokens.Color.tertiaryText)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
        .disabled(!media.canControl)
        .accessibilityLabel(label)
        .accessibilityValue(value ?? (on ? "On" : "Off"))
    }
}

/// The playing app's icon (click to bring it forward). Looked up once per bundle id.
struct SourceAppIcon: View {
    let bundleID: String?

    @MainActor private static var cache: [String: (URL, NSImage)?] = [:]

    @MainActor private static func lookup(_ id: String) -> (URL, NSImage)? {
        if let hit = cache[id] { return hit }
        let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { ($0, NSWorkspace.shared.icon(forFile: $0.path)) }
        cache[id] = found
        return found
    }

    var body: some View {
        if let bundleID, let (url, icon) = Self.lookup(bundleID) {
            appButton(url: url, icon: icon)
        } else {
            // Keep the slot so play/pause stays centred: a quiet glyph instead of a hole.
            Image(systemName: "music.note")
                .font(IslandTokens.Glyph.small)
                .foregroundStyle(Color.white.opacity(0.35))
                .frame(width: 36, height: 32)
                .accessibilityHidden(true)
        }
    }

    private func appButton(url: URL, icon: NSImage) -> some View {
            Button {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            } label: {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 18, height: 18)
                    .frame(width: 36, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("Open \(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))")
    }
}

/// Elapsed · bar · remaining. Ticks once a second while the panel is open. No glide between ticks:
/// a SwiftUI animation runs in the app at 120 Hz and cost 60+ dropped frames per 15 s of morphing
/// (measured, ADR 0005). Drag or click to seek; the bar holds the new position
/// until the player confirms it. Live streams (no duration) show LIVE instead of a bar.
struct Scrubber: View {
    let media: MediaState
    let onSeek: (TimeInterval) -> Void
    @State private var dragFraction: Double?
    @State private var pendingSeek: (fraction: Double, at: Date)?
    @State private var hovering = false

    private var duration: TimeInterval { media.duration ?? 0 }
    private var seekable: Bool { duration > 0 && media.canControl && media.capabilities.contains(.seek) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let position = media.position(at: media.isPlaying ? ctx.date : media.elapsedAt)
            let pending = pendingSeek.flatMap { Date.now.timeIntervalSince($0.at) < 1.2 ? $0.fraction : nil }
            let fraction = dragFraction ?? pending ?? (duration > 0 ? (position ?? 0) / duration : 0)
            let shown = duration > 0 ? fraction * duration : (position ?? 0)
            // Both time slots are sized by the same template, so the bar is centred and hours fit.
            let template = max(duration, shown) >= 3600 ? "0:00:00" : "00:00"
            HStack(spacing: IslandTokens.Space.s) {
                if duration > 0 || position != nil {
                    timeSlot(Self.format(shown), template: template, alignment: .leading)
                }
                if duration > 0 {
                    GeometryReader { geo in
                        // Light grey fill: the scrubber is chrome, the art carries the colour.
                        LevelBar(value: fraction, tint: IslandTokens.scrubFill)
                            .opacity(seekable ? 1 : 0.5)
                            .frame(height: hovering || dragFraction != nil ? 7 : 5)
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0)
                                .onChanged { v in
                                    guard seekable else { return }
                                    dragFraction = min(1, max(0, v.location.x / max(1, geo.size.width)))
                                }
                                .onEnded { v in
                                    guard seekable else { return }
                                    let f = min(1, max(0, v.location.x / max(1, geo.size.width)))
                                    pendingSeek = (f, .now)
                                    onSeek(f * duration)
                                    dragFraction = nil
                                })
                            .onHover { hovering = $0 && seekable }
                    }
                    .frame(height: IslandTokens.hitTarget)
                    .help(seekable ? "" : "This player doesn't support seeking")
                    timeSlot("\u{2212}" + Self.format(max(0, duration - shown)), template: "\u{2212}" + template, alignment: .trailing)
                } else {
                    // A live stream: a static track and a red LIVE tag, not an empty row.
                    Capsule().fill(IslandTokens.Color.tertiary).frame(height: 5)
                    Text("LIVE")
                        .font(IslandTokens.Font.caption.weight(.semibold))
                        .tracking(0.6)
                        .foregroundStyle(Color(ActivityTint.red))
                }
            }
            .frame(height: IslandTokens.hitTarget)
            .font(IslandTokens.Font.caption.monospacedDigit())
            .foregroundStyle(media.canControl ? IslandTokens.Color.secondary : IslandTokens.Color.tertiary)
            .animation(.easeOut(duration: 0.12), value: hovering)
            .onChange(of: media.elapsedAt) { pendingSeek = nil }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Playback position")
            .accessibilityValue(duration > 0 ? "\(Self.spoken(position ?? 0)) of \(Self.spoken(duration))" : "Live")
            .modifier(SeekAdjustable(enabled: seekable) { dir in
                let step: TimeInterval = dir == .increment ? 10 : -10
                onSeek(min(max(0, (position ?? 0) + step), duration))
            })
        }
    }

    private func timeSlot(_ text: String, template: String, alignment: Alignment) -> some View {
        Text(template).hidden().overlay(alignment: alignment) { Text(text) }
    }

    static func spoken(_ t: TimeInterval) -> String {
        Duration.seconds(max(0, t.rounded())).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }

    static func format(_ t: TimeInterval) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        let s = Int(t.rounded(.down))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Five controls spread across the panel. Left slot: ★ favourite where the player supports it,
/// otherwise the source app. Podcasts get ⟲15 / ⟳30 in place of previous/next. Right: output.
/// The hovered control gets a dark rounded backdrop (RowButtonStyle).
/// VoiceOver's adjustable action, only when seeking actually works (otherwise it announces
/// "adjustable" and does nothing).
struct SeekAdjustable: ViewModifier {
    let enabled: Bool
    let adjust: (AccessibilityAdjustmentDirection) -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityAdjustableAction(adjust)
        } else {
            content.accessibilityAddTraits(.isStaticText)
        }
    }
}

struct Transport: View {
    let media: MediaState
    var tint: ActivityTint?
    let onAction: (MediaAction) -> Void
    /// Optimistic favourite: flips on tap, cleared when the player reports back.
    @State private var likeOverride: Bool?

    var body: some View {
        let enabled = media.canControl
        let caps = media.capabilities
        let skipsByInterval = !caps.contains(.nextPrevious) && caps.contains(.skipInterval)
        HStack(spacing: 0) {
            Group {
                if caps.contains(.like) {
                    let liked = likeOverride ?? (media.liked ?? false)
                    Button {
                        likeOverride = !liked
                        onAction(.like)
                    } label: {
                        Image(systemName: liked ? "star.fill" : "star")
                            .font(IslandTokens.Glyph.transportSkip)
                            .foregroundStyle(liked ? (tint.map(Color.init) ?? IslandTokens.Color.primary) : IslandTokens.Color.secondary)
                            .symbolEffect(.bounce, value: liked)
                            .frame(width: 36, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(RowButtonStyle())
                    .disabled(!enabled)
                    .help(liked ? "Remove from favourites" : "Add to favourites")
                    .accessibilityLabel("Favourite")
                    .accessibilityValue(liked ? "On" : "Off")
                    .accessibilityAddTraits(liked ? .isSelected : [])
                } else {
                    SourceAppIcon(bundleID: media.bundleID)
                }
            }
            .frame(width: 36)
            Spacer(minLength: 0)
            if skipsByInterval {
                control("gobackward.15", font: .system(size: 16, weight: .semibold), label: "Back 15 seconds") { onAction(.skip(-15)) }
                    .disabled(!enabled)
            } else {
                control("backward.fill", font: IslandTokens.Glyph.transportSkip, label: "Previous track") { onAction(.previous) }
                    .disabled(!enabled || !caps.contains(.nextPrevious))
            }
            Spacer(minLength: 0)
            control(media.isPlaying ? "pause.fill" : "play.fill", font: IslandTokens.Glyph.transportPlay, label: media.isPlaying ? "Pause" : "Play", width: 46) { onAction(.toggle) }
                .disabled(!enabled)
            Spacer(minLength: 0)
            if skipsByInterval {
                control("goforward.30", font: .system(size: 16, weight: .semibold), label: "Forward 30 seconds") { onAction(.skip(30)) }
                    .disabled(!enabled)
            } else {
                control("forward.fill", font: IslandTokens.Glyph.transportSkip, label: "Next track") { onAction(.next) }
                    .disabled(!enabled || !caps.contains(.nextPrevious))
            }
            Spacer(minLength: 0)
            control("airplayaudio", font: IslandTokens.Glyph.transportSkip, label: "Choose audio output", dimmed: true) { onAction(.showOutputs) }
        }
        // Outer glyph edges line up with the art and the time column.
        .padding(.horizontal, -9)
        .onChange(of: media.liked) { likeOverride = nil }
    }

    private func control(_ symbol: String, font: Font, label: String, width: CGFloat = 36, dimmed: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(font)
                .foregroundStyle(dimmed ? IslandTokens.Color.secondary : IslandTokens.Color.primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: width, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityLabel(label)
    }
}


/// The player's volume: a slim bar between a quiet and a loud speaker. Its track lines up with
/// the scrubber's above it (the speakers sit in the time labels' columns). Dragging sets the
/// default output's level live; the bar thickens under the pointer.
struct VolumeSlider: View {
    let volume: OutputVolume
    let onChange: (Double) -> Void
    @State private var drag: Double?
    @State private var hovering = false

    var body: some View {
        let value = drag ?? (volume.muted ? 0 : volume.value)
        HStack(spacing: IslandTokens.Space.s) {
            column(alignment: .leading) {
                step(value <= 0.001 ? "speaker.slash.fill" : "speaker.fill", to: max(0, value - 0.0625))
            }
            GeometryReader { geo in
                LevelBar(value: value, tint: IslandTokens.scrubFill)
                    .opacity(volume.settable ? 1 : 0.5)
                    .frame(height: hovering || drag != nil ? 7 : 5)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            guard volume.settable else { return }
                            let f = min(1, max(0, v.location.x / max(1, geo.size.width)))
                            drag = f
                            onChange(f)
                        }
                        .onEnded { _ in drag = nil })
                    .onHover { hovering = $0 && volume.settable }
            }
            column(alignment: .trailing) {
                step("speaker.wave.3.fill", to: min(1, value + 0.0625))
            }
        }
        .font(IslandTokens.Font.caption.monospacedDigit())
        .foregroundStyle(IslandTokens.Color.secondary)
        .disabled(!volume.settable)
        .modifier(HelpIf(text: volume.settable ? nil : "This output's volume can't be changed here"))
        .animation(.easeOut(duration: 0.12), value: hovering || drag != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume")
        .accessibilityValue(volume.muted ? "Muted" : "\(LevelHUDView.percent(value)) percent")
        .accessibilityAdjustableAction { dir in
            onChange(min(1, max(0, value + (dir == .increment ? 0.0625 : -0.0625))))
        }
    }

    /// The same width as the scrubber's time labels, so both tracks share their edges.
    private func column<C: View>(alignment: Alignment, @ViewBuilder _ content: () -> C) -> some View {
        Text("00:00").hidden().overlay(alignment: alignment, content: content)
    }

    private func step(_ symbol: String, to target: Double) -> some View {
        Button { onChange(target) } label: {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(height: IslandTokens.hitTarget - 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHidden(true)
    }
}

/// `.help` only when there's something to say (an empty tooltip still registers).
struct HelpIf: ViewModifier {
    let text: String?
    func body(content: Content) -> some View {
        if let text { content.help(text) } else { content }
    }
}
