import AppKit

/// A borderless, non-activating panel that floats over the notch above the menu bar.
final class NotchPanel: NSPanel {

    override var canBecomeKey: Bool { true }    // allow text fields / drag interaction when open
    override var canBecomeMain: Bool { false }

    init(_ contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel], // MUST be set at init on macOS 26
                   backing: .buffered,
                   defer: false)

        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        // Level: `.statusBar + 8` — above the menu bar, but BELOW the screen-saver level (≥1000),
        // which is a system-reserved overlay band that is EXCLUDED from drag-and-drop destination
        // resolution (a file drag onto a `.screenSaver`-level window is never delivered — it falls
        // through to the window below; that's why notch file-drop didn't work). This is exactly the
        // level NotchDrop uses for its notch file-drop. Space-swipe pinning is held by `.canJoinAllSpaces`
        // + `.stationary` + `animationBehavior = .none` + the unchanged-frame guard in `screensChanged`.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 8)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none   // never let the WindowServer animate this panel's frame

        // Defensive: if the non-activating tag didn't register, force it (private, 26-safe).
        if !styleMask.contains(.nonactivatingPanel) {
            perform(Selector(("_setPreventsActivation:")), with: NSNumber(value: true))
        }
    }
}
