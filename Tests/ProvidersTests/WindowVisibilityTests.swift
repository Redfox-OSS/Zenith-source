import AppKit
import Testing
@testable import IslandUI

/// The Settings previews pause when their window can't be seen; a closed window once kept them
/// redrawing at 45% CPU.
@MainActor
struct WindowVisibilityTests {
    @Test func followsTheWindowFromHiddenToShownToClosed() async throws {
        var reports: [Bool] = []
        let view = WindowVisibilityView { reports.append($0) }
        let window = OccludableWindow(contentRect: NSRect(x: 0, y: 0, width: 50, height: 50), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false

        window.contentView?.addSubview(view)
        try await settle()
        #expect(reports == [false])

        window.setVisible(true)
        try await settle()
        window.setVisible(true) // a repeat is not reported again
        try await settle()
        window.setVisible(false)
        try await settle()
        #expect(reports == [false, true, false])
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(50)) }
}

/// Stands in for the window server, so the test needs no visible screen.
private final class OccludableWindow: NSWindow {
    private var shown = false
    override var occlusionState: NSWindow.OcclusionState { shown ? [.visible] : [] }
    func setVisible(_ v: Bool) {
        shown = v
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self)
    }
}
