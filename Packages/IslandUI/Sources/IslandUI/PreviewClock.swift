import AppKit
import SwiftUI

/// The slow 24 s drift behind the Settings previews, as a 0…1 phase.
///
/// Cost: about 30 redraws a second while the window can be seen, nothing otherwise. The Settings
/// window is kept after it closes, and a `TimelineView` in a closed window keeps ticking (45% CPU,
/// measured on 1.1.3), so the clock follows the window's occlusion instead of the view's lifetime.
struct PreviewClock<Content: View>: View {
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var windowVisible = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || !windowVisible)) { ctx in
            content(reduceMotion ? 0.3 : ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 24) / 24)
        }
        .background(WindowVisibilityReader { windowVisible = $0 })
    }
}

/// Reports whether any part of the enclosing window can be seen: false once it is closed,
/// minimised, fully covered or on another Space.
private struct WindowVisibilityReader: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> WindowVisibilityView { WindowVisibilityView(onChange: onChange) }
    func updateNSView(_ view: WindowVisibilityView, context: Context) { view.onChange = onChange }
}

@MainActor
final class WindowVisibilityView: NSView {
    var onChange: @MainActor (Bool) -> Void
    private var last: Bool?

    init(onChange: @escaping @MainActor (Bool) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            center.addObserver(self, selector: #selector(occlusionChanged),
                               name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        occlusionChanged()
    }

    @objc private func occlusionChanged() {
        let visible = window?.occlusionState.contains(.visible) ?? false
        guard visible != last else { return }
        last = visible
        // After the current pass: this can arrive while SwiftUI is laying the window out.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.last == visible else { return }
            self.onChange(visible)
        }
    }
}
