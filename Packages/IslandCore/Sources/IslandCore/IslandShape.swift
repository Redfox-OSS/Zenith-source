import CoreGraphics

/// The island's presentation states (PLAN.md §4.1). Peek is declared for completeness; M0 morphs
/// Dormant ↔ Compact ↔ Expanded only.
public enum IslandState: String, Sendable, CaseIterable {
    case dormant, compact, peek, expanded
}

/// The four numbers that fully describe the island's silhouette. Every state is one of these,
/// and every frame of a morph is an interpolation between two of them.
public struct IslandShapeSpec: Sendable, Equatable {
    /// Width of the straight-sided body (excluding the shoulders' flare).
    public var bodyWidth: CGFloat
    /// Height from the top of the screen to the bottom edge.
    public var height: CGFloat
    /// Continuous-curvature bottom corner radius (iOS-style "continuous" corner, 1.528 × r long).
    public var cornerRadius: CGFloat
    /// Concave top shoulders flaring into the bezel. 0 = square top corners.
    public var shoulderRadius: CGFloat

    public init(bodyWidth: CGFloat, height: CGFloat, cornerRadius: CGFloat, shoulderRadius: CGFloat) {
        self.bodyWidth = bodyWidth
        self.height = height
        self.cornerRadius = cornerRadius
        self.shoulderRadius = shoulderRadius
    }

    /// Full width at the top edge, shoulders included.
    public var topWidth: CGFloat { bodyWidth + 2 * shoulderRadius }

    public func interpolated(to other: IslandShapeSpec, fraction t: CGFloat) -> IslandShapeSpec {
        IslandShapeSpec(
            bodyWidth: bodyWidth + (other.bodyWidth - bodyWidth) * t,
            height: height + (other.height - height) * t,
            cornerRadius: cornerRadius + (other.cornerRadius - cornerRadius) * t,
            shoulderRadius: shoulderRadius + (other.shoulderRadius - shoulderRadius) * t
        )
    }
}

/// Shape tokens from PLAN.md §5.2, resolved against the actual notch.
public struct IslandLayout: Sendable, Equatable {
    public var notch: NotchGeometry
    /// Width of each compact ear for what the primary activity shows (both ears match, so the
    /// island stays centred on the camera). Sized by `compactEar(fittingText:)`.
    public var compactEar: CGFloat = IslandLayout.compactEarWidth

    /// Shoulder radius once the island grows out of the notch (§5.2).
    public static let shoulderRadius: CGFloat = 6
    /// Dormant bottom radius. Deliberately ≥ the hardware notch's own corner radius so the
    /// dormant shape sits entirely inside the camera housing and can never show a black speck
    /// in the menu bar. (A continuous corner with r=10 on a 32pt-tall body is the largest that fits.)
    public static let dormantCornerRadius: CGFloat = 10
    /// Smallest width of each compact "ear" either side of the camera (a glyph fits in 40 pt).
    public static let compactEarWidth: CGFloat = 40
    /// Text in an ear keeps this far from the camera housing. The notch's sides are straight at
    /// mid-height on every MacBook (13" to 16"), so a fixed gap clears the camera on all of them.
    public static let earInnerPad: CGFloat = 8
    /// …and this far from the island's rounded outer edge (`compactCornerRadius` is 10).
    public static let earOuterPad: CGFloat = 10
    /// Long text (a script's custom status) truncates rather than stretching across the menu bar.
    public static let maxCompactEar: CGFloat = 100
    /// The ear width that fits `textWidth` points of text (plus 1 pt so Core Text never truncates
    /// on rounding). On a notch it adds both paddings; inside a pill there's no camera to clear.
    public static func compactEar(fittingText textWidth: CGFloat, onNotch: Bool = true) -> CGFloat {
        let pads = onNotch ? earInnerPad + earOuterPad : 0
        return min(maxCompactEar, max(compactEarWidth, ceil(textWidth) + 1 + pads))
    }
    public static let compactCornerRadius: CGFloat = 10
    public static let peekExtraHeight: CGFloat = 24
    public static let peekMinWidth: CGFloat = 320
    /// Side bubbles (secondary activities): circles just right of the compact island.
    public static let bubbleGap: CGFloat = 6

    /// On a notch the ears sit either side of the camera; on a pill there's no camera, so content
    /// goes inside the pill, which only grows when the content is wider than it.
    public var compactWidth: CGFloat {
        notch.kind == .notch ? notch.width + 2 * compactEar : max(notch.width, 2 * compactEar + 12)
    }

    public var bubbleDiameter: CGFloat { max(16, notch.height - 6) }

    /// Centre of side bubble `index` (0 or 1), in the stage's y-down space (`centerX` = island centre).
    public func bubbleCenter(index: Int, centerX: CGFloat) -> CGPoint {
        let d = bubbleDiameter
        let x = centerX + compactWidth / 2 + Self.shoulderRadius + Self.bubbleGap + d / 2 + CGFloat(index) * (d + Self.bubbleGap)
        return CGPoint(x: x, y: notch.height / 2)
    }
    public static let peekCornerRadius: CGFloat = 14
    /// The largest the panel can get. The stage window is sized for it once; the panel itself is
    /// content-sized (`panelSize`) so a media player or an empty state never opens a huge slab.
    public static let expandedSize = CGSize(width: 640, height: 300)
    public static let expandedCornerRadius: CGFloat = 24

    /// The open panel's size for what it currently shows (clamped to `expandedSize`).
    public var panelSize: CGSize

    /// How Peek looks. Alerts drop a row under the notch; level HUDs (volume, brightness) widen the
    /// island sideways at notch height and never hang below the menu bar (the HUD shape).
    public enum PeekStyle: Sendable, Equatable {
        case row
        case ears(width: CGFloat)
    }
    public var peekStyle: PeekStyle = .row

    public init(notch: NotchGeometry, panelSize: CGSize = IslandLayout.expandedSize, peekStyle: PeekStyle = .row) {
        self.notch = notch
        self.panelSize = panelSize
        self.peekStyle = peekStyle
    }

    /// Body width when ears of `ear` points flank the camera (or split a pill).
    public func earsWidth(_ ear: CGFloat) -> CGFloat {
        notch.kind == .notch ? notch.width + 2 * ear : max(notch.width, 2 * ear + 8)
    }

    public func spec(for state: IslandState) -> IslandShapeSpec {
        let w = notch.width
        let h = notch.height
        switch state {
        case .dormant:
            // On a real notch: exactly the housing, no shoulders. On a pill screen the dormant
            // island is a hairline-thin sliver hidden under the menu bar's top edge.
            if notch.kind == .notch {
                return IslandShapeSpec(bodyWidth: w, height: h, cornerRadius: Self.dormantCornerRadius, shoulderRadius: 0)
            } else {
                return IslandShapeSpec(bodyWidth: w * 0.6, height: 0, cornerRadius: 0, shoulderRadius: 0)
            }
        case .compact:
            if notch.hidesAtRest { return spec(for: .dormant) }
            return IslandShapeSpec(
                bodyWidth: compactWidth, height: h,
                cornerRadius: Self.compactCornerRadius, shoulderRadius: Self.shoulderRadius
            )
        case .peek:
            if case .ears(let ear) = peekStyle {
                return IslandShapeSpec(bodyWidth: earsWidth(ear), height: h,
                                       cornerRadius: Self.compactCornerRadius, shoulderRadius: Self.shoulderRadius)
            }
            return IslandShapeSpec(
                bodyWidth: max(compactWidth, Self.peekMinWidth), height: h + Self.peekExtraHeight,
                cornerRadius: Self.peekCornerRadius, shoulderRadius: Self.shoulderRadius
            )
        case .expanded:
            let size = CGSize(width: min(panelSize.width, Self.expandedSize.width), height: min(panelSize.height, Self.expandedSize.height))
            return IslandShapeSpec(
                bodyWidth: max(size.width, compactWidth),
                height: max(size.height, h + Self.peekExtraHeight),
                cornerRadius: min(Self.expandedCornerRadius, (size.height - h) / 2 + 6), shoulderRadius: Self.shoulderRadius
            )
        }
    }

    /// The panel at its largest; the stage window and the content host are sized from this.
    public var maxExpandedSpec: IslandShapeSpec {
        IslandShapeSpec(bodyWidth: max(Self.expandedSize.width, compactWidth), height: Self.expandedSize.height,
                        cornerRadius: Self.expandedCornerRadius, shoulderRadius: Self.shoulderRadius)
    }

    /// The fixed size of the stage window: the largest state plus headroom for spring overshoot
    /// (`island.expand` physically overshoots ≈ 0.5%; we leave 8–12% for flings and the M3 drag bulge) so the window is never resized per frame.
    public var stageSize: CGSize {
        let e = maxExpandedSpec
        return CGSize(width: ceil(e.topWidth * 1.08), height: ceil(e.height * 1.12))
    }
}

/// Builds the island silhouette as a `CGPath`.
///
/// Coordinates are y-down with the screen's top edge at `y = 0`, centred on `centerX`. The path
/// **always** emits the same element sequence (1 move, 8 cubics, 4 lines, 1 close: 14 elements),
/// even when a radius is zero, so Core Animation can interpolate between any two states natively
/// and SwiftUI's `animatableData` never changes shape topology mid-flight.
public enum IslandPathBuilder {
    /// Element count for every path this builder produces.
    public static let elementCount = 14

    /// Kappa for approximating a quarter circle with one cubic.
    static let kappa: CGFloat = 0.552_284_75
    /// The iOS continuous-corner ("squircle") profile: the corner starts 1.528 × r from the vertex
    /// and is made of three cubics with zero curvature where it meets the straight edges.
    static let continuousExtent: CGFloat = 1.528_664_83

    public static func path(for spec: IslandShapeSpec, centerX: CGFloat) -> CGPath {
        let path = CGMutablePath()
        addPath(to: path, spec: spec, centerX: centerX)
        return path
    }

    /// Radii after clamping so the profile always fits the body (no self-intersections).
    public static func clamped(_ spec: IslandShapeSpec) -> IslandShapeSpec {
        var s = spec
        s.bodyWidth = max(0, s.bodyWidth)
        s.height = max(0, s.height)
        s.shoulderRadius = max(0, min(s.shoulderRadius, s.height / 2))
        let maxCornerExtent = max(0, min(s.bodyWidth / 2, s.height - s.shoulderRadius))
        s.cornerRadius = max(0, min(s.cornerRadius, maxCornerExtent / continuousExtent))
        return s
    }

    public static func addPath(to path: CGMutablePath, spec rawSpec: IslandShapeSpec, centerX: CGFloat) {
        let s = clamped(rawSpec)
        let rs = s.shoulderRadius
        let r = s.cornerRadius
        let h = s.height
        let left = centerX - s.bodyWidth / 2
        let right = centerX + s.bodyWidth / 2
        let k = kappa * rs

        // 1. Top-left, at the outer end of the left shoulder.
        path.move(to: CGPoint(x: left - rs, y: 0))
        // 2. Left concave shoulder: quarter circle centred at (left - rs, rs).
        path.addCurve(to: CGPoint(x: left, y: rs),
                      control1: CGPoint(x: left - rs + k, y: 0),
                      control2: CGPoint(x: left, y: rs - k))
        // 3. Left side, straight down to the corner.
        path.addLine(to: CGPoint(x: left, y: h - continuousExtent * r))
        // 4–6. Bottom-left continuous corner.
        addContinuousCorner(to: path, vertex: CGPoint(x: left, y: h), r: r, edgeIn: CGVector(dx: 0, dy: 1), edgeOut: CGVector(dx: 1, dy: 0))
        // 7. Bottom edge.
        path.addLine(to: CGPoint(x: right - continuousExtent * r, y: h))
        // 8–10. Bottom-right continuous corner.
        addContinuousCorner(to: path, vertex: CGPoint(x: right, y: h), r: r, edgeIn: CGVector(dx: 1, dy: 0), edgeOut: CGVector(dx: 0, dy: -1))
        // 11. Right side, straight up to the shoulder.
        path.addLine(to: CGPoint(x: right, y: rs))
        // 12. Right concave shoulder: quarter circle centred at (right + rs, rs).
        path.addCurve(to: CGPoint(x: right + rs, y: 0),
                      control1: CGPoint(x: right, y: rs - k),
                      control2: CGPoint(x: right + rs - k, y: 0))
        // 13. Top edge back across (hidden under the bezel / notch).
        path.addLine(to: CGPoint(x: left - rs, y: 0))
        // 14. Close.
        path.closeSubpath()
    }

    /// Adds the three-cubic continuous corner. `edgeIn` is the direction of travel along the edge
    /// arriving at `vertex`; `edgeOut` the direction leaving it. Assumes the current point is
    /// `vertex - edgeIn * 1.528r`.
    private static func addContinuousCorner(to path: CGMutablePath, vertex v: CGPoint, r: CGFloat, edgeIn a: CGVector, edgeOut b: CGVector) {
        // Point at distance `along` before the vertex on the incoming edge, offset `inward` along
        // the outgoing direction (and vice versa); this mirrors the published squircle constants.
        func p(_ beforeVertex: CGFloat, _ afterVertex: CGFloat) -> CGPoint {
            CGPoint(x: v.x - a.dx * beforeVertex * r + b.dx * afterVertex * r,
                    y: v.y - a.dy * beforeVertex * r + b.dy * afterVertex * r)
        }
        path.addCurve(to: p(0.631_493_99, 0.074_911_00),
                      control1: p(1.088_492_99, 0),
                      control2: p(0.868_407_01, 0))
        path.addCurve(to: p(0.074_911_00, 0.631_493_99),
                      control1: p(0.372_824_01, 0.169_058_99),
                      control2: p(0.169_060_01, 0.372_821_99))
        path.addCurve(to: p(0, 1.528_664_83),
                      control1: p(0, 0.868_407_01),
                      control2: p(0, 1.088_492_99))
    }

    /// Number of path elements, for tests and debug assertions.
    public static func countElements(_ path: CGPath) -> Int {
        var n = 0
        path.applyWithBlock { _ in n += 1 }
        return n
    }
}
